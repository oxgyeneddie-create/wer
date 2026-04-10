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

  bool _showLyrics = false,
      _editingLyrics = false,
      _isFavorite = false;
  double _playbackSpeed = 1.0;
  int? _sleepMinutes;
  final TextEditingController _lyricsCtrl = TextEditingController();
  List<Map<String, dynamic>> _syncedLyrics = [];
  int _currentLyricIndex = 0;
  final List<double> _speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  // Visualizer bars
  late List<double> _vizBars;
  final int _barCount = 28;

  // Artist songs
  List<Map<String, dynamic>> _artistSongs = [];
  bool _loadingArtistSongs = false;
  String _lastLoadedArtist = '';

  @override
  void initState() {
    super.initState();
    playerIsOpen.value = true;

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

    // Cassette tape reel rotation
    _cassetteCtrl = AnimationController(
        vsync: this, duration: const Duration(seconds: 2))
      ..repeat();

    // Visualizer animation — randomly mutates bar heights
    _vizCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 120))
      ..addListener(() {
        if (mounted) {
          setState(() {
            for (int i = 0; i < _barCount; i++) {
              _vizBars[i] = (_vizBars[i] +
                      (math.Random().nextDouble() - 0.5) * 0.3)
                  .clamp(0.05, 1.0);
            }
          });
        }
      })
      ..repeat();

    _loadLyrics();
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
    super.dispose();
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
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

  Future<void> _loadLyrics() async {
    try {
      if (widget.songPath.startsWith('http')) {
        final song = await SongService.getSongByUrl(widget.songPath);
        if (song != null) {
          final lyrics = song['lyrics'] as String? ?? '';
          if (lyrics.isNotEmpty && mounted) {
            setState(() {
              _lyricsCtrl.text = lyrics;
              _syncedLyrics = _parseLyrics(lyrics);
            });
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _loadArtistSongs(String artist) async {
    if (artist.isEmpty ||
        artist == _lastLoadedArtist ||
        _loadingArtistSongs) return;
    setState(() => _loadingArtistSongs = true);
    _lastLoadedArtist = artist;
    try {
      final songs = await SongService.getSongsByArtist(artist);
      if (mounted) {
        setState(() {
          _artistSongs = songs
              .where((s) => (s['url'] ?? '') != widget.songPath)
              .toList();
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

        return StreamBuilder<MediaItem?>(
          stream: audioHandler.mediaItem,
          builder: (context, mediaSnap) {
            final mediaItem = mediaSnap.data;
            final title = mediaItem?.title ?? widget.songTitle;
            final artist = mediaItem?.artist ?? widget.songArtist;
            final duration = mediaItem?.duration ?? Duration.zero;
            final albumArtBytes = _getAlbumArt(mediaItem);
            final isStreamed =
                (mediaItem?.id ?? widget.songPath).startsWith('http');
            final networkArtUrl = mediaItem?.artUri?.toString();

            if (isStreamed &&
                artist.isNotEmpty &&
                artist != _lastLoadedArtist) {
              WidgetsBinding.instance
                  .addPostFrameCallback((_) => _loadArtistSongs(artist));
            }

            return StreamBuilder<Duration>(
              stream: AudioService.position,
              builder: (context, posSnap) {
                final position = posSnap.data ?? Duration.zero;
                final progress = duration.inMilliseconds > 0
                    ? (position.inMilliseconds / duration.inMilliseconds)
                        .clamp(0.0, 1.0)
                    : 0.0;

                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _updateLyric(position);
                });

                // Pause visualizer when not playing
                if (isPlaying && !_vizCtrl.isAnimating) _vizCtrl.repeat();
                if (!isPlaying && _vizCtrl.isAnimating) _vizCtrl.stop();
                if (isPlaying && !_cassetteCtrl.isAnimating) _cassetteCtrl.repeat();
                if (!isPlaying && _cassetteCtrl.isAnimating) _cassetteCtrl.stop();

                return AnimatedBuilder(
                  animation: _slideAnim,
                  builder: (_, child) => Transform.translate(
                    offset: Offset(0,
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
                    ),
                  ),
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
        );
      case 'Visualizer':
        return _buildVisualizerPlayer(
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
        );
      case 'Cassette':
        return _buildCassettePlayer(
          isPlaying: isPlaying,
          isBuffering: isBuffering,
          shuffleOn: shuffleOn,
          repeatMode: repeatMode,
          title: title,
          artist: artist,
          duration: duration,
          position: position,
          progress: progress,
        );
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
        );
    }
  }

  // ─────────────────────────────────────────────────────────────
  // 1. FULL PLAYER (original — untouched)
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
                    : _albumCard(albumArtBytes, networkArtUrl, isPlaying),
              ),
              const SizedBox(height: 10),
              _songInfo(title, artist, isStreamed),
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
  // Just album art bar at top + title + big controls. Clean.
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
            // Back button
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Row(children: [
                _glassBtn(
                    onTap: () => Navigator.pop(context),
                    child: const Icon(Icons.keyboard_arrow_down_rounded,
                        color: Colors.white, size: 28)),
                const Spacer(),
                Text('MINIMAL',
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
            // Small square art
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: SizedBox(
                width: 180,
                height: 180,
                child: _artImage(albumArtBytes, networkArtUrl),
              ),
            ),
            const SizedBox(height: 28),
            // Title + artist
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(children: [
                Text(title,
                    style: GoogleFonts.syne(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: Colors.white),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center),
                const SizedBox(height: 6),
                Text(artist,
                    style: TextStyle(
                        color: Colors.white54, fontSize: 14),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
              ]),
            ),
            const SizedBox(height: 28),
            // Progress
            _progressBar(position, duration, progress),
            const SizedBox(height: 16),
            // Controls — minimal layout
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
            const Spacer(),
          ]),
        ),
      ]),
    );
  }

  // ─────────────────────────────────────────────────────────────
  // 3. VISUALIZER PLAYER
  // Frequency bars animate behind the album art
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
  }) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        // Dark gradient background
        Positioned.fill(child: _gradBg()),
        // Visualizer bars behind everything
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
                  color: HSLColor.fromAHSL(
                          0.6, hue, 0.9, 0.55)
                      .toColor(),
                  borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(4)),
                ),
              );
            }),
          ),
        ),
        // Dark overlay over bars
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
            // Top bar
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Row(children: [
                _glassBtn(
                    onTap: () => Navigator.pop(context),
                    child: const Icon(Icons.keyboard_arrow_down_rounded,
                        color: Colors.white, size: 28)),
                const Spacer(),
                Text('VISUALIZER',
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
            // Album art circle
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
                  child: ClipOval(child: _artImage(albumArtBytes, networkArtUrl)),
                ),
              ),
            ),
            const SizedBox(height: 24),
            // Title + artist
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(children: [
                Text(title,
                    style: GoogleFonts.syne(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: Colors.white),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center),
                const SizedBox(height: 4),
                Text(artist,
                    style:
                        TextStyle(color: Colors.white54, fontSize: 13)),
              ]),
            ),
            const SizedBox(height: 20),
            _progressBar(position, duration, progress),
            const SizedBox(height: 14),
            _controls(isPlaying, isBuffering, shuffleOn, repeatMode),
            const SizedBox(height: 16),
            // Shuffle + repeat row
            Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              GestureDetector(
                onTap: () => audioHandler.setShuffleMode(shuffleOn
                    ? AudioServiceShuffleMode.none
                    : AudioServiceShuffleMode.all),
                child: Icon(Icons.shuffle_rounded,
                    color: shuffleOn
                        ? WerColors.gold
                        : Colors.white38,
                    size: 22),
              ),
              GestureDetector(
                onTap: () => _speedSheet(context),
                child: Text('${_playbackSpeed}x',
                    style: TextStyle(
                        color: _playbackSpeed != 1.0
                            ? WerColors.gold
                            : Colors.white38,
                        fontSize: 13,
                        fontWeight: FontWeight.w700)),
              ),
              GestureDetector(
                onTap: () {
                  if (repeatMode == AudioServiceRepeatMode.none) {
                    audioHandler
                        .setRepeatMode(AudioServiceRepeatMode.all);
                  } else if (repeatMode == AudioServiceRepeatMode.all) {
                    audioHandler
                        .setRepeatMode(AudioServiceRepeatMode.one);
                  } else {
                    audioHandler
                        .setRepeatMode(AudioServiceRepeatMode.none);
                  }
                },
                child: Icon(
                    repeatMode == AudioServiceRepeatMode.one
                        ? Icons.repeat_one_rounded
                        : Icons.repeat_rounded,
                    color: repeatMode != AudioServiceRepeatMode.none
                        ? WerColors.gold
                        : Colors.white38,
                    size: 22),
              ),
            ]),
          ]),
        ),
      ]),
    );
  }

  // ─────────────────────────────────────────────────────────────
  // 4. CASSETTE / RETRO PLAYER
  // Animated tape reel, warm colours, retro typography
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
  }) {
    return Scaffold(
      backgroundColor: const Color(0xFF1A1008),
      body: Stack(children: [
        // Warm dark gradient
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
            // Top bar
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
            // Cassette body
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
                  // Tape window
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
                          // Left reel
                          _cassetteReel(isPlaying, 38),
                          // Tape label strip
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
                          // Right reel
                          _cassetteReel(isPlaying, 28),
                        ],
                      ),
                    ),
                  ),
                  // Bottom screw holes
                  Positioned(
                    bottom: 12,
                    left: 24,
                    child: _screwHole(),
                  ),
                  Positioned(
                    bottom: 12,
                    right: 24,
                    child: _screwHole(),
                  ),
                  // Brand label
                  Positioned(
                    bottom: 8,
                    left: 0,
                    right: 0,
                    child: Center(
                        child: Text('WER AUDIO ◆ TYPE I',
                            style: GoogleFonts.robotoMono(
                                color:
                                    WerColors.gold.withOpacity(0.4),
                                fontSize: 8,
                                letterSpacing: 2))),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 24),
            // Song title on cassette label style
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 32),
              padding: const EdgeInsets.symmetric(
                  horizontal: 20, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFF2A1800),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: WerColors.gold.withOpacity(0.25)),
              ),
              child: Column(children: [
                Text(title,
                    style: GoogleFonts.syne(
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
            // Progress bar styled as tape counter
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: progress,
                    backgroundColor: Colors.white.withOpacity(0.1),
                    valueColor: const AlwaysStoppedAnimation(WerColors.gold),
                    minHeight: 6,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(_fmt(position),
                          style: GoogleFonts.robotoMono(
                              color: Colors.white38, fontSize: 11)),
                      Text(_fmt(duration),
                          style: GoogleFonts.robotoMono(
                              color: Colors.white38, fontSize: 11)),
                    ]),
              ]),
            ),
            const SizedBox(height: 20),
            // Retro controls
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
            const SizedBox(height: 16),
            // Shuffle + repeat
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              GestureDetector(
                onTap: () => audioHandler.setShuffleMode(shuffleOn
                    ? AudioServiceShuffleMode.none
                    : AudioServiceShuffleMode.all),
                child: Icon(Icons.shuffle_rounded,
                    color:
                        shuffleOn ? WerColors.gold : Colors.white24,
                    size: 20),
              ),
              const SizedBox(width: 32),
              GestureDetector(
                onTap: () {
                  if (repeatMode == AudioServiceRepeatMode.none) {
                    audioHandler
                        .setRepeatMode(AudioServiceRepeatMode.all);
                  } else {
                    audioHandler
                        .setRepeatMode(AudioServiceRepeatMode.none);
                  }
                },
                child: Icon(Icons.repeat_rounded,
                    color: repeatMode != AudioServiceRepeatMode.none
                        ? WerColors.gold
                        : Colors.white24,
                    size: 20),
              ),
            ]),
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
          border: Border.all(
              color: WerColors.gold.withOpacity(0.4), width: 1.5),
        ),
        child: Stack(alignment: Alignment.center, children: [
          // Spokes
          ...List.generate(
              6,
              (i) => Transform.rotate(
                    angle: i * math.pi / 3,
                    child: Container(
                        width: 1.5,
                        height: 24,
                        color: WerColors.gold.withOpacity(0.35)),
                  )),
          // Hub
          Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: WerColors.gold.withOpacity(0.7),
            ),
          ),
          // Tape fill indicator
          SizedBox(
            width: 50,
            height: 50,
            child: CircularProgressIndicator(
              value: tapeAmount / 60,
              backgroundColor: Colors.transparent,
              valueColor: AlwaysStoppedAnimation(
                  WerColors.gold.withOpacity(0.2)),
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
          border:
              Border.all(color: WerColors.gold.withOpacity(0.3)),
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
  // SHARED WIDGETS (used across multiple player styles)
  // ─────────────────────────────────────────────────────────────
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
          Row(children: [
            const Icon(Icons.library_music_rounded,
                color: WerColors.gold, size: 16),
            const SizedBox(width: 8),
            Text('More from $artist',
                style: GoogleFonts.syne(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Colors.white)),
          ]),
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
      onTap: () async {
        if (!hasUrl) return;
        HapticFeedback.lightImpact();
        final mediaItem = MediaItem(
          id: url,
          title: song['title'] ?? 'Unknown',
          artist: song['artist'] ?? '',
          artUri: song['cover_url'] != null
              ? Uri.parse(song['cover_url'])
              : null,
        );
        await audioHandler.updateQueue([mediaItem]);
        await audioHandler.skipToQueueItem(0);
        await audioHandler.play();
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
                scale: isPlaying ? _cardScaleAnim.value : 0.90,
                child: child),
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
                                blurRadius:
                                    40 + _pulseCtrl.value * 20,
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
                Text(
                    isStreamed ? '☁️ WER STREAM' : '📱 LOCAL',
                    style: TextStyle(
                        fontSize: 9,
                        color: Colors.white.withOpacity(0.55),
                        letterSpacing: 2.5,
                        fontWeight: FontWeight.w700)),
                Text('Now Playing',
                    style: GoogleFonts.syne(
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

  Widget _songInfo(String title, String artist, bool isStreamed) {
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Row(children: [
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(title,
                    style: GoogleFonts.syne(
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
                  if (_sleepMinutes != null) ...[
                    const SizedBox(width: 8),
                    _badge('😴 ${_sleepMinutes}m', WerColors.purple),
                  ],
                ]),
              ])),
          const SizedBox(width: 12),
          if (isStreamed)
            GestureDetector(
              onTap: () {
                HapticFeedback.mediumImpact();
                setState(() => _isFavorite = !_isFavorite);
              },
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                transitionBuilder: (child, anim) =>
                    ScaleTransition(scale: anim, child: child),
                child: Icon(
                    _isFavorite
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    key: ValueKey(_isFavorite),
                    color: _isFavorite ? Colors.red : Colors.white70,
                    size: 28),
              ),
            ),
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
                value: progress.clamp(0.0, 1.0),
                onChanged: duration.inMilliseconds > 0
                    ? (v) => audioHandler.seek(Duration(
                        milliseconds:
                            (v * duration.inMilliseconds).round()))
                    : null),
          ),
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(_fmt(position),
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
                  onTap: () {
                    HapticFeedback.lightImpact();
                    audioHandler.setShuffleMode(shuffleOn
                        ? AudioServiceShuffleMode.none
                        : AudioServiceShuffleMode.all);
                  },
                  child: Icon(Icons.shuffle_rounded,
                      color: shuffleOn
                          ? WerColors.gold
                          : Colors.white.withOpacity(0.5),
                      size: 24)),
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
                                colors: [
                                  WerColors.goldLight,
                                  WerColors.gold
                                ],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight),
                            boxShadow: isPlaying
                                ? [
                                    BoxShadow(
                                        color: WerColors.gold.withOpacity(
                                            0.35 +
                                                _pulseCtrl.value * 0.2),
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
                onTap: () {
                  HapticFeedback.lightImpact();
                  if (!repeatOn)
                    audioHandler
                        .setRepeatMode(AudioServiceRepeatMode.all);
                  else if (!repeatOne)
                    audioHandler
                        .setRepeatMode(AudioServiceRepeatMode.one);
                  else
                    audioHandler
                        .setRepeatMode(AudioServiceRepeatMode.none);
                },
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
                        top: -4,
                        right: -4,
                        child: Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: WerColors.gold))),
                ]),
              ),
            ]));
  }

  Widget _extras(
      BuildContext context, PlaybackState? state, MediaItem? mediaItem) {
    return StreamBuilder<List<MediaItem>>(
        stream: audioHandler.queue,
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
                    _extraBtn(
                        icon: Icons.bedtime_outlined,
                        label: _sleepMinutes != null
                            ? '${_sleepMinutes}m'
                            : 'Sleep',
                        active: _sleepMinutes != null,
                        onTap: () => _sleepSheet(context)),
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
                  color: active ? WerColors.gold : Colors.white70,
                  size: 20)),
          const SizedBox(height: 5),
          Text(label,
              style: TextStyle(
                  fontSize: 10,
                  color: active
                      ? WerColors.gold
                      : Colors.white.withOpacity(0.55),
                  fontWeight:
                      active ? FontWeight.w700 : FontWeight.w400)),
        ]));
  }

  Widget _lyricsView() {
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            _pill(
                _syncedLyrics.isNotEmpty ? '🔄 Auto Sync' : '— No Sync',
                _syncedLyrics.isNotEmpty
                    ? WerColors.green
                    : Colors.white38),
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
                        url: widget.songPath, lyrics: newLyrics);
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
      padding:
          const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
          color: color.withOpacity(0.1),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withOpacity(0.35))),
      child: Text(text,
          style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w600)));

  Widget _lyricsEditor() => ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.07),
                  borderRadius: BorderRadius.circular(18),
                  border:
                      Border.all(color: Colors.white.withOpacity(0.12))),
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
                    fontWeight: isCurrent
                        ? FontWeight.w800
                        : FontWeight.w400,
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
              style: GoogleFonts.syne(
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
                                    color: Colors.white
                                        .withOpacity(0.15))),
                        child: Text('${speed}x',
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: sel
                                    ? Colors.black
                                    : Colors.white))));
              }).toList()),
          const SizedBox(height: 8),
        ])));
  }

  void _sleepSheet(BuildContext context) {
    final options = [5, 10, 15, 30, 45, 60];
    showModalBottomSheet(
        context: context,
        backgroundColor: Colors.transparent,
        builder: (_) => _sheet(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
          _sheetHandle(),
          const SizedBox(height: 16),
          Text('Sleep Timer',
              style: GoogleFonts.syne(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: WerColors.gold)),
          if (_sleepMinutes != null) ...[
            const SizedBox(height: 6),
            Text('Stops in $_sleepMinutes min',
                style: const TextStyle(
                    color: WerColors.gold, fontSize: 12)),
          ],
          const SizedBox(height: 16),
          Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center, children: [
            if (_sleepMinutes != null)
              GestureDetector(
                  onTap: () {
                    setState(() => _sleepMinutes = null);
                    Navigator.pop(context);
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
            ...options.map((min) {
              final sel = _sleepMinutes == min;
              return GestureDetector(
                  onTap: () {
                    HapticFeedback.lightImpact();
                    setState(() => _sleepMinutes = min);
                    Future.delayed(Duration(minutes: min), () {
                      if (mounted) {
                        audioHandler.pause();
                        setState(() => _sleepMinutes = null);
                      }
                    });
                    Navigator.pop(context);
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
                                  color:
                                      Colors.white.withOpacity(0.15))),
                      child: Text('$min min',
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color:
                                  sel ? Colors.black : Colors.white))));
            }),
          ]),
          const SizedBox(height: 8),
        ])));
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
                        mainAxisAlignment:
                            MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Up Next',
                              style: GoogleFonts.syne(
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
                              if (context.mounted)
                                Navigator.pop(context);
                            },
                            child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                margin: const EdgeInsets.only(bottom: 6),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                    color: isCur
                                        ? WerColors.gold.withOpacity(0.1)
                                        : Colors.transparent,
                                    borderRadius:
                                        BorderRadius.circular(14),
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
                                            overflow:
                                                TextOverflow.ellipsis),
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

  void _moreSheet(BuildContext context) {
    showModalBottomSheet(
        context: context,
        backgroundColor: Colors.transparent,
        builder: (_) => _sheet(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
          _sheetHandle(),
          const SizedBox(height: 16),
          _moreOption(Icons.share_outlined, 'Share Song', WerColors.gold,
              () => Navigator.pop(context)),
          _moreOption(Icons.playlist_add_rounded, 'Add to Playlist',
              Colors.white, () => Navigator.pop(context)),
          _moreOption(Icons.style_outlined, 'Change Player Style',
              Colors.white, () {
            Navigator.pop(context);
            _changeStyleSheet(context);
          }),
          _moreOption(Icons.info_outline_rounded, 'Song Info', Colors.white,
              () => Navigator.pop(context)),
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
              style: GoogleFonts.syne(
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
                padding: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: 12),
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
                      color:
                          isSelected ? WerColors.gold : Colors.white54,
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
                            style: TextStyle(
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
                      top: BorderSide(
                          color: Colors.white.withOpacity(0.1)))),
              padding: const EdgeInsets.fromLTRB(24, 14, 24, 36),
              child: child)));

  Widget _sheetHandle() => Center(
      child: Container(
          width: 38,
          height: 4,
          decoration: BoxDecoration(
              color: Colors.grey.withOpacity(0.35),
              borderRadius: BorderRadius.circular(2))));

  Widget _glassBtn(
          {required Widget child, required VoidCallback onTap}) =>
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

  Widget _circleBtn(
          {required double size, required Widget child}) =>
      Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withOpacity(0.12),
              border: Border.all(color: Colors.white.withOpacity(0.2))),
          child: child);
}