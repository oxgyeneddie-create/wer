import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:ui';
import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:audio_service/audio_service.dart';
import 'package:file_picker/file_picker.dart';
import 'package:shimmer/shimmer.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:provider/provider.dart';
import 'login_screen.dart';
import 'music_player_screen.dart';
import 'music_screen.dart';
import 'community_screen.dart';
import 'studio_screen.dart';
import 'discover_screen.dart';
import 'signup_screen.dart';
import 'theme.dart';
import 'globals.dart';
import 'supabase_service.dart';
import 'wer_providers.dart';

// ─────────────────────────────────────────────────────────────
// HOME SCREEN
// ─────────────────────────────────────────────────────────────
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin {
  int _currentIndex = 0;
  late AnimationController _navAnimCtrl;
  final List<Widget> _screens = [
    const HomePage(),
    const CommunityScreen(),
    const MusicScreen(),
    const StudioScreen(),
    const ProfilePage(),
  ];

  @override
  void initState() {
    super.initState();
    _navAnimCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 300));
  }

  @override
  void dispose() {
    _navAnimCtrl.dispose();
    super.dispose();
  }

  void _onNavTap(int index) {
    HapticFeedback.lightImpact();
    setState(() => _currentIndex = index);
    _navAnimCtrl.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? WerColors.darkBg1 : WerColors.lightBg1;
    return Scaffold(
      backgroundColor: bg,
      extendBody: true,
      body: Stack(
        children: [
          const Positioned.fill(child: AmbientBlobs()),
          IndexedStack(index: _currentIndex, children: _screens),
          Positioned(
            bottom: 80,
            left: 12,
            right: 12,
            child: ValueListenableBuilder<bool>(
              valueListenable: playerIsOpen,
              builder: (_, open, __) =>
                  open ? const SizedBox.shrink() : _MiniPlayer(isDark: isDark),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _GlassNavBar(
        currentIndex: _currentIndex,
        onTap: _onNavTap,
        isDark: isDark,
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// GLASS BOTTOM NAV BAR
// ─────────────────────────────────────────────────────────────
class _GlassNavBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;
  final bool isDark;
  const _GlassNavBar(
      {required this.currentIndex,
      required this.onTap,
      required this.isDark});

  @override
  Widget build(BuildContext context) {
    final items = [
      ('🏠', 'Home'),
      ('👥', 'Community'),
      ('🎵', 'Music'),
      ('🎙️', 'Studio'),
      ('👤', 'Profile'),
    ];
    return ClipRRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
        child: Container(
          height: 72,
          decoration: BoxDecoration(
            color: isDark
                ? Colors.white.withOpacity(0.05)
                : Colors.white.withOpacity(0.7),
            border: Border(
              top: BorderSide(
                  color: Colors.white.withOpacity(isDark ? 0.1 : 0.5)),
            ),
          ),
          child: Row(
            children: List.generate(items.length, (i) {
              final isActive = currentIndex == i;
              return Expanded(
                child: GestureDetector(
                  onTap: () => onTap(i),
                  behavior: HitTestBehavior.opaque,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeOutBack,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 250),
                          width: isActive ? 20 : 0,
                          height: 3,
                          margin: const EdgeInsets.only(bottom: 4),
                          decoration: BoxDecoration(
                            color: WerColors.gold,
                            borderRadius: BorderRadius.circular(2),
                            boxShadow: isActive
                                ? [BoxShadow(color: WerColors.goldGlow, blurRadius: 8)]
                                : [],
                          ),
                        ),
                        TweenAnimationBuilder<double>(
                          tween: Tween(begin: 1.0, end: isActive ? 1.15 : 1.0),
                          duration: const Duration(milliseconds: 300),
                          curve: Curves.easeOutBack,
                          builder: (_, scale, child) =>
                              Transform.scale(scale: scale, child: child),
                          child: Text(items[i].$1,
                              style: TextStyle(
                                  fontSize: 22,
                                  color: isActive ? null : Colors.grey)),
                        ),
                        const SizedBox(height: 2),
                        Text(items[i].$2,
                            style: TextStyle(
                                fontSize: 9,
                                fontWeight: isActive
                                    ? FontWeight.w700
                                    : FontWeight.w400,
                                color: isActive ? WerColors.gold : Colors.grey,
                                letterSpacing: 0.5)),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// MINI PLAYER
// ─────────────────────────────────────────────────────────────
class _MiniPlayer extends StatelessWidget {
  final bool isDark;
  const _MiniPlayer({required this.isDark});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<MediaItem?>(
      stream: audioHandler.mediaItem,
      builder: (context, mediaSnap) {
        final mediaItem = mediaSnap.data;
        if (mediaItem == null) return const SizedBox.shrink();
        return StreamBuilder<PlaybackState>(
          stream: audioHandler.playbackState,
          builder: (context, stateSnap) {
            final isPlaying = stateSnap.data?.playing ?? false;
            return GestureDetector(
              onTap: () => Navigator.push(
                context,
                PageRouteBuilder(
                  pageBuilder: (_, a, __) => MusicPlayerScreen(
                    songPath: mediaItem.id,
                    songTitle: mediaItem.title,
                    songArtist: mediaItem.artist ?? '',
                  ),
                  transitionsBuilder: (_, anim, __, child) => SlideTransition(
                    position: Tween<Offset>(
                            begin: const Offset(0, 1), end: Offset.zero)
                        .animate(CurvedAnimation(
                            parent: anim, curve: Curves.easeOutCubic)),
                    child: child,
                  ),
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: isDark
                          ? Colors.white.withOpacity(0.08)
                          : Colors.white.withOpacity(0.75),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: WerColors.gold.withOpacity(0.3)),
                      boxShadow: [
                        BoxShadow(color: Colors.black.withOpacity(0.3), blurRadius: 20),
                        BoxShadow(color: WerColors.gold.withOpacity(0.05), blurRadius: 40),
                      ],
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            gradient: const LinearGradient(
                                colors: [WerColors.goldLight, WerColors.purple]),
                          ),
                          child: globalAlbumArts[mediaItem.id] != null
                              ? ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: Image.memory(globalAlbumArts[mediaItem.id]!,
                                      fit: BoxFit.cover),
                                )
                              : mediaItem.artUri != null
                                  ? ClipRRect(
                                      borderRadius: BorderRadius.circular(10),
                                      child: Image.network(mediaItem.artUri.toString(),
                                          fit: BoxFit.cover),
                                    )
                                  : const Icon(Icons.music_note,
                                      color: Colors.white, size: 20),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(mediaItem.title,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700, fontSize: 13),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis),
                              Text(mediaItem.artist ?? '',
                                  style: TextStyle(
                                      fontSize: 11,
                                      color: isDark
                                          ? WerColors.darkTextSub
                                          : WerColors.lightTextSub)),
                              const SizedBox(height: 4),
                              StreamBuilder<Duration>(
                                stream: AudioService.position,
                                builder: (context, posSnap) {
                                  final pos = posSnap.data ?? Duration.zero;
                                  final dur = mediaItem.duration ?? Duration.zero;
                                  final progress = dur.inMilliseconds > 0
                                      ? pos.inMilliseconds / dur.inMilliseconds
                                      : 0.0;
                                  return ClipRRect(
                                    borderRadius: BorderRadius.circular(2),
                                    child: LinearProgressIndicator(
                                      value: progress.clamp(0.0, 1.0),
                                      backgroundColor: Colors.white.withOpacity(0.15),
                                      valueColor:
                                          const AlwaysStoppedAnimation(WerColors.gold),
                                      minHeight: 2,
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        _miniCtrlBtn(
                            icon: Icons.skip_previous_rounded,
                            onTap: () {
                              HapticFeedback.lightImpact();
                              audioHandler.skipToPrevious();
                            },
                            isDark: isDark),
                        const SizedBox(width: 6),
                        GestureDetector(
                          onTap: () {
                            HapticFeedback.mediumImpact();
                            isPlaying ? audioHandler.pause() : audioHandler.play();
                          },
                          child: Container(
                            width: 38,
                            height: 38,
                            decoration: goldButtonDecoration(radius: 19),
                            child: Icon(
                                isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                color: Colors.black,
                                size: 22),
                          ),
                        ),
                        const SizedBox(width: 6),
                        _miniCtrlBtn(
                            icon: Icons.skip_next_rounded,
                            onTap: () {
                              HapticFeedback.lightImpact();
                              audioHandler.skipToNext();
                            },
                            isDark: isDark),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _miniCtrlBtn(
      {required IconData icon, required VoidCallback onTap, required bool isDark}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white.withOpacity(isDark ? 0.08 : 0.5),
          border:
              Border.all(color: Colors.white.withOpacity(isDark ? 0.12 : 0.6)),
        ),
        child: Icon(icon,
            size: 16,
            color: isDark ? WerColors.darkText : WerColors.lightText),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// HOME PAGE
// ─────────────────────────────────────────────────────────────
class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  Future<void> _onRefresh() async {
    HapticFeedback.mediumImpact();
    await Future.delayed(const Duration(milliseconds: 800));
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: RefreshIndicator(
        onRefresh: _onRefresh,
        color: WerColors.gold,
        backgroundColor: isDark ? WerColors.darkBg2 : WerColors.lightBg2,
        displacement: 60,
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics()),
          slivers: [
            SliverToBoxAdapter(child: _buildTopBar(isDark)),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: _HeroCard(isDark: isDark),
              ),
            ),
            SliverToBoxAdapter(
                child: _SectionHeader(label: '🔥 Trending Now', isDark: isDark)),
            SliverToBoxAdapter(child: _TrendingRow(isDark: isDark)),
            SliverToBoxAdapter(child: _DiscoverWeeklySection(isDark: isDark)),
            SliverToBoxAdapter(
                child: _SectionHeader(
                    label: '🎤 Featured Artists', isDark: isDark)),
            _ArtistsList(isDark: isDark),
            const SliverToBoxAdapter(child: SizedBox(height: 180)),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(bool isDark) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            ShaderMask(
              shaderCallback: (bounds) => const LinearGradient(
                      colors: [WerColors.goldLight, WerColors.gold])
                  .createShader(bounds),
              child: Text('W E R',
                  style: GoogleFonts.syne(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 6,
                      color: Colors.white)),
            ),
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(isDark ? 0.07 : 0.6),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: WerColors.gold.withOpacity(0.35)),
                      ),
                      child: const Row(children: [
                        Text('🐚', style: TextStyle(fontSize: 13)),
                        SizedBox(width: 5),
                        Text('0 Roots',
                            style: TextStyle(
                                color: WerColors.gold,
                                fontSize: 12,
                                fontWeight: FontWeight.w600)),
                      ]),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: () {
                    HapticFeedback.lightImpact();
                    final newMode = themeNotifier.value == ThemeMode.dark
                        ? ThemeMode.light
                        : ThemeMode.dark;
                    themeNotifier.value = newMode;
                    saveTheme(newMode);
                  },
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(isDark ? 0.07 : 0.6),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                              color: Colors.white
                                  .withOpacity(isDark ? 0.12 : 0.5)),
                        ),
                        child: Center(
                            child: Text(isDark ? '☀️' : '🌙',
                                style: const TextStyle(fontSize: 16))),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(isDark ? 0.07 : 0.6),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: Colors.white
                                .withOpacity(isDark ? 0.12 : 0.5)),
                      ),
                      child: const Center(
                          child: Text('🔔',
                              style: TextStyle(fontSize: 16))),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// DISCOVER WEEKLY SECTION
// ─────────────────────────────────────────────────────────────
class _DiscoverWeeklySection extends StatelessWidget {
  final bool isDark;
  const _DiscoverWeeklySection({required this.isDark});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return const SizedBox.shrink();
    return StreamBuilder<Map<String, dynamic>?>(
      stream: DiscoverService.streamPlaylist(user.uid),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return _buildShimmer();
        }
        final data = snap.data;
        if (data == null) return _buildEmptyBanner(context);
        DiscoverPlaylist? playlist;
        try {
          playlist = DiscoverPlaylist.fromMap(data);
        } catch (_) {
          return const SizedBox.shrink();
        }
        if (playlist.songs.isEmpty) return _buildEmptyBanner(context);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('🎯 Discover Weekly',
                      style: GoogleFonts.syne(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: WerColors.gold,
                          letterSpacing: 0.5)),
                  GestureDetector(
                    onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const DiscoverWeeklyScreen())),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 5),
                      decoration: BoxDecoration(
                        color: WerColors.gold.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: WerColors.gold.withOpacity(0.3)),
                      ),
                      child: const Text('See All',
                          style: TextStyle(
                              color: WerColors.gold,
                              fontSize: 12,
                              fontWeight: FontWeight.w600)),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 175,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: playlist.songs.length > 8 ? 8 : playlist.songs.length,
                itemBuilder: (ctx, i) {
                  final song = playlist!.songs[i];
                  return _DiscoverSongCard(
                    song: song,
                    isDark: isDark,
                    onTap: () async {
                      HapticFeedback.lightImpact();
                      final queue = playlist!.songs.map((s) => s.toMediaItem()).toList();
                      final mediaItems = queue
                          .map((m) => MediaItem(
                                id: m.id,
                                title: m.title,
                                artist: m.artist,
                                artUri: m.artUri,
                              ))
                          .toList();
                      await audioHandler.updateQueue(mediaItems);
                      await audioHandler.skipToQueueItem(i);
                      await audioHandler.play();
                      if (ctx.mounted) {
                        Navigator.push(
                          ctx,
                          PageRouteBuilder(
                            pageBuilder: (_, a, __) => MusicPlayerScreen(
                              songPath: song.url ?? song.id,
                              songTitle: song.title,
                              songArtist: song.artist,
                            ),
                            transitionsBuilder: (_, anim, __, child) =>
                                SlideTransition(
                              position: Tween<Offset>(
                                      begin: const Offset(0, 1),
                                      end: Offset.zero)
                                  .animate(CurvedAnimation(
                                      parent: anim,
                                      curve: Curves.easeOutCubic)),
                              child: child,
                            ),
                          ),
                        );
                      }
                    },
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildShimmer() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 12),
          child: Text('🎯 Discover Weekly',
              style: GoogleFonts.syne(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: WerColors.gold)),
        ),
        SizedBox(
          height: 175,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: 4,
            itemBuilder: (_, __) => Shimmer.fromColors(
              baseColor: isDark
                  ? Colors.white.withOpacity(0.06)
                  : Colors.black.withOpacity(0.06),
              highlightColor: isDark
                  ? Colors.white.withOpacity(0.15)
                  : Colors.black.withOpacity(0.12),
              child: Container(
                width: 130,
                margin: const EdgeInsets.only(right: 12),
                decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18)),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyBanner(BuildContext context) {
    return GestureDetector(
      onTap: () => Navigator.push(context,
          MaterialPageRoute(builder: (_) => const DiscoverWeeklyScreen())),
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [
            WerColors.purple.withOpacity(0.3),
            WerColors.gold.withOpacity(0.1)
          ]),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: WerColors.gold.withOpacity(0.3)),
        ),
        child: Row(
          children: [
            const Text('🎯', style: TextStyle(fontSize: 36)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Discover Weekly',
                        style: GoogleFonts.syne(
                            fontWeight: FontWeight.w700,
                            color: WerColors.gold,
                            fontSize: 15)),
                    Text('Your personalised playlist is being prepared...',
                        style: TextStyle(
                            color: isDark ? Colors.white54 : Colors.black45,
                            fontSize: 12)),
                  ]),
            ),
            const Icon(Icons.arrow_forward_ios_rounded,
                color: WerColors.gold, size: 16),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// DISCOVER SONG CARD
// ─────────────────────────────────────────────────────────────
class _DiscoverSongCard extends StatelessWidget {
  final DiscoverSong song;
  final bool isDark;
  final VoidCallback onTap;
  const _DiscoverSongCard(
      {required this.song, required this.isDark, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 130,
        margin: const EdgeInsets.only(right: 12),
        decoration: BoxDecoration(
          color: isDark
              ? Colors.white.withOpacity(0.05)
              : Colors.white.withOpacity(0.6),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
              color: Colors.white.withOpacity(isDark ? 0.1 : 0.5)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(18)),
              child: song.coverUrl != null
                  ? Image.network(song.coverUrl!,
                      height: 100,
                      width: 130,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => _placeholder())
                  : _placeholder(),
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(song.title,
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: isDark
                                ? WerColors.darkText
                                : WerColors.lightText),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 3),
                    Text(song.artist,
                        style: TextStyle(
                            fontSize: 10,
                            color: isDark
                                ? WerColors.darkTextSub
                                : WerColors.lightTextSub),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 5),
                    Row(children: [
                      const Icon(Icons.auto_awesome,
                          color: WerColors.gold, size: 9),
                      const SizedBox(width: 3),
                      Expanded(
                          child: Text(song.reason,
                              style: const TextStyle(
                                  color: WerColors.gold, fontSize: 9),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis)),
                    ]),
                  ]),
            ),
          ],
        ),
      ),
    );
  }

  Widget _placeholder() => Container(
      height: 100,
      width: 130,
      color: WerColors.purple.withOpacity(0.2),
      child: const Icon(Icons.music_note, color: WerColors.gold, size: 36));
}

// ─────────────────────────────────────────────────────────────
// HERO CARD
// ─────────────────────────────────────────────────────────────
class _HeroCard extends StatefulWidget {
  final bool isDark;
  const _HeroCard({required this.isDark});
  @override
  State<_HeroCard> createState() => _HeroCardState();
}

class _HeroCardState extends State<_HeroCard>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _glow;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
        vsync: this, duration: const Duration(seconds: 3))
      ..repeat(reverse: true);
    _glow = Tween<double>(begin: 0.08, end: 0.25)
        .animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _glow,
      builder: (_, __) => GestureDetector(
        onTap: () => HapticFeedback.lightImpact(),
        child: Container(
          height: 170,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: LinearGradient(
              colors: [
                WerColors.gold.withOpacity(0.25),
                WerColors.purple.withOpacity(0.15)
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            border:
                Border.all(color: WerColors.gold.withOpacity(_glow.value)),
            boxShadow: [
              BoxShadow(
                  color: WerColors.gold.withOpacity(_glow.value * 0.5),
                  blurRadius: 40,
                  spreadRadius: 2)
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
              child: Padding(
                padding: const EdgeInsets.all(22),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: WerColors.gold.withOpacity(0.2),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                  color: WerColors.gold.withOpacity(0.4)),
                            ),
                            child: const Text('🔥 NEW RELEASE',
                                style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: WerColors.goldLight,
                                    letterSpacing: 1)),
                          ),
                          const SizedBox(height: 10),
                          Text('Afro Nights\nVol. 3',
                              style: GoogleFonts.syne(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w800,
                                  height: 1.1)),
                          const SizedBox(height: 6),
                          Text('Various Artists · East Africa',
                              style: TextStyle(
                                  fontSize: 12,
                                  color: widget.isDark
                                      ? WerColors.darkTextSub
                                      : WerColors.lightTextSub)),
                        ],
                      ),
                    ),
                    GestureDetector(
                      onTap: () async {
                        HapticFeedback.mediumImpact();
                        final song = await SongService.getTopSong();
                        if (song == null) return;
                        final url = song['url'] as String?;
                        if (url == null || url.isEmpty) return;
                        final mediaItem = MediaItem(
                          id: url,
                          title: song['title'] ?? 'Unknown',
                          artist: song['artist'] ?? 'Unknown Artist',
                          artUri: song['cover_url'] != null
                              ? Uri.parse(song['cover_url'])
                              : null,
                        );
                        await audioHandler.updateQueue([mediaItem]);
                        await audioHandler.skipToQueueItem(0);
                        await audioHandler.play();
                        if (context.mounted) {
                          Navigator.push(
                            context,
                            PageRouteBuilder(
                              pageBuilder: (_, a, __) => MusicPlayerScreen(
                                songPath: url,
                                songTitle: song['title'] ?? 'Unknown',
                                songArtist: song['artist'] ?? 'Unknown Artist',
                              ),
                              transitionsBuilder: (_, anim, __, child) =>
                                  SlideTransition(
                                position: Tween<Offset>(
                                        begin: const Offset(0, 1),
                                        end: Offset.zero)
                                    .animate(CurvedAnimation(
                                        parent: anim,
                                        curve: Curves.easeOutCubic)),
                                child: child,
                              ),
                            ),
                          );
                        }
                      },
                      child: Container(
                        width: 56,
                        height: 56,
                        decoration: goldButtonDecoration(radius: 28),
                        child: const Icon(Icons.play_arrow_rounded,
                            color: Colors.black, size: 32),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// SECTION HEADER
// ─────────────────────────────────────────────────────────────
class _SectionHeader extends StatelessWidget {
  final String label;
  final bool isDark;
  const _SectionHeader({required this.label, required this.isDark});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 12),
      child: Text(label,
          style: GoogleFonts.syne(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: WerColors.gold,
              letterSpacing: 0.5)),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// TRENDING ROW
// ─────────────────────────────────────────────────────────────
class _TrendingRow extends StatelessWidget {
  final bool isDark;
  const _TrendingRow({required this.isDark});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 175,
      child: StreamBuilder<List<Map<String, dynamic>>>(
        stream: SongService.streamTrending(limit: 10),
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: 4,
              itemBuilder: (_, __) => _SkeletonSongCard(isDark: isDark),
            );
          }
          final songs = snap.data ?? [];
          if (songs.isEmpty) {
            return ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: 4,
              itemBuilder: (_, i) =>
                  _PlaceholderSongCard(isDark: isDark, index: i),
            );
          }
          return ListView.builder(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: songs.length,
            itemBuilder: (context, i) =>
                _SongCard(song: songs[i], isDark: isDark, index: i),
          );
        },
      ),
    );
  }
}

class _SkeletonSongCard extends StatelessWidget {
  final bool isDark;
  const _SkeletonSongCard({required this.isDark});
  @override
  Widget build(BuildContext context) {
    return Shimmer.fromColors(
      baseColor: isDark
          ? Colors.white.withOpacity(0.06)
          : Colors.black.withOpacity(0.06),
      highlightColor: isDark
          ? Colors.white.withOpacity(0.15)
          : Colors.black.withOpacity(0.12),
      child: Container(
        width: 130,
        margin: const EdgeInsets.only(right: 12),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(18)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
              height: 100,
              decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius:
                      BorderRadius.vertical(top: Radius.circular(18)))),
          Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(height: 10, width: 90, color: Colors.white),
                    const SizedBox(height: 6),
                    Container(height: 8, width: 60, color: Colors.white),
                  ])),
        ]),
      ),
    );
  }
}

class _PlaceholderSongCard extends StatelessWidget {
  final bool isDark;
  final int index;
  const _PlaceholderSongCard({required this.isDark, required this.index});
  static const _emojis = ['🎵', '🎶', '🎸', '🎹'];
  static const _gradients = [
    [WerColors.gold, WerColors.purple],
    [Color(0xFF22C55E), Color(0xFF0E5A30)],
    [Color(0xFF3B82F6), WerColors.purple],
    [Color(0xFFEC4899), WerColors.gold],
  ];
  @override
  Widget build(BuildContext context) {
    final i = index % 4;
    return Container(
      width: 130,
      margin: const EdgeInsets.only(right: 12),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withOpacity(0.05)
            : Colors.white.withOpacity(0.6),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
            color: Colors.white.withOpacity(isDark ? 0.1 : 0.5)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          height: 100,
          decoration: BoxDecoration(
            gradient: LinearGradient(
                colors: _gradients[i]
                    .map((c) => c.withOpacity(0.3))
                    .toList()),
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(18)),
          ),
          child: Center(
              child: Text(_emojis[i], style: const TextStyle(fontSize: 36))),
        ),
        Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Coming Soon',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: isDark
                              ? WerColors.darkText
                              : WerColors.lightText)),
                  const SizedBox(height: 3),
                  Text('WER Artist',
                      style: TextStyle(
                          fontSize: 10,
                          color: isDark
                              ? WerColors.darkTextSub
                              : WerColors.lightTextSub)),
                ])),
      ]),
    );
  }
}

class _SongCard extends StatelessWidget {
  final Map<String, dynamic> song;
  final bool isDark;
  final int index;
  const _SongCard(
      {required this.song, required this.isDark, required this.index});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () async {
        HapticFeedback.lightImpact();
        final url = song['url'] as String?;
        if (url == null || url.isEmpty) return;
        final mediaItem = MediaItem(
          id: url,
          title: song['title'] ?? 'Unknown',
          artist: song['artist'] ?? 'Unknown Artist',
          artUri: song['cover_url'] != null
              ? Uri.parse(song['cover_url'])
              : null,
        );
        await audioHandler.updateQueue([mediaItem]);
        await audioHandler.skipToQueueItem(0);
        await audioHandler.play();
        if (context.mounted) {
          Navigator.push(
            context,
            PageRouteBuilder(
              pageBuilder: (_, a, __) => MusicPlayerScreen(
                songPath: url,
                songTitle: song['title'] ?? 'Unknown',
                songArtist: song['artist'] ?? 'Unknown Artist',
              ),
              transitionsBuilder: (_, anim, __, child) => SlideTransition(
                position: Tween<Offset>(
                        begin: const Offset(0, 1), end: Offset.zero)
                    .animate(CurvedAnimation(
                        parent: anim, curve: Curves.easeOutCubic)),
                child: child,
              ),
            ),
          );
        }
      },
      child: Container(
        width: 130,
        margin: const EdgeInsets.only(right: 12),
        decoration: BoxDecoration(
          color: isDark
              ? Colors.white.withOpacity(0.05)
              : Colors.white.withOpacity(0.6),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
              color: Colors.white.withOpacity(isDark ? 0.1 : 0.5)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(18)),
            child: song['cover_url'] != null
                ? Image.network(song['cover_url'],
                    height: 100,
                    width: 130,
                    fit: BoxFit.cover,
                    loadingBuilder: (_, child, progress) {
                      if (progress == null) return child;
                      return Shimmer.fromColors(
                        baseColor:
                            Colors.white.withOpacity(isDark ? 0.06 : 0.3),
                        highlightColor:
                            Colors.white.withOpacity(isDark ? 0.15 : 0.6),
                        child: Container(
                            height: 100, width: 130, color: Colors.white),
                      );
                    })
                : Container(
                    height: 100,
                    width: 130,
                    color: WerColors.gold.withOpacity(0.15),
                    child: const Icon(Icons.music_note,
                        color: WerColors.gold, size: 36)),
          ),
          Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(song['title'] ?? 'Unknown',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: isDark
                                ? WerColors.darkText
                                : WerColors.lightText),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 3),
                    Text(song['artist'] ?? '',
                        style: TextStyle(
                            fontSize: 10,
                            color: isDark
                                ? WerColors.darkTextSub
                                : WerColors.lightTextSub),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: song['is_free'] == true
                            ? WerColors.green.withOpacity(0.15)
                            : WerColors.gold.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: song['is_free'] == true
                                ? WerColors.green.withOpacity(0.4)
                                : WerColors.gold.withOpacity(0.4)),
                      ),
                      child: Text(
                        song['is_free'] == true
                            ? 'Free'
                            : '${song['price']} Roots',
                        style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                            color: song['is_free'] == true
                                ? WerColors.green
                                : WerColors.gold),
                      ),
                    ),
                  ])),
        ]),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// ARTISTS LIST
// ─────────────────────────────────────────────────────────────
class _ArtistsList extends StatelessWidget {
  final bool isDark;
  const _ArtistsList({required this.isDark});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: UserService.streamArtists(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return SliverList(
            delegate: SliverChildBuilderDelegate(
              (_, i) => _SkeletonArtistRow(isDark: isDark),
              childCount: 3,
            ),
          );
        }
        final artists = snap.data ?? [];
        if (artists.isEmpty) {
          return SliverToBoxAdapter(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Text('No artists yet — be the first! 🎤',
                    style: TextStyle(
                        color: isDark
                            ? WerColors.darkTextSub
                            : WerColors.lightTextSub)),
              ),
            ),
          );
        }
        return SliverList(
          delegate: SliverChildBuilderDelegate(
            (context, i) => _ArtistRow(
                artist: artists[i],
                artistId: artists[i]['id'] as String,
                isDark: isDark),
            childCount: artists.length,
          ),
        );
      },
    );
  }
}

class _SkeletonArtistRow extends StatelessWidget {
  final bool isDark;
  const _SkeletonArtistRow({required this.isDark});
  @override
  Widget build(BuildContext context) {
    return Shimmer.fromColors(
      baseColor: isDark
          ? Colors.white.withOpacity(0.06)
          : Colors.black.withOpacity(0.06),
      highlightColor: isDark
          ? Colors.white.withOpacity(0.15)
          : Colors.black.withOpacity(0.12),
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(18)),
        child: Row(children: [
          const CircleAvatar(radius: 24, backgroundColor: Colors.white),
          const SizedBox(width: 14),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(height: 12, width: 120, color: Colors.white),
            const SizedBox(height: 6),
            Container(height: 10, width: 80, color: Colors.white),
          ]),
          const Spacer(),
          Container(
              height: 32,
              width: 72,
              decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20))),
        ]),
      ),
    );
  }
}

class _ArtistRow extends StatefulWidget {
  final Map<String, dynamic> artist;
  final String artistId;
  final bool isDark;
  const _ArtistRow(
      {required this.artist, required this.artistId, required this.isDark});

  @override
  State<_ArtistRow> createState() => _ArtistRowState();
}

class _ArtistRowState extends State<_ArtistRow> {
  bool _isFollowing = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _checkFollowing();
  }

  Future<void> _checkFollowing() async {
    final following = await FollowService.isFollowing(widget.artistId);
    if (mounted) setState(() { _isFollowing = following; _loading = false; });
  }

  Future<void> _toggleFollow() async {
    HapticFeedback.mediumImpact();
    setState(() => _isFollowing = !_isFollowing);
    if (_isFollowing) {
      await FollowService.follow(widget.artistId);
    } else {
      await FollowService.unfollow(widget.artistId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final photoUrl = widget.artist['photo_url'] as String?;
    final name = widget.artist['display_name'] ?? 'Unknown';
    return GestureDetector(
      onTap: () => HapticFeedback.lightImpact(),
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: widget.isDark
              ? Colors.white.withOpacity(0.04)
              : Colors.white.withOpacity(0.6),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
              color: Colors.white.withOpacity(widget.isDark ? 0.08 : 0.5)),
        ),
        child: Row(children: [
          CircleAvatar(
            radius: 24,
            backgroundColor: WerColors.gold,
            backgroundImage:
                photoUrl != null ? NetworkImage(photoUrl) : null,
            child: photoUrl == null
                ? Text(name[0].toUpperCase(),
                    style: const TextStyle(
                        color: Colors.black, fontWeight: FontWeight.w800))
                : null,
          ),
          const SizedBox(width: 14),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(name,
                    style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: widget.isDark
                            ? WerColors.darkText
                            : WerColors.lightText)),
                const SizedBox(height: 3),
                StreamBuilder<List<Map<String, dynamic>>>(
                  stream: FollowService.streamFollowers(widget.artistId),
                  builder: (_, snap) {
                    final count = snap.data?.length ?? 0;
                    return Text('Uganda 🇺🇬 · $count followers',
                        style: TextStyle(
                            fontSize: 11,
                            color: widget.isDark
                                ? WerColors.darkTextSub
                                : WerColors.lightTextSub));
                  },
                ),
              ])),
          if (!_loading)
            GestureDetector(
              onTap: _toggleFollow,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: _isFollowing
                    ? BoxDecoration(
                        color: Colors.white.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: WerColors.gold.withOpacity(0.5)))
                    : goldButtonDecoration(radius: 20),
                child: Text(_isFollowing ? 'Following' : 'Follow',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color:
                            _isFollowing ? WerColors.gold : Colors.black)),
              ),
            ),
        ]),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// APP SETTINGS MODEL  (local UI state only)
// ─────────────────────────────────────────────────────────────
class AppSettings extends ChangeNotifier {
  ThemeMode themeMode = ThemeMode.dark;
  String font = 'Default';
  bool logoAnimation = true;
  Color accentColor = WerColors.gold;

  Map<String, bool> notifications = {
    'New follower': true,
    'Comments': true,
    'Tip received': true,
    'New song from followed artist': true,
    'Live stream started': true,
  };
  bool autoPlay = true;
  String downloadQuality = 'High (320kbps)';

  String playerStyle = 'Full';
  bool crossfade = false;
  int? sleepTimerMinutes;

  void setTheme(ThemeMode m) { themeMode = m; notifyListeners(); }
  void setFont(String f) { font = f; notifyListeners(); }
  void setLogoAnimation(bool v) { logoAnimation = v; notifyListeners(); }
  void setAccentColor(Color c) { accentColor = c; notifyListeners(); }
  void setNotification(String key, bool v) { notifications[key] = v; notifyListeners(); }
  void setAutoPlay(bool v) { autoPlay = v; notifyListeners(); }
  void setDownloadQuality(String v) { downloadQuality = v; notifyListeners(); }
  void setPlayerStyle(String v) { playerStyle = v; notifyListeners(); }
  void setCrossfade(bool v) { crossfade = v; notifyListeners(); }
  void setSleepTimer(int? v) { sleepTimerMinutes = v; notifyListeners(); }
}

// ─────────────────────────────────────────────────────────────
// PROFILE PAGE  — all 9 fixes applied
// ─────────────────────────────────────────────────────────────
class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage>
    with TickerProviderStateMixin, AutomaticKeepAliveClientMixin {

  // FIX #7 — keep alive so data doesn't disappear on tab switch
  @override
  bool get wantKeepAlive => true;

  // ── profile state ───────────────────────────────────────────
  bool _isArtist = false;
  File? _profileImage;
  File? _coverImage;           // FIX #8 — cover photo
  String _displayName = '';
  String _username = '';
  String _bio = '';
  String _email = '';
  String? _photoUrl;
  String? _coverUrl;           // FIX #8
  bool _isUploadingPhoto = false;
  int _rootsBalance = 0;
  int _followersCount = 0;
  int _followingCount = 0;

  List<SavedAccount> _savedAccounts = [];
  bool _switchingUid = false;
  String? _activeSwitchUid;

  late AnimationController _switcherCtrl;
  late Animation<double> _switcherAnim;

  final AppSettings _settings = AppSettings();
  List<Map<String, dynamic>> _followingArtists = [];

  @override
  void initState() {
    super.initState();
    _switcherCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 400));
    _switcherAnim =
        CurvedAnimation(parent: _switcherCtrl, curve: Curves.easeOut);
    _loadUserData();
    _loadSavedAccounts();
    _loadFollowing();
  }

  @override
  void dispose() {
    _switcherCtrl.dispose();
    super.dispose();
  }

  // ── FIX #7 — load cached data instantly, then refresh from server ──

  void _loadUserData() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    // Step 1: restore from SharedPreferences immediately (no flicker)
    SharedPreferences.getInstance().then((prefs) {
      if (!mounted) return;
      setState(() {
        _displayName = prefs.getString('cached_name_${user.uid}')
            ?? user.displayName
            ?? user.email?.split('@')[0]
            ?? 'User';
        _photoUrl = prefs.getString('cached_photo_${user.uid}')
            ?? user.photoURL;
        _coverUrl = prefs.getString('cached_cover_${user.uid}');
        _email = user.email ?? '';
      });
    });

    // Step 2: fresh from Supabase
    UserService.getUser(user.uid).then((data) {
      if (data != null && mounted) {
        final name = data['display_name'] ?? user.displayName ?? 'User';
        final photo = data['photo_url'] as String? ?? user.photoURL;
        final cover = data['cover_url'] as String?;
        setState(() {
          _displayName = name;
          _photoUrl = photo;
          _coverUrl = cover;
          _isArtist = data['is_artist'] ?? false;
          _username = data['username'] ?? '';
          _bio = data['bio'] ?? '';
          _rootsBalance = data['roots_balance'] ?? 0;
          _followersCount = data['followers_count'] ?? 0;
          _followingCount = data['following_count'] ?? 0;
        });
        // Persist for next cold start
        SharedPreferences.getInstance().then((prefs) {
          prefs.setString('cached_name_${user.uid}', name);
          if (photo != null) prefs.setString('cached_photo_${user.uid}', photo);
          if (cover != null) prefs.setString('cached_cover_${user.uid}', cover);
        });
      }
    });
  }

  Future<void> _loadSavedAccounts() async {
    final all = await AccountStorage.loadAll();
    final currentUid = FirebaseAuth.instance.currentUser?.uid;
    if (!mounted) return;
    setState(() {
      _savedAccounts = all.where((a) => a.uid != currentUid).toList();
    });
    if (_savedAccounts.isNotEmpty) _switcherCtrl.forward();
  }

  Future<void> _loadFollowing() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    if (mounted) {
      setState(() {
        _followingArtists = [
          {'uid': 'a1', 'display_name': 'Bobi Wine', 'photo_url': null},
          {'uid': 'a2', 'display_name': 'Eddy Kenzo', 'photo_url': null},
          {'uid': 'a3', 'display_name': 'Spice Diana', 'photo_url': null},
          {'uid': 'a4', 'display_name': 'Azawi', 'photo_url': null},
          {'uid': 'a5', 'display_name': 'Fik Fameika', 'photo_url': null},
        ];
      });
    }
  }

  // ── FIX #9 — avatar: tap = fullscreen, long press = change ──

  Future<void> _pickProfileImage() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery);
    if (picked == null) return;

    final cropped = await ImageCropper().cropImage(
      sourcePath: picked.path,
      aspectRatio: const CropAspectRatio(ratioX: 1, ratioY: 1),
      uiSettings: [
        AndroidUiSettings(
          toolbarTitle: 'Crop Profile Photo',
          toolbarColor: Colors.black,
          toolbarWidgetColor: Colors.white,
          lockAspectRatio: true,
        ),
        IOSUiSettings(
          title: 'Crop Profile Photo',
          aspectRatioLockEnabled: true,
          resetAspectRatioEnabled: false,
        ),
      ],
    );
    if (cropped == null) return;
    if (!mounted) return;

    final save = await showDialog<bool>(
      context: context,
      builder: (_) => _AvatarPreviewDialog(file: File(cropped.path)),
    );
    if (save != true) return;

    final file = File(cropped.path);
    setState(() { _profileImage = file; _isUploadingPhoto = true; });

    try {
      final user = FirebaseAuth.instance.currentUser!;
      final ts = DateTime.now().millisecondsSinceEpoch;
      final url = await R2Service.upload(
        file: file,
        folder: 'profiles',
        fileName: '${user.uid}_$ts.jpg',
        contentType: 'image/jpeg',
      );
      if (url == null) throw Exception('Upload failed');
      await user.updatePhotoURL(url);
      await UserService.updatePhotoUrl(user.uid, url);
      setState(() => _photoUrl = url);
      // Persist immediately
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('cached_photo_${user.uid}', url);
      _showSnack('Profile photo updated ✓');
    } catch (e) {
      _showSnack('Failed: $e');
    } finally {
      setState(() => _isUploadingPhoto = false);
    }
  }

  // FIX #8 — cover photo picker
  Future<void> _pickCoverImage() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery);
    if (picked == null) return;
    setState(() => _coverImage = File(picked.path));
    // TODO: upload to R2 folder 'covers' and save URL same as profile photo
  }

  // ── account switching ────────────────────────────────────────

  Future<void> _logOut() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? Colors.white : Colors.black87;
    final subColor = isDark ? Colors.white70 : Colors.black54;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: isDark ? WerColors.darkBg2 : Colors.grey[100],
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Logout', style: TextStyle(color: textColor)),
        content: Text('Are you sure?', style: TextStyle(color: subColor)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text('Cancel',
                  style: TextStyle(
                      color: isDark ? Colors.grey : Colors.black54))),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Logout',
                  style: TextStyle(color: Colors.redAccent))),
        ],
      ),
    );
    if (confirmed != true) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) await UserService.setOnline(false);
    await FirebaseAuth.instance.signOut();
    if (mounted) {
      Navigator.pushAndRemoveUntil(context,
          MaterialPageRoute(builder: (_) => LoginScreen()), (r) => false);
    }
  }

  Future<void> _switchToAccount(SavedAccount account) async {
    setState(() { _switchingUid = true; _activeSwitchUid = account.uid; });
    HapticFeedback.mediumImpact();
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedPw = prefs.getString('pw_${account.uid}');
      if (savedPw == null) {
        _showPasswordPrompt(account);
        setState(() { _switchingUid = false; _activeSwitchUid = null; });
        return;
      }
      await FirebaseAuth.instance.signOut();
      await FirebaseAuth.instance.signInWithEmailAndPassword(
          email: account.email, password: savedPw);
      await AccountStorage.upsert(account);
      if (mounted) {
        Navigator.pushAndRemoveUntil(context,
            MaterialPageRoute(builder: (_) => HomeScreen()), (r) => false);
      }
    } catch (e) {
      if (mounted) _showSnack('Switch failed: $e');
      setState(() { _switchingUid = false; _activeSwitchUid = null; });
    }
  }

  void _showPasswordPrompt(SavedAccount account) {
    final pwCtrl = TextEditingController();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _PasswordPromptSheet(
        account: account,
        controller: pwCtrl,
        onConfirm: (pw) async {
          Navigator.pop(context);
          setState(() { _switchingUid = true; _activeSwitchUid = account.uid; });
          try {
            await FirebaseAuth.instance.signOut();
            await FirebaseAuth.instance.signInWithEmailAndPassword(
                email: account.email, password: pw);
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString('pw_${account.uid}', pw);
            await AccountStorage.upsert(account);
            if (mounted) {
              Navigator.pushAndRemoveUntil(context,
                  MaterialPageRoute(builder: (_) => HomeScreen()), (r) => false);
            }
          } catch (e) {
            if (mounted) _showSnack('Wrong password: $e');
            setState(() { _switchingUid = false; _activeSwitchUid = null; });
          }
        },
      ),
    );
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: Theme.of(context).brightness == Brightness.dark ? WerColors.darkBg2 : Colors.grey[100],
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ));
  }

  // ── navigation helpers ───────────────────────────────────────

  void _openWallet() => _showSnack('Opening Roots Wallet…');

  void _showQR() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => _QRSheet(
        uid: user.uid,
        name: _displayName,
        username: _username.isNotEmpty ? _username : _displayName,
      ),
    );
  }

  void _openFollowing() => _showSnack('Opening Following…');
  void _openFollowers() => _showSnack('Opening Followers…');

  void _openSuggested() {
    Navigator.push(context,
        MaterialPageRoute(builder: (_) => const _SuggestedArtistsScreen()));
  }

  void _openEditProfile() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _EditProfileSheet(
        displayName: _displayName,
        username: _username,
        bio: _bio,
        onSave: (name, username, bio) async {
          setState(() {
            _displayName = name;
            _username = username;
            _bio = bio;
          });
          final user = FirebaseAuth.instance.currentUser;
          if (user == null) return;
          await user.updateDisplayName(name);
          await UserService.updateDisplayName(user.uid, name);
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('cached_name_${user.uid}', name);
        },
      ),
    );
  }

  void _openArtistProfile(Map<String, dynamic> artist) {
    _showSnack("Opening ${artist['display_name']}'s profile…");
  }

  // ── FIX #1 — font picker now calls the app-level provider ───

  void _openThemePicker() {
    _showOptionPicker('Theme', ['Dark', 'Light', 'AMOLED'],
        _settings.themeMode == ThemeMode.light ? 'Light' : 'Dark', (v) {
      setState(() => _settings.setTheme(
          v == 'Light' ? ThemeMode.light : ThemeMode.dark));
      themeNotifier.value = v == 'Light' ? ThemeMode.light : ThemeMode.dark;
      saveTheme(themeNotifier.value);
    });
  }

  void _openFontPicker() {
    // Options match WerFontProvider.fontOptions
    _showOptionPicker(
      'Font',
      ['Default', 'Syne', 'Poppins', 'Inter', 'Montserrat', 'Roboto Mono'],
      _settings.font,
      (v) {
        setState(() => _settings.setFont(v));
        // FIX #1 — actually updates the MaterialApp TextTheme
        context.read<WerFontProvider>().setFont(v);
      },
    );
  }

  void _openColorPicker() {
    Color temp = _settings.accentColor;
    showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).brightness == Brightness.dark ? WerColors.darkBg2 : Colors.grey[100],
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => StatefulBuilder(
        builder: (ctx, setLocal) => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Accent Color',
                style: GoogleFonts.syne(
                    color: WerColors.gold,
                    fontWeight: FontWeight.w700,
                    fontSize: 16)),
            const SizedBox(height: 16),
            ColorPicker(
                pickerColor: temp,
                onColorChanged: (c) => setLocal(() => temp = c),
                pickerAreaHeightPercent: 0.4),
            const SizedBox(height: 12),
            GestureDetector(
              onTap: () {
                setState(() => _settings.setAccentColor(temp));
                // Also update app-level accent
                context.read<WerAccentProvider>().setAccent(temp);
                Navigator.pop(ctx);
              },
              child: Container(
                height: 46,
                width: double.infinity,
                decoration: BoxDecoration(
                    color: temp, borderRadius: BorderRadius.circular(30)),
                child: const Center(
                    child: Text('Apply',
                        style: TextStyle(
                            color: Colors.black,
                            fontWeight: FontWeight.w700))),
              ),
            ),
            const SizedBox(height: 8),
          ]),
        ),
      ),
    );
  }

  void _openBlockList() {
    Navigator.push(context,
        MaterialPageRoute(builder: (_) => const _BlockListScreen()));
  }

  void _openNotificationSettings() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).brightness == Brightness.dark ? WerColors.darkBg2 : Colors.grey[100],
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        final isDark2 = Theme.of(ctx).brightness == Brightness.dark;
        final textColor2 = isDark2 ? Colors.white : Colors.black87;
        return StatefulBuilder(
          builder: (ctx2, setLocal) => Padding(
            padding: const EdgeInsets.all(20),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('Notifications',
                  style: GoogleFonts.syne(
                      color: WerColors.gold,
                      fontWeight: FontWeight.w700,
                      fontSize: 16)),
              const SizedBox(height: 12),
              ..._settings.notifications.entries.map((e) =>
                  SwitchListTile.adaptive(
                    title: Text(e.key,
                        style: TextStyle(color: textColor2, fontSize: 14)),
                    value: e.value,
                    activeColor: WerColors.gold,
                    onChanged: (v) {
                      setLocal(() => _settings.setNotification(e.key, v));
                      setState(() {});
                    },
                  )),
              const SizedBox(height: 8),
            ]),
          ),
        );
      },
    );
  }

  void _openDownloadQuality() {
    _showOptionPicker(
        'Download Quality',
        ['Low (64kbps)', 'Medium (128kbps)', 'High (320kbps)'],
        _settings.downloadQuality,
        (v) => setState(() => _settings.setDownloadQuality(v)));
  }

  // FIX #6 — player style now calls the app-level provider
  void _openPlayerStyle() {
    _showOptionPicker(
      'Player Style',
      ['Full', 'Minimal', 'Visualizer', 'Cassette'],
      _settings.playerStyle,
      (v) {
        setState(() => _settings.setPlayerStyle(v));
        // FIX #6 — actually switches the player UI
        context.read<WerPlayerStyleProvider>().setStyle(v);
      },
    );
  }

  // FIX #3 — equalizer sheet (UI only for now; wire just_audio_equalizer when added)
  void _openEqualizer() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).brightness == Brightness.dark ? WerColors.darkBg2 : Colors.grey[100],
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => const _EqualizerSheet(),
    );
  }

  void _openSleepTimer() {
    _showOptionPicker(
        'Sleep Timer',
        ['Off', '15 min', '30 min', '45 min', '60 min'],
        _settings.sleepTimerMinutes == null
            ? 'Off'
            : '${_settings.sleepTimerMinutes} min',
        (v) => setState(() => _settings.setSleepTimer(
            v == 'Off' ? null : int.parse(v.split(' ')[0]))));
  }

  Future<void> _openPolicies() async {
    const url = 'https://wer.app/policies';
    if (await canLaunchUrl(Uri.parse(url))) {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } else {
      _showSnack('Could not open policies page');
    }
  }

  void _shareApp() {
    Share.share(
      'Listen to East African music on WER 🎵\nDownload: https://wer.app',
      subject: 'WER – East African Music',
    );
  }

  void _openReport() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).brightness == Brightness.dark ? WerColors.darkBg2 : Colors.grey[100],
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => const _ReportSheet(),
    );
  }

  Future<void> _rateApp() async {
    const android = 'market://details?id=com.wer.app';
    const ios = 'https://apps.apple.com/app/idYOUR_APP_ID';
    if (await canLaunchUrl(Uri.parse(android))) {
      await launchUrl(Uri.parse(android));
    } else if (await canLaunchUrl(Uri.parse(ios))) {
      await launchUrl(Uri.parse(ios));
    } else {
      _showSnack('Could not open store');
    }
  }

  void _showOptionPicker(String title, List<String> options, String selected,
      ValueChanged<String> onSelect) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? Colors.white : Colors.black87;
    showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? WerColors.darkBg2 : Colors.grey[100],
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(title,
              style: GoogleFonts.syne(
                  color: WerColors.gold,
                  fontWeight: FontWeight.w700,
                  fontSize: 16)),
          const SizedBox(height: 12),
          ...options.map((o) => ListTile(
                title: Text(o, style: TextStyle(color: textColor)),
                trailing: o == selected
                    ? const Icon(Icons.check, color: WerColors.gold)
                    : null,
                onTap: () {
                  onSelect(o);
                  Navigator.pop(context);
                },
              )),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  // ── BUILD ────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    super.build(context); // required by AutomaticKeepAliveClientMixin
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // FIX #8 — Stack layout: cover photo behind content
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          // Full-bleed cover at top
          Positioned(
            top: 0, left: 0, right: 0,
            height: 260,
            child: _buildCoverPhoto(isDark),
          ),
          // Gradient fade from cover into page background
          Positioned(
            top: 190, left: 0, right: 0,
            height: 80,
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    isDark ? WerColors.darkBg1 : WerColors.lightBg1,
                  ],
                ),
              ),
            ),
          ),
          // Scrollable content
          SafeArea(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 180),
              child: Column(children: [
                _buildTopBar(isDark),
                const SizedBox(height: 170), // space below cover
                _buildProfileSection(isDark),
                const SizedBox(height: 16),
                _buildFollowRow(isDark),
                const SizedBox(height: 20),
                _buildFollowingBubbles(isDark),
                const SizedBox(height: 28),
                _buildSettingsCard(isDark),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  // ── FIX #8 — cover photo widget ─────────────────────────────

  Widget _buildCoverPhoto(bool isDark) {
    return GestureDetector(
      onTap: _pickCoverImage,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Image layer
          _coverImage != null
              ? Image.file(_coverImage!, fit: BoxFit.cover)
              : _coverUrl != null
                  ? Image.network(
                      _coverUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => _defaultCover(isDark),
                    )
                  : _defaultCover(isDark),
          // Bottom shadow so text is legible
          Positioned(
            bottom: 0, left: 0, right: 0, height: 70,
            child: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Colors.black54],
                ),
              ),
            ),
          ),
          // Camera icon bottom-right
          Positioned(
            bottom: 12, right: 14,
            child: Container(
              padding: const EdgeInsets.all(7),
              decoration: goldButtonDecoration(radius: 18),
              child: const Icon(Icons.camera_alt, size: 15, color: Colors.black),
            ),
          ),
        ],
      ),
    );
  }

  Widget _defaultCover(bool isDark) => Container(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        colors: [Color(0xFF0D1A0D), Color(0xFF1A2010), WerColors.purple],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
    ),
  );

  // ── top bar ─────────────────────────────────────────────────

  Widget _buildTopBar(bool isDark) {
    return Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
      Text('WER PROFILE',
          style: GoogleFonts.syne(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: WerColors.gold,
              letterSpacing: 1)),
      GestureDetector(
        onTap: _openWallet,
        child: GlassCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          radius: 20,
          child: Row(children: [
            const Text('🐚', style: TextStyle(fontSize: 13)),
            const SizedBox(width: 5),
            Text('$_rootsBalance Roots',
                style: const TextStyle(
                    color: WerColors.gold,
                    fontWeight: FontWeight.w600,
                    fontSize: 12)),
          ]),
        ),
      ),
    ]);
  }

  // ── profile section ─────────────────────────────────────────

  Widget _buildProfileSection(bool isDark) {
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Column(children: [
        // FIX #9 — tap = fullscreen, long press = change photo
        GestureDetector(
          onTap: () {
            if (_profileImage != null || _photoUrl != null) {
              Navigator.push(context, MaterialPageRoute(
                builder: (_) => _FullscreenAvatarView(
                  file: _profileImage,
                  url: _photoUrl,
                ),
              ));
            }
          },
          onLongPress: _isUploadingPhoto ? null : _pickProfileImage,
          child: Hero(
            tag: 'profile_avatar',
            child: Stack(children: [
              Container(
                width: 100,
                height: 100,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                      colors: [WerColors.goldLight, WerColors.purple]),
                  boxShadow: [
                    BoxShadow(color: WerColors.goldGlow, blurRadius: 20)
                  ],
                ),
                child: CircleAvatar(
                  radius: 48,
                  backgroundColor: Colors.transparent,
                  backgroundImage: _profileImage != null
                      ? FileImage(_profileImage!) as ImageProvider
                      : _photoUrl != null
                          ? NetworkImage(_photoUrl!)
                          : null,
                  child: _profileImage == null && _photoUrl == null
                      ? const Icon(Icons.person, size: 42, color: Colors.white)
                      : null,
                ),
              ),
              if (_isUploadingPhoto)
                Positioned.fill(
                  child: CircleAvatar(
                    backgroundColor: Colors.black54,
                    child: const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(
                          color: WerColors.gold, strokeWidth: 2),
                    ),
                  ),
                ),
              Positioned(
                bottom: 2,
                right: 2,
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: goldButtonDecoration(radius: 20),
                  child: const Icon(Icons.camera_alt,
                      size: 14, color: Colors.black),
                ),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 6),
        Text('Hold to change',
            style: TextStyle(
                color: isDark ? Colors.white38 : Colors.black38,
                fontSize: 9)),
      ]),
      const SizedBox(width: 14),
      Expanded(
        child: GestureDetector(
          onTap: _openEditProfile,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark
                  ? Colors.white.withOpacity(0.06)
                  : Colors.black.withOpacity(0.04),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                  color: isDark
                      ? Colors.white.withOpacity(0.12)
                      : Colors.black.withOpacity(0.08)),
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_displayName.isEmpty ? 'Loading...' : _displayName,
                          style: GoogleFonts.syne(
                              color: isDark ? Colors.white : Colors.black87,
                              fontWeight: FontWeight.w800,
                              fontSize: 15)),
                      if (_username.isNotEmpty)
                        Text(_username,
                            style: const TextStyle(
                                color: WerColors.gold,
                                fontSize: 12,
                                fontWeight: FontWeight.w500)),
                      const SizedBox(height: 4),
                      if (_bio.isNotEmpty)
                        Text(_bio,
                            style: TextStyle(
                                color: isDark
                                    ? WerColors.darkTextSub
                                    : WerColors.lightTextSub,
                                fontSize: 12),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 4),
                      Text(_email,
                          style: TextStyle(
                              color: isDark
                                  ? Colors.white38
                                  : Colors.black38,
                              fontSize: 11),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                    ]),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: _showQR,
                child: Icon(Icons.qr_code_2_rounded,
                    color: isDark ? Colors.white54 : Colors.black45,
                    size: 36),
              ),
            ]),
          ),
        ),
      ),
    ]);
  }

  // ── follow row ──────────────────────────────────────────────

  Widget _buildFollowRow(bool isDark) {
    final divColor = isDark ? Colors.white12 : Colors.black12;
    return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      _followStat('$_followingCount', 'Following', _openFollowing, isDark),
      Container(height: 24, width: 1, color: divColor),
      _followStat('$_followersCount', 'Followers', _openFollowers, isDark),
      Container(height: 24, width: 1, color: divColor),
      _followStat('', 'Suggested', _openSuggested, isDark),
    ]);
  }

  Widget _followStat(
      String count, String label, VoidCallback onTap, bool isDark) {
    return GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(children: [
          if (count.isNotEmpty)
            Text(count,
                style: GoogleFonts.syne(
                    color: WerColors.gold,
                    fontWeight: FontWeight.w800,
                    fontSize: 16)),
          Text(label,
              style: TextStyle(
                  color: isDark ? Colors.white60 : Colors.black54,
                  fontSize: 12)),
        ]),
      ),
    );
  }

  Widget _buildFollowingBubbles(bool isDark) {
    if (_followingArtists.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 90,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _followingArtists.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (_, i) {
          final a = _followingArtists[i];
          final photoUrl = a['photo_url'] as String?;
          final name = a['display_name'] as String? ?? '';
          return GestureDetector(
            onTap: () => _openArtistProfile(a),
            child: Column(children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                      colors: [WerColors.goldLight, WerColors.purple]),
                  border: Border.all(
                      color: WerColors.gold.withOpacity(0.4), width: 1.5),
                  image: photoUrl != null
                      ? DecorationImage(
                          image: NetworkImage(photoUrl), fit: BoxFit.cover)
                      : null,
                ),
                child: photoUrl == null
                    ? Center(
                        child: Text(
                          name.isNotEmpty ? name[0].toUpperCase() : 'W',
                          style: const TextStyle(
                              color: Colors.black,
                              fontWeight: FontWeight.w800,
                              fontSize: 18),
                        ),
                      )
                    : null,
              ),
              const SizedBox(height: 4),
              SizedBox(
                width: 60,
                child: Text(name.split(' ').first,
                    style: TextStyle(
                        color: isDark ? Colors.white60 : Colors.black54,
                        fontSize: 10),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center),
              ),
            ]),
          );
        },
      ),
    );
  }

  // ── settings card ────────────────────────────────────────────
  // FIX #2 — Data Saver removed
  // FIX #4 — Language / Region removed

  Widget _buildSettingsCard(bool isDark) {
    final List<_SettingsItem> items = [
      // Appearance
      _SettingsItem('Themes', Icons.brightness_4_outlined, _openThemePicker),
      _SettingsItem('Fonts', Icons.text_fields_outlined, _openFontPicker),
      _SettingsItem('Accent Color', Icons.color_lens_outlined, _openColorPicker),
      _SettingsItem('Logo Animation', Icons.animation_outlined, null,
          isSwitch: true,
          switchValue: _settings.logoAnimation,
          onSwitch: (v) => setState(() => _settings.setLogoAnimation(v))),
      // Social & Security
      _SettingsItem('Block / Unblock', Icons.block_outlined, _openBlockList),
      _SettingsItem('Notifications', Icons.notifications_outlined, _openNotificationSettings),
      // Playback
      // FIX #5 — autoPlay switch now calls audioHandler.setAutoPlay
      _SettingsItem('Auto-play Next', Icons.skip_next_outlined, null,
          isSwitch: true,
          switchValue: _settings.autoPlay,
          onSwitch: (v) {
            setState(() => _settings.setAutoPlay(v));
            audioHandler.setAutoPlay(v); // ← connected to player
          }),
      _SettingsItem('Crossfade', Icons.compare_arrows_outlined, null,
          isSwitch: true,
          switchValue: _settings.crossfade,
          onSwitch: (v) => setState(() => _settings.setCrossfade(v))),
      _SettingsItem('Download Quality', Icons.high_quality_outlined, _openDownloadQuality),
      // Player
      _SettingsItem('Player Style', Icons.style_outlined, _openPlayerStyle),
      _SettingsItem('Equalizer', Icons.graphic_eq, _openEqualizer),
      _SettingsItem('Sleep Timer', Icons.bedtime_outlined, _openSleepTimer),
      // App
      _SettingsItem('Policies', Icons.policy_outlined, _openPolicies),
      _SettingsItem('Share App', Icons.share_outlined, _shareApp),
      _SettingsItem('Report a Problem', Icons.flag_outlined, _openReport),
      _SettingsItem('Rate App', Icons.star_outline, _rateApp),
    ];

    final cardBg = isDark
        ? Colors.white.withOpacity(0.06)
        : Colors.black.withOpacity(0.04);
    final cardBorder = isDark
        ? Colors.white.withOpacity(0.1)
        : Colors.black.withOpacity(0.08);
    final dividerColor = isDark
        ? Colors.white.withOpacity(0.06)
        : Colors.black.withOpacity(0.06);
    final textColor = isDark ? Colors.white : Colors.black87;
    final subColor = isDark ? Colors.white54 : Colors.black45;
    final iconColor = isDark ? Colors.white70 : Colors.black54;
    final chevronColor = isDark ? Colors.white24 : Colors.black26;

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: cardBorder),
      ),
      child: Column(children: [
        ...List.generate(items.length, (i) {
          final item = items[i];
          return Column(children: [
            _settingsTile(item, isDark,
                textColor: textColor,
                subColor: subColor,
                iconColor: iconColor,
                chevronColor: chevronColor),
            if (i < items.length - 1)
              Divider(color: dividerColor, height: 1, indent: 52),
          ]);
        }),

        Divider(color: dividerColor, height: 1),
        const SizedBox(height: 12),

        // Saved accounts
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(children: [
                  Icon(Icons.people_outline, color: subColor, size: 18),
                  const SizedBox(width: 10),
                  Text('Accounts',
                      style: TextStyle(color: textColor, fontSize: 14)),
                ]),
                GestureDetector(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const SignupScreen()),
                  ).then((_) => _loadSavedAccounts()),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(
                      color: WerColors.gold.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(20),
                      border:
                          Border.all(color: WerColors.gold.withOpacity(0.4)),
                    ),
                    child: const Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.add_circle_outline,
                          color: WerColors.gold, size: 13),
                      SizedBox(width: 4),
                      Text('Add Account',
                          style: TextStyle(
                              color: WerColors.gold,
                              fontSize: 11,
                              fontWeight: FontWeight.w600)),
                    ]),
                  ),
                ),
              ]),
        ),

        if (_savedAccounts.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text('No other accounts saved.',
                style: TextStyle(color: subColor, fontSize: 12)),
          )
        else
          SizedBox(
            height: 120,
            child: FadeTransition(
              opacity: _switcherAnim,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                physics: const BouncingScrollPhysics(),
                itemCount: _savedAccounts.length,
                itemBuilder: (_, i) {
                  final account = _savedAccounts[i];
                  final isSwitching = _activeSwitchUid == account.uid;
                  return Padding(
                    padding: EdgeInsets.only(
                        right: i < _savedAccounts.length - 1 ? 10 : 0),
                    child: _SwitcherCard(
                      account: account,
                      isDark: isDark,
                      isSwitching: isSwitching,
                      onTap: _switchingUid
                          ? null
                          : () => _switchToAccount(account),
                      onRemove: () async {
                        await AccountStorage.remove(account.uid);
                        _loadSavedAccounts();
                      },
                    ),
                  );
                },
              ),
            ),
          ),

        Divider(color: dividerColor, height: 1),

        ListTile(
          leading:
              const Icon(Icons.logout_outlined, color: Colors.redAccent, size: 20),
          title: const Text('Logout',
              style: TextStyle(color: Colors.redAccent, fontSize: 14)),
          trailing:
              Icon(Icons.chevron_right, color: chevronColor, size: 18),
          onTap: _logOut,
        ),

        const SizedBox(height: 8),
      ]),
    );
  }

  Widget _settingsTile(
    _SettingsItem item,
    bool isDark, {
    required Color textColor,
    required Color subColor,
    required Color iconColor,
    required Color chevronColor,
  }) {
    if (item.isSwitch) {
      return ListTile(
        dense: true,
        leading: Icon(item.icon, color: iconColor, size: 20),
        title: Text(item.label,
            style: TextStyle(color: textColor, fontSize: 14)),
        trailing: Switch.adaptive(
          value: item.switchValue!,
          onChanged: item.onSwitch,
          activeColor: WerColors.gold,
        ),
      );
    }
    return ListTile(
      dense: true,
      leading: Icon(item.icon, color: iconColor, size: 20),
      title: Text(item.label,
          style: TextStyle(color: textColor, fontSize: 14)),
      trailing: Icon(Icons.chevron_right, color: chevronColor, size: 18),
      onTap: item.onTap,
    );
  }
}

// ─────────────────────────────────────────────────────────────
// SETTINGS ITEM MODEL
// ─────────────────────────────────────────────────────────────
class _SettingsItem {
  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool isSwitch;
  final bool? switchValue;
  final ValueChanged<bool>? onSwitch;

  _SettingsItem(this.label, this.icon, this.onTap,
      {this.isSwitch = false, this.switchValue, this.onSwitch});
}

// ─────────────────────────────────────────────────────────────
// FIX #9 — FULLSCREEN AVATAR VIEWER
// ─────────────────────────────────────────────────────────────
class _FullscreenAvatarView extends StatelessWidget {
  final File? file;
  final String? url;
  const _FullscreenAvatarView({this.file, this.url});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onTap: () => Navigator.pop(context),
        child: Center(
          child: Hero(
            tag: 'profile_avatar',
            child: file != null
                ? Image.file(file!, fit: BoxFit.contain)
                : url != null
                    ? Image.network(
                        url!,
                        fit: BoxFit.contain,
                        loadingBuilder: (_, child, progress) {
                          if (progress == null) return child;
                          return const CircularProgressIndicator(
                              color: WerColors.gold);
                        },
                        errorBuilder: (_, __, ___) =>
                            const Icon(Icons.person, color: Colors.white, size: 120),
                      )
                    : const Icon(Icons.person, color: Colors.white, size: 120),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// SAVED EMAIL DROPDOWN
// ─────────────────────────────────────────────────────────────
class SavedEmailDropdown extends StatefulWidget {
  final ValueChanged<String> onSelect;
  const SavedEmailDropdown({super.key, required this.onSelect});

  @override
  State<SavedEmailDropdown> createState() => _SavedEmailDropdownState();
}

class _SavedEmailDropdownState extends State<SavedEmailDropdown> {
  List<SavedAccount> _accounts = [];
  String? _selected;

  @override
  void initState() {
    super.initState();
    AccountStorage.loadAll().then((list) {
      if (mounted) setState(() => _accounts = list);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_accounts.isEmpty) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? Colors.white.withOpacity(0.07) : Colors.black.withOpacity(0.05);
    final dropBg = isDark ? const Color(0xFF1A1A1A) : Colors.grey[100]!;
    final hintColor = isDark ? Colors.white38 : Colors.black38;
    final textColor = isDark ? Colors.white : Colors.black87;
    final subColor = isDark ? Colors.white38 : Colors.black38;
    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: WerColors.gold.withOpacity(0.3)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          isExpanded: true,
          dropdownColor: dropBg,
          hint: Row(children: [
            Icon(Icons.account_circle_outlined, color: hintColor, size: 18),
            const SizedBox(width: 8),
            Text('Choose saved account',
                style: TextStyle(color: hintColor, fontSize: 14)),
          ]),
          value: _selected,
          icon: Icon(Icons.keyboard_arrow_down, color: hintColor),
          items: _accounts.map((a) {
            return DropdownMenuItem<String>(
              value: a.email,
              child: Row(children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                        colors: [WerColors.goldLight, WerColors.purple]),
                  ),
                  child: a.avatarUrl != null
                      ? ClipOval(child: Image.network(a.avatarUrl!, fit: BoxFit.cover))
                      : Center(
                          child: Text(
                            a.displayName.isNotEmpty
                                ? a.displayName[0].toUpperCase()
                                : 'W',
                            style: const TextStyle(
                                color: Colors.black,
                                fontWeight: FontWeight.w800,
                                fontSize: 13),
                          ),
                        ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                    Text(a.displayName,
                        style: TextStyle(
                            color: textColor,
                            fontSize: 13,
                            fontWeight: FontWeight.w600),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    Text(a.email,
                        style: TextStyle(color: subColor, fontSize: 11),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                  ]),
                ),
                if (a.isArtist)
                  const Padding(
                    padding: EdgeInsets.only(left: 4),
                    child: Text('🎤', style: TextStyle(fontSize: 12)),
                  ),
              ]),
            );
          }).toList(),
          onChanged: (val) {
            if (val == null) return;
            setState(() => _selected = val);
            widget.onSelect(val);
          },
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// AVATAR PREVIEW DIALOG
// ─────────────────────────────────────────────────────────────
class _AvatarPreviewDialog extends StatelessWidget {
  final File file;
  const _AvatarPreviewDialog({required this.file});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Theme.of(context).brightness == Brightness.dark ? WerColors.darkBg2 : Colors.grey[100],
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Text('Preview Photo',
          style: TextStyle(color: WerColors.gold)),
      content: ClipOval(
          child: Image.file(file, width: 180, height: 180, fit: BoxFit.cover)),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Retake', style: TextStyle(color: Colors.grey))),
        GestureDetector(
          onTap: () => Navigator.pop(context, true),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            decoration: goldButtonDecoration(radius: 20),
            child: const Text('Save',
                style:
                    TextStyle(color: Colors.black, fontWeight: FontWeight.w700)),
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────
// QR SHEET
// ─────────────────────────────────────────────────────────────
class _QRSheet extends StatelessWidget {
  final String uid;
  final String name;
  final String username;
  const _QRSheet(
      {required this.uid, required this.name, required this.username});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? WerColors.darkBg2 : Colors.grey[100]!;
    final handleColor = isDark ? Colors.white24 : Colors.black12;
    final subColor = isDark ? Colors.white54 : Colors.black45;
    final btnBg = isDark ? Colors.white.withOpacity(0.07) : Colors.black.withOpacity(0.06);
    final btnBorder = isDark ? Colors.white24 : Colors.black12;
    final btnTextColor = isDark ? Colors.white : Colors.black87;
    final qrData = 'wer://profile/$uid?name=$name&username=$username';
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
                color: handleColor, borderRadius: BorderRadius.circular(2))),
        const SizedBox(height: 20),
        Text('Scan to follow $name',
            style: GoogleFonts.syne(
                color: WerColors.gold,
                fontWeight: FontWeight.w700,
                fontSize: 16)),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
              color: Colors.white, borderRadius: BorderRadius.circular(20)),
          child: QrImageView(
              data: qrData, size: 180, version: QrVersions.auto),
        ),
        const SizedBox(height: 14),
        Text('@$username',
            style: TextStyle(color: subColor, fontSize: 13)),
        const SizedBox(height: 16),
        GestureDetector(
          onTap: () {
            Clipboard.setData(
                ClipboardData(text: 'https://wer.app/profile/$uid'));
            Navigator.pop(context);
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('Profile link copied ✓'),
              behavior: SnackBarBehavior.floating,
            ));
          },
          child: Container(
            width: double.infinity,
            height: 46,
            decoration: BoxDecoration(
              color: btnBg,
              borderRadius: BorderRadius.circular(30),
              border: Border.all(color: btnBorder),
            ),
            child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.copy, color: btnTextColor, size: 16),
                  const SizedBox(width: 8),
                  Text('Copy Profile Link',
                      style: TextStyle(
                          color: btnTextColor, fontWeight: FontWeight.w600)),
                ]),
          ),
        ),
        const SizedBox(height: 8),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// EDIT PROFILE SHEET
// ─────────────────────────────────────────────────────────────
class _EditProfileSheet extends StatefulWidget {
  final String displayName;
  final String username;
  final String bio;
  final Future<void> Function(String name, String username, String bio) onSave;

  const _EditProfileSheet({
    required this.displayName,
    required this.username,
    required this.bio,
    required this.onSave,
  });

  @override
  State<_EditProfileSheet> createState() => _EditProfileSheetState();
}

class _EditProfileSheetState extends State<_EditProfileSheet> {
  late final TextEditingController _name;
  late final TextEditingController _username;
  late final TextEditingController _bio;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.displayName);
    _username = TextEditingController(text: widget.username);
    _bio = TextEditingController(text: widget.bio);
  }

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    _bio.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? WerColors.darkBg2 : Colors.grey[100]!;
    final textColor = isDark ? Colors.white : Colors.black87;
    final hintColor = isDark ? Colors.white38 : Colors.black38;
    final fillColor = isDark
        ? Colors.white.withOpacity(0.07)
        : Colors.black.withOpacity(0.05);
    return Padding(
      padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: bg,
          borderRadius:
              const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                  color: isDark ? Colors.white24 : Colors.black12,
                  borderRadius: BorderRadius.circular(2))),
          const SizedBox(height: 16),
          Text('Edit Profile',
              style: GoogleFonts.syne(
                  color: WerColors.gold,
                  fontWeight: FontWeight.w700,
                  fontSize: 16)),
          const SizedBox(height: 16),
          _field('Display Name', _name, textColor, hintColor, fillColor),
          const SizedBox(height: 10),
          _field('Username', _username, textColor, hintColor, fillColor),
          const SizedBox(height: 10),
          _field('Bio', _bio, textColor, hintColor, fillColor, maxLines: 3),
          const SizedBox(height: 16),
          GestureDetector(
            onTap: _saving
                ? null
                : () async {
                    setState(() => _saving = true);
                    await widget.onSave(
                        _name.text, _username.text, _bio.text);
                    if (mounted) Navigator.pop(context);
                  },
            child: Container(
              height: 50,
              width: double.infinity,
              decoration: goldButtonDecoration(radius: 30),
              child: Center(
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            color: Colors.black, strokeWidth: 2))
                    : const Text('Save',
                        style: TextStyle(
                            color: Colors.black,
                            fontWeight: FontWeight.w700,
                            fontSize: 15)),
              ),
            ),
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  Widget _field(String hint, TextEditingController ctrl,
      Color textColor, Color hintColor, Color fillColor,
      {int maxLines = 1}) {
    return TextField(
      controller: ctrl,
      maxLines: maxLines,
      style: TextStyle(color: textColor),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: hintColor),
        filled: true,
        fillColor: fillColor,
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide:
                BorderSide(color: WerColors.gold.withOpacity(0.5))),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// EQUALIZER SHEET — FIX #3
// UI is real; wire just_audio_equalizer when package is added
// ─────────────────────────────────────────────────────────────
class _EqualizerSheet extends StatefulWidget {
  const _EqualizerSheet();
  @override
  State<_EqualizerSheet> createState() => _EqualizerSheetState();
}

class _EqualizerSheetState extends State<_EqualizerSheet> {
  final List<_EqBand> _bands = [
    _EqBand('60Hz', 0.0),
    _EqBand('230Hz', 0.0),
    _EqBand('910Hz', 0.0),
    _EqBand('3.6kHz', 0.0),
    _EqBand('14kHz', 0.0),
  ];
  String _preset = 'Flat';

  // Preset gain values [60Hz, 230Hz, 910Hz, 3.6kHz, 14kHz]
  static const Map<String, List<double>> _presetValues = {
    'Flat':          [0, 0, 0, 0, 0],
    'Bass Boost':    [8, 6, 0, -2, -3],
    'Treble Boost':  [-3, -2, 0, 6, 8],
    'Pop':           [-1, 3, 5, 3, -1],
    'Rock':          [5, 3, -1, 3, 5],
    'Jazz':          [3, 1, 0, 2, 4],
    'Classical':     [4, 2, -1, 2, 4],
  };

  void _applyPreset(String preset) {
    final gains = _presetValues[preset] ?? [0, 0, 0, 0, 0];
    setState(() {
      _preset = preset;
      for (int i = 0; i < _bands.length; i++) {
        _bands[i].gain = gains[i];
      }
    });
    // TODO: when just_audio_equalizer is added, apply gains to each band here:
    // final params = await audioHandler.equalizer.parameters;
    // for (int i = 0; i < params.bands.length; i++) {
    //   await params.bands[i].setGain(gains[i]);
    // }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? Colors.white : Colors.black87;
    final subColor = isDark ? Colors.white54 : Colors.black45;
    final dimColor = isDark ? Colors.white38 : Colors.black38;
    final chipUnsel = isDark ? Colors.white.withOpacity(0.08) : Colors.black.withOpacity(0.06);
    final chipBorder = isDark ? Colors.white24 : Colors.black12;
    final handleColor = isDark ? Colors.white24 : Colors.black12;

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
                color: handleColor,
                borderRadius: BorderRadius.circular(2))),
        const SizedBox(height: 16),
        Text('Equalizer',
            style: GoogleFonts.syne(
                color: WerColors.gold,
                fontWeight: FontWeight.w700,
                fontSize: 16)),
        const SizedBox(height: 12),
        // Preset chips
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: _presetValues.keys.map((p) => GestureDetector(
            onTap: () => _applyPreset(p),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: _preset == p ? WerColors.gold : chipUnsel,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                    color: _preset == p ? WerColors.gold : chipBorder),
              ),
              child: Text(p,
                  style: TextStyle(
                      color: _preset == p ? Colors.black : textColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w600)),
            ),
          )).toList(),
        ),
        const SizedBox(height: 16),
        // Band sliders
        ..._bands.map((band) => Row(children: [
          SizedBox(
              width: 52,
              child: Text(band.label,
                  style: TextStyle(color: subColor, fontSize: 12))),
          Expanded(
            child: Slider(
              value: band.gain,
              min: -12,
              max: 12,
              divisions: 24,
              activeColor: WerColors.gold,
              inactiveColor: isDark ? Colors.white12 : Colors.black12,
              onChanged: (v) {
                setState(() {
                  band.gain = v;
                  _preset = 'Custom';
                });
                // TODO: audioHandler.equalizer apply gain here
              },
            ),
          ),
          SizedBox(
            width: 40,
            child: Text('${band.gain.toStringAsFixed(0)}dB',
                style: TextStyle(color: dimColor, fontSize: 11),
                textAlign: TextAlign.right),
          ),
        ])),
        const SizedBox(height: 12),
        GestureDetector(
          onTap: () => Navigator.pop(context),
          child: Container(
            height: 46,
            width: double.infinity,
            decoration: goldButtonDecoration(radius: 30),
            child: const Center(
                child: Text('Apply',
                    style: TextStyle(
                        color: Colors.black, fontWeight: FontWeight.w700))),
          ),
        ),
        const SizedBox(height: 8),
      ]),
    );
  }
}

class _EqBand {
  final String label;
  double gain;
  _EqBand(this.label, this.gain);
}

// ─────────────────────────────────────────────────────────────
// REPORT SHEET
// ─────────────────────────────────────────────────────────────
class _ReportSheet extends StatefulWidget {
  const _ReportSheet();
  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  String? _selected;
  final _ctrl = TextEditingController();
  final _reasons = [
    'Bug / Technical Issue',
    'Inappropriate Content',
    'Payment Problem',
    'Account Issue',
    'Other',
  ];

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? Colors.white : Colors.black87;
    final hintColor = isDark ? Colors.white38 : Colors.black38;
    final fillColor = isDark ? Colors.white.withOpacity(0.07) : Colors.black.withOpacity(0.05);
    final handleColor = isDark ? Colors.white24 : Colors.black12;
    final disabledBorder = isDark ? Colors.white12 : Colors.black12;
    return Padding(
      padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
          left: 20,
          right: 20,
          top: 20),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
                color: handleColor,
                borderRadius: BorderRadius.circular(2))),
        const SizedBox(height: 16),
        Text('Report a Problem',
            style: GoogleFonts.syne(
                color: WerColors.gold,
                fontWeight: FontWeight.w700,
                fontSize: 16)),
        const SizedBox(height: 12),
        ..._reasons.map((r) => RadioListTile<String>(
              title: Text(r, style: TextStyle(color: textColor, fontSize: 14)),
              value: r,
              groupValue: _selected,
              activeColor: WerColors.gold,
              onChanged: (v) => setState(() => _selected = v),
            )),
        const SizedBox(height: 8),
        TextField(
          controller: _ctrl,
          maxLines: 3,
          style: TextStyle(color: textColor),
          decoration: InputDecoration(
            hintText: 'Describe the issue…',
            hintStyle: TextStyle(color: hintColor),
            filled: true,
            fillColor: fillColor,
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none),
          ),
        ),
        const SizedBox(height: 12),
        GestureDetector(
          onTap: _selected == null
              ? null
              : () {
                  Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text('Report submitted ✓'),
                    behavior: SnackBarBehavior.floating,
                  ));
                },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            height: 46,
            width: double.infinity,
            decoration: _selected != null
                ? goldButtonDecoration(radius: 30)
                : BoxDecoration(
                    color: isDark
                        ? Colors.white.withOpacity(0.05)
                        : Colors.black.withOpacity(0.04),
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(color: disabledBorder)),
            child: Center(
                child: Text('Submit Report',
                    style: TextStyle(
                        color: _selected != null
                            ? Colors.black
                            : (isDark ? Colors.white38 : Colors.black38),
                        fontWeight: FontWeight.w700))),
          ),
        ),
        const SizedBox(height: 16),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// BLOCK LIST SCREEN
// ─────────────────────────────────────────────────────────────
class _BlockListScreen extends StatefulWidget {
  const _BlockListScreen();
  @override
  State<_BlockListScreen> createState() => _BlockListScreenState();
}

class _BlockListScreenState extends State<_BlockListScreen> {
  final List<Map<String, String>> _blocked = [
    {'uid': 'u1', 'name': 'User One', 'username': '@userone'},
    {'uid': 'u2', 'name': 'Artist Two', 'username': '@artisttwo'},
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? Colors.black : Colors.white;
    final textColor = isDark ? Colors.white : Colors.black87;
    final subColor = isDark ? Colors.white38 : Colors.black38;
    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        title: Text('Blocked Users',
            style: GoogleFonts.syne(color: WerColors.gold)),
        iconTheme: IconThemeData(color: isDark ? Colors.white : Colors.black87),
      ),
      body: _blocked.isEmpty
          ? Center(
              child: Text('No blocked users',
                  style: TextStyle(color: subColor)))
          : ListView.builder(
              itemCount: _blocked.length,
              itemBuilder: (_, i) {
                final u = _blocked[i];
                return ListTile(
                  leading: const CircleAvatar(
                      backgroundColor: Colors.grey,
                      child: Icon(Icons.person, color: Colors.white)),
                  title: Text(u['name']!,
                      style: TextStyle(color: textColor)),
                  subtitle: Text(u['username']!,
                      style: TextStyle(color: subColor)),
                  trailing: GestureDetector(
                    onTap: () => setState(() => _blocked.removeAt(i)),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.red.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.red.withOpacity(0.4)),
                      ),
                      child: const Text('Unblock',
                          style: TextStyle(
                              color: Colors.redAccent,
                              fontWeight: FontWeight.w600,
                              fontSize: 12)),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// SUGGESTED ARTISTS SCREEN
// ─────────────────────────────────────────────────────────────
class _SuggestedArtistsScreen extends StatefulWidget {
  const _SuggestedArtistsScreen();
  @override
  State<_SuggestedArtistsScreen> createState() =>
      _SuggestedArtistsScreenState();
}

class _SuggestedArtistsScreenState extends State<_SuggestedArtistsScreen> {
  final List<Map<String, dynamic>> _artists = [
    {'uid': 's1', 'name': 'Sheebah Karungi', 'genre': 'Afrobeats', 'followers': 12400, 'following': false},
    {'uid': 's2', 'name': 'A Pass', 'genre': 'Afro-pop', 'followers': 8900, 'following': false},
    {'uid': 's3', 'name': 'Rema (UG)', 'genre': 'R&B', 'followers': 6700, 'following': false},
    {'uid': 's4', 'name': 'Winnie Nwagi', 'genre': 'Dance', 'followers': 9100, 'following': false},
    {'uid': 's5', 'name': 'Grenade Official', 'genre': 'Reggae', 'followers': 5500, 'following': true},
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? Colors.black : Colors.white;
    final cardBg = isDark ? Colors.white.withOpacity(0.05) : Colors.black.withOpacity(0.04);
    final cardBorder = isDark ? Colors.white12 : Colors.black12;
    final textColor = isDark ? Colors.white : Colors.black87;
    final subColor = isDark ? Colors.white38 : Colors.black38;
    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        title: Text('Suggested Artists',
            style: GoogleFonts.syne(color: WerColors.gold)),
        iconTheme: IconThemeData(color: isDark ? Colors.white : Colors.black87),
      ),
      body: ListView.builder(
        itemCount: _artists.length,
        itemBuilder: (_, i) {
          final a = _artists[i];
          return Container(
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: cardBorder),
            ),
            child: Row(children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: WerColors.gold,
                child: Text(a['name'].toString()[0],
                    style: const TextStyle(
                        color: Colors.black, fontWeight: FontWeight.w800)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(a['name'],
                      style: TextStyle(
                          color: textColor, fontWeight: FontWeight.w700)),
                  Text('${a['genre']} · ${a['followers']} followers',
                      style: TextStyle(color: subColor, fontSize: 12)),
                ]),
              ),
              GestureDetector(
                onTap: () =>
                    setState(() => _artists[i]['following'] = !a['following']),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 7),
                  decoration: a['following']
                      ? BoxDecoration(
                          color: isDark
                              ? Colors.white.withOpacity(0.08)
                              : Colors.black.withOpacity(0.06),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                              color: WerColors.gold.withOpacity(0.5)))
                      : goldButtonDecoration(radius: 20),
                  child: Text(
                      a['following'] ? 'Following' : 'Follow',
                      style: TextStyle(
                          color: a['following'] ? WerColors.gold : Colors.black,
                          fontWeight: FontWeight.w700,
                          fontSize: 12)),
                ),
              ),
            ]),
          );
        },
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// SWITCHER CARD
// ─────────────────────────────────────────────────────────────
class _SwitcherCard extends StatelessWidget {
  final SavedAccount account;
  final bool isDark;
  final bool isSwitching;
  final VoidCallback? onTap;
  final VoidCallback onRemove;

  const _SwitcherCard({
    required this.account,
    required this.isDark,
    required this.isSwitching,
    required this.onTap,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      onLongPress: () {
        HapticFeedback.mediumImpact();
        showModalBottomSheet(
          context: context,
          backgroundColor: Colors.transparent,
          builder: (_) =>
              _RemoveAccountSheet(account: account, onRemove: onRemove),
        );
      },
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: 100,
            padding:
                const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white
                  .withOpacity(isSwitching ? 0.12 : (isDark ? 0.06 : 0.5)),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: WerColors.gold
                    .withOpacity(isSwitching ? 0.7 : 0.25),
                width: isSwitching ? 1.5 : 1,
              ),
              boxShadow: isSwitching
                  ? [
                      BoxShadow(
                          color: WerColors.gold.withOpacity(0.2),
                          blurRadius: 16)
                    ]
                  : [],
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Stack(alignment: Alignment.center, children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                          colors: [WerColors.goldLight, WerColors.purple]),
                      border: Border.all(
                          color: WerColors.gold.withOpacity(0.5),
                          width: 1.5),
                    ),
                    child: account.avatarUrl != null
                        ? ClipOval(
                            child: Image.network(account.avatarUrl!,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) =>
                                    _initials(account.displayName)))
                        : _initials(account.displayName),
                  ),
                  if (isSwitching)
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.black.withOpacity(0.45)),
                      child: const Center(
                          child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                  color: WerColors.gold, strokeWidth: 2))),
                    ),
                ]),
                const SizedBox(height: 7),
                Text(
                  account.displayName.split(' ').first,
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: isDark ? Colors.white : Colors.black87),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (account.isArtist)
                  const Text('🎤', style: TextStyle(fontSize: 9)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _initials(String name) => Center(
        child: Text(
          name.isNotEmpty ? name[0].toUpperCase() : 'W',
          style: const TextStyle(
              color: Colors.black, fontWeight: FontWeight.w800, fontSize: 18),
        ),
      );
}

// ─────────────────────────────────────────────────────────────
// REMOVE ACCOUNT SHEET
// ─────────────────────────────────────────────────────────────
class _RemoveAccountSheet extends StatelessWidget {
  final SavedAccount account;
  final VoidCallback onRemove;
  const _RemoveAccountSheet(
      {required this.account, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
        child: Container(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 36),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.08),
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border.all(color: Colors.white.withOpacity(0.12)),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 20),
            Text(account.displayName,
                style: const TextStyle(
                    color: WerColors.gold,
                    fontWeight: FontWeight.w700,
                    fontSize: 16)),
            const SizedBox(height: 4),
            Text(account.email,
                style: const TextStyle(
                    color: Color(0xFF8B6020), fontSize: 12)),
            const SizedBox(height: 20),
            GestureDetector(
              onTap: () {
                Navigator.pop(context);
                onRemove();
              },
              child: Container(
                width: double.infinity,
                height: 50,
                decoration: BoxDecoration(
                  color: Colors.red.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(color: Colors.red.withOpacity(0.4)),
                ),
                child: const Center(
                    child: Text('Remove from switcher',
                        style: TextStyle(
                            color: Colors.redAccent,
                            fontWeight: FontWeight.w700,
                            fontSize: 14))),
              ),
            ),
            const SizedBox(height: 10),
            GestureDetector(
              onTap: () => Navigator.pop(context),
              child: Container(
                width: double.infinity,
                height: 46,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.07),
                  borderRadius: BorderRadius.circular(30),
                  border:
                      Border.all(color: Colors.white.withOpacity(0.15)),
                ),
                child: const Center(
                    child: Text('Cancel',
                        style: TextStyle(
                            color: Colors.white70,
                            fontWeight: FontWeight.w500,
                            fontSize: 14))),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// PASSWORD PROMPT SHEET
// ─────────────────────────────────────────────────────────────
class _PasswordPromptSheet extends StatelessWidget {
  final SavedAccount account;
  final TextEditingController controller;
  final Function(String) onConfirm;

  const _PasswordPromptSheet({
    required this.account,
    required this.controller,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
        child: Container(
          padding: EdgeInsets.fromLTRB(
              24, 16, 24, MediaQuery.of(context).viewInsets.bottom + 36),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.08),
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border.all(color: Colors.white.withOpacity(0.12)),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 20),
            Text('Switch to ${account.displayName}',
                style: const TextStyle(
                    color: WerColors.gold,
                    fontWeight: FontWeight.w700,
                    fontSize: 16)),
            const SizedBox(height: 4),
            Text(account.email,
                style: const TextStyle(
                    color: Color(0xFF8B6020), fontSize: 12)),
            const SizedBox(height: 20),
            TextField(
              controller: controller,
              obscureText: true,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: 'Enter password',
                hintStyle: const TextStyle(color: Colors.white38),
                filled: true,
                fillColor: Colors.white.withOpacity(0.07),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide:
                      BorderSide(color: WerColors.gold.withOpacity(0.3)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide:
                      BorderSide(color: WerColors.gold.withOpacity(0.3)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: const BorderSide(color: WerColors.gold),
                ),
              ),
            ),
            const SizedBox(height: 16),
            GestureDetector(
              onTap: () => onConfirm(controller.text),
              child: Container(
                width: double.infinity,
                height: 50,
                decoration: goldButtonDecoration(radius: 30),
                child: const Center(
                    child: Text('Switch Account',
                        style: TextStyle(
                            color: Colors.black,
                            fontWeight: FontWeight.w700,
                            fontSize: 14))),
              ),
            ),
            const SizedBox(height: 10),
            GestureDetector(
              onTap: () => Navigator.pop(context),
              child: Container(
                width: double.infinity,
                height: 46,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.07),
                  borderRadius: BorderRadius.circular(30),
                  border:
                      Border.all(color: Colors.white.withOpacity(0.15)),
                ),
                child: const Center(
                    child: Text('Cancel',
                        style: TextStyle(
                            color: Colors.white70,
                            fontWeight: FontWeight.w500,
                            fontSize: 14))),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}