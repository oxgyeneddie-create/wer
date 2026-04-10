import 'dart:typed_data';
import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';
import 'package:firebase_auth/firebase_auth.dart';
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

class MyAudioHandler extends BaseAudioHandler with QueueHandler, SeekHandler {
  final AudioPlayer _player = AudioPlayer();
  List<MediaItem> _queue = [];
  int _currentIndex = 0;
  bool _shuffle = false;
  bool _autoPlay = true;
  AudioServiceRepeatMode _repeatMode = AudioServiceRepeatMode.none;

  MyAudioHandler() {
    _player.playbackEventStream.map(_transformEvent).pipe(playbackState);
    _player.durationStream.listen((duration) {
      final current = mediaItem.value;
      if (current != null && duration != null) {
        mediaItem.add(current.copyWith(duration: duration));
      }
    });
    _player.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed) {
        _onSongComplete();
      }
    });
  }

  void setAutoPlay(bool value) => _autoPlay = value;
  bool get autoPlay => _autoPlay;

  void _onSongComplete() {
    if (!_autoPlay && _repeatMode == AudioServiceRepeatMode.none && !_shuffle) return;
    if (_repeatMode == AudioServiceRepeatMode.one) {
      _player.seek(Duration.zero);
      _player.play();
      return;
    }
    if (_shuffle) {
      final indices = List.generate(_queue.length, (i) => i)
        ..removeWhere((i) => i == _currentIndex)
        ..shuffle();
      if (indices.isNotEmpty) { _currentIndex = indices.first; _loadAndPlay(_currentIndex); }
      return;
    }
    if (_currentIndex < _queue.length - 1) {
      _currentIndex++;
      _loadAndPlay(_currentIndex);
    } else if (_repeatMode == AudioServiceRepeatMode.all) {
      _currentIndex = 0;
      _loadAndPlay(_currentIndex);
    }
  }

  PlaybackState _transformEvent(PlaybackEvent event) {
    return PlaybackState(
      controls: [
        MediaControl.skipToPrevious,
        if (_player.playing) MediaControl.pause else MediaControl.play,
        MediaControl.skipToNext,
        MediaControl.stop,
      ],
      systemActions: const { MediaAction.seek, MediaAction.seekForward, MediaAction.seekBackward },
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
      queueIndex: _currentIndex,
      shuffleMode: _shuffle ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none,
      repeatMode: _repeatMode,
    );
  }

  @override Future<void> play() => _player.play();
  @override Future<void> pause() => _player.pause();
  @override Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> stop() async { await _player.stop(); await super.stop(); }

  @override
  Future<void> setSpeed(double speed) async {
    await _player.setSpeed(speed);
    playbackState.add(playbackState.value.copyWith(speed: speed));
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode mode) async {
    _shuffle = mode != AudioServiceShuffleMode.none;
    final c = playbackState.value;
    playbackState.add(PlaybackState(
      controls: c.controls, systemActions: c.systemActions,
      androidCompactActionIndices: c.androidCompactActionIndices,
      processingState: c.processingState, playing: c.playing,
      updatePosition: _player.position, bufferedPosition: _player.bufferedPosition,
      speed: c.speed, queueIndex: _currentIndex,
      shuffleMode: mode, repeatMode: _repeatMode,
    ));
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode mode) async {
    _repeatMode = mode;
    final c = playbackState.value;
    playbackState.add(PlaybackState(
      controls: c.controls, systemActions: c.systemActions,
      androidCompactActionIndices: c.androidCompactActionIndices,
      processingState: c.processingState, playing: c.playing,
      updatePosition: _player.position, bufferedPosition: _player.bufferedPosition,
      speed: c.speed, queueIndex: _currentIndex,
      shuffleMode: _shuffle ? AudioServiceShuffleMode.all : AudioServiceShuffleMode.none,
      repeatMode: mode,
    ));
  }

  @override
  Future<void> skipToNext() async {
    if (_queue.isEmpty) return;
    if (_shuffle) {
      final indices = List.generate(_queue.length, (i) => i)
        ..removeWhere((i) => i == _currentIndex)..shuffle();
      if (indices.isNotEmpty) _currentIndex = indices.first;
    } else if (_currentIndex < _queue.length - 1) {
      _currentIndex++;
    } else if (_repeatMode == AudioServiceRepeatMode.all) {
      _currentIndex = 0;
    } else { return; }
    await _loadAndPlay(_currentIndex);
  }

  @override
  Future<void> skipToPrevious() async {
    if (_queue.isEmpty) return;
    if (_player.position.inSeconds > 3) { await _player.seek(Duration.zero); return; }
    if (_shuffle) {
      final indices = List.generate(_queue.length, (i) => i)
        ..removeWhere((i) => i == _currentIndex)..shuffle();
      if (indices.isNotEmpty) _currentIndex = indices.first;
    } else if (_currentIndex > 0) {
      _currentIndex--;
    } else if (_repeatMode == AudioServiceRepeatMode.all) {
      _currentIndex = _queue.length - 1;
    } else { await _player.seek(Duration.zero); return; }
    await _loadAndPlay(_currentIndex);
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    if (index < 0 || index >= _queue.length) return;
    _currentIndex = index;
    await _loadAndPlay(index);
  }

  @override Future<void> updateQueue(List<MediaItem> q) async { _queue = List.from(q); queue.add(_queue); }
  @override Future<void> addQueueItem(MediaItem item) async { _queue.add(item); queue.add(List.from(_queue)); }
  @override Future<void> removeQueueItemAt(int index) async {
    if (index < 0 || index >= _queue.length) return;
    _queue.removeAt(index); queue.add(List.from(_queue));
  }

  Future<void> _loadAndPlay(int index) async {
    if (_queue.isEmpty || index >= _queue.length) return;
    final item = _queue[index];
    mediaItem.add(item);
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        final dynamic rawSongId = item.extras?['songId'] ?? item.extras?['songDocId'];
        final int? songId = rawSongId is int ? rawSongId : int.tryParse(rawSongId?.toString() ?? '');
        if (songId != null) {
          await PlayEventService.recordPlay(songId: songId, genre: item.extras?['genre']?.toString(), mood: item.extras?['mood']?.toString());
          await SongService.incrementPlays(songId);
        }
      }
    } catch (_) {}
    try {
      await _player.setAudioSource(AudioSource.uri(Uri.parse(item.id)), preload: true);
      await _player.play();
    } catch (e) {
      if (_currentIndex < _queue.length - 1) { _currentIndex++; await _loadAndPlay(_currentIndex); }
    }
  }

  bool get isShuffle => _shuffle;
  AudioServiceRepeatMode get currentRepeatMode => _repeatMode;
  AudioPlayer get player => _player;
  int get currentIndex => _currentIndex;
}

// ─────────────────────────────────────────────────────────────
// GLOBAL INSTANCES — imported by main.dart and all screen files
// ─────────────────────────────────────────────────────────────
late MyAudioHandler audioHandler;
Map<String, Uint8List?> globalAlbumArts = {};

/// Convenience wrapper so home_screen.dart doesn't need MyAudioHandler in scope
void setAutoPlay(bool value) => audioHandler.setAutoPlay(value);