import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:ui';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:audio_service/audio_service.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:shimmer/shimmer.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'theme.dart';
import 'globals.dart';
import 'supabase_service.dart';
import 'wer_providers.dart';
import 'favorites_service.dart';
import 'artist_profile_screen.dart';

// ─────────────────────────────────────────────
// Global flag — hides mini player when full player is open
// ─────────────────────────────────────────────
final ValueNotifier<bool> playerIsOpen = ValueNotifier(false);

class MusicPlayerScreen extends StatefulWidget {
  final String songPath;
  final String songTitle;
  final String songArtist;
  const MusicPlayerScreen({
    super.key,
    required this.songPath,
    required this.songTitle,
    required this.songArtist,
  });
  @override
  State<MusicPlayerScreen> createState() => _MusicPlayerScreenState();
}

class _MusicPlayerScreenState extends State<MusicPlayerScreen>
    with TickerProviderStateMixin {
  late AnimationController _bgZoomCtrl,
      _cardPulseCtrl,
      _pulseCtrl,
      _slideCtrl,
      _cassetteCtrl,
      _vizCtrl;
  late Animation<double> _bgZoomAnim, _cardScaleAnim, _slideAnim;

  bool _showLyrics = false, _editingLyrics = false;
  double _playbackSpeed = 1.0;
  final TextEditingController _lyricsCtrl = TextEditingController();
  List<Map<String, dynamic>> _syncedLyrics = [];
  int _currentLyricIndex = 0;
  final List<double> _speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  // Lyrics belong to the song that is playing now
  String? _lyricsForId;

  // Swipeable album art
  PageController? _pager;
  int _lastPagerIdx = -1;

  // Progress bar drag (we only seek when the finger lifts)
  double? _dragProgress;

  // Visualizer bars
  late List<double> _vizBars;
  final int _barCount = 28;
  bool _vizActive = false;

  // Artist songs
  List<Map<String, dynamic>> _artistSongs = [];
  bool _loadingArtistSongs = false;
  String _lastLoadedUrl = '';
  String? _artistLibraryId; // opens the artist's profile
  String? _artistUserId;

  @override
  void initState() {
    super.initState();
    playerIsOpen.value = true;
    FavoritesService.load();
    _playbackSpeed = audioHandler.playbackState.value.speed;

    // Random visualizer bar heights
    _vizBars = List.generate(
        _barCount, (_) => 0.2 + math.Random().nextDouble() * 0.8);

    _bgZoomCtrl = AnimationController(
        vsync: this, duration: const Duration(seconds: 10))
      ..repeat(reverse: true);
    _bgZoomAnim = Tween<double>(begin: 1.0, end: 1.15).animate(
        CurvedAnimation(parent: _bgZoomCtrl, curve: Curves.easeInOut));

    _cardPulseCtrl = AnimationController(
        vsync: this, duration: const Duration(seconds: 3))
      ..repeat(reverse: true);
    _cardScaleAnim = Tween<double>(begin: 0.96, end: 1.0).animate(
        CurvedAnimation(parent: _cardPulseCtrl, curve: Curves.easeInOut));

    _pulseCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1200))
      ..repeat(reverse: true);

    _slideCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 450));
    _slideAnim = Tween<double>(begin: 1.0, end: 0.0).animate(
        CurvedAnimation(parent: _slideCtrl, curve: Curves.easeOutCubic));
    _slideCtrl.forward();

    // Cassette tape reel rotation (only runs in Cassette style while playing)
    _cassetteCtrl = AnimationController(
        vsync: this, duration: const Duration(seconds: 2));

    // Visualizer animation (only runs in Visualizer style while playing)
    _vizCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 120))
      ..addListener(() {
        if (mounted && _vizActive) {
          setState(() {
            for (int i = 0; i < _barCount; i++) {
              _vizBars[i] = (_vizBars[i] +
                      (math.Random().nextDouble() - 0.5) * 0.3)
                  .clamp(0.05, 1.0);
            }
          });
        }
      });
  }

  @override
  void dispose() {
    playerIsOpen.value = false;
    _bgZoomCtrl.dispose();
    _cardPulseCtrl.dispose();
    _pulseCtrl.dispose();
    _slideCtrl.dispose();
    _cassetteCtrl.dispose();
    _vizCtrl.dispose();
    _lyricsCtrl.dispose();
    _pager?.dispose();
    super.dispose();
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _flash(String msg) {
    if (!mounted) return;
    final m = ScaffoldMessenger.of(context);
    m.clearSnackBars();
    m.showSnackBar(SnackBar(
      content: Text(msg),
      duration: const Duration(milliseconds: 1300),
      backgroundColor: WerColors.darkBg2,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ));
  }

  Uint8List? _getAlbumArt(MediaItem? mediaItem) {
    if (mediaItem == null) return globalAlbumArts[widget.songPath];
    if (globalAlbumArts.containsKey(mediaItem.id))
      return globalAlbumArts[mediaItem.id];
    final path = mediaItem.extras?['filePath'] as String?;
    if (path != null && globalAlbumArts.containsKey(path))
      return globalAlbumArts[path];
    return globalAlbumArts[widget.songPath];
  }

  // Art for any song in the queue (no fallback to the first song's art)
  Uint8List? _bytesFor(MediaItem item) {
    if (globalAlbumArts.containsKey(item.id)) return globalAlbumArts[item.id];
    final path = item.extras?['filePath'] as String?;
    if (path != null) return globalAlbumArts[path];
    return null;
  }

  // ─────────────────────────────────────────────
  // LYRICS — reloaded every time the song changes
  // ─────────────────────────────────────────────
  Future<void> _loadLyrics(String id) async {
    if (_lyricsForId == id) return;
    _lyricsForId = id;
    if (mounted) {
      setState(() {
        _lyricsCtrl.text = '';
        _syncedLyrics = [];
        _currentLyricIndex = 0;
        _editingLyrics = false;
      });
    }
    if (!id.startsWith('http')) return;
    try {
      final song = await SongService.getSongByUrl(id);
      if (song == null || !mounted || _lyricsForId != id) return;
      final lyrics = song['lyrics'] as String? ?? '';
      if (lyrics.isNotEmpty) {
        setState(() {
          _lyricsCtrl.text = lyrics;
          _syncedLyrics = _parseLyrics(lyrics);
        });
      }
    } catch (_) {}
  }

  // Loads "More from <artist>".
  // 1) Looks up the playing song to get its library_id
  // 2) If it has one → every song in that Library (Artist or Label)
  // 3) If not (old songs) → falls back to matching the artist name
  // Reloads whenever the playing song changes.
  Future<void> _loadArtistSongs(String artist, String currentUrl) async {
    if (artist.isEmpty ||
        _loadingArtistSongs ||
        currentUrl == _lastLoadedUrl) return;
    _lastLoadedUrl = currentUrl;
    setState(() => _loadingArtistSongs = true);
    try {
      final current = await SongService.getSongByUrl(currentUrl);
      final libraryId = current?['library_id']?.toString();
      _artistLibraryId = (libraryId != null && libraryId.isNotEmpty) ? libraryId : null;
      _artistUserId = current?['user_id']?.toString();
      final songs = (libraryId != null && libraryId.isNotEmpty)
          ? await SongService.getSongsByLibrary(libraryId)
          : await SongService.getSongsByArtist(artist);
      if (mounted) {
        setState(() {
          _artistSongs =
              songs.where((s) => (s['url'] ?? '') != currentUrl).toList();
          _loadingArtistSongs = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingArtistSongs = false);
    }
  }

  List<Map<String, dynamic>> _parseLyrics(String text) {
    final lines = text.split('\n');
    final synced = <Map<String, dynamic>>[];
    final lrcRegex = RegExp(r'\[(\d+):(\d+)(?:\.\d+)?\](.*)');
    bool isLrc = false;
    for (final line in lines) {
      final match = lrcRegex.firstMatch(line);
      if (match != null) {
        isLrc = true;
        final mins = int.parse(match.group(1)!);
        final secs = int.parse(match.group(2)!);
        final txt = match.group(3)!.trim();
        if (txt.isNotEmpty) synced.add({'time': mins * 60 + secs, 'text': txt});
      }
    }
    if (!isLrc) {
      int t = 0;
      for (final line in lines) {
        if (line.trim().isNotEmpty) {
          synced.add({'time': t, 'text': line.trim()});
          t += 5;
        }
      }
    }
    return synced;
  }

  void _updateLyric(Duration position) {
    if (_syncedLyrics.isEmpty || !mounted) return;
    final secs = position.inSeconds;
    for (int i = _syncedLyrics.length - 1; i >= 0; i--) {
      if (secs >= (_syncedLyrics[i]['time'] as int)) {
        if (_currentLyricIndex != i) setState(() => _currentLyricIndex = i);
        break;
      }
    }
  }

  // ─────────────────────────────────────────────
  // SHUFFLE / REPEAT / SLEEP helpers (all go through audioHandler)
  // ─────────────────────────────────────────────
  void _toggleShuffle(bool shuffleOn) {
    HapticFeedback.lightImpact();
    audioHandler.setShuffleMode(shuffleOn
        ? AudioServiceShuffleMode.none
        : AudioServiceShuffleMode.all);
    _flash(shuffleOn ? 'Shuffle off' : 'Shuffle on');
  }

  void _cycleRepeat(AudioServiceRepeatMode mode) {
    HapticFeedback.lightImpact();
    switch (mode) {
      case AudioServiceRepeatMode.none:
        audioHandler.setRepeatMode(AudioServiceRepeatMode.all);
        _flash('Repeat all');
        break;
      case AudioServiceRepeatMode.all:
        audioHandler.setRepeatMode(AudioServiceRepeatMode.one);
        _flash('Repeat one');
        break;
      default:
        audioHandler.setRepeatMode(AudioServiceRepeatMode.none);
        _flash('Repeat off');
    }
  }

  // Text for the sleep timer: "End of song" or a live "12:34" countdown
  String? _sleepLabel() {
    final m = audioHandler.sleepMinutes.value;
    if (m == null) return null;
    if (m == -1) return 'End of song';
    final end = audioHandler.sleepEndsAt.value;
    if (end == null) return '${m}m';
    final left = end.difference(DateTime.now());
    if (left.isNegative) return '0:00';
    final mm = left.inMinutes;
    final ss = left.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  // Swipe anywhere (used by Visualizer and Cassette styles)
  Widget _swipeSkip(Widget child) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragEnd: (d) {
          final v = d.primaryVelocity ?? 0;
          if (v < -300) {
            HapticFeedback.lightImpact();
            audioHandler.skipToNext();
          } else if (v > 300) {
            HapticFeedback.lightImpact();
            audioHandler.skipToPrevious();
          }
        },
        child: child,
      );

  // ─────────────────────────────────────────────────────────────
  // BUILD — reads player style and routes to correct UI
  // ─────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final playerStyle = context.watch<WerPlayerStyleProvider>().style;

    return StreamBuilder<PlaybackState>(
      stream: audioHandler.playbackState,
      builder: (context, stateSnap) {
        final state = stateSnap.data;
        final isPlaying = state?.playing ?? false;
        final isBuffering =
            state?.processingState == AudioProcessingState.buffering ||
                state?.processingState == AudioProcessingState.loading;
        final shuffleOn =
            (state?.shuffleMode ?? AudioServiceShuffleMode.none) !=
                AudioServiceShuffleMode.none;
        final repeatMode =
            state?.repeatMode ?? AudioServiceRepeatMode.none;
        _playbackSpeed = state?.speed ?? _playbackSpeed;

        // Only animate what the current style actually shows
        final needViz = playerStyle == 'Visualizer' && isPlaying;
        _vizActive = needViz;
        if (needViz && !_vizCtrl.isAnimating) _vizCtrl.repeat();
        if (!needViz && _vizCtrl.isAnimating) _vizCtrl.stop();
        final needCass = playerStyle == 'Cassette' && isPlaying;
        if (needCass && !_cassetteCtrl.isAnimating) _cassetteCtrl.repeat();
        if (!needCass && _cassetteCtrl.isAnimating) _cassetteCtrl.stop();

        return StreamBuilder<MediaItem?>(
          stream: audioHandler.mediaItem,
          builder: (context, mediaSnap) {
            final mediaItem = mediaSnap.data;
            final curId = mediaItem?.id ?? widget.songPath;
            final title = mediaItem?.title ?? widget.songTitle;
            final artist = mediaItem?.artist ?? widget.songArtist;
            final duration = mediaItem?.duration ?? Duration.zero;
            final albumArtBytes = _getAlbumArt(mediaItem);
            final isStreamed = curId.startsWith('http');
            final networkArtUrl = mediaItem?.artUri?.toString();

            if (curId != _lyricsForId) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _loadLyrics(curId);
              });
            }
            if (isStreamed && artist.isNotEmpty && curId != _lastLoadedUrl) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _loadArtistSongs(artist, curId);
              });
            }

            return StreamBuilder<List<MediaItem>>(
              stream: audioHandler.queue,
              initialData: audioHandler.queue.value,
              builder: (context, qSnap) {
                final queue = qSnap.data ?? const <MediaItem>[];
                int currentIdx = state?.queueIndex ?? -1;
                if (currentIdx < 0 || currentIdx >= queue.length) {
                  currentIdx = queue.indexWhere((m) => m.id == curId);
                }
                if (currentIdx < 0) currentIdx = 0;

                return StreamBuilder<Duration>(
                  stream: AudioService.position,
                  builder: (context, posSnap) {
                    final position = posSnap.data ?? Duration.zero;
                    final progress = duration.inMilliseconds > 0
                        ? (position.inMilliseconds /
                                duration.inMilliseconds)
                            .clamp(0.0, 1.0)
                        : 0.0;

                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) _updateLyric(position);
                    });

                    return AnimatedBuilder(
                      animation: _slideAnim,
                      builder: (_, child) => Transform.translate(
                        offset: Offset(
                            0,
                            _slideAnim.value *
                                MediaQuery.of(context).size.height *
                                0.25),
                        child: child,
                      ),
                      child: GestureDetector(
                        onVerticalDragEnd: (d) {
                          if ((d.primaryVelocity ?? 0) > 300)
                            Navigator.pop(context);
                        },
                        child: _buildForStyle(
                          playerStyle: playerStyle,
                          isPlaying: isPlaying,
                          isBuffering: isBuffering,
                          shuffleOn: shuffleOn,
                          repeatMode: repeatMode,
                          title: title,
                          artist: artist,
                          duration: duration,
                          position: position,
                          progress: progress,
                          albumArtBytes: albumArtBytes,
                          networkArtUrl: networkArtUrl,
                          isStreamed: isStreamed,
                          state: state,
                          mediaItem: mediaItem,
                          queue: queue,
                          currentIdx: currentIdx,
                        ),
                      ),
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  // ─────────────────────────────────────────────────────────────
  // ROUTE TO CORRECT PLAYER STYLE
  // ─────────────────────────────────────────────────────────────
  Widget _buildForStyle({
    required String playerStyle,
    required bool isPlaying,
    required bool isBuffering,
    required bool shuffleOn,
    required AudioServiceRepeatMode repeatMode,
    required String title,
    required String artist,
    required Duration duration,
    required Duration position,
    required double progress,
    required Uint8List? albumArtBytes,
    required String? networkArtUrl,
    required bool isStreamed,
    required PlaybackState? state,
    required MediaItem? mediaItem,
    required List<MediaItem> queue,
    required int currentIdx,
  }) {
    switch (playerStyle) {
      case 'Minimal':
        return _buildMinimalPlayer(
          isPlaying: isPlaying,
          isBuffering: isBuffering,
          shuffleOn: shuffleOn,
          repeatMode: repeatMode,
          title: title,
          artist: artist,
          duration: duration,
          position: position,
          progress: progress,
          albumArtBytes: albumArtBytes,
          networkArtUrl: networkArtUrl,
          mediaItem: mediaItem,
          queue: queue,
          currentIdx: currentIdx,
        );
      case 'Visualizer':
        return _swipeSkip(_buildVisualizerPlayer(
          isPlaying: isPlaying,
          isBuffering: isBuffering,
          shuffleOn: shuffleOn,
          repeatMode: repeatMode,
          title: title,
          artist: artist,
          duration: duration,
          position: position,
          progress: progress,
          albumArtBytes: albumArtBytes,
          networkArtUrl: networkArtUrl,
          mediaItem: mediaItem,
        ));
      case 'Cassette':
        return _swipeSkip(_buildCassettePlayer(
          isPlaying: isPlaying,
          isBuffering: isBuffering,
          shuffleOn: shuffleOn,
          repeatMode: repeatMode,
          title: title,
          artist: artist,
          duration: duration,
          position: position,
          progress: progress,
          mediaItem: mediaItem,
        ));
      case 'Full':
      default:
        return _buildFullPlayer(
          isPlaying: isPlaying,
          isBuffering: isBuffering,
          shuffleOn: shuffleOn,
          repeatMode: repeatMode,
          title: title,
          artist: artist,
          duration: duration,
          position: position,
          progress: progress,
          albumArtBytes: albumArtBytes,
          networkArtUrl: networkArtUrl,
          isStreamed: isStreamed,
          state: state,
          mediaItem: mediaItem,
          queue: queue,
          currentIdx: currentIdx,
        );
    }
  }

  // ─────────────────────────────────────────────────────────────
  // SWIPEABLE ALBUM ART — swipe left/right to change song
  // ─────────────────────────────────────────────────────────────
  double _pagerPage(PageController c, int fallback) =>
      (c.hasClients && c.position.haveDimensions)
          ? (c.page ?? fallback.toDouble())
          : fallback.toDouble();

  Widget _artPager({
    required List<MediaItem> queue,
    required int currentIdx,
    required bool isPlaying,
    required Uint8List? curBytes,
    required String? curUrl,
  }) {
    // One song only: nothing to swipe to
    if (queue.length <= 1) return _albumCard(curBytes, curUrl, isPlaying);

    final idx = currentIdx.clamp(0, queue.length - 1);
    _pager ??= PageController(initialPage: idx, viewportFraction: 0.82);
    final pager = _pager!;

    // Move the pager only when the playing song really changed
    // (notification, mini player, next button, shuffle, song ended...)
    if (idx != _lastPagerIdx) {
      final first = _lastPagerIdx == -1;
      _lastPagerIdx = idx;
      if (!first) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !pager.hasClients) return;
          final cur = _pagerPage(pager, idx).round();
          if (cur == idx) return;
          if ((cur - idx).abs() > 1) {
            pager.jumpToPage(idx);
          } else {
            pager.animateToPage(idx,
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutCubic);
          }
        });
      }
    }

    return NotificationListener<ScrollEndNotification>(
      onNotification: (n) {
        if (n.depth != 0 || !pager.hasClients) return false;
        final p = _pagerPage(pager, idx).round();
        if (p != idx && p >= 0 && p < queue.length) {
          HapticFeedback.lightImpact();
          audioHandler.skipToQueueItem(p);
          audioHandler.play();
        }
        return false;
      },
      child: PageView.builder(
        controller: pager,
        physics: const BouncingScrollPhysics(),
        itemCount: queue.length,
        itemBuilder: (_, i) {
          final item = queue[i];
          final isCur = i == idx;
          return AnimatedBuilder(
            animation: pager,
            builder: (_, child) {
              final d =
                  (_pagerPage(pager, idx) - i).abs().clamp(0.0, 1.0).toDouble();
              return Transform.scale(
                scale: 1.0 - d * 0.14,
                child: Opacity(opacity: 1.0 - d * 0.45, child: child),
              );
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
              child: Center(
                child: AspectRatio(
                  aspectRatio: 1,
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(26),
                      boxShadow: [
                        if (isCur && isPlaying)
                          BoxShadow(
                              color: WerColors.gold.withOpacity(0.25),
                              blurRadius: 40,
                              spreadRadius: 3,
                              offset: const Offset(0, 8)),
                        BoxShadow(
                            color: Colors.black.withOpacity(0.5),
                            blurRadius: 30,
                            offset: const Offset(0, 10)),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(26),
                      child: isCur
                          ? _artImage(curBytes, curUrl)
                          : _artImage(
                              _bytesFor(item), item.artUri?.toString()),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────
  // 1. FULL PLAYER
  // ─────────────────────────────────────────────────────────────
  Widget _buildFullPlayer({
    required bool isPlaying,
    required bool isBuffering,
    required bool shuffleOn,
    required AudioServiceRepeatMode repeatMode,
    required String title,
    required String artist,
    required Duration duration,
    required Duration position,
    required double progress,
    required Uint8List? albumArtBytes,
    required String? networkArtUrl,
    required bool isStreamed,
    required PlaybackState? state,
    required MediaItem? mediaItem,
    required List<MediaItem> queue,
    required int currentIdx,
  }) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        Positioned.fill(
            child: AnimatedBuilder(
                animation: _bgZoomAnim,
                builder: (_, __) => Transform.scale(
                    scale: _bgZoomAnim.value,
                    child: _buildBg(albumArtBytes, networkArtUrl)))),
        Positioned.fill(
            child: Container(
                decoration: BoxDecoration(
                    gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
              Colors.black.withOpacity(0.25),
              Colors.black.withOpacity(0.65),
              Colors.black.withOpacity(0.92),
            ])))),
        SafeArea(
            child: CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
                child: Column(children: [
              _topBar(context, isStreamed),
              if (isBuffering)
                Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 32, vertical: 4),
                    child: Shimmer.fromColors(
                        baseColor: WerColors.gold.withOpacity(0.3),
                        highlightColor: WerColors.gold,
                        child: Container(
                            height: 2,
                            decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(1))))),
              const SizedBox(height: 4),
              SizedBox(
                height: MediaQuery.of(context).size.height * 0.36,
                child: _showLyrics
                    ? _lyricsView()
                    : _artPager(
                        queue: queue,
                        currentIdx: currentIdx,
                        isPlaying: isPlaying,
                        curBytes: albumArtBytes,
                        curUrl: networkArtUrl),
              ),
              const SizedBox(height: 10),
              _songInfo(title, artist, mediaItem),
              const SizedBox(height: 14),
              _progressBar(position, duration, progress),
              const SizedBox(height: 14),
              _controls(isPlaying, isBuffering, shuffleOn, repeatMode),
              const SizedBox(height: 14),
              _extras(context, state, mediaItem),
              const SizedBox(height: 20),
            ])),
            if (isStreamed)
              SliverToBoxAdapter(child: _artistSongsSection(artist)),
            const SliverToBoxAdapter(child: SizedBox(height: 40)),
          ],
        )),
      ]),
    );
  }

  // ─────────────────────────────────────────────────────────────
  // 2. MINIMAL PLAYER
  // ─────────────────────────────────────────────────────────────
  Widget _buildMinimalPlayer({
    required bool isPlaying,
    required bool isBuffering,
    required bool shuffleOn,
    required AudioServiceRepeatMode repeatMode,
    required String title,
    required String artist,
    required Duration duration,
    required Duration position,
    required double progress,
    required Uint8List? albumArtBytes,
    required String? networkArtUrl,
    required MediaItem? mediaItem,
    required List<MediaItem> queue,
    required int currentIdx,
  }) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        // Blurred art as background
        Positioned.fill(child: _buildBg(albumArtBytes, networkArtUrl)),
        Positioned.fill(
            child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 40, sigmaY: 40),
          child: Container(color: Colors.black.withOpacity(0.7)),
        )),
        SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Row(children: [
                _glassBtn(
                    onTap: () => Navigator.pop(context),
                    child: const Icon(Icons.keyboard_arrow_down_rounded,
                        color: Colors.white, size: 28)),
                const Spacer(),
                const Text('MINIMAL',
                    style: TextStyle(
                        color: Colors.white38,
                        fontSize: 10,
                        letterSpacing: 2)),
                const Spacer(),
                _glassBtn(
                    onTap: () => _moreSheet(context),
                    child: const Icon(Icons.more_vert,
                        color: Colors.white, size: 22)),
              ]),
            ),
            const Spacer(),
            SizedBox(
              height: 220,
              child: _artPager(
                  queue: queue,
                  currentIdx: currentIdx,
                  isPlaying: isPlaying,
                  curBytes: albumArtBytes,
                  curUrl: networkArtUrl),
            ),
            const SizedBox(height: 24),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(children: [
                Text(title,
                    style: GoogleFonts.manrope(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: Colors.white),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center),
                const SizedBox(height: 6),
                Text(artist,
                    style: const TextStyle(
                        color: Colors.white54, fontSize: 14),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
              ]),
            ),
            const SizedBox(height: 22),
            _progressBar(position, duration, progress),
            const SizedBox(height: 12),
            Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              GestureDetector(
                  onTap: () => audioHandler.skipToPrevious(),
                  child: const Icon(Icons.skip_previous_rounded,
                      color: Colors.white70, size: 36)),
              GestureDetector(
                onTap: () =>
                    isPlaying ? audioHandler.pause() : audioHandler.play(),
                child: Container(
                  width: 70,
                  height: 70,
                  decoration: goldButtonDecoration(radius: 35),
                  child: isBuffering
                      ? const Padding(
                          padding: EdgeInsets.all(20),
                          child: CircularProgressIndicator(
                              color: Colors.black, strokeWidth: 2.5))
                      : Icon(
                          isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          color: Colors.black,
                          size: 36),
                ),
              ),
              GestureDetector(
                  onTap: () => audioHandler.skipToNext(),
                  child: const Icon(Icons.skip_next_rounded,
                      color: Colors.white70, size: 36)),
            ]),
            const SizedBox(height: 14),
            _modeRow(
                shuffleOn: shuffleOn,
                repeatMode: repeatMode,
                item: mediaItem),
            const Spacer(),
          ]),
        ),
      ]),
    );
  }

  // ─────────────────────────────────────────────────────────────
  // 3. VISUALIZER PLAYER
  // ─────────────────────────────────────────────────────────────
  Widget _buildVisualizerPlayer({
    required bool isPlaying,
    required bool isBuffering,
    required bool shuffleOn,
    required AudioServiceRepeatMode repeatMode,
    required String title,
    required String artist,
    required Duration duration,
    required Duration position,
    required double progress,
    required Uint8List? albumArtBytes,
    required String? networkArtUrl,
    required MediaItem? mediaItem,
  }) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        Positioned.fill(child: _gradBg()),
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          height: MediaQuery.of(context).size.height * 0.55,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(_barCount, (i) {
              final height = _vizBars[i] *
                  MediaQuery.of(context).size.height *
                  0.45;
              final hue = (i / _barCount * 60 + 30).toDouble();
              return AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                width: (MediaQuery.of(context).size.width - 32) / _barCount,
                height: isPlaying ? height : 4.0,
                margin: const EdgeInsets.symmetric(horizontal: 1),
                decoration: BoxDecoration(
                  color: HSLColor.fromAHSL(0.6, hue, 0.9, 0.55).toColor(),
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(4)),
                ),
              );
            }),
          ),
        ),
        Positioned.fill(
            child: Container(
                decoration: BoxDecoration(
                    gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
              Colors.black.withOpacity(0.3),
              Colors.transparent,
              Colors.black.withOpacity(0.8),
            ])))),
        SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Row(children: [
                _glassBtn(
                    onTap: () => Navigator.pop(context),
                    child: const Icon(Icons.keyboard_arrow_down_rounded,
                        color: Colors.white, size: 28)),
                const Spacer(),
                const Text('VISUALIZER',
                    style: TextStyle(
                        color: Colors.white38,
                        fontSize: 10,
                        letterSpacing: 2)),
                const Spacer(),
                _glassBtn(
                    onTap: () => _moreSheet(context),
                    child: const Icon(Icons.more_vert,
                        color: Colors.white, size: 22)),
              ]),
            ),
            const SizedBox(height: 20),
            Center(
              child: AnimatedBuilder(
                animation: _pulseCtrl,
                builder: (_, child) => Container(
                  width: 240,
                  height: 240,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    boxShadow: isPlaying
                        ? [
                            BoxShadow(
                                color: WerColors.gold.withOpacity(
                                    0.2 + _pulseCtrl.value * 0.25),
                                blurRadius: 50 + _pulseCtrl.value * 30,
                                spreadRadius: 8),
                          ]
                        : [],
                  ),
                  child:
                      ClipOval(child: _artImage(albumArtBytes, networkArtUrl)),
                ),
              ),
            ),
            const SizedBox(height: 24),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(children: [
                Text(title,
                    style: GoogleFonts.manrope(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: Colors.white),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center),
                const SizedBox(height: 4),
                Text(artist,
                    style: const TextStyle(
                        color: Colors.white54, fontSize: 13)),
              ]),
            ),
            const SizedBox(height: 20),
            _progressBar(position, duration, progress),
            const SizedBox(height: 14),
            _controls(isPlaying, isBuffering, shuffleOn, repeatMode),
            const SizedBox(height: 16),
            _modeRow(
                shuffleOn: shuffleOn,
                repeatMode: repeatMode,
                item: mediaItem,
                withSpeed: true),
          ]),
        ),
      ]),
    );
  }

  // ─────────────────────────────────────────────────────────────
  // 4. CASSETTE / RETRO PLAYER
  // ─────────────────────────────────────────────────────────────
  Widget _buildCassettePlayer({
    required bool isPlaying,
    required bool isBuffering,
    required bool shuffleOn,
    required AudioServiceRepeatMode repeatMode,
    required String title,
    required String artist,
    required Duration duration,
    required Duration position,
    required double progress,
    required MediaItem? mediaItem,
  }) {
    return Scaffold(
      backgroundColor: const Color(0xFF1A1008),
      body: Stack(children: [
        Positioned.fill(
            child: Container(
                decoration: const BoxDecoration(
                    gradient: LinearGradient(
                        colors: [
              Color(0xFF1A1008),
              Color(0xFF2D1E00),
              Color(0xFF1A0A00),
            ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight)))),
        SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Row(children: [
                _glassBtn(
                    onTap: () => Navigator.pop(context),
                    child: const Icon(Icons.keyboard_arrow_down_rounded,
                        color: Colors.white, size: 28)),
                const Spacer(),
                Text('CASSETTE',
                    style: GoogleFonts.robotoMono(
                        color: WerColors.gold.withOpacity(0.6),
                        fontSize: 10,
                        letterSpacing: 3)),
                const Spacer(),
                _glassBtn(
                    onTap: () => _moreSheet(context),
                    child: const Icon(Icons.more_vert,
                        color: Colors.white, size: 22)),
              ]),
            ),
            const SizedBox(height: 20),
            Center(
              child: Container(
                width: 300,
                height: 180,
                decoration: BoxDecoration(
                  color: const Color(0xFF2A1800),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                      color: WerColors.gold.withOpacity(0.3), width: 2),
                  boxShadow: [
                    BoxShadow(
                        color: WerColors.gold.withOpacity(0.15),
                        blurRadius: 30,
                        spreadRadius: 4),
                  ],
                ),
                child: Stack(children: [
                  Positioned(
                    top: 28,
                    left: 20,
                    right: 20,
                    child: Container(
                      height: 90,
                      decoration: BoxDecoration(
                        color: Colors.black,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: WerColors.gold.withOpacity(0.2)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          _cassetteReel(isPlaying, 38),
                          Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text('WER',
                                    style: GoogleFonts.robotoMono(
                                        color: WerColors.gold,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 4)),
                                const SizedBox(height: 2),
                                Container(
                                    width: 60,
                                    height: 2,
                                    color: WerColors.gold.withOpacity(0.3)),
                              ]),
                          _cassetteReel(isPlaying, 28),
                        ],
                      ),
                    ),
                  ),
                  Positioned(bottom: 12, left: 24, child: _screwHole()),
                  Positioned(bottom: 12, right: 24, child: _screwHole()),
                  Positioned(
                    bottom: 8,
                    left: 0,
                    right: 0,
                    child: Center(
                        child: Text('WER AUDIO ◆ TYPE I',
                            style: GoogleFonts.robotoMono(
                                color: WerColors.gold.withOpacity(0.4),
                                fontSize: 8,
                                letterSpacing: 2))),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 24),
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 32),
              padding:
                  const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFF2A1800),
                borderRadius: BorderRadius.circular(12),
                border:
                    Border.all(color: WerColors.gold.withOpacity(0.25)),
              ),
              child: Column(children: [
                Text(title,
                    style: GoogleFonts.manrope(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: Colors.white),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center),
                const SizedBox(height: 4),
                Text(artist,
                    style: GoogleFonts.robotoMono(
                        color: WerColors.gold.withOpacity(0.7),
                        fontSize: 12),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
              ]),
            ),
            const SizedBox(height: 20),
            _progressBar(position, duration, progress),
            const SizedBox(height: 16),
            Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              _retroBtn(Icons.fast_rewind_rounded,
                  () => audioHandler.skipToPrevious()),
              GestureDetector(
                onTap: () =>
                    isPlaying ? audioHandler.pause() : audioHandler.play(),
                child: Container(
                  width: 68,
                  height: 68,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: WerColors.gold,
                    boxShadow: [
                      BoxShadow(
                          color: WerColors.gold.withOpacity(0.4),
                          blurRadius: 20)
                    ],
                  ),
                  child: isBuffering
                      ? const Padding(
                          padding: EdgeInsets.all(18),
                          child: CircularProgressIndicator(
                              color: Colors.black, strokeWidth: 2.5))
                      : Icon(
                          isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          color: Colors.black,
                          size: 36),
                ),
              ),
              _retroBtn(
                  Icons.fast_forward_rounded, () => audioHandler.skipToNext()),
            ]),
            const SizedBox(height: 14),
            _modeRow(
                shuffleOn: shuffleOn,
                repeatMode: repeatMode,
                item: mediaItem,
                inactive: Colors.white24),
          ]),
        ),
      ]),
    );
  }

  // ─────────────────────────────────────────────────────────────
  // CASSETTE HELPER WIDGETS
  // ─────────────────────────────────────────────────────────────
  Widget _cassetteReel(bool isPlaying, double tapeAmount) {
    return AnimatedBuilder(
      animation: _cassetteCtrl,
      builder: (_, child) => Transform.rotate(
        angle: isPlaying ? _cassetteCtrl.value * 2 * math.pi : 0,
        child: child,
      ),
      child: Container(
        width: 60,
        height: 60,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0xFF3A2800),
          border:
              Border.all(color: WerColors.gold.withOpacity(0.4), width: 1.5),
        ),
        child: Stack(alignment: Alignment.center, children: [
          ...List.generate(
              6,
              (i) => Transform.rotate(
                    angle: i * math.pi / 3,
                    child: Container(
                        width: 1.5,
                        height: 24,
                        color: WerColors.gold.withOpacity(0.35)),
                  )),
          Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: WerColors.gold.withOpacity(0.7),
            ),
          ),
          SizedBox(
            width: 50,
            height: 50,
            child: CircularProgressIndicator(
              value: tapeAmount / 60,
              backgroundColor: Colors.transparent,
              valueColor:
                  AlwaysStoppedAnimation(WerColors.gold.withOpacity(0.2)),
              strokeWidth: 6,
            ),
          ),
        ]),
      ),
    );
  }

  Widget _screwHole() => Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.black,
          border: Border.all(color: WerColors.gold.withOpacity(0.3)),
        ),
      );

  Widget _retroBtn(IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      child: Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          color: const Color(0xFF2A1800),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: WerColors.gold.withOpacity(0.3)),
        ),
        child: Icon(icon, color: Colors.white70, size: 26),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────
  // SHARED: shuffle / repeat / favorite / sleep row (Minimal, Visualizer, Cassette)
  // ─────────────────────────────────────────────────────────────
  Widget _modeIcon(
          IconData icon, bool on, Color inactive, VoidCallback onTap) =>
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(icon, color: on ? WerColors.gold : inactive, size: 22),
        ),
      );

  Widget _modeRow({
    required bool shuffleOn,
    required AudioServiceRepeatMode repeatMode,
    required MediaItem? item,
    Color inactive = Colors.white38,
    bool withSpeed = false,
  }) {
    final repeatOn = repeatMode != AudioServiceRepeatMode.none;
    final repeatOne = repeatMode == AudioServiceRepeatMode.one;
    return Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
      _modeIcon(Icons.shuffle_rounded, shuffleOn, inactive,
          () => _toggleShuffle(shuffleOn)),
      _modeIcon(
          repeatOne ? Icons.repeat_one_rounded : Icons.repeat_rounded,
          repeatOn,
          inactive,
          () => _cycleRepeat(repeatMode)),
      if (withSpeed)
        GestureDetector(
          onTap: () => _speedSheet(context),
          child: Text('${_playbackSpeed}x',
              style: TextStyle(
                  color: _playbackSpeed != 1.0 ? WerColors.gold : inactive,
                  fontSize: 13,
                  fontWeight: FontWeight.w700)),
        ),
      _favButton(item, size: 22, inactive: inactive),
      ValueListenableBuilder<int?>(
        valueListenable: audioHandler.sleepMinutes,
        builder: (_, m, __) => _modeIcon(Icons.bedtime_outlined, m != null,
            inactive, () => _sleepSheet(context)),
      ),
    ]);
  }

  Widget _favButton(MediaItem? item,
      {double size = 28, Color inactive = Colors.white70}) {
    if (item == null) return const SizedBox.shrink();
    return ValueListenableBuilder<Set<String>>(
      valueListenable: FavoritesService.ids,
      builder: (_, ids, __) {
        final fav = ids.contains(item.id);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () async {
            HapticFeedback.mediumImpact();
            final added = await FavoritesService.toggle(item);
            _flash(added ? 'Added to favorites' : 'Removed from favorites');
          },
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              transitionBuilder: (child, anim) =>
                  ScaleTransition(scale: anim, child: child),
              child: Icon(
                  fav
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  key: ValueKey(fav),
                  color: fav ? Colors.red : inactive,
                  size: size),
            ),
          ),
        );
      },
    );
  }

  // ─────────────────────────────────────────────────────────────
  // SHARED WIDGETS (used across multiple player styles)
  // ─────────────────────────────────────────────────────────────
  MediaItem _songToItem(Map<String, dynamic> song) {
    final cover = song['cover_url'] as String?;
    return MediaItem(
      id: song['url'] as String,
      title: (song['title'] ?? 'Unknown').toString(),
      artist: (song['artist'] ?? '').toString(),
      artUri: (cover != null && cover.isNotEmpty) ? Uri.parse(cover) : null,
      extras: {
        'songId': song['id'],
        'genre': song['genre'],
        'mood': song['mood'],
      },
    );
  }

  // Tapping a song in "More from" plays it AND queues the others,
  // so you can swipe the album art to move through them.
  Future<void> _playArtistSong(String url) async {
    HapticFeedback.lightImpact();
    final items = <MediaItem>[];
    for (final s in _artistSongs) {
      final u = s['url'] as String?;
      if (u != null && u.isNotEmpty) items.add(_songToItem(s));
    }
    final start = items.indexWhere((m) => m.id == url);
    if (start < 0) return;
    await audioHandler.playFromList(items, start);
  }

  Widget _artistSongsSection(String artist) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
              height: 1,
              color: Colors.white.withOpacity(0.08),
              margin: const EdgeInsets.only(bottom: 20)),
          GestureDetector(
            onTap: () => openArtistProfile(context,
                libraryId: _artistLibraryId, userId: _artistUserId),
            behavior: HitTestBehavior.opaque,
            child: Row(children: [
            const Icon(Icons.library_music_rounded,
                color: WerColors.gold, size: 16),
            const SizedBox(width: 8),
            Text('More from $artist',
                style: GoogleFonts.manrope(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Colors.white)),
            const Spacer(),
            Text('View profile',
                style: TextStyle(
                    color: WerColors.gold.withOpacity(0.9), fontSize: 12)),
            const Icon(Icons.chevron_right_rounded,
                color: WerColors.gold, size: 18),
          ])),
          const SizedBox(height: 14),
          if (_loadingArtistSongs)
            Column(
                children: List.generate(3, (_) => _artistSongSkeleton())),
          if (!_loadingArtistSongs && _artistSongs.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                  child: Column(children: [
                const Text('🎵', style: TextStyle(fontSize: 36)),
                const SizedBox(height: 10),
                Text('No other songs from $artist',
                    style: TextStyle(
                        color: Colors.white.withOpacity(0.45),
                        fontSize: 13)),
              ])),
            ),
          if (!_loadingArtistSongs && _artistSongs.isNotEmpty)
            Column(
                children:
                    _artistSongs.map((s) => _artistSongTile(s)).toList()),
        ],
      ),
    );
  }

  Widget _artistSongTile(Map<String, dynamic> song) {
    final url = song['url'] as String?;
    final hasUrl = url != null && url.isNotEmpty;
    return GestureDetector(
      onTap: () {
        if (!hasUrl) return;
        _playArtistSong(url);
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.06),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withOpacity(0.1)),
        ),
        child: Row(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: song['cover_url'] != null
                ? CachedNetworkImage(
                    imageUrl: song['cover_url'],
                    width: 46,
                    height: 46,
                    fit: BoxFit.cover,
                    errorWidget: (_, __, ___) => _songArtPlaceholder())
                : _songArtPlaceholder(),
          ),
          const SizedBox(width: 12),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(song['title'] ?? 'Unknown',
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        fontSize: 13),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
                const SizedBox(height: 3),
                Row(children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: song['is_free'] == true
                          ? WerColors.green.withOpacity(0.15)
                          : WerColors.gold.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                          color: song['is_free'] == true
                              ? WerColors.green.withOpacity(0.4)
                              : WerColors.gold.withOpacity(0.4)),
                    ),
                    child: Text(
                        song['is_free'] == true
                            ? 'Free'
                            : '${song['price'] ?? 0} Roots',
                        style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                            color: song['is_free'] == true
                                ? WerColors.green
                                : WerColors.gold)),
                  ),
                  if (song['genre'] != null) ...[
                    const SizedBox(width: 6),
                    Text(song['genre'],
                        style: TextStyle(
                            color: Colors.white.withOpacity(0.35),
                            fontSize: 10)),
                  ],
                ]),
              ])),
          Container(
            width: 34,
            height: 34,
            decoration: hasUrl
                ? goldButtonDecoration(radius: 17)
                : BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withOpacity(0.08)),
            child: Icon(
                hasUrl ? Icons.play_arrow_rounded : Icons.error_outline,
                color: hasUrl ? Colors.black : Colors.grey,
                size: 18),
          ),
        ]),
      ),
    );
  }

  Widget _songArtPlaceholder() => Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
            gradient: const LinearGradient(
                colors: [WerColors.gold, WerColors.purple]),
            borderRadius: BorderRadius.circular(10)),
        child: const Icon(Icons.music_note, color: Colors.white, size: 20),
      );

  Widget _artistSongSkeleton() => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.05),
            borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(10))),
          const SizedBox(width: 12),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Container(
                    height: 11,
                    width: 130,
                    decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(6))),
                const SizedBox(height: 6),
                Container(
                    height: 9,
                    width: 80,
                    decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.06),
                        borderRadius: BorderRadius.circular(6))),
              ])),
        ]),
      );

  Widget _buildBg(Uint8List? bytes, String? url) {
    if (bytes != null) return Image.memory(bytes, fit: BoxFit.cover);
    if (url != null && url.isNotEmpty)
      return CachedNetworkImage(
          imageUrl: url,
          fit: BoxFit.cover,
          errorWidget: (_, __, ___) => _gradBg());
    return _gradBg();
  }

  Widget _gradBg() => Container(
      decoration: const BoxDecoration(
          gradient: LinearGradient(
              colors: [Color(0xFF1A0A00), WerColors.purple, WerColors.darkBg2],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight)));

  Widget _albumCard(Uint8List? bytes, String? url, bool isPlaying) {
    return Center(
        child: AnimatedBuilder(
            animation: _cardScaleAnim,
            builder: (_, child) => Transform.scale(
                scale: isPlaying ? _cardScaleAnim.value : 0.90, child: child),
            child: AnimatedBuilder(
                animation: _pulseCtrl,
                builder: (_, child) => Container(
                    width: 285,
                    height: 285,
                    decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(26),
                        boxShadow: [
                          if (isPlaying)
                            BoxShadow(
                                color: WerColors.gold.withOpacity(
                                    0.18 + _pulseCtrl.value * 0.18),
                                blurRadius: 40 + _pulseCtrl.value * 20,
                                spreadRadius: 4,
                                offset: const Offset(0, 8)),
                          BoxShadow(
                              color: Colors.black.withOpacity(0.5),
                              blurRadius: 30,
                              offset: const Offset(0, 10)),
                        ]),
                    child: child),
                child: ClipRRect(
                    borderRadius: BorderRadius.circular(26),
                    child: _artImage(bytes, url)))));
  }

  Widget _artImage(Uint8List? bytes, String? url) {
    if (bytes != null) return Image.memory(bytes, fit: BoxFit.cover);
    if (url != null && url.isNotEmpty)
      return CachedNetworkImage(
          imageUrl: url,
          fit: BoxFit.cover,
          placeholder: (_, __) => Shimmer.fromColors(
              baseColor: WerColors.darkBg3,
              highlightColor: WerColors.gold.withOpacity(0.3),
              child: Container(color: WerColors.darkBg3)),
          errorWidget: (_, __, ___) => _artFallback());
    return _artFallback();
  }

  Widget _artFallback() => Container(
      decoration: const BoxDecoration(
          gradient: LinearGradient(
              colors: [WerColors.gold, WerColors.purple],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight)),
      child: const Icon(Icons.music_note, color: Colors.white, size: 80));

  Widget _topBar(BuildContext context, bool isStreamed) {
    return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _glassBtn(
                  onTap: () => Navigator.pop(context),
                  child: const Icon(Icons.keyboard_arrow_down_rounded,
                      color: Colors.white, size: 28)),
              Column(children: [
                Text(isStreamed ? '☁️ WER STREAM' : '📱 LOCAL',
                    style: TextStyle(
                        fontSize: 9,
                        color: Colors.white.withOpacity(0.55),
                        letterSpacing: 2.5,
                        fontWeight: FontWeight.w700)),
                Text('Now Playing',
                    style: GoogleFonts.manrope(
                        fontSize: 14,
                        color: Colors.white,
                        fontWeight: FontWeight.w700)),
              ]),
              _glassBtn(
                  onTap: () => _moreSheet(context),
                  child: const Icon(Icons.more_vert,
                      color: Colors.white, size: 22)),
            ]));
  }

  Widget _songInfo(String title, String artist, MediaItem? item) {
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Row(children: [
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(title,
                    style: GoogleFonts.manrope(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: Colors.white),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
                const SizedBox(height: 4),
                Row(children: [
                  Flexible(
                      child: Text(artist,
                          style: TextStyle(
                              fontSize: 14,
                              color: Colors.white.withOpacity(0.65)),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis)),
                  ValueListenableBuilder<int?>(
                    valueListenable: audioHandler.sleepMinutes,
                    builder: (_, m, __) {
                      final label = _sleepLabel();
                      if (m == null || label == null)
                        return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: _badge('😴 $label', WerColors.purple),
                      );
                    },
                  ),
                ]),
              ])),
          const SizedBox(width: 12),
          _favButton(item, size: 28),
        ]));
  }

  Widget _badge(String text, Color color) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
          color: color.withOpacity(0.2),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withOpacity(0.4))),
      child: Text(text,
          style: TextStyle(
              color: color, fontSize: 9, fontWeight: FontWeight.w700)));

  Widget _progressBar(Duration position, Duration duration, double progress) {
    final dragging = _dragProgress != null;
    final shown = _dragProgress ?? progress;
    final shownPos = dragging
        ? Duration(
            milliseconds: (_dragProgress! * duration.inMilliseconds).round())
        : position;
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(children: [
          SliderTheme(
            data: SliderThemeData(
                trackHeight: 4,
                thumbShape:
                    const RoundSliderThumbShape(enabledThumbRadius: 7),
                overlayShape:
                    const RoundSliderOverlayShape(overlayRadius: 16),
                activeTrackColor: WerColors.gold,
                inactiveTrackColor: Colors.white.withOpacity(0.2),
                thumbColor: WerColors.goldLight,
                overlayColor: WerColors.goldGlow),
            child: Slider(
                value: shown.clamp(0.0, 1.0),
                onChanged: duration.inMilliseconds > 0
                    ? (v) => setState(() => _dragProgress = v)
                    : null,
                onChangeEnd: (v) {
                  audioHandler.seek(Duration(
                      milliseconds: (v * duration.inMilliseconds).round()));
                  setState(() => _dragProgress = null);
                }),
          ),
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(_fmt(shownPos),
                        style: TextStyle(
                            fontSize: 12,
                            color: Colors.white.withOpacity(0.6))),
                    Text(_fmt(duration),
                        style: TextStyle(
                            fontSize: 12,
                            color: Colors.white.withOpacity(0.6))),
                  ])),
        ]));
  }

  Widget _controls(bool isPlaying, bool isBuffering, bool shuffleOn,
      AudioServiceRepeatMode repeatMode) {
    final repeatOn = repeatMode != AudioServiceRepeatMode.none;
    final repeatOne = repeatMode == AudioServiceRepeatMode.one;
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _toggleShuffle(shuffleOn),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(Icons.shuffle_rounded,
                        color: shuffleOn
                            ? WerColors.gold
                            : Colors.white.withOpacity(0.5),
                        size: 24),
                  )),
              GestureDetector(
                  onTap: () {
                    HapticFeedback.lightImpact();
                    audioHandler.skipToPrevious();
                  },
                  child: _circleBtn(
                      size: 52,
                      child: const Icon(Icons.skip_previous_rounded,
                          color: Colors.white, size: 28))),
              GestureDetector(
                onTap: () {
                  HapticFeedback.mediumImpact();
                  isPlaying ? audioHandler.pause() : audioHandler.play();
                },
                child: AnimatedBuilder(
                    animation: _pulseCtrl,
                    builder: (_, child) => Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: const LinearGradient(
                                colors: [WerColors.goldLight, WerColors.gold],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight),
                            boxShadow: isPlaying
                                ? [
                                    BoxShadow(
                                        color: WerColors.gold.withOpacity(
                                            0.35 + _pulseCtrl.value * 0.2),
                                        blurRadius:
                                            28 + _pulseCtrl.value * 16,
                                        spreadRadius: 2)
                                  ]
                                : []),
                        child: isBuffering
                            ? const Padding(
                                padding: EdgeInsets.all(20),
                                child: CircularProgressIndicator(
                                    color: Colors.black, strokeWidth: 2.5))
                            : Icon(
                                isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                color: Colors.black,
                                size: 38))),
              ),
              GestureDetector(
                  onTap: () {
                    HapticFeedback.lightImpact();
                    audioHandler.skipToNext();
                  },
                  child: _circleBtn(
                      size: 52,
                      child: const Icon(Icons.skip_next_rounded,
                          color: Colors.white, size: 28))),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _cycleRepeat(repeatMode),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Stack(clipBehavior: Clip.none, children: [
                    Icon(
                        repeatOne
                            ? Icons.repeat_one_rounded
                            : Icons.repeat_rounded,
                        color: repeatOn
                            ? WerColors.gold
                            : Colors.white.withOpacity(0.5),
                        size: 24),
                    if (repeatOn)
                      Positioned(
                          top: -2,
                          right: -2,
                          child: Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: WerColors.gold))),
                  ]),
                ),
              ),
            ]));
  }

  Widget _extras(
      BuildContext context, PlaybackState? state, MediaItem? mediaItem) {
    return StreamBuilder<List<MediaItem>>(
        stream: audioHandler.queue,
        initialData: audioHandler.queue.value,
        builder: (context, qSnap) {
          final queue = qSnap.data ?? [];
          final currentIdx = state?.queueIndex ?? 0;
          return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _extraBtn(
                        icon: Icons.lyrics_outlined,
                        label: 'Lyrics',
                        active: _showLyrics,
                        onTap: () {
                          HapticFeedback.lightImpact();
                          setState(() => _showLyrics = !_showLyrics);
                        }),
                    _extraBtn(
                        icon: Icons.queue_music_rounded,
                        label: 'Queue',
                        active: false,
                        onTap: () =>
                            _queueSheet(context, queue, currentIdx)),
                    _extraBtn(
                        icon: Icons.speed_rounded,
                        label: _playbackSpeed == 1.0
                            ? 'Speed'
                            : '${_playbackSpeed}x',
                        active: _playbackSpeed != 1.0,
                        onTap: () => _speedSheet(context)),
                    ValueListenableBuilder<int?>(
                      valueListenable: audioHandler.sleepMinutes,
                      builder: (_, m, __) => _extraBtn(
                          icon: Icons.bedtime_outlined,
                          label: _sleepLabel() ?? 'Sleep',
                          active: m != null,
                          onTap: () => _sleepSheet(context)),
                    ),
                  ]));
        });
  }

  Widget _extraBtn(
      {required IconData icon,
      required String label,
      required bool active,
      required VoidCallback onTap}) {
    return GestureDetector(
        onTap: onTap,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: active
                      ? WerColors.gold.withOpacity(0.18)
                      : Colors.white.withOpacity(0.1),
                  border: Border.all(
                      color: active
                          ? WerColors.gold.withOpacity(0.5)
                          : Colors.white.withOpacity(0.18))),
              child: Icon(icon,
                  color: active ? WerColors.gold : Colors.white70, size: 20)),
          const SizedBox(height: 5),
          Text(label,
              style: TextStyle(
                  fontSize: 10,
                  color:
                      active ? WerColors.gold : Colors.white.withOpacity(0.55),
                  fontWeight: active ? FontWeight.w700 : FontWeight.w400)),
        ]));
  }

  Widget _lyricsView() {
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            _pill(
                _syncedLyrics.isNotEmpty ? '🔄 Auto Sync' : '— No Sync',
                _syncedLyrics.isNotEmpty ? WerColors.green : Colors.white38),
            GestureDetector(
              onTap: () async {
                if (_editingLyrics) {
                  final newLyrics = _lyricsCtrl.text;
                  setState(() {
                    _syncedLyrics = _parseLyrics(newLyrics);
                    _editingLyrics = false;
                  });
                  try {
                    await SongService.updateLyricsByUrl(
                        url: _lyricsForId ?? widget.songPath,
                        lyrics: newLyrics);
                  } catch (_) {}
                  if (mounted)
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                        content: const Text('✅ Lyrics saved!'),
                        backgroundColor: WerColors.purple,
                        behavior: SnackBarBehavior.floating,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12))));
                } else {
                  setState(() => _editingLyrics = true);
                }
              },
              child: _pill(_editingLyrics ? '💾 Save' : '✏️ Edit',
                  _editingLyrics ? WerColors.gold : Colors.white54),
            ),
          ]),
          const SizedBox(height: 12),
          Expanded(
              child: _editingLyrics
                  ? _lyricsEditor()
                  : _syncedLyrics.isNotEmpty
                      ? _lyricsList()
                      : _noLyrics()),
        ]));
  }

  Widget _pill(String text, Color color) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
          color: color.withOpacity(0.1),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withOpacity(0.35))),
      child: Text(text,
          style: TextStyle(
              color: color, fontSize: 11, fontWeight: FontWeight.w600)));

  Widget _lyricsEditor() => ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.07),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: Colors.white.withOpacity(0.12))),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Tip: [00:12] line for auto-sync',
                        style: TextStyle(
                            fontSize: 10,
                            color: Colors.white.withOpacity(0.4),
                            height: 1.5)),
                    const SizedBox(height: 8),
                    Expanded(
                        child: TextField(
                            controller: _lyricsCtrl,
                            maxLines: null,
                            expands: true,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                                height: 1.7),
                            decoration: const InputDecoration(
                                hintText:
                                    'Enter lyrics...\n\n[00:05] First line\n[00:10] Second line',
                                hintStyle: TextStyle(
                                    color: Colors.white24, fontSize: 13),
                                border: InputBorder.none,
                                contentPadding: EdgeInsets.zero))),
                  ]))));

  Widget _lyricsList() => ListView.builder(
      physics: const BouncingScrollPhysics(),
      itemCount: _syncedLyrics.length,
      itemBuilder: (_, i) {
        final isCurrent = i == _currentLyricIndex;
        return AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            margin: const EdgeInsets.only(bottom: 4),
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
            decoration: BoxDecoration(
                color: isCurrent
                    ? WerColors.gold.withOpacity(0.12)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(12)),
            child: AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 300),
                style: TextStyle(
                    fontSize: isCurrent ? 20 : 15,
                    fontWeight:
                        isCurrent ? FontWeight.w800 : FontWeight.w400,
                    color: isCurrent
                        ? Colors.white
                        : Colors.white.withOpacity(0.3),
                    height: 1.6),
                child: Text(_syncedLyrics[i]['text'],
                    textAlign: TextAlign.center)));
      });

  Widget _noLyrics() => Center(
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        const Text('🎵', style: TextStyle(fontSize: 52)),
        const SizedBox(height: 16),
        const Text('No lyrics yet',
            style: TextStyle(
                color: Colors.white70,
                fontSize: 18,
                fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Text('Tap Edit to add lyrics\nUse [mm:ss] format for auto-sync',
            textAlign: TextAlign.center,
            style: TextStyle(
                color: Colors.white.withOpacity(0.4),
                fontSize: 13,
                height: 1.6)),
      ]));

  void _speedSheet(BuildContext context) {
    showModalBottomSheet(
        context: context,
        backgroundColor: Colors.transparent,
        builder: (_) => _sheet(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
          _sheetHandle(),
          const SizedBox(height: 16),
          Text('Playback Speed',
              style: GoogleFonts.manrope(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: WerColors.gold)),
          const SizedBox(height: 20),
          Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: _speeds.map((speed) {
                final sel = _playbackSpeed == speed;
                return GestureDetector(
                    onTap: () async {
                      HapticFeedback.lightImpact();
                      setState(() => _playbackSpeed = speed);
                      await audioHandler.setSpeed(speed);
                      if (context.mounted) Navigator.pop(context);
                    },
                    child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 22, vertical: 12),
                        decoration: sel
                            ? goldButtonDecoration(radius: 20)
                            : BoxDecoration(
                                color: Colors.white.withOpacity(0.08),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                    color: Colors.white.withOpacity(0.15))),
                        child: Text('${speed}x',
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: sel ? Colors.black : Colors.white))));
              }).toList()),
          const SizedBox(height: 8),
        ])));
  }

  // ─────────────────────────────────────────────────────────────
  // SLEEP TIMER — runs inside the audio handler, so it keeps working
  // after you close the player and even with the screen off.
  // ─────────────────────────────────────────────────────────────
  void _sleepSheet(BuildContext context) {
    final options = [5, 10, 15, 30, 45, 60];
    showModalBottomSheet(
        context: context,
        backgroundColor: Colors.transparent,
        builder: (sheetCtx) => _sheet(
            child: ValueListenableBuilder<int?>(
          valueListenable: audioHandler.sleepMinutes,
          builder: (_, active, __) {
            Widget chip(String text, bool sel, VoidCallback onTap) =>
                GestureDetector(
                    onTap: onTap,
                    child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 22, vertical: 12),
                        decoration: sel
                            ? goldButtonDecoration(radius: 20)
                            : BoxDecoration(
                                color: Colors.white.withOpacity(0.08),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                    color: Colors.white.withOpacity(0.15))),
                        child: Text(text,
                            style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: sel ? Colors.black : Colors.white))));

            return Column(mainAxisSize: MainAxisSize.min, children: [
              _sheetHandle(),
              const SizedBox(height: 16),
              Text('Sleep Timer',
                  style: GoogleFonts.manrope(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: WerColors.gold)),
              if (active != null) ...[
                const SizedBox(height: 6),
                // live countdown, refreshed every second
                StreamBuilder<int>(
                  stream: Stream.periodic(
                      const Duration(seconds: 1), (i) => i),
                  builder: (_, __) => Text(
                      active == -1
                          ? 'Music stops when this song ends'
                          : 'Music stops in ${_sleepLabel() ?? ''}',
                      style: const TextStyle(
                          color: WerColors.gold, fontSize: 12)),
                ),
              ],
              const SizedBox(height: 16),
              Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: [
                    if (active != null)
                      GestureDetector(
                          onTap: () {
                            audioHandler.cancelSleepTimer();
                            Navigator.pop(sheetCtx);
                            _flash('Sleep timer cancelled');
                          },
                          child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 22, vertical: 12),
                              decoration: BoxDecoration(
                                  color: Colors.red.withOpacity(0.15),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                      color: Colors.red.withOpacity(0.4))),
                              child: const Text('Cancel',
                                  style: TextStyle(
                                      color: Colors.red,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14)))),
                    chip('End of song', active == -1, () {
                      HapticFeedback.lightImpact();
                      audioHandler.sleepAtEndOfSong();
                      Navigator.pop(sheetCtx);
                      _flash('Music will stop when this song ends');
                    }),
                    ...options.map((min) => chip('$min min', active == min, () {
                          HapticFeedback.lightImpact();
                          audioHandler.startSleepTimer(min);
                          Navigator.pop(sheetCtx);
                          _flash('Sleep timer: $min min');
                        })),
                  ]),
              const SizedBox(height: 8),
            ]);
          },
        )));
  }

  void _queueSheet(
      BuildContext context, List<MediaItem> queue, int currentIdx) {
    showModalBottomSheet(
        context: context,
        backgroundColor: Colors.transparent,
        isScrollControlled: true,
        builder: (_) => Container(
            height: MediaQuery.of(context).size.height * 0.65,
            decoration: const BoxDecoration(
                color: WerColors.darkBg2,
                borderRadius:
                    BorderRadius.vertical(top: Radius.circular(28))),
            child: Column(children: [
              Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
                  child: Column(children: [
                    _sheetHandle(),
                    const SizedBox(height: 14),
                    Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Up Next',
                              style: GoogleFonts.manrope(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: WerColors.gold)),
                          Text('${queue.length} songs',
                              style: const TextStyle(
                                  color: Colors.white54, fontSize: 12)),
                        ])
                  ])),
              Divider(color: Colors.white.withOpacity(0.08), height: 1),
              Expanded(
                  child: ListView.builder(
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      itemCount: queue.length,
                      itemBuilder: (_, i) {
                        final item = queue[i];
                        final isCur = i == currentIdx;
                        return GestureDetector(
                            onTap: () async {
                              HapticFeedback.lightImpact();
                              await audioHandler.skipToQueueItem(i);
                              audioHandler.play();
                              if (context.mounted) Navigator.pop(context);
                            },
                            child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                margin: const EdgeInsets.only(bottom: 6),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                    color: isCur
                                        ? WerColors.gold.withOpacity(0.1)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(14),
                                    border: isCur
                                        ? Border.all(
                                            color: WerColors.gold
                                                .withOpacity(0.3))
                                        : null),
                                child: Row(children: [
                                  SizedBox(
                                      width: 24,
                                      child: Text('${i + 1}',
                                          style: TextStyle(
                                              fontSize: 12,
                                              color: isCur
                                                  ? WerColors.gold
                                                  : Colors.white38))),
                                  const SizedBox(width: 10),
                                  Expanded(
                                      child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                        Text(item.title,
                                            style: TextStyle(
                                                fontWeight: FontWeight.w600,
                                                fontSize: 13,
                                                color: isCur
                                                    ? WerColors.gold
                                                    : Colors.white),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis),
                                        Text(item.artist ?? '',
                                            style: const TextStyle(
                                                fontSize: 11,
                                                color: Colors.white38)),
                                      ])),
                                  if (isCur)
                                    const Icon(Icons.volume_up_rounded,
                                        color: WerColors.gold, size: 16),
                                ])));
                      })),
            ])));
  }

  // ─────────────────────────────────────────────────────────────
  // MORE MENU
  // ─────────────────────────────────────────────────────────────
  void _moreSheet(BuildContext context) {
    final item = audioHandler.mediaItem.value;
    showModalBottomSheet(
        context: context,
        backgroundColor: Colors.transparent,
        builder: (sheetCtx) => _sheet(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
          _sheetHandle(),
          const SizedBox(height: 16),
          _moreOption(Icons.share_outlined, 'Share Song', WerColors.gold,
              () async {
            Navigator.pop(sheetCtx);
            if (item == null) return;
            await Clipboard.setData(ClipboardData(
                text:
                    'Listen to ${item.title} by ${item.artist ?? 'an artist'} on WER'));
            _flash('Song details copied');
          }),
          _moreOption(Icons.playlist_add_rounded, 'Add to Playlist',
              Colors.white, () {
            Navigator.pop(sheetCtx);
            _flash('Playlists are coming soon');
          }),
          _moreOption(
              Icons.style_outlined, 'Change Player Style', Colors.white, () {
            Navigator.pop(sheetCtx);
            _changeStyleSheet(context);
          }),
          _moreOption(Icons.info_outline_rounded, 'Song Info', Colors.white,
              () {
            Navigator.pop(sheetCtx);
            _infoSheet(context, item);
          }),
          const SizedBox(height: 8),
        ])));
  }

  Widget _infoRow(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
              width: 80,
              child: Text(label,
                  style:
                      const TextStyle(color: Colors.white38, fontSize: 13))),
          Expanded(
              child: Text(value,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600))),
        ]),
      );

  void _infoSheet(BuildContext context, MediaItem? item) {
    showModalBottomSheet(
        context: context,
        backgroundColor: Colors.transparent,
        builder: (_) => _sheet(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
          _sheetHandle(),
          const SizedBox(height: 16),
          Text('Song Info',
              style: GoogleFonts.manrope(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: WerColors.gold)),
          const SizedBox(height: 12),
          _infoRow('Title', item?.title ?? widget.songTitle),
          _infoRow('Artist', item?.artist ?? widget.songArtist),
          _infoRow(
              'Source',
              (item?.id ?? widget.songPath).startsWith('http')
                  ? 'WER cloud'
                  : 'This phone'),
          if (item?.duration != null)
            _infoRow('Length', _fmt(item!.duration!)),
          const SizedBox(height: 8),
        ])));
  }

  // Player style picker accessible from the more menu
  void _changeStyleSheet(BuildContext context) {
    final styleProvider = context.read<WerPlayerStyleProvider>();
    showModalBottomSheet(
        context: context,
        backgroundColor: Colors.transparent,
        builder: (_) => _sheet(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
          _sheetHandle(),
          const SizedBox(height: 16),
          Text('Player Style',
              style: GoogleFonts.manrope(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: WerColors.gold)),
          const SizedBox(height: 16),
          ...[
            ('Full', Icons.fullscreen_rounded, 'Classic full-screen player'),
            ('Minimal', Icons.minimize_rounded, 'Clean, distraction-free'),
            ('Visualizer', Icons.equalizer_rounded, 'Frequency bars animation'),
            ('Cassette', Icons.album_rounded, 'Retro tape reel experience'),
          ].map((item) {
            final isSelected = styleProvider.style == item.$1;
            return GestureDetector(
              onTap: () async {
                await styleProvider.setStyle(item.$1);
                if (context.mounted) Navigator.pop(context);
              },
              child: Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: isSelected
                      ? WerColors.gold.withOpacity(0.12)
                      : Colors.white.withOpacity(0.05),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                      color: isSelected
                          ? WerColors.gold.withOpacity(0.5)
                          : Colors.white.withOpacity(0.1)),
                ),
                child: Row(children: [
                  Icon(item.$2,
                      color: isSelected ? WerColors.gold : Colors.white54,
                      size: 22),
                  const SizedBox(width: 14),
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(item.$1,
                            style: TextStyle(
                                color: isSelected
                                    ? WerColors.gold
                                    : Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 14)),
                        Text(item.$3,
                            style: const TextStyle(
                                color: Colors.white38, fontSize: 11)),
                      ])),
                  if (isSelected)
                    const Icon(Icons.check_circle_rounded,
                        color: WerColors.gold, size: 18),
                ]),
              ),
            );
          }),
          const SizedBox(height: 8),
        ])));
  }

  Widget _moreOption(IconData icon, String label, Color color,
          VoidCallback onTap) =>
      GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(children: [
                Icon(icon, color: color, size: 22),
                const SizedBox(width: 16),
                Text(label,
                    style: TextStyle(
                        fontSize: 15,
                        color: color,
                        fontWeight: FontWeight.w500)),
              ])));

  Widget _sheet({required Widget child}) => ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
          child: Container(
              decoration: BoxDecoration(
                  color: WerColors.darkBg2.withOpacity(0.97),
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(28)),
                  border: Border(
                      top: BorderSide(color: Colors.white.withOpacity(0.1)))),
              padding: const EdgeInsets.fromLTRB(24, 14, 24, 36),
              child: child)));

  Widget _sheetHandle() => Center(
      child: Container(
          width: 38,
          height: 4,
          decoration: BoxDecoration(
              color: Colors.grey.withOpacity(0.35),
              borderRadius: BorderRadius.circular(2))));

  Widget _glassBtn({required Widget child, required VoidCallback onTap}) =>
      GestureDetector(
          onTap: onTap,
          child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                  child: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                              color: Colors.white.withOpacity(0.18))),
                      child: Center(child: child)))));

  Widget _circleBtn({required double size, required Widget child}) =>
      Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withOpacity(0.12),
              border: Border.all(color: Colors.white.withOpacity(0.2))),
          child: child);
}