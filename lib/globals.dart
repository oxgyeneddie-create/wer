import 'dart:async';
import 'dart:typed_data';
import 'package:audio_service/audio_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'supabase_service.dart';

// ─────────────────────────────────────────────────────────────
// AUDIO HANDLER + GLOBALS
// Everything in one file. main.dart and all screens import only
// this file — no more circular import chain.
// ─────────────────────────────────────────────────────────────

Future<MyAudioHandler> initAudioService() async {
  return await AudioService.init(
    builder: () => MyAudioHandler(),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.example.wer.audio',
      androidNotificationChannelName: 'WER Music',
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: true,
    ),
  );
}

/// WER audio handler.
///
/// Why the old "first pause plays again" bug happened: the old code did
/// `await _player.play()` inside skipToQueueItem. just_audio's play() only
/// finishes when the song is paused or ends, so the screen code that did
///   await skipToQueueItem(0);  await play();
/// was stuck on the first line until you pressed pause, and then ran play()
/// again. Here play() never waits, so that cannot happen.
class MyAudioHandler extends BaseAudioHandler with QueueHandler, SeekHandler {
  final AudioPlayer _player = AudioPlayer();
  ConcatenatingAudioSource _playlist = ConcatenatingAudioSource(children: []);

  bool _autoPlay = true;
  // What the user last asked for. If the player ever starts by itself while
  // this is false, the guard in the constructor pauses it again.
  bool _wantsToPlay = false;
  bool _sleepAtEndOfSong = false;
  Timer? _sleepTimer;
  String? _lastRecordedId;

  /// null = no timer, -1 = stop at end of current song, otherwise minutes chosen.
  final ValueNotifier<int?> sleepMinutes = ValueNotifier<int?>(null);

  /// When the timed sleep timer will stop the music (null if none / end-of-song).
  /// The player screen uses this to show a live countdown.
  final ValueNotifier<DateTime?> sleepEndsAt = ValueNotifier<DateTime?>(null);

  MyAudioHandler() {
    // Playback state -> notification, mini player, full player
    _player.playbackEventStream.listen(
      (event) => playbackState.add(_transform(event)),
      onError: (Object e, StackTrace st) {
        debugPrint('Audio error: $e');
        // A song that cannot load: move on to the next one
        if (_player.hasNext) _player.seekToNext();
      },
    );

    // Current song changed -> tell the UI which MediaItem is playing
    _player.currentIndexStream.listen((index) {
      final q = queue.value;
      if (index != null && index >= 0 && index < q.length) {
        mediaItem.add(q[index]);
        if (_wantsToPlay) _recordPlay(q[index]);
      }
    });

    // Real duration arrives after loading -> put it on the MediaItem
    _player.durationStream.listen((duration) {
      final index = _player.currentIndex;
      final q = queue.value;
      if (index == null || duration == null) return;
      if (index < 0 || index >= q.length) return;
      if (q[index].duration == duration) return;
      final updated = q[index].copyWith(duration: duration);
      final newQueue = List<MediaItem>.from(q);
      newQueue[index] = updated;
      queue.add(newQueue);
      mediaItem.add(updated);
    });

    // A song finished by itself and moved on to the next one
    _player.positionDiscontinuityStream.listen((d) {
      if (d.reason != PositionDiscontinuityReason.autoAdvance) return;
      if (_sleepAtEndOfSong) {
        _clearSleepState();
        _pauseNow();
        return;
      }
      if (!_autoPlay) _pauseNow();
    });

    // Whole queue finished: stop cleanly instead of staying in "playing" state
    _player.processingStateStream.listen((state) {
      if (state == ProcessingState.completed) {
        _clearSleepState();
        _pauseNow();
        _player.seek(Duration.zero, index: 0);
      }
    });

    // Guard: if the player starts by itself after the user paused, pause again.
    _player.playerStateStream.listen((state) {
      if (state.playing && !_wantsToPlay) {
        debugPrint('GUARD: player started by itself, pausing again');
        _player.pause();
      }
    });
  }

  PlaybackState _transform(PlaybackEvent event) {
    return PlaybackState(
      controls: [
        MediaControl.skipToPrevious,
        if (_player.playing) MediaControl.pause else MediaControl.play,
        MediaControl.skipToNext,
        MediaControl.stop,
      ],
      systemActions: const {
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
      },
      androidCompactActionIndices: const [0, 1, 2],
      processingState: const {
        ProcessingState.idle: AudioProcessingState.idle,
        ProcessingState.loading: AudioProcessingState.loading,
        ProcessingState.buffering: AudioProcessingState.buffering,
        ProcessingState.ready: AudioProcessingState.ready,
        ProcessingState.completed: AudioProcessingState.completed,
      }[_player.processingState]!,
      playing: _player.playing,
      updatePosition: _player.position,
      bufferedPosition: _player.bufferedPosition,
      speed: _player.speed,
      queueIndex: event.currentIndex,
      shuffleMode: _player.shuffleModeEnabled
          ? AudioServiceShuffleMode.all
          : AudioServiceShuffleMode.none,
      repeatMode: const {
        LoopMode.off: AudioServiceRepeatMode.none,
        LoopMode.one: AudioServiceRepeatMode.one,
        LoopMode.all: AudioServiceRepeatMode.all,
      }[_player.loopMode]!,
    );
  }

  AudioSource _toSource(MediaItem item) =>
      AudioSource.uri(Uri.parse(item.id), tag: item);

  // ───────────────────────────────────────────────────────────
  // PLAY COUNTS (feeds trending + For You)
  // Only songs whose MediaItem has extras {'songId': ..} are recorded.
  // ───────────────────────────────────────────────────────────
  void _recordPlay(MediaItem item) {
    if (_lastRecordedId == item.id) return;
    _lastRecordedId = item.id;
    () async {
      try {
        if (FirebaseAuth.instance.currentUser == null) return;
        final dynamic raw = item.extras?['songId'] ?? item.extras?['songDocId'];
        final int? songId =
            raw is int ? raw : int.tryParse(raw?.toString() ?? '');
        if (songId == null) return;
        await PlayEventService.recordPlay(
          songId: songId,
          genre: item.extras?['genre']?.toString(),
          mood: item.extras?['mood']?.toString(),
        );
        await SongService.incrementPlays(songId);
      } catch (_) {}
    }();
  }

  // ───────────────────────────────────────────────────────────
  // BASIC CONTROLS
  // ───────────────────────────────────────────────────────────
  @override
  Future<void> play() async {
    _wantsToPlay = true;
    final current = mediaItem.value;
    if (current != null) _recordPlay(current);
    // Do NOT await: just_audio's play() only completes when paused or ended.
    // ignore: unawaited_futures
    _player.play();
  }

  @override
  Future<void> pause() => _pauseNow();

  Future<void> _pauseNow() {
    _wantsToPlay = false;
    return _player.pause();
  }

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> skipToNext() async {
    if (_player.hasNext) {
      await _player.seekToNext();
    } else if (_player.loopMode == LoopMode.all && queue.value.isNotEmpty) {
      await _player.seek(Duration.zero, index: 0);
    }
  }

  @override
  Future<void> skipToPrevious() async {
    // Like Spotify: more than 3 seconds in -> restart the song first
    if (_player.position > const Duration(seconds: 3) || !_player.hasPrevious) {
      await _player.seek(Duration.zero);
    } else {
      await _player.seekToPrevious();
    }
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    final q = queue.value;
    if (index < 0 || index >= q.length) return;
    await _player.seek(Duration.zero, index: index);
    mediaItem.add(q[index]);
  }

  @override
  Future<void> stop() async {
    _wantsToPlay = false;
    await _player.stop();
    return super.stop();
  }

  // ───────────────────────────────────────────────────────────
  // QUEUE
  // ───────────────────────────────────────────────────────────
  Future<void> _setQueue(List<MediaItem> items, int initialIndex) async {
    _lastRecordedId = null;
    // "Stop at end of song" belongs to the old song; a timed timer keeps going
    if (_sleepAtEndOfSong) _clearSleepState();
    queue.add(List<MediaItem>.from(items));
    if (items.isEmpty) {
      mediaItem.add(null);
      return;
    }
    _playlist = ConcatenatingAudioSource(children: items.map(_toSource).toList());
    final i = initialIndex.clamp(0, items.length - 1);
    await _player.setAudioSource(_playlist, initialIndex: i);
    mediaItem.add(items[i]);
  }

  /// Replace the whole queue (old callers: updateQueue -> skipToQueueItem -> play).
  @override
  Future<void> updateQueue(List<MediaItem> newQueue) => _setQueue(newQueue, 0);

  /// One call to play a list starting at [index].
  Future<void> playFromList(List<MediaItem> items, int index) async {
    if (items.isEmpty) return;
    await _setQueue(items, index);
    await play();
  }

  @override
  Future<void> addQueueItem(MediaItem item) async {
    queue.add([...queue.value, item]);
    await _playlist.add(_toSource(item));
    if (mediaItem.value == null && queue.value.length == 1) {
      mediaItem.add(item);
    }
  }

  /// Add many songs at the end (used for the background "Up next" queue).
  Future<void> appendToQueue(List<MediaItem> items) async {
    if (items.isEmpty) return;
    queue.add([...queue.value, ...items]);
    await _playlist.addAll(items.map(_toSource).toList());
  }

  @override
  Future<void> insertQueueItem(int index, MediaItem item) async {
    final q = List<MediaItem>.from(queue.value);
    final i = index.clamp(0, q.length);
    q.insert(i, item);
    queue.add(q);
    await _playlist.insert(i, _toSource(item));
  }

  @override
  Future<void> removeQueueItemAt(int index) async {
    final q = List<MediaItem>.from(queue.value);
    if (index < 0 || index >= q.length) return;
    q.removeAt(index);
    queue.add(q);
    await _playlist.removeAt(index);
  }

  // ───────────────────────────────────────────────────────────
  // SHUFFLE / REPEAT / SPEED
  // ───────────────────────────────────────────────────────────
  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    final on = shuffleMode != AudioServiceShuffleMode.none;
    if (on) await _player.shuffle();
    await _player.setShuffleModeEnabled(on);
    playbackState.add(playbackState.value.copyWith(shuffleMode: shuffleMode));
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    switch (repeatMode) {
      case AudioServiceRepeatMode.none:
        await _player.setLoopMode(LoopMode.off);
        break;
      case AudioServiceRepeatMode.one:
        await _player.setLoopMode(LoopMode.one);
        break;
      case AudioServiceRepeatMode.all:
      case AudioServiceRepeatMode.group:
        await _player.setLoopMode(LoopMode.all);
        break;
    }
    playbackState.add(playbackState.value.copyWith(repeatMode: repeatMode));
  }

  @override
  Future<void> setSpeed(double speed) async {
    await _player.setSpeed(speed);
    playbackState.add(playbackState.value.copyWith(speed: speed));
  }

  // ───────────────────────────────────────────────────────────
  // AUTO-PLAY NEXT
  // ───────────────────────────────────────────────────────────
  void setAutoPlay(bool value) => _autoPlay = value;
  bool get autoPlay => _autoPlay;

  // ───────────────────────────────────────────────────────────
  // SLEEP TIMER (lives here so it works even when the player screen is closed)
  // ───────────────────────────────────────────────────────────
  void _clearSleepState() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepAtEndOfSong = false;
    sleepMinutes.value = null;
    sleepEndsAt.value = null;
  }

  void startSleepTimer(int minutes) {
    _clearSleepState();
    sleepMinutes.value = minutes;
    sleepEndsAt.value = DateTime.now().add(Duration(minutes: minutes));
    _sleepTimer = Timer(Duration(minutes: minutes), () {
      _pauseNow();
      _clearSleepState();
    });
  }

  void sleepAtEndOfSong() {
    _clearSleepState();
    _sleepAtEndOfSong = true;
    sleepMinutes.value = -1;
  }

  void cancelSleepTimer() => _clearSleepState();

  // ───────────────────────────────────────────────────────────
  // MINI PLAYER "X" — stop everything and hide the mini player
  // ───────────────────────────────────────────────────────────
  Future<void> dismiss() async {
    _clearSleepState();
    _wantsToPlay = false;
    _lastRecordedId = null;
    await _player.stop();
    await _playlist.clear();
    queue.add([]);
    mediaItem.add(null);
  }

  // ───────────────────────────────────────────────────────────
  // Getters other screens may use
  // ───────────────────────────────────────────────────────────
  bool get isShuffle => _player.shuffleModeEnabled;
  AudioServiceRepeatMode get currentRepeatMode =>
      playbackState.value.repeatMode;
  AudioPlayer get player => _player;
  int get currentIndex => _player.currentIndex ?? 0;
}

// ─────────────────────────────────────────────────────────────
// GLOBAL INSTANCES — imported by main.dart and all screen files
// ─────────────────────────────────────────────────────────────
late MyAudioHandler audioHandler;
Map<String, Uint8List?> globalAlbumArts = {};

/// Convenience wrapper so home_screen.dart doesn't need MyAudioHandler in scope
void setAutoPlay(bool value) => audioHandler.setAutoPlay(value);