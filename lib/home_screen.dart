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
import 'login_screen.dart';
import 'music_player_screen.dart';
import 'music_screen.dart';
import 'community_screen.dart';
import 'studio_screen.dart';
import 'discover_screen.dart';
import 'signup_screen.dart';
import 'theme.dart';
import 'main.dart';
import 'supabase_service.dart';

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
                                ? [
                                    BoxShadow(
                                        color: WerColors.goldGlow,
                                        blurRadius: 8)
                                  ]
                                : [],
                          ),
                        ),
                        TweenAnimationBuilder<double>(
                          tween:
                              Tween(begin: 1.0, end: isActive ? 1.15 : 1.0),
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
                                color: isActive
                                    ? WerColors.gold
                                    : Colors.grey,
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
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: isDark
                          ? Colors.white.withOpacity(0.08)
                          : Colors.white.withOpacity(0.75),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                          color: WerColors.gold.withOpacity(0.3)),
                      boxShadow: [
                        BoxShadow(
                            color: Colors.black.withOpacity(0.3),
                            blurRadius: 20),
                        BoxShadow(
                            color: WerColors.gold.withOpacity(0.05),
                            blurRadius: 40),
                      ],
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            gradient: const LinearGradient(colors: [
                              WerColors.goldLight,
                              WerColors.purple
                            ]),
                          ),
                          child: globalAlbumArts[mediaItem.id] != null
                              ? ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: Image.memory(
                                      globalAlbumArts[mediaItem.id]!,
                                      fit: BoxFit.cover),
                                )
                              : mediaItem.artUri != null
                                  ? ClipRRect(
                                      borderRadius: BorderRadius.circular(10),
                                      child: Image.network(
                                          mediaItem.artUri.toString(),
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
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13),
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
                                  final pos =
                                      posSnap.data ?? Duration.zero;
                                  final dur =
                                      mediaItem.duration ?? Duration.zero;
                                  final progress =
                                      dur.inMilliseconds > 0
                                          ? pos.inMilliseconds /
                                              dur.inMilliseconds
                                          : 0.0;
                                  return ClipRRect(
                                    borderRadius: BorderRadius.circular(2),
                                    child: LinearProgressIndicator(
                                      value: progress.clamp(0.0, 1.0),
                                      backgroundColor:
                                          Colors.white.withOpacity(0.15),
                                      valueColor:
                                          const AlwaysStoppedAnimation(
                                              WerColors.gold),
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
                            isPlaying
                                ? audioHandler.pause()
                                : audioHandler.play();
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
      {required IconData icon,
      required VoidCallback onTap,
      required bool isDark}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white.withOpacity(isDark ? 0.08 : 0.5),
          border: Border.all(
              color: Colors.white.withOpacity(isDark ? 0.12 : 0.6)),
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
                child: _SectionHeader(
                    label: '🔥 Trending Now', isDark: isDark)),
            SliverToBoxAdapter(child: _TrendingRow(isDark: isDark)),
            SliverToBoxAdapter(
                child: _DiscoverWeeklySection(isDark: isDark)),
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
                        color: Colors.white
                            .withOpacity(isDark ? 0.07 : 0.6),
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
                    final newMode =
                        themeNotifier.value == ThemeMode.dark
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
                          color: Colors.white
                              .withOpacity(isDark ? 0.07 : 0.6),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                              color: Colors.white
                                  .withOpacity(isDark ? 0.12 : 0.5)),
                        ),
                        child: Center(
                            child: Text(isDark ? '☀️' : '🌙',
                                style:
                                    const TextStyle(fontSize: 16))),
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
                        color: Colors.white
                            .withOpacity(isDark ? 0.07 : 0.6),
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
                            builder: (_) =>
                                const DiscoverWeeklyScreen())),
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
                itemCount: playlist.songs.length > 8
                    ? 8
                    : playlist.songs.length,
                itemBuilder: (ctx, i) {
                  final song = playlist!.songs[i];
                  return _DiscoverSongCard(
                    song: song,
                    isDark: isDark,
                    onTap: () async {
                      HapticFeedback.lightImpact();
                      final queue = playlist!.songs
                          .map((s) => s.toMediaItem())
                          .toList();
                      // Convert MediaItemLike to audio_service MediaItem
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
                            pageBuilder: (_, a, __) =>
                                MusicPlayerScreen(
                              songPath: song.url ?? song.id,
                              songTitle: song.title,
                              songArtist: song.artist,
                            ),
                            transitionsBuilder:
                                (_, anim, __, child) =>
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
          border:
              Border.all(color: WerColors.gold.withOpacity(0.3)),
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
                    Text(
                        'Your personalised playlist is being prepared...',
                        style: TextStyle(
                            color: isDark
                                ? Colors.white54
                                : Colors.black45,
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
      child:
          const Icon(Icons.music_note, color: WerColors.gold, size: 36));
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
            border: Border.all(
                color: WerColors.gold.withOpacity(_glow.value)),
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
                                  color:
                                      WerColors.gold.withOpacity(0.4)),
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
                    // Play button — fetches top song from Supabase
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
                          artist:
                              song['artist'] ?? 'Unknown Artist',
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
                              pageBuilder: (_, a, __) =>
                                  MusicPlayerScreen(
                                songPath: url,
                                songTitle:
                                    song['title'] ?? 'Unknown',
                                songArtist:
                                    song['artist'] ?? 'Unknown Artist',
                              ),
                              transitionsBuilder:
                                  (_, anim, __, child) =>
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
// TRENDING ROW — now uses Supabase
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
            color: Colors.white,
            borderRadius: BorderRadius.circular(18)),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                  height: 100,
                  decoration: const BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.vertical(
                          top: Radius.circular(18)))),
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
  const _PlaceholderSongCard(
      {required this.isDark, required this.index});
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
              child:
                  Text(_emojis[i], style: const TextStyle(fontSize: 36))),
        ),
        Padding(
            padding: const EdgeInsets.all(10),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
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
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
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
                        baseColor: Colors.white
                            .withOpacity(isDark ? 0.06 : 0.3),
                        highlightColor: Colors.white
                            .withOpacity(isDark ? 0.15 : 0.6),
                        child: Container(
                            height: 100,
                            width: 130,
                            color: Colors.white),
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
// ARTISTS LIST — now uses Supabase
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
                child: Text(
                    'No artists yet — be the first! 🎤',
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
          const CircleAvatar(
              radius: 24, backgroundColor: Colors.white),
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
      {required this.artist,
      required this.artistId,
      required this.isDark});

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
              color: Colors.white
                  .withOpacity(widget.isDark ? 0.08 : 0.5)),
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
                        color: Colors.black,
                        fontWeight: FontWeight.w800))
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
                // Follower count via stream
                StreamBuilder<List<Map<String, dynamic>>>(
                  stream:
                      FollowService.streamFollowers(widget.artistId),
                  builder: (_, snap) {
                    final count = snap.data?.length ?? 0;
                    return Text(
                        'Uganda 🇺🇬 · $count followers',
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
                padding: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: 8),
                decoration: _isFollowing
                    ? BoxDecoration(
                        color: Colors.white.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: WerColors.gold.withOpacity(0.5)))
                    : goldButtonDecoration(radius: 20),
                child: Text(
                    _isFollowing ? 'Following' : 'Follow',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: _isFollowing
                            ? WerColors.gold
                            : Colors.black)),
              ),
            ),
        ]),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// PROFILE PAGE — migrated to Supabase
// ─────────────────────────────────────────────────────────────
class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage>
    with TickerProviderStateMixin {
  bool _isArtist = false;
  File? _profileImage;
  String _displayName = 'Loading...';
  String _email = '';
  String? _photoUrl;
  bool _isUploadingPhoto = false;

  List<SavedAccount> _savedAccounts = [];
  bool _switchingUid = false;
  String? _activeSwitchUid;

  late AnimationController _switcherCtrl;
  late Animation<double> _switcherAnim;

  @override
  void initState() {
    super.initState();
    _switcherCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 400));
    _switcherAnim =
        CurvedAnimation(parent: _switcherCtrl, curve: Curves.easeOut);
    _loadUserData();
    _loadSavedAccounts();
  }

  @override
  void dispose() {
    _switcherCtrl.dispose();
    super.dispose();
  }

  void _loadUserData() {
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      setState(() {
        _displayName =
            user.displayName ?? user.email?.split('@')[0] ?? 'User';
        _email = user.email ?? '';
        _photoUrl = user.photoURL;
      });
      // Load extended profile from Supabase
      UserService.getUser(user.uid).then((data) {
        if (data != null && mounted) {
          setState(() {
            _photoUrl = data['photo_url'] ?? _photoUrl;
            _isArtist = data['is_artist'] ?? false;
          });
        }
      });
    }
  }

  Future<void> _loadSavedAccounts() async {
    final all = await AccountStorage.loadAll();
    final currentUid = FirebaseAuth.instance.currentUser?.uid;
    if (!mounted) return;
    setState(() {
      _savedAccounts =
          all.where((a) => a.uid != currentUid).toList();
    });
    if (_savedAccounts.isNotEmpty) _switcherCtrl.forward();
  }

  Future<void> _switchToAccount(SavedAccount account) async {
    setState(() {
      _switchingUid = true;
      _activeSwitchUid = account.uid;
    });
    HapticFeedback.mediumImpact();
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedPw = prefs.getString('pw_${account.uid}');
      if (savedPw == null) {
        _showPasswordPrompt(account);
        setState(() {
          _switchingUid = false;
          _activeSwitchUid = null;
        });
        return;
      }
      await FirebaseAuth.instance.signOut();
      await FirebaseAuth.instance.signInWithEmailAndPassword(
          email: account.email, password: savedPw);
      await AccountStorage.upsert(account);
      if (mounted) {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (_) => HomeScreen()),
          (route) => false,
        );
      }
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Switch failed: ${e.toString()}')));
      setState(() {
        _switchingUid = false;
        _activeSwitchUid = null;
      });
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
          setState(() {
            _switchingUid = true;
            _activeSwitchUid = account.uid;
          });
          try {
            await FirebaseAuth.instance.signOut();
            await FirebaseAuth.instance.signInWithEmailAndPassword(
                email: account.email, password: pw);
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString('pw_${account.uid}', pw);
            await AccountStorage.upsert(account);
            if (mounted) {
              Navigator.pushAndRemoveUntil(
                context,
                MaterialPageRoute(builder: (_) => HomeScreen()),
                (route) => false,
              );
            }
          } catch (e) {
            if (mounted)
              ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Wrong password: $e')));
            setState(() {
              _switchingUid = false;
              _activeSwitchUid = null;
            });
          }
        },
      ),
    );
  }

  Future<void> _pickProfileImage() async {
    final result =
        await FilePicker.platform.pickFiles(type: FileType.image);
    if (result == null || result.files.single.path == null) return;
    final file = File(result.files.single.path!);
    setState(() {
      _profileImage = file;
      _isUploadingPhoto = true;
    });
    try {
      final user = FirebaseAuth.instance.currentUser!;
      final ts = DateTime.now().millisecondsSinceEpoch;
      // Upload to R2 instead of Firebase Storage
      final url = await R2Service.upload(
        file: file,
        folder: 'profiles',
        fileName: '${user.uid}_${ts}.jpg',
        contentType: 'image/jpeg',
      );
      if (url == null) throw Exception('Upload failed');
      await user.updatePhotoURL(url);
      await UserService.updatePhotoUrl(user.uid, url);
      setState(() => _photoUrl = url);
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: const Text('✅ Profile photo updated!'),
          backgroundColor: WerColors.darkBg2,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12)),
        ));
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Failed: $e'),
          backgroundColor: Colors.red.withOpacity(0.8),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12)),
        ));
    } finally {
      setState(() => _isUploadingPhoto = false);
    }
  }

  Future<void> _toggleArtistMode() async {
    HapticFeedback.mediumImpact();
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final newValue = !_isArtist;
    setState(() => _isArtist = newValue);
    await UserService.setArtistMode(user.uid, newValue);
  }

  Future<void> _logOut() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      await UserService.setOnline(false);
    }
    await FirebaseAuth.instance.signOut();
    if (mounted)
      Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (_) => LoginScreen()),
          (route) => false);
  }

  Future<void> _editProfile() async {
    HapticFeedback.lightImpact();
    final controller = TextEditingController(text: _displayName);
    await showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: WerColors.darkBg2,
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Edit Profile',
            style: TextStyle(color: WerColors.gold)),
        content: TextField(
          controller: controller,
          style: const TextStyle(color: Colors.white),
          decoration:
              const InputDecoration(labelText: 'Display Name'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel',
                  style: TextStyle(color: Colors.grey))),
          GestureDetector(
            onTap: () async {
              final user = FirebaseAuth.instance.currentUser;
              if (user == null) return;
              await user.updateDisplayName(controller.text);
              await UserService.updateDisplayName(
                  user.uid, controller.text);
              setState(() => _displayName = controller.text);
              Navigator.pop(context);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(
                  horizontal: 20, vertical: 8),
              decoration: goldButtonDecoration(radius: 20),
              child: const Text('Save',
                  style: TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 180),
          child: Column(children: [
            Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Profile',
                      style: GoogleFonts.syne(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: WerColors.gold)),
                  GestureDetector(
                    onTap: () {
                      HapticFeedback.lightImpact();
                      final newMode =
                          themeNotifier.value == ThemeMode.dark
                              ? ThemeMode.light
                              : ThemeMode.dark;
                      themeNotifier.value = newMode;
                      saveTheme(newMode);
                    },
                    child: GlassCard(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      radius: 20,
                      child: Row(children: [
                        Text(isDark ? '☀️' : '🌙',
                            style: const TextStyle(fontSize: 14)),
                        const SizedBox(width: 6),
                        Text(isDark ? 'Dark' : 'Light',
                            style: const TextStyle(
                                color: WerColors.gold,
                                fontWeight: FontWeight.w600,
                                fontSize: 12)),
                      ]),
                    ),
                  ),
                ]),
            const SizedBox(height: 24),
            GlassCard(
              padding: const EdgeInsets.all(4),
              radius: 30,
              child: Row(children: [
                _pillOption('Listener', !_isArtist,
                    () => _isArtist ? _toggleArtistMode() : null),
                _pillOption('Artist', _isArtist,
                    () => !_isArtist ? _toggleArtistMode() : null),
              ]),
            ),
            const SizedBox(height: 28),
            Stack(children: [
              Container(
                width: 110,
                height: 110,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                      colors: [WerColors.goldLight, WerColors.purple]),
                  boxShadow: [
                    BoxShadow(
                        color: WerColors.goldGlow,
                        blurRadius: 30,
                        spreadRadius: 2)
                  ],
                ),
                child: CircleAvatar(
                  radius: 53,
                  backgroundColor: Colors.transparent,
                  backgroundImage: _profileImage != null
                      ? FileImage(_profileImage!) as ImageProvider
                      : _photoUrl != null
                          ? NetworkImage(_photoUrl!)
                          : null,
                  child: _profileImage == null && _photoUrl == null
                      ? Icon(_isArtist ? Icons.mic : Icons.person,
                          size: 50, color: Colors.white)
                      : null,
                ),
              ),
              if (_isUploadingPhoto)
                Positioned.fill(
                    child: CircleAvatar(
                  backgroundColor: Colors.black54,
                  child: const CircularProgressIndicator(
                      color: WerColors.gold),
                )),
              Positioned(
                bottom: 2,
                right: 2,
                child: GestureDetector(
                  onTap: _isUploadingPhoto ? null : _pickProfileImage,
                  child: Container(
                    padding: const EdgeInsets.all(7),
                    decoration: goldButtonDecoration(radius: 20),
                    child: const Icon(Icons.camera_alt,
                        size: 15, color: Colors.black),
                  ),
                ),
              ),
            ]),
            const SizedBox(height: 14),
            Text(_displayName,
                style: GoogleFonts.syne(
                    fontSize: 22, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(_email,
                style: TextStyle(
                    color: isDark
                        ? WerColors.darkTextSub
                        : WerColors.lightTextSub,
                    fontSize: 13)),
            const SizedBox(height: 6),
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: WerColors.gold.withOpacity(0.12),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                    color: WerColors.gold.withOpacity(0.3)),
              ),
              child: Text(
                _isArtist
                    ? '🎤 Artist · Uganda 🇺🇬'
                    : '🎧 Listener · Uganda 🇺🇬',
                style: const TextStyle(
                    color: WerColors.gold,
                    fontSize: 12,
                    fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: 24),
            GlassCard(
              padding: EdgeInsets.zero,
              radius: 20,
              child: Row(children: [
                _statBox('0', 'Followers', isDark),
                _divider(),
                _statBox('0', 'Following', isDark),
                if (_isArtist) ...[
                  _divider(),
                  _statBox('0', 'Roots', isDark)
                ],
              ]),
            ),
            const SizedBox(height: 20),
            GestureDetector(
              onTap: _editProfile,
              child: Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(vertical: 15),
                decoration: BoxDecoration(
                  border: Border.all(
                      color: WerColors.gold.withOpacity(0.5)),
                  borderRadius: BorderRadius.circular(30),
                  color: WerColors.gold.withOpacity(0.08),
                ),
                child: const Center(
                    child: Text('Edit Profile',
                        style: TextStyle(
                            color: WerColors.gold,
                            fontWeight: FontWeight.w700))),
              ),
            ),
            const SizedBox(height: 28),

            // Switch Account
            if (_savedAccounts.isNotEmpty || true) ...[
              Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Switch Account',
                        style: GoogleFonts.syne(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: WerColors.gold,
                            letterSpacing: 0.3)),
                    GestureDetector(
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const SignupScreen()),
                      ).then((_) => _loadSavedAccounts()),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: BackdropFilter(
                          filter:
                              ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 7),
                            decoration: BoxDecoration(
                              color: WerColors.gold.withOpacity(0.1),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                  color:
                                      WerColors.gold.withOpacity(0.4)),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.add_circle_outline,
                                    color: WerColors.gold, size: 14),
                                SizedBox(width: 5),
                                Text('Add Account',
                                    style: TextStyle(
                                        color: WerColors.gold,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ]),
              const SizedBox(height: 12),
              if (_savedAccounts.isEmpty)
                ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: BackdropFilter(
                    filter:
                        ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 18),
                      decoration: BoxDecoration(
                        color: Colors.white
                            .withOpacity(isDark ? 0.04 : 0.5),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                            color: Colors.white
                                .withOpacity(isDark ? 0.08 : 0.5)),
                      ),
                      child: Column(children: [
                        const Text('👤',
                            style: TextStyle(fontSize: 28)),
                        const SizedBox(height: 6),
                        Text(
                          'No other accounts yet.\nTap "Add Account" to sign into another.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: isDark
                                  ? WerColors.darkTextSub
                                  : WerColors.lightTextSub,
                              fontSize: 12),
                        ),
                      ]),
                    ),
                  ),
                )
              else
                SizedBox(
                  height: 120,
                  child: FadeTransition(
                    opacity: _switcherAnim,
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      itemCount: _savedAccounts.length,
                      itemBuilder: (_, i) {
                        final account = _savedAccounts[i];
                        final isSwitching =
                            _activeSwitchUid == account.uid;
                        return Padding(
                          padding: EdgeInsets.only(
                              right: i < _savedAccounts.length - 1
                                  ? 10
                                  : 0),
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
              const SizedBox(height: 20),
            ],

            GestureDetector(
              onTap: _logOut,
              child: GlassCard(
                radius: 30,
                padding: const EdgeInsets.symmetric(vertical: 15),
                child: const Center(
                    child: Text('Log Out',
                        style: TextStyle(
                            color: Colors.redAccent,
                            fontWeight: FontWeight.w600))),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _pillOption(
      String label, bool active, VoidCallback? onTap) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutBack,
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            gradient: active
                ? const LinearGradient(
                    colors: [WerColors.goldLight, WerColors.gold])
                : null,
            borderRadius: BorderRadius.circular(26),
          ),
          child: Center(
              child: Text(label,
                  style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color:
                          active ? Colors.black : WerColors.darkTextSub,
                      fontSize: 13))),
        ),
      ),
    );
  }

  Widget _statBox(String count, String label, bool isDark) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(children: [
          Text(count,
              style: GoogleFonts.syne(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: WerColors.gold)),
          const SizedBox(height: 3),
          Text(label,
              style: TextStyle(
                  fontSize: 10,
                  color: isDark
                      ? WerColors.darkTextSub
                      : WerColors.lightTextSub,
                  letterSpacing: 0.5)),
        ]),
      ),
    );
  }

  Widget _divider() => Container(
      width: 1,
      height: 40,
      color: Colors.white.withOpacity(0.1));
}

// ─── Switcher Card ────────────────────────────────────────────────────────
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
          builder: (_) => _RemoveAccountSheet(
              account: account, onRemove: onRemove),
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
              color: Colors.white.withOpacity(
                  isSwitching ? 0.12 : (isDark ? 0.06 : 0.5)),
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
                Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(colors: [
                          WerColors.goldLight,
                          WerColors.purple
                        ]),
                        border: Border.all(
                            color: WerColors.gold.withOpacity(0.5),
                            width: 1.5),
                      ),
                      child: account.avatarUrl != null
                          ? ClipOval(
                              child: Image.network(
                                account.avatarUrl!,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) =>
                                    _initials(account.displayName),
                              ),
                            )
                          : _initials(account.displayName),
                    ),
                    if (isSwitching)
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.black.withOpacity(0.45),
                        ),
                        child: const Center(
                          child: SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                                color: WerColors.gold, strokeWidth: 2),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 7),
                Text(
                  account.displayName.split(' ').first,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.white : Colors.black87,
                  ),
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
              color: Colors.black,
              fontWeight: FontWeight.w800,
              fontSize: 18),
        ),
      );
}

// ─── Remove Account Sheet ─────────────────────────────────────────────────
class _RemoveAccountSheet extends StatelessWidget {
  final SavedAccount account;
  final VoidCallback onRemove;
  const _RemoveAccountSheet(
      {required this.account, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius:
          const BorderRadius.vertical(top: Radius.circular(28)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
        child: Container(
          padding:
              const EdgeInsets.fromLTRB(24, 16, 24, 36),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.08),
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border.all(
                color: Colors.white.withOpacity(0.12)),
          ),
          child:
              Column(mainAxisSize: MainAxisSize.min, children: [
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
                  border: Border.all(
                      color: Colors.red.withOpacity(0.4)),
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
                  border: Border.all(
                      color: Colors.white.withOpacity(0.15)),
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

// ─── Password Prompt Sheet ────────────────────────────────────────────────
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
      borderRadius:
          const BorderRadius.vertical(top: Radius.circular(28)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
        child: Container(
          padding: EdgeInsets.fromLTRB(24, 16, 24,
              MediaQuery.of(context).viewInsets.bottom + 36),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.08),
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border.all(
                color: Colors.white.withOpacity(0.12)),
          ),
          child:
              Column(mainAxisSize: MainAxisSize.min, children: [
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
                hintStyle:
                    const TextStyle(color: Colors.white38),
                filled: true,
                fillColor: Colors.white.withOpacity(0.07),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(
                      color: WerColors.gold.withOpacity(0.3)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(
                      color: WerColors.gold.withOpacity(0.3)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide:
                      const BorderSide(color: WerColors.gold),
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
                  border: Border.all(
                      color: Colors.white.withOpacity(0.15)),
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