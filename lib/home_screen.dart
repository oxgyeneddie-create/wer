import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:async';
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
import 'package:path_provider/path_provider.dart';
import 'login_screen.dart';
import 'music_player_screen.dart';
import 'music_screen.dart';
import 'community_screen.dart';
import 'studio_screen.dart';
import 'search_screen.dart';
import 'app_role.dart';
import 'discover_screen.dart';
import 'signup_screen.dart';
import 'theme.dart';
import 'globals.dart';
import 'supabase_service.dart';
import 'banner_service.dart';
import 'wer_providers.dart';
import 'genre_screen.dart'; // 3a
import 'profile_screen.dart'; // the Profile tab now lives in its own file
import 'artist_profile_screen.dart';
import 'mute_service.dart';
import 'followed_artists.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;
import 'artists_screen.dart';
import 'song_actions.dart' show showSongInfo;
import 'song_cleanup.dart'; // songsChanged: Home refreshes after a delete

// ─────────────────────────────────────────────────────────────
// TYPOGRAPHY HELPERS
// ─────────────────────────────────────────────────────────────
TextStyle werHeader({
  double fontSize = 20,
  Color color = Colors.white,
  double letterSpacing = 0.5,
}) {
  return GoogleFonts.manrope(
    fontSize: fontSize,
    fontWeight: FontWeight.w800,
    color: color,
    letterSpacing: letterSpacing,
  );
}

TextStyle werBody({
  double fontSize = 14,
  FontWeight fontWeight = FontWeight.normal,
  Color color = Colors.white,
  double? letterSpacing,
}) {
  return GoogleFonts.inter(
    fontSize: fontSize,
    fontWeight: fontWeight,
    color: color,
    letterSpacing: letterSpacing,
  );
}

// ─────────────────────────────────────────────────────────────
// PLAY A LIST OF SONGS — one shared function for every song card.
// Sends the WHOLE list to the player (so next / previous / shuffle /
// repeat / queue work), starts at [index], then opens the player.
// ─────────────────────────────────────────────────────────────
Future<void> playSongList(
  BuildContext context,
  List<Map<String, dynamic>> songs,
  int index,
) async {
  if (index < 0 || index >= songs.length) return;
  final tappedUrl = songs[index]['url'] as String?;
  if (tappedUrl == null || tappedUrl.isEmpty) return;

  // Keep only songs that can actually play, and find where the tapped one lands
  final playable = <Map<String, dynamic>>[];
  int start = 0;
  for (int i = 0; i < songs.length; i++) {
    final url = songs[i]['url'] as String?;
    if (url == null || url.isEmpty) continue;
    if (i == index) start = playable.length;
    playable.add(songs[i]);
  }

  final items = playable.map((s) {
    final cover = s['cover_url'] as String?;
    return MediaItem(
      id: s['url'] as String,
      title: (s['title'] ?? 'Unknown') as String,
      artist: (s['artist'] ?? 'Unknown Artist') as String,
      artUri: cover != null && cover.isNotEmpty ? Uri.parse(cover) : null,
      // lets the player count this play (trending + For You)
      extras: {'songId': s['id'], 'genre': s['genre']},
    );
  }).toList();

  await audioHandler.playFromList(items, start);

  final tapped = playable[start];
  if (context.mounted) {
    Navigator.push(
      context,
      PageRouteBuilder(
        pageBuilder: (_, a, __) => MusicPlayerScreen(
          songPath: tapped['url'] as String,
          songTitle: (tapped['title'] ?? 'Unknown') as String,
          songArtist: (tapped['artist'] ?? 'Unknown Artist') as String,
        ),
        transitionsBuilder: (_, anim, __, child) => SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, 1), end: Offset.zero)
              .animate(CurvedAnimation(
                  parent: anim, curve: Curves.easeOutCubic)),
          child: child,
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// WER THEME SYSTEM — one theme only (charcoal)
// ─────────────────────────────────────────────────────────────
// The enum keeps its old values so other screens that mention
// WerThemeMode still compile. All of them now give the same
// charcoal look. Once nothing else uses it, this can be deleted.
enum WerThemeMode { dark, creamy, navy }

final ValueNotifier<WerThemeMode> werThemeNotifier =
    ValueNotifier(WerThemeMode.dark);

Future<void> saveWerTheme(WerThemeMode mode) async {
  // Only one theme now, nothing to save.
}

Future<void> loadWerTheme() async {
  werThemeNotifier.value = WerThemeMode.dark;
}

class WerThemeColors {
  final Color bg1;
  final Color bg2;
  final Color cardBg;
  final Color cardBorder;
  final Color text;
  final Color subText;
  final Color navBg;
  final List<Color> blobColors;

  const WerThemeColors({
    required this.bg1,
    required this.bg2,
    required this.cardBg,
    required this.cardBorder,
    required this.text,
    required this.subText,
    required this.navBg,
    required this.blobColors,
  });

  static const WerThemeColors _charcoal = WerThemeColors(
    bg1: WerColors.charcoal,
    bg2: WerColors.charcoalRaised,
    cardBg: Color(0x0FFFFFFF),
    cardBorder: Color(0x1FFFFFFF),
    text: WerColors.warmWhite,
    subText: Color(0xFFA39E94),
    navBg: Color(0xCC1C1C1E),
    blobColors: [WerColors.red, WerColors.beige],
  );

  // Every mode returns the same charcoal palette.
  static WerThemeColors of(WerThemeMode mode) => _charcoal;
}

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

  @override
  void initState() {
    super.initState();
    _navAnimCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 300));
    loadWerTheme();
    BlockService.load();
    MuteService.load();
    refreshArtistRole(); // decides Studio tab (artist) or Profile tab (listener)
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
    return ValueListenableBuilder<WerThemeMode>(
      valueListenable: werThemeNotifier,
      builder: (_, mode, __) {
        final tc = WerThemeColors.of(mode);
        return Scaffold(
          backgroundColor: tc.bg1,
          extendBody: true,
          body: Stack(
            children: [
              IndexedStack(index: _currentIndex, children: [
                // Home reloads itself whenever a song is deleted
                ValueListenableBuilder<int>(
                  valueListenable: songsChanged,
                  builder: (_, tick, __) => HomePage(key: ValueKey(tick)),
                ),
                const CommunityScreen(),
                const SearchScreen(),
                const MusicScreen(), // Library tab
                // Last tab: artists get Studio, listeners get Profile
                ValueListenableBuilder<bool>(
                  valueListenable: isArtistNotifier,
                  builder: (_, isArtist, __) => isArtist
                      ? const StudioScreen(
                          header: StudioProfileHeader(),
                          footer: StudioSettingsCard())
                      : const ProfileScreen(),
                ),
              ]),
              Positioned(
                bottom: 80,
                left: 12,
                right: 12,
                child: ValueListenableBuilder<bool>(
                  valueListenable: playerIsOpen,
                  builder: (_, open, __) => open
                      ? const SizedBox.shrink()
                      : _MiniPlayer(tc: tc),
                ),
              ),
            ],
          ),
          bottomNavigationBar: ValueListenableBuilder<bool>(
            valueListenable: isArtistNotifier,
            builder: (_, isArtist, __) => _GlassNavBar(
                currentIndex: _currentIndex,
                onTap: _onNavTap,
                tc: tc,
                isArtist: isArtist),
          ),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────
// GLASS BOTTOM NAV BAR — active item is muted red
// ─────────────────────────────────────────────────────────────
class _GlassNavBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;
  final WerThemeColors tc;
  final bool isArtist;
  const _GlassNavBar(
      {required this.currentIndex,
      required this.onTap,
      required this.tc,
      required this.isArtist});

  @override
  Widget build(BuildContext context) {
    final items = [
      (Icons.home_rounded, 'Home'),
      (Icons.people_rounded, 'Backstage'),
      (Icons.search_rounded, 'Search'),
      (Icons.library_music_rounded, 'Library'),
      isArtist
          ? (Icons.mic_rounded, 'Studio')
          : (Icons.person_rounded, 'Profile'),
    ];
    return ClipRRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
        child: Container(
          height: 72,
          decoration: BoxDecoration(
            color: tc.navBg,
            border: Border(top: BorderSide(color: tc.cardBorder)),
          ),
          child: Row(
            children: List.generate(items.length, (i) {
              final isActive = currentIndex == i;
              return Expanded(
                child: GestureDetector(
                  onTap: () => onTap(i),
                  behavior: HitTestBehavior.opaque,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        width: isActive ? 20 : 0,
                        height: 3,
                        margin: const EdgeInsets.only(bottom: 4),
                        decoration: BoxDecoration(
                            color: WerColors.red,
                            borderRadius: BorderRadius.circular(2),
                            boxShadow: isActive
                                ? [BoxShadow(color: WerColors.redGlow, blurRadius: 8)]
                                : []),
                      ),
                      TweenAnimationBuilder<double>(
                        tween: Tween(begin: 1.0, end: isActive ? 1.15 : 1.0),
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.easeOutBack,
                        builder: (_, scale, child) =>
                            Transform.scale(scale: scale, child: child),
                        child: Icon(items[i].$1, size: 22,
                            color: isActive ? WerColors.red : tc.subText),
                      ),
                      const SizedBox(height: 2),
                      Text(items[i].$2,
                          style: werBody(
                              fontSize: 9,
                              fontWeight: isActive ? FontWeight.w700 : FontWeight.w400,
                              color: isActive ? WerColors.red : tc.subText,
                              letterSpacing: 0.5)),
                    ],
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
// MINI PLAYER — progress bar is muted red, play button warm white.
// Has an X button that stops the music and hides the mini player.
// ─────────────────────────────────────────────────────────────
class _MiniPlayer extends StatelessWidget {
  final WerThemeColors tc;
  const _MiniPlayer({required this.tc});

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
              onTap: () => Navigator.push(context, PageRouteBuilder(
                pageBuilder: (_, a, __) => MusicPlayerScreen(
                    songPath: mediaItem.id,
                    songTitle: mediaItem.title,
                    songArtist: mediaItem.artist ?? ''),
                transitionsBuilder: (_, anim, __, child) => SlideTransition(
                    position: Tween<Offset>(
                            begin: const Offset(0, 1), end: Offset.zero)
                        .animate(CurvedAnimation(
                            parent: anim, curve: Curves.easeOutCubic)),
                    child: child),
              )),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: tc.cardBg,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: WerColors.gold.withOpacity(0.3)),
                      boxShadow: [
                        BoxShadow(color: Colors.black.withOpacity(0.3), blurRadius: 20),
                      ],
                    ),
                    child: Row(children: [
                      Container(
                        width: 42, height: 42,
                        decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            gradient: const LinearGradient(
                                colors: [WerColors.goldLight, WerColors.purple])),
                        child: globalAlbumArts[mediaItem.id] != null
                            ? ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Image.memory(globalAlbumArts[mediaItem.id]!, fit: BoxFit.cover))
                            : mediaItem.artUri != null
                                ? ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: Image.network(mediaItem.artUri.toString(), fit: BoxFit.cover))
                                : const Icon(Icons.music_note, color: Colors.white, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                            Text(mediaItem.title,
                                style: werBody(fontWeight: FontWeight.w700, fontSize: 13, color: tc.text),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis),
                            Text(mediaItem.artist ?? '',
                                style: werBody(fontSize: 11, color: tc.subText)),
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
                                        valueColor: const AlwaysStoppedAnimation(WerColors.red),
                                        minHeight: 2));
                              },
                            ),
                          ])),
                      const SizedBox(width: 10),
                      _miniBtn(icon: Icons.skip_previous_rounded,
                          onTap: () { HapticFeedback.lightImpact(); audioHandler.skipToPrevious(); }, tc: tc),
                      const SizedBox(width: 6),
                      GestureDetector(
                        onTap: () { HapticFeedback.mediumImpact(); isPlaying ? audioHandler.pause() : audioHandler.play(); },
                        child: Container(
                            width: 38, height: 38,
                            decoration: goldButtonDecoration(radius: 19),
                            child: Icon(isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                color: WerColors.charcoal, size: 22)),
                      ),
                      const SizedBox(width: 6),
                      _miniBtn(icon: Icons.skip_next_rounded,
                          onTap: () { HapticFeedback.lightImpact(); audioHandler.skipToNext(); }, tc: tc),
                      const SizedBox(width: 6),
                      // X: stop the music and close the mini player
                      _miniBtn(icon: Icons.close_rounded,
                          onTap: () { HapticFeedback.lightImpact(); audioHandler.dismiss(); }, tc: tc),
                    ]),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _miniBtn({required IconData icon, required VoidCallback onTap, required WerThemeColors tc}) {
    return GestureDetector(
        onTap: onTap,
        child: Container(
            width: 32, height: 32,
            decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: tc.cardBg,
                border: Border.all(color: tc.cardBorder)),
            child: Icon(icon, size: 16, color: tc.text)));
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
    with AutomaticKeepAliveClientMixin, TickerProviderStateMixin {
  @override
  bool get wantKeepAlive => true;

  bool _searchOpen = false;
  final TextEditingController _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _searchResults = [];
  bool _searching = false;
  late AnimationController _searchAnimCtrl;
  late Animation<double> _searchAnim;

  List<String> _liveGenres = []; // 3c

  // Changing this number makes the 3-Phase row load again (pull-to-refresh)
  int _refreshTick = 0;

  static const List<String> _genres = [
    'Afrobeats', 'Dancehall', 'Gospel', 'Hip Hop', 'R&B',
    'Reggae', 'Afropop', 'Amapiano', 'Kadongo Kamu',
    'Band Music', 'Acapella', 'Cover Songs', 'Podcast',
  ];

  @override
  void initState() {
    super.initState();
    _searchAnimCtrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 300));
    _searchAnim = CurvedAnimation(parent: _searchAnimCtrl, curve: Curves.easeOutCubic);
    _loadLiveGenres(); // 3d
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _searchAnimCtrl.dispose();
    super.dispose();
  }

  // 3d — fetch live genres
  Future<void> _loadLiveGenres() async {
    try {
      final counts = await SongService.getGenreSongCounts();
      if (counts.isEmpty) return;
      final sorted = counts.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      if (mounted) {
        setState(() => _liveGenres = sorted.map((e) => e.key).toList());
      }
    } catch (_) {}
  }

  // Tapping a section header opens the full list for that section
  void _openSeeAll(String title,
      Stream<List<Map<String, dynamic>>> Function() streamBuilder,
      WerThemeColors tc) {
    HapticFeedback.lightImpact();
    Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => _SeeAllScreen(
                title: title, streamBuilder: streamBuilder, tc: tc)));
  }

  void _openFollowedArtists() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    HapticFeedback.lightImpact();
    Navigator.push(context,
        MaterialPageRoute(builder: (_) => _FollowingListScreen(uid: uid)));
  }

  // Search is parked: nothing on the home screen opens it right now.
  void _openSearch() {
    HapticFeedback.mediumImpact();
    setState(() => _searchOpen = true);
    _searchAnimCtrl.forward();
  }

  void _closeSearch() {
    _searchAnimCtrl.reverse().then((_) {
      if (mounted) {
        setState(() {
          _searchOpen = false;
          _searchResults = [];
          _searchCtrl.clear();
        });
      }
    });
  }

  Future<void> _runSearch(String query) async {
    if (query.trim().isEmpty) { setState(() => _searchResults = []); return; }
    setState(() => _searching = true);
    try {
      final songs = await SongService.searchSongs(query);
      final artists = await UserService.searchUsers(query);
      final combined = [
        ...songs.map((s) => {...s, '_type': 'song'}),
        ...artists.map((a) => {...a, '_type': 'artist'}),
      ];
      if (mounted) setState(() { _searchResults = combined; _searching = false; });
    } catch (_) {
      if (mounted) setState(() => _searching = false);
    }
  }

  // 3e — refresh genres on pull-to-refresh
  Future<void> _onRefresh() async {
    HapticFeedback.mediumImpact();
    await Future.delayed(const Duration(milliseconds: 800));
    await BlockService.load();
    await MuteService.load();
    await _loadLiveGenres();
    if (mounted) setState(() => _refreshTick++);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ValueListenableBuilder<WerThemeMode>(
      valueListenable: werThemeNotifier,
      builder: (_, mode, __) {
        final tc = WerThemeColors.of(mode);
        return Scaffold(
          backgroundColor: Colors.transparent,
          body: Stack(
            children: [
              RefreshIndicator(
                onRefresh: _onRefresh,
                color: WerColors.gold,
                backgroundColor: tc.bg2,
                displacement: 60,
                child: CustomScrollView(
                  physics: const BouncingScrollPhysics(
                      parent: AlwaysScrollableScrollPhysics()),
                  slivers: [
                    const SliverToBoxAdapter(child: SizedBox(height: 8)),

                    // ── HEADER: just the WILD word, with space above ──
                    const SliverToBoxAdapter(child: _WerHeader()),

                    // ── BILLBOARD ────────────────────────────────────
                    SliverToBoxAdapter(child: _Billboard(
                        key: ValueKey('banner$_refreshTick'), tc: tc, height: 230)),

                    // ── NEW RELEASE / GENRES / REGIONAL ─────────────
                    SliverToBoxAdapter(
                        child: _TopCards(tc: tc, genres: _genres)),

                    // ── QUICK PICK (6 per page, swipe sideways) ──────
                    SliverToBoxAdapter(
                        child: _SectionLabel(
                            text: 'Quick Pick', lightning: false, tc: tc)),
                    SliverToBoxAdapter(
                        child: _ForYouPages(
                            key: ValueKey('foryou$_refreshTick'), tc: tc)),

                    // ── MORE FROM ────────────────────────────────────
                    SliverToBoxAdapter(
                        child: _MoreFrom(key: ValueKey('more$_refreshTick'))),

                    const SliverToBoxAdapter(child: SizedBox(height: 200)),
                  ],
                ),
              ),

              // Search blur overlay
              if (_searchOpen)
                Positioned.fill(
                  child: GestureDetector(
                    onTap: _closeSearch,
                    child: ClipRect(
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                        child: Container(color: Colors.black.withOpacity(0.55)),
                      ),
                    ),
                  ),
                ),

              // Search sheet
              if (_searchOpen)
                Positioned(
                  left: 0, right: 0, bottom: 0,
                  child: SlideTransition(
                    position: Tween<Offset>(
                            begin: const Offset(0, 1), end: Offset.zero)
                        .animate(_searchAnim),
                    child: _SearchSheet(
                      tc: tc,
                      controller: _searchCtrl,
                      results: _searchResults,
                      searching: _searching,
                      onChanged: _runSearch,
                      onClose: _closeSearch,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────
// SECTION LABEL
// ─────────────────────────────────────────────────────────────
class _SectionLabel extends StatelessWidget {
  final String text;
  final bool lightning;
  final WerThemeColors tc;
  final VoidCallback? onTap;
  const _SectionLabel(
      {required this.text,
      required this.lightning,
      required this.tc,
      this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 26, 20, 12),
        child: Row(children: [
          if (lightning) ...[
            const Icon(Icons.bolt_rounded, color: Colors.white, size: 20),
            const SizedBox(width: 6),
          ],
          Text(text, style: werHeader(fontSize: 17, color: tc.text)),
        ]),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// SEE ALL SCREEN — opened by tapping a section header
// ─────────────────────────────────────────────────────────────
class _SeeAllScreen extends StatelessWidget {
  final String title;
  final Stream<List<Map<String, dynamic>>> Function() streamBuilder;
  final WerThemeColors tc;
  const _SeeAllScreen(
      {required this.title, required this.streamBuilder, required this.tc});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: tc.bg1,
      appBar: AppBar(
        backgroundColor: tc.bg1,
        elevation: 0,
        iconTheme: IconThemeData(color: tc.text),
        title: Text(title, style: werHeader(fontSize: 18, color: tc.text)),
      ),
      body: StreamBuilder<List<Map<String, dynamic>>>(
        stream: streamBuilder(),
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return ListView(
                children: List.generate(
                    8, (_) => _SkeletonListItem(tc: tc)));
          }
          final songs = snap.data ?? [];
          if (songs.isEmpty) {
            return Center(
                child: Text('Nothing here yet',
                    style: werBody(color: tc.subText)));
          }
          return ListView.builder(
            padding: const EdgeInsets.only(top: 8, bottom: 120),
            itemCount: songs.length,
            itemBuilder: (_, i) => _SongListItem(
                song: songs[i], tc: tc, queue: songs, index: i),
          );
        },
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// SONG LIST ITEM — like reference images (cover + title + artist + 3-dot)
// Tapping plays the whole list it belongs to (queue) starting at this song.
// ─────────────────────────────────────────────────────────────
class _SongListItem extends StatelessWidget {
  final Map<String, dynamic> song;
  final WerThemeColors tc;
  final int? rank;
  final List<Map<String, dynamic>>? queue;
  final int? index;
  final double art; // cover size; For You uses a bigger one

  const _SongListItem(
      {this.art = 56,
      required this.song,
      required this.tc,
      this.rank,
      this.queue,
      this.index});

  @override
  Widget build(BuildContext context) {
    final coverUrl = song['cover_url'] as String?;
    final title = (song['title'] ?? 'Unknown') as String;
    final artist = (song['artist'] ?? '') as String;
    final featuredArtists = song['featured_artists'] as String?;

    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        playSongList(context, queue ?? [song], index ?? 0);
      },
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Row(
          children: [
            // Rank number
            if (rank != null) ...[
              SizedBox(
                width: 28,
                child: Text(
                  '$rank',
                  style: werBody(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: rank! <= 3 ? WerColors.gold : tc.subText,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(width: 8),
            ],

            // Cover art
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: coverUrl != null
                  ? Image.network(
                      coverUrl,
                      width: art, height: art,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => _placeholder(),
                    )
                  : _placeholder(),
            ),
            const SizedBox(width: 12),

            // Title + artist
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: werBody(
                      fontSize: art > 56 ? 16 : 14,
                      fontWeight: FontWeight.w700,
                      color: tc.text,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    artist,
                    style: werBody(fontSize: 12, color: tc.subText),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (featuredArtists != null && featuredArtists.isNotEmpty) ...[
                    const SizedBox(height: 1),
                    Text(
                      'Feat. $featuredArtists',
                      style: werBody(
                        fontSize: 11,
                        color: tc.subText.withOpacity(0.7),
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),

            // 3-dot menu
            GestureDetector(
              onTap: () => HapticFeedback.lightImpact(),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Icon(Icons.more_vert_rounded, color: tc.subText, size: 20),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _placeholder() => Container(
      width: art, height: art,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        gradient: LinearGradient(
          colors: [
            WerColors.gold.withOpacity(0.4),
            WerColors.purple.withOpacity(0.6),
          ],
        ),
      ),
      child: const Icon(Icons.music_note, color: WerColors.gold, size: 26));
}

// ─────────────────────────────────────────────────────────────
// SKELETON LIST ITEM
// ─────────────────────────────────────────────────────────────
class _SkeletonListItem extends StatelessWidget {
  final WerThemeColors tc;
  const _SkeletonListItem({required this.tc});

  @override
  Widget build(BuildContext context) {
    return Shimmer.fromColors(
      baseColor: tc.cardBg.withOpacity(0.3),
      highlightColor: tc.cardBg.withOpacity(0.8),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(children: [
          Container(
            width: 56, height: 56,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(height: 14, width: double.infinity, color: Colors.white),
                const SizedBox(height: 6),
                Container(height: 11, width: 120, color: Colors.white),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// 3-PHASE — horizontal scroll cards (Spotify style)
// FIXED: loads once with a normal query (no live stream), never hides
// silently, and shows a "tap to retry" message if loading fails.
// ─────────────────────────────────────────────────────────────
class _ThreePhaseList extends StatefulWidget {
  final WerThemeColors tc;
  const _ThreePhaseList({super.key, required this.tc});
  @override
  State<_ThreePhaseList> createState() => _ThreePhaseListState();
}

class _ThreePhaseListState extends State<_ThreePhaseList> {
  List<Map<String, dynamic>> _songs = [];
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final songs = await SongService.getTrending(limit: 10);
      if (!mounted) return;
      setState(() {
        _songs = songs;
        _loading = false;
        _failed = false;
      });
    } catch (e) {
      debugPrint('3-Phase load error: $e');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = _songs.isEmpty;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tc = widget.tc;
    if (_loading) {
      return SizedBox(
        height: 200,
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: 4,
          itemBuilder: (_, __) => Shimmer.fromColors(
            baseColor: tc.cardBg.withOpacity(0.3),
            highlightColor: tc.cardBg.withOpacity(0.8),
            child: Container(
              width: 140, height: 190,
              margin: const EdgeInsets.only(right: 12),
              decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16)),
            ),
          ),
        ),
      );
    }
    if (_failed || _songs.isEmpty) {
      return GestureDetector(
        onTap: () {
          setState(() => _loading = true);
          _load();
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
          child: Text(
            _failed ? "Couldn't load. Tap to retry" : 'No songs yet',
            style: werBody(fontSize: 13, color: tc.subText),
          ),
        ),
      );
    }
    return SizedBox(
      height: 200,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: _songs.length,
        itemBuilder: (_, i) => _ThreePhaseCard(
            song: _songs[i], tc: tc, rank: i + 1, songs: _songs),
      ),
    );
  }
}

class _ThreePhaseCard extends StatelessWidget {
  final Map<String, dynamic> song;
  final WerThemeColors tc;
  final int rank;
  final List<Map<String, dynamic>> songs;
  const _ThreePhaseCard(
      {required this.song,
      required this.tc,
      required this.rank,
      required this.songs});

  @override
  Widget build(BuildContext context) {
    final coverUrl = song['cover_url'] as String?;
    final title = (song['title'] ?? 'Unknown') as String;
    final artist = (song['artist'] ?? '') as String;
    final isFree = song['is_free'] == true;

    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        playSongList(context, songs, rank - 1);
      },
      child: Container(
        width: 140,
        height: 190,
        margin: const EdgeInsets.only(right: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withOpacity(0.35),
                blurRadius: 12,
                offset: const Offset(0, 4)),
            BoxShadow(
                color: Colors.white.withOpacity(0.08),
                blurRadius: 16,
                spreadRadius: 1),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Stack(fit: StackFit.expand, children: [
            // Cover
            coverUrl != null
                ? Image.network(coverUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => _placeholder())
                : _placeholder(),

            // Gradient overlay
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.3, 0.65, 1.0],
                    colors: [
                      Colors.transparent,
                      Colors.black.withOpacity(0.5),
                      Colors.black.withOpacity(0.88),
                    ],
                  ),
                ),
              ),
            ),

            // Play button
            Positioned(
              top: 8, right: 8,
              child: Container(
                width: 30, height: 30,
                decoration: goldButtonDecoration(radius: 15),
                child: const Icon(Icons.play_arrow_rounded,
                    color: Colors.black, size: 18),
              ),
            ),

            // Text info
            Positioned(
              left: 10, right: 10, bottom: 10,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title,
                      style: werBody(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Colors.white),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text(artist,
                      style: werBody(fontSize: 10, color: Colors.white70),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 5),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 5, vertical: 2),
                    decoration: BoxDecoration(
                      color: isFree
                          ? WerColors.green.withOpacity(0.25)
                          : WerColors.gold.withOpacity(0.25),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                          color: isFree
                              ? WerColors.green.withOpacity(0.6)
                              : WerColors.gold.withOpacity(0.6)),
                    ),
                    child: Text(
                        isFree ? 'Free' : '${song['price']} Roots',
                        style: werBody(
                            fontSize: 8,
                            fontWeight: FontWeight.w700,
                            color: isFree
                                ? WerColors.green
                                : WerColors.gold)),
                  ),
                ],
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _placeholder() => Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [
          WerColors.gold.withOpacity(0.4),
          WerColors.purple.withOpacity(0.6),
        ]),
      ),
      child: const Icon(Icons.music_note, color: WerColors.gold, size: 40));
}

// ─────────────────────────────────────────────────────────────
// FOR YOU LIST — algorithm-driven, list style
// ─────────────────────────────────────────────────────────────
class _ForYouList extends StatefulWidget {
  final WerThemeColors tc;
  const _ForYouList({required this.tc});

  @override
  State<_ForYouList> createState() => _ForYouListState();
}

class _ForYouListState extends State<_ForYouList> {
  late Future<List<Map<String, dynamic>>> _future;

  @override
  void initState() {
    super.initState();
    _future = RecommendationService.fetchForYou(limit: 10);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return Column(children: List.generate(
              4, (_) => _SkeletonListItem(tc: widget.tc)));
        }
        final songs = snap.data ?? [];
        if (songs.isEmpty) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
            child: Text(
              'Play some songs to personalise your feed',
              style: werBody(fontSize: 13, color: widget.tc.subText),
            ),
          );
        }
        return Column(
          children: List.generate(songs.length, (i) => _SongListItem(
              song: songs[i], tc: widget.tc, queue: songs, index: i)),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────
// NEW RELEASE LIST — list style
// ─────────────────────────────────────────────────────────────
class _NewReleaseList extends StatelessWidget {
  final WerThemeColors tc;
  const _NewReleaseList({required this.tc});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: SongService.streamNewReleases(limit: 10),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return Column(children: List.generate(
              4, (_) => _SkeletonListItem(tc: tc)));
        }
        final songs = snap.data ?? [];
        if (songs.isEmpty) return const SizedBox.shrink();
        return Column(
          children: List.generate(songs.length, (i) => _SongListItem(
              song: songs[i], tc: tc, queue: songs, index: i)),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────
// GENRE GRID — 4 per row, vertical cards, admin-controlled image
// ─────────────────────────────────────────────────────────────

const Map<String, String> _genreEmojis = {
  'Afrobeats':    '🥁',
  'Dancehall':    '🎉',
  'Gospel':       '🙏',
  'Hip Hop':      '🎤',
  'R&B':          '💜',
  'Reggae':       '🌿',
  'Afropop':      '🌍',
  'Amapiano':     '🎹',
  'Kadongo Kamu': '🪘',
  'Band Music':   '🎺',
  'Acapella':     '🎵',
  'Cover Songs':  '🎸',
  'Podcast':      '🎙️',
};

// Fallback gradient per genre (shown until admin sets an image)
const Map<String, List<Color>> _genreGradients = {
  'Afrobeats':    [Color(0xFFE65C00), Color(0xFFF9D423)],
  'Dancehall':    [Color(0xFF11998E), Color(0xFF38EF7D)],
  'Gospel':       [Color(0xFF5C258D), Color(0xFF4389A2)],
  'Hip Hop':      [Color(0xFF0F0C29), Color(0xFF302B63)],
  'R&B':          [Color(0xFFB91372), Color(0xFF5C0099)],
  'Reggae':       [Color(0xFF1D6348), Color(0xFFD4A017)],
  'Afropop':      [Color(0xFFFF416C), Color(0xFFFF4B2B)],
  'Amapiano':     [Color(0xFF1A1A2E), Color(0xFF16213E)],
  'Kadongo Kamu': [Color(0xFF7B4F00), Color(0xFFD4A017)],
  'Band Music':   [Color(0xFF2C3E50), Color(0xFF4CA1AF)],
  'Acapella':     [Color(0xFF3A1C71), Color(0xFFD76D77)],
  'Cover Songs':  [Color(0xFF134E5E), Color(0xFF71B280)],
  'Podcast':      [Color(0xFF232526), Color(0xFF414345)],
};

class _GenreGrid extends StatefulWidget {
  final List<String> genres;
  final WerThemeColors tc;
  const _GenreGrid({required this.genres, required this.tc});

  @override
  State<_GenreGrid> createState() => _GenreGridState();
}

class _GenreGridState extends State<_GenreGrid> {
  // In future, this will be fetched from Supabase admin table
  // Map of genre -> image_url (null = use gradient fallback)
  final Map<String, String?> _adminImages = {};

  @override
  Widget build(BuildContext context) {
    // 4 per row grid with edge fade
    return ShaderMask(
      shaderCallback: (bounds) => const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          Colors.transparent,
          Colors.white,
          Colors.white,
          Colors.transparent,
        ],
        stops: [0.0, 0.05, 0.95, 1.0],
      ).createShader(bounds),
      blendMode: BlendMode.dstIn,
      child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 4,
          crossAxisSpacing: 6,
          mainAxisSpacing: 6,
          childAspectRatio: 0.75,
        ),
        itemCount: widget.genres.length,
        itemBuilder: (_, i) {
          final genre = widget.genres[i];
          final imageUrl = _adminImages[genre];
          final colors = _genreGradients[genre] ??
              [const Color(0xFF2C2C2C), const Color(0xFF1A1A1A)];
          final emoji = _genreEmojis[genre] ?? '🎵';

          return GestureDetector(
            // 3b — navigate to GenreScreen
            onTap: () {
              HapticFeedback.selectionClick();
              Navigator.push(context, PageRouteBuilder(
                pageBuilder: (_, a, __) => GenreScreen(genre: genre),
                transitionsBuilder: (_, anim, __, child) => SlideTransition(
                    position: Tween<Offset>(
                            begin: const Offset(1, 0), end: Offset.zero)
                        .animate(CurvedAnimation(
                            parent: anim, curve: Curves.easeOutCubic)),
                    child: child),
              ));
            },
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Background: admin image or gradient fallback
                  imageUrl != null
                      ? Image.network(
                          imageUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => _gradientBox(colors),
                        )
                      : _gradientBox(colors),

                  // Dark overlay for text readability
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.transparent,
                            Colors.black.withOpacity(0.65),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Left edge fade (blends into background)
                  Positioned(
                    left: 0, top: 0, bottom: 0,
                    width: 10,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          colors: [
                            Colors.black.withOpacity(0.45),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Right edge fade
                  Positioned(
                    right: 0, top: 0, bottom: 0,
                    width: 10,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerRight,
                          end: Alignment.centerLeft,
                          colors: [
                            Colors.black.withOpacity(0.45),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Content
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(emoji, style: const TextStyle(fontSize: 20)),
                        Text(
                          genre,
                          style: werBody(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
      ), // end Padding
    ); // end ShaderMask
  }

  Widget _gradientBox(List<Color> colors) => Container(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors: colors,
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
    ),
  );
}

// ─────────────────────────────────────────────────────────────
// REGIONAL GRID — 5 regions, admin-controlled images
// ─────────────────────────────────────────────────────────────

class _RegionalItem {
  final String id;
  final String label;
  final String emoji;
  final List<Color> fallbackColors;
  const _RegionalItem({
    required this.id,
    required this.label,
    required this.emoji,
    required this.fallbackColors,
  });
}

const _ugandaRegions = [
  _RegionalItem(
    id: 'eastern',
    label: 'Eastern',
    emoji: '🌄',
    fallbackColors: [Color(0xFFB7410E), Color(0xFFE88D00)],
  ),
  _RegionalItem(
    id: 'western',
    label: 'Western',
    emoji: '🏔️',
    fallbackColors: [Color(0xFF134E5E), Color(0xFF1A6B3A)],
  ),
  _RegionalItem(
    id: 'central',
    label: 'Central',
    emoji: '🏙️',
    fallbackColors: [Color(0xFF6C0EDA), Color(0xFF9B34EF)],
  ),
  _RegionalItem(
    id: 'northern',
    label: 'Northern',
    emoji: '🌅',
    fallbackColors: [Color(0xFF3A0CA3), Color(0xFF7209B7)],
  ),
  _RegionalItem(
    id: 'southern',
    label: 'Southern',
    emoji: '🌊',
    fallbackColors: [Color(0xFF0077B6), Color(0xFF00B4D8)],
  ),
];

class _RegionalGrid extends StatefulWidget {
  final WerThemeColors tc;
  const _RegionalGrid({required this.tc});

  @override
  State<_RegionalGrid> createState() => _RegionalGridState();
}

class _RegionalGridState extends State<_RegionalGrid> {
  String? _selectedRegion;
  // Admin-controlled images — will come from Supabase admin table
  final Map<String, String?> _adminImages = {};

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
          childAspectRatio: 0.85,
        ),
        itemCount: _ugandaRegions.length,
        itemBuilder: (_, i) {
          final region = _ugandaRegions[i];
          final isSelected = _selectedRegion == region.id;
          final imageUrl = _adminImages[region.id];

          return GestureDetector(
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() =>
                  _selectedRegion = isSelected ? null : region.id);
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isSelected
                      ? WerColors.gold
                      : Colors.white.withOpacity(0.08),
                  width: isSelected ? 2 : 1,
                ),
                boxShadow: isSelected
                    ? [BoxShadow(
                        color: WerColors.gold.withOpacity(0.4),
                        blurRadius: 12,
                        spreadRadius: 1,
                      )]
                    : [],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(13),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // Admin image or gradient fallback
                    imageUrl != null
                        ? Image.network(
                            imageUrl,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) =>
                                _regionGradient(region.fallbackColors),
                          )
                        : _regionGradient(region.fallbackColors),

                    // Overlay
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.black.withOpacity(0.6),
                            ],
                          ),
                        ),
                      ),
                    ),

                    // Beige overlay when selected
                    if (isSelected)
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                WerColors.gold.withOpacity(0.15),
                                Colors.transparent,
                              ],
                            ),
                          ),
                        ),
                      ),

                    // Content
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(region.emoji,
                              style: const TextStyle(fontSize: 22)),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                region.label,
                                style: werBody(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                              if (isSelected) ...[
                                const SizedBox(height: 4),
                                Container(
                                  width: 20, height: 2,
                                  decoration: BoxDecoration(
                                    color: WerColors.gold,
                                    borderRadius: BorderRadius.circular(1),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _regionGradient(List<Color> colors) => Container(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors: colors,
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
    ),
  );
}

// ─────────────────────────────────────────────────────────────
// HEADER — only the WILD word, with space above it
// ─────────────────────────────────────────────────────────────
class _WerHeader extends StatelessWidget {
  const _WerHeader();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 56, 20, 4),
        child: ShaderMask(
          shaderCallback: (bounds) => const LinearGradient(
                  colors: [WerColors.goldLight, WerColors.gold])
              .createShader(bounds),
          child: Text('WILD',
              style: werHeader(
                  fontSize: 30, color: Colors.white, letterSpacing: 4)),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// BILLBOARD — Featured hero card. Shows banner images from the
// `banners` table (swipe, auto-advances). No banners = placeholder.
// ─────────────────────────────────────────────────────────────
class _Billboard extends StatefulWidget {
  final WerThemeColors tc;
  final double height;
  const _Billboard({super.key, required this.tc, required this.height});
  @override
  State<_Billboard> createState() => _BillboardState();
}

class _BillboardState extends State<_Billboard>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _glow;
  final PageController _page = PageController();
  Timer? _timer;
  List<Map<String, dynamic>> _banners = [];
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(seconds: 3))
      ..repeat(reverse: true);
    _glow = Tween<double>(begin: 0.06, end: 0.22)
        .animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut));
    _loadBanners();
  }

  Future<void> _loadBanners() async {
    final list = await BannerService.getActive();
    if (!mounted) return;
    setState(() => _banners = list);
    _timer?.cancel();
    if (list.length > 1) {
      _timer = Timer.periodic(const Duration(seconds: 5), (_) {
        if (!mounted || !_page.hasClients || _banners.length < 2) return;
        final next = (_index + 1) % _banners.length;
        _page.animateToPage(next,
            duration: const Duration(milliseconds: 450),
            curve: Curves.easeInOut);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _page.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  Widget _placeholderContent() {
    return Stack(children: [
      Positioned.fill(
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                WerColors.gold.withOpacity(0.15),
                Colors.black.withOpacity(0.7),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: WerColors.gold.withOpacity(0.2),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: WerColors.gold.withOpacity(0.5)),
              ),
              child: Text('FEATURED',
                  style: werHeader(
                      fontSize: 9,
                      color: WerColors.goldLight,
                      letterSpacing: 2)),
            ),
          ],
        ),
      ),
      Positioned(
        right: 20,
        bottom: 20,
        child: Container(
          width: 48,
          height: 48,
          decoration: goldButtonDecoration(radius: 24),
          child: const Icon(Icons.play_arrow_rounded,
              color: Colors.black, size: 28),
        ),
      ),
    ]);
  }

  Widget _bannerContent() {
    return Stack(children: [
      PageView.builder(
        controller: _page,
        itemCount: _banners.length,
        onPageChanged: (i) => setState(() => _index = i),
        itemBuilder: (_, i) {
          final url = (_banners[i]['image_url'] ?? '').toString();
          return Image.network(
            url,
            fit: BoxFit.cover,
            width: double.infinity,
            height: double.infinity,
            errorBuilder: (_, __, ___) => _placeholderContent(),
          );
        },
      ),
      if (_banners.length > 1)
        Positioned(
          left: 0,
          right: 0,
          bottom: 10,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(_banners.length, (i) {
              final on = i == _index;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: on ? 16 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: on ? WerColors.gold : Colors.white38,
                  borderRadius: BorderRadius.circular(3),
                ),
              );
            }),
          ),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _glow,
      builder: (_, __) => GestureDetector(
        onTap: () => HapticFeedback.lightImpact(),
        child: Container(
          margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: const LinearGradient(
              colors: [Color(0xFF232325), Color(0xFF3A2A2A)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            border: Border.all(
                color: WerColors.gold.withOpacity(_glow.value), width: 1.5),
            boxShadow: [
              BoxShadow(
                  color: WerColors.gold.withOpacity(_glow.value * 0.4),
                  blurRadius: 36,
                  spreadRadius: 2),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: _banners.isEmpty ? _placeholderContent() : _bannerContent(),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// FOLLOWED ARTISTS ROW — unchanged
// ─────────────────────────────────────────────────────────────
class _FollowedArtistsRow extends StatelessWidget {
  final WerThemeColors tc;
  const _FollowedArtistsRow({required this.tc});

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return const SizedBox.shrink();

    return FutureBuilder<List<Map<String, dynamic>>>(
      future: FollowService.getFollowedArtists(uid),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return SizedBox(
            height: 100,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: 5,
              itemBuilder: (_, __) => Shimmer.fromColors(
                baseColor: tc.cardBg.withOpacity(0.3),
                highlightColor: tc.cardBg.withOpacity(0.8),
                child: Container(
                  width: 64, height: 64,
                  margin: const EdgeInsets.only(right: 16),
                  decoration: const BoxDecoration(
                      color: Colors.white, shape: BoxShape.circle),
                ),
              ),
            ),
          );
        }

        final artists = snap.data ?? [];
        if (artists.isEmpty) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('Follow artists to see them here',
                style: werBody(fontSize: 13, color: tc.subText)),
          );
        }

        return SizedBox(
          height: 100,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: artists.length,
            itemBuilder: (_, i) {
              final artist = artists[i];
              final name = (artist['display_name'] as String?) ?? 'Artist';
              final photoUrl = artist['photo_url'] as String?;
              return GestureDetector(
                onTap: () {
                  HapticFeedback.lightImpact();
                  openArtistProfile(context, userId: artist['id']?.toString());
                },
                child: Container(
                  margin: const EdgeInsets.only(right: 16),
                  child: Column(children: [
                    Container(
                      width: 64, height: 64,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(
                            colors: [WerColors.goldLight, WerColors.purple]),
                        border: Border.all(
                            color: WerColors.gold.withOpacity(0.5), width: 2),
                        image: photoUrl != null
                            ? DecorationImage(
                                image: NetworkImage(photoUrl), fit: BoxFit.cover)
                            : null,
                      ),
                      child: photoUrl == null
                          ? Center(
                              child: Text(name[0].toUpperCase(),
                                  style: werBody(
                                      color: Colors.black,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 20)))
                          : null,
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      width: 64,
                      child: Text(name.split(' ').first,
                          style: werBody(fontSize: 11, color: tc.subText),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center),
                    ),
                  ]),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────
// SEARCH SHEET — unchanged
// ─────────────────────────────────────────────────────────────
class _SearchSheet extends StatelessWidget {
  final WerThemeColors tc;
  final TextEditingController controller;
  final List<Map<String, dynamic>> results;
  final bool searching;
  final ValueChanged<String> onChanged;
  final VoidCallback onClose;

  const _SearchSheet({
    required this.tc,
    required this.controller,
    required this.results,
    required this.searching,
    required this.onChanged,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.78),
      decoration: BoxDecoration(
        color: tc.bg2,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(color: tc.cardBorder),
      ),
      child: Column(children: [
        Container(
          margin: const EdgeInsets.only(top: 12),
          width: 40, height: 4,
          decoration: BoxDecoration(
              color: tc.cardBorder, borderRadius: BorderRadius.circular(2)),
        ),
        const SizedBox(height: 16),

        Padding(
          padding: EdgeInsets.only(
            left: 16, right: 16,
            bottom: MediaQuery.of(context).viewInsets.bottom,
          ),
          child: Row(children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: tc.cardBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: WerColors.gold.withOpacity(0.5)),
                ),
                child: TextField(
                  controller: controller,
                  autofocus: true,
                  onChanged: onChanged,
                  style: werBody(color: tc.text, fontSize: 15),
                  cursorColor: WerColors.gold,
                  decoration: InputDecoration(
                    hintText: 'Search songs, artists...',
                    hintStyle: werBody(color: tc.subText),
                    prefixIcon: const Icon(Icons.search_rounded, color: WerColors.gold),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 14),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            GestureDetector(
              onTap: onClose,
              child: Text('Cancel',
                  style: werBody(
                      color: WerColors.gold,
                      fontWeight: FontWeight.w600,
                      fontSize: 14)),
            ),
          ]),
        ),

        const SizedBox(height: 8),

        Flexible(
          child: searching
              ? const Center(
                  child: Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(
                      color: WerColors.gold, strokeWidth: 2),
                ))
              : results.isEmpty
                  ? Center(
                      child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        controller.text.isEmpty
                            ? 'Type to search WER...'
                            : 'No results found',
                        style: werBody(color: tc.subText),
                      ),
                    ))
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                      itemCount: results.length,
                      itemBuilder: (_, i) {
                        final item = results[i];
                        final isSong = item['_type'] == 'song';
                        final name = isSong
                            ? (item['title'] ?? 'Unknown')
                            : (item['display_name'] ?? 'Unknown');
                        final sub = isSong
                            ? (item['artist'] ?? '')
                            : item['is_artist'] == true ? 'Artist' : 'Listener';
                        final imageUrl = isSong
                            ? item['cover_url']
                            : item['photo_url'];

                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(vertical: 4),
                          leading: ClipRRect(
                            borderRadius:
                                BorderRadius.circular(isSong ? 10 : 22),
                            child: imageUrl != null
                                ? Image.network(imageUrl,
                                    width: 44, height: 44, fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) =>
                                        _placeholder(isSong, name))
                                : _placeholder(isSong, name),
                          ),
                          title: Text(name,
                              style: werBody(
                                  color: tc.text,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14)),
                          subtitle: Text(sub,
                              style: werBody(color: tc.subText, fontSize: 12)),
                          trailing: Icon(
                              isSong
                                  ? Icons.music_note_rounded
                                  : Icons.person_rounded,
                              color: WerColors.gold,
                              size: 18),
                          onTap: () => HapticFeedback.lightImpact(),
                        );
                      },
                    ),
        ),
      ]),
    );
  }

  Widget _placeholder(bool isSong, String name) {
    return Container(
      width: 44, height: 44,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
            colors: [WerColors.goldLight, WerColors.purple]),
        borderRadius: BorderRadius.circular(isSong ? 10 : 22),
      ),
      child: Center(
        child: isSong
            ? const Icon(Icons.music_note, color: Colors.black, size: 20)
            : Text(name.isNotEmpty ? name[0].toUpperCase() : 'W',
                style: werBody(
                    color: Colors.black,
                    fontWeight: FontWeight.w800,
                    fontSize: 16)),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// APP SETTINGS — kept for later (not used by the profile page right now)
// ─────────────────────────────────────────────────────────────
class AppSettings extends ChangeNotifier {
  ThemeMode themeMode = ThemeMode.dark;
  String font = 'Default';
  bool logoAnimation = true;
  Color accentColor = WerColors.gold;
  Map<String, bool> notifications = {
    'New follower': true, 'Comments': true, 'Tip received': true,
    'New song from followed artist': true, 'Live stream started': true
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
// FOLLOWING LIST — real data from FollowService
// ─────────────────────────────────────────────────────────────
class _FollowingListScreen extends StatelessWidget {
  final String uid;
  const _FollowingListScreen({required this.uid});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? Colors.black : Colors.white;
    final tc = isDark ? Colors.white : Colors.black87;
    final sc = isDark ? Colors.white38 : Colors.black38;
    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(backgroundColor: bg, title: Text('Following', style: werHeader(fontSize: 16, color: WerColors.gold)), iconTheme: IconThemeData(color: tc)),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: FollowService.getFollowedArtists(uid),
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator(color: WerColors.gold, strokeWidth: 2));
          }
          final artists = snap.data ?? [];
          if (artists.isEmpty) {
            return Center(child: Text("You're not following anyone yet", style: werBody(color: sc)));
          }
          return ListView.builder(
            itemCount: artists.length,
            itemBuilder: (_, i) {
              final a = artists[i];
              final name = (a['display_name'] as String?) ?? 'Artist';
              final photo = a['photo_url'] as String?;
              return ListTile(
                leading: Container(width: 46, height: 46, decoration: BoxDecoration(shape: BoxShape.circle, gradient: const LinearGradient(colors: [WerColors.goldLight, WerColors.purple]), image: photo != null ? DecorationImage(image: NetworkImage(photo), fit: BoxFit.cover) : null), child: photo == null ? Center(child: Text(name.isNotEmpty ? name[0].toUpperCase() : 'W', style: werBody(color: Colors.black, fontWeight: FontWeight.w800, fontSize: 16))) : null),
                title: Text(name, style: werBody(color: tc, fontWeight: FontWeight.w600)),
                subtitle: Text('Artist', style: werBody(color: sc, fontSize: 12)),
                onTap: () => openArtistProfile(context, userId: a['id']?.toString()),
              );
            },
          );
        },
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// SAVED EMAIL DROPDOWN — used by the login screen
// ─────────────────────────────────────────────────────────────
class SavedEmailDropdown extends StatefulWidget {
  final ValueChanged<String> onSelect;
  const SavedEmailDropdown({super.key, required this.onSelect});
  @override State<SavedEmailDropdown> createState() => _SavedEmailDropdownState();
}
class _SavedEmailDropdownState extends State<SavedEmailDropdown> {
  List<SavedAccount> _accounts = []; String? _selected;
  @override void initState() { super.initState(); AccountStorage.loadAll().then((list) { if (mounted) setState(() => _accounts = list); }); }
  @override
  Widget build(BuildContext context) {
    if (_accounts.isEmpty) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hintColor = isDark ? Colors.white38 : Colors.black38;
    final textColor = isDark ? Colors.white : Colors.black87;
    final subColor = isDark ? Colors.white38 : Colors.black38;
    return Container(decoration: BoxDecoration(color: isDark ? Colors.white.withOpacity(0.07) : Colors.black.withOpacity(0.05), borderRadius: BorderRadius.circular(14), border: Border.all(color: WerColors.gold.withOpacity(0.3))), padding: const EdgeInsets.symmetric(horizontal: 14),
      child: DropdownButtonHideUnderline(child: DropdownButton<String>(isExpanded: true, dropdownColor: isDark ? const Color(0xFF1A1A1A) : Colors.grey[100], hint: Row(children: [Icon(Icons.account_circle_outlined, color: hintColor, size: 18), const SizedBox(width: 8), Text('Choose saved account', style: werBody(color: hintColor, fontSize: 14))]), value: _selected, icon: Icon(Icons.keyboard_arrow_down, color: hintColor),
        items: _accounts.map((a) => DropdownMenuItem<String>(value: a.email, child: Row(children: [Container(width: 32, height: 32, decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [WerColors.goldLight, WerColors.purple])), child: a.avatarUrl!=null?ClipOval(child: Image.network(a.avatarUrl!, fit: BoxFit.cover)):Center(child: Text(a.displayName.isNotEmpty?a.displayName[0].toUpperCase():'W', style: werBody(color: Colors.black, fontWeight: FontWeight.w800, fontSize: 13)))), const SizedBox(width: 10), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [Text(a.displayName, style: werBody(color: textColor, fontSize: 13, fontWeight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis), Text(a.email, style: werBody(color: subColor, fontSize: 11), maxLines: 1, overflow: TextOverflow.ellipsis)])), if (a.isArtist) const Padding(padding: EdgeInsets.only(left: 4), child: Text('🎤', style: TextStyle(fontSize: 12)))]))).toList(),
        onChanged: (val) { if (val == null) return; setState(() => _selected = val); widget.onSelect(val); })));
  }
}
// ─────────────────────────────────────────────────────────────
// TOP CARDS — New release, Genres, Regional
// ─────────────────────────────────────────────────────────────
void _push(BuildContext context, Widget page) {
  HapticFeedback.lightImpact();
  Navigator.push(context, MaterialPageRoute(builder: (_) => page));
}

class _TopCards extends StatelessWidget {
  final WerThemeColors tc;
  final List<String> genres;
  const _TopCards({required this.tc, required this.genres});

  Widget _card(String label, Color neon, VoidCallback onTap) => Expanded(
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            height: 96,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: tc.bg1,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: neon, width: 2),
              boxShadow: [
                BoxShadow(color: neon.withOpacity(0.55), blurRadius: 12),
              ],
            ),
            child: Text(label,
                textAlign: TextAlign.center,
                style: werHeader(fontSize: 14, color: tc.text)),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 18, 12, 0),
      child: Row(children: [
        _card(
            'New release',
            const Color(0xFF39E6FF),
            () => _push(
                context,
                _SeeAllScreen(
                    title: 'New release',
                    streamBuilder: () =>
                        SongService.streamNewReleases(limit: 100),
                    tc: tc))),
        _card(
            'Genres',
            const Color(0xFFB6FF3B),
            () => _push(
                context,
                _BrowsePage(
                    title: 'Genres',
                    tc: tc,
                    child: _GenreGrid(genres: genres, tc: tc)))),
        _card(
            'Regional',
            const Color(0xFFFF4FD8),
            () => _push(context,
                _BrowsePage(title: 'Regional', tc: tc, child: _RegionList(tc: tc)))),
      ]),
    );
  }
}

class _BrowsePage extends StatelessWidget {
  final String title;
  final WerThemeColors tc;
  final Widget child;
  const _BrowsePage(
      {required this.title, required this.tc, required this.child});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: tc.bg1,
      appBar: AppBar(
        backgroundColor: tc.bg1,
        elevation: 0,
        iconTheme: IconThemeData(color: tc.text),
        title: Text(title, style: werHeader(fontSize: 18, color: tc.text)),
      ),
      body: SingleChildScrollView(
          padding: const EdgeInsets.only(top: 8, bottom: 120), child: child),
    );
  }
}

class _RegionList extends StatelessWidget {
  final WerThemeColors tc;
  const _RegionList({required this.tc});

  Future<List<Map<String, dynamic>>> _load(String id) async {
    final songs = await SongService.getTrending(limit: 300);
    return songs.where((s) {
      if ('${s['url'] ?? ''}'.isEmpty) return false;
      final regions = s['regions'];
      final tags = [
        if (regions is List) ...regions.map((e) => '$e'),
        '${s['region'] ?? ''}',
      ];
      return tags.any((t) => t.toLowerCase().contains(id));
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      for (final r in _ugandaRegions)
        GestureDetector(
          onTap: () => _push(
              context,
              _SeeAllScreen(
                  title: r.label,
                  streamBuilder: () => Stream.fromFuture(_load(r.id)),
                  tc: tc)),
          child: Container(
            height: 84,
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
            padding: const EdgeInsets.symmetric(horizontal: 20),
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: LinearGradient(colors: r.fallbackColors),
            ),
            child: Text(r.label, style: werHeader(fontSize: 18)),
          ),
        ),
    ]);
  }
}

// ─────────────────────────────────────────────────────────────
// PLAY HISTORY — your songs, most played first
// ─────────────────────────────────────────────────────────────
class _History {
  final List<Map<String, dynamic>> songs = [];
  final Map<String, int> count = {};
  final Map<String, DateTime> last = {};
}

Future<_History> _loadPlays() async {
  final history = _History();
  final uid = FirebaseAuth.instance.currentUser?.uid;
  if (uid == null) return history;
  final db = Supabase.instance.client;
  final ids = <String, dynamic>{};
  for (int from = 0; from < 5000; from += 1000) {
    final rows = await db
        .from('play_events')
        .select()
        .eq('user_id', uid)
        .order('created_at', ascending: false)
        .range(from, from + 999);
    for (final e in rows) {
      final id = e['song_id'];
      if (id == null) continue;
      final key = '$id';
      ids[key] = id;
      history.count[key] = (history.count[key] ?? 0) + 1;
      final at = DateTime.tryParse('${e['created_at']}');
      final seen = history.last[key];
      if (at != null && (seen == null || at.isAfter(seen))) {
        history.last[key] = at;
      }
    }
    if (rows.length < 1000) break;
  }
  final all = ids.values.toList();
  for (int i = 0; i < all.length; i += 200) {
    final res = await db
        .from('songs')
        .select()
        .inFilter('id', all.skip(i).take(200).toList());
    history.songs.addAll(List<Map<String, dynamic>>.from(res).where(
        (r) => '${r['url'] ?? ''}'.isNotEmpty && BlockService.allows(r)));
  }
  history.songs.sort((a, b) =>
      history.count['${b['id']}']!.compareTo(history.count['${a['id']}']!));
  return history;
}

// ─────────────────────────────────────────────────────────────
// QUICK PICK — your most played first, 6 songs stacked, swipe sideways; loads more at the end
// ─────────────────────────────────────────────────────────────
class _ForYouPages extends StatefulWidget {
  final WerThemeColors tc;
  const _ForYouPages({super.key, required this.tc});
  @override
  State<_ForYouPages> createState() => _ForYouPagesState();
}

class _ForYouPagesState extends State<_ForYouPages> {
  static const int _perPage = 6;
  static const int _batch = 18;
  final PageController _page = PageController(viewportFraction: 0.92);
  final List<Map<String, dynamic>> _songs = [];
  bool _loading = true;
  bool _busy = false;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  // Your most played songs go on top, other songs follow
  Future<void> _start() async {
    try {
      final history = await _loadPlays();
      _songs.addAll(history.songs);
    } catch (e) {
      debugPrint('Quick Pick history error: $e');
    }
    await _loadMore();
  }

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  Future<void> _loadMore() async {
    if (_busy || _done) return;
    _busy = true;
    try {
      final rows = await RecommendationService.fetchForYou(
          limit: _songs.length + _batch);
      final have = _songs.map((s) => s['id']).toSet();
      final fresh = rows.where((s) => !have.contains(s['id'])).toList();
      _songs.addAll(fresh);
      if (fresh.isEmpty) _done = true;
    } catch (e) {
      debugPrint('Quick Pick error: $e');
    }
    _busy = false;
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final tc = widget.tc;
    if (_loading) {
      return Column(
          children: List.generate(4, (_) => _SkeletonListItem(tc: tc)));
    }
    if (_songs.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
        child: Text('Play some songs and your picks show here',
            style: werBody(fontSize: 13, color: tc.subText)),
      );
    }
    final pages = (_songs.length / _perPage).ceil();
    final rows = _songs.length < _perPage ? _songs.length : _perPage;
    return SizedBox(
      height: rows * 84.0,
      child: PageView.builder(
        controller: _page,
        padEnds: false,
        itemCount: pages,
        onPageChanged: (i) {
          if (i >= pages - 2) _loadMore();
        },
        itemBuilder: (_, p) => Column(children: [
          for (int i = p * _perPage;
              i < (p + 1) * _perPage && i < _songs.length;
              i++)
            SizedBox(
                height: 84,
                child: _SongListItem(
                    art: 72,
                    song: _songs[i], tc: tc, queue: _songs, index: i)),
        ]),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// MORE FROM + REMEMBER THESE HITS
// More from: Studio artists you follow or play a lot.
// Hits: songs you played a lot but not in the last 5 days.
// ─────────────────────────────────────────────────────────────
class _MoreFrom extends StatefulWidget {
  const _MoreFrom({super.key});
  @override
  State<_MoreFrom> createState() => _MoreFromState();
}

class _MoreFromState extends State<_MoreFrom> {
  static const int _lot = 5; // plays that count as "a lot"
  static const int _quietDays = 5; // not played for this long

  List<Map<String, dynamic>> _artists = [];
  List<Map<String, dynamic>> _hits = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    // 1. Studio artists you follow show first
    try {
      final followed = await FollowedArtists.load(uid);
      if (mounted) {
        setState(() => _artists =
            followed.where((a) => a['is_library'] == true).toList());
      }
    } catch (e) {
      debugPrint('More from follows error: $e');
    }

    // 2. Listening history
    try {
      final history = await _loadPlays();

      final cutoff = DateTime.now().subtract(const Duration(days: _quietDays));
      final hits = history.songs.where((r) {
        final key = '${r['id']}';
        final at = history.last[key];
        return (history.count[key] ?? 0) >= _lot &&
            at != null &&
            at.isBefore(cutoff);
      }).toList();
      if (mounted) setState(() => _hits = hits.take(10).toList());

      // Studio artists you play a lot (all their songs added together)
      final plays = <String, int>{};
      for (final r in history.songs) {
        final lib = '${r['library_id'] ?? ''}';
        if (lib.isEmpty) continue;
        plays[lib] = (plays[lib] ?? 0) + (history.count['${r['id']}'] ?? 0);
      }
      final have = _artists.map((a) => '${a['library_id']}').toSet();
      final top = plays.keys
          .where((k) => plays[k]! >= _lot && !have.contains(k))
          .toList()
        ..sort((a, b) => plays[b]!.compareTo(plays[a]!));
      if (top.isEmpty) return;

      final res = await Supabase.instance.client
          .from('libraries')
          .select()
          .inFilter('id', top.take(10).toList());
      final libs = {
        for (final l in List<Map<String, dynamic>>.from(res)) '${l['id']}': l
      };
      final merged = List<Map<String, dynamic>>.from(_artists);
      for (final k in top.take(10)) {
        final lib = libs[k];
        final name = '${lib?['stage_name'] ?? ''}'.trim();
        if (name.isEmpty) continue;
        merged.add({
          'display_name': name,
          'photo_url': lib!['photo_url'],
          'library_id': k,
        });
      }
      if (mounted) setState(() => _artists = merged);
    } catch (e) {
      debugPrint('Listening history error: $e');
    }
  }

  // Medium card: photo fades to dark, name written on it
  Widget _card(String name, VoidCallback onTap,
      {String? photo, IconData icon = Icons.person_rounded}) {
    final blank = Container(
        color: const Color(0xFF111113),
        child: Icon(icon, color: Colors.white38, size: 48));
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 150,
        height: 220,
        margin: const EdgeInsets.only(right: 14),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(22)),
        child: Stack(fit: StackFit.expand, children: [
          if (photo != null && photo.isNotEmpty)
            Image.network(photo,
                fit: BoxFit.cover, errorBuilder: (_, __, ___) => blank)
          else
            blank,
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0.5, 1.0],
                colors: [Colors.transparent, Color(0xF0000000)],
              ),
            ),
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 14,
            child: Text(name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: werHeader(fontSize: 15, color: Colors.white)),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tc = WerThemeColors.of(werThemeNotifier.value);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 26, 20, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('More from',
              style: GoogleFonts.unbounded(
                  fontSize: 28, fontWeight: FontWeight.w700, color: tc.text)),
          Text('your favourite artists',
              style: GoogleFonts.caveat(
                  fontSize: 22, fontWeight: FontWeight.w700, color: tc.text)),
        ]),
      ),
      SizedBox(
        height: 220,
        child: ListView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          children: [
            for (final a in _artists)
              _card('${a['display_name'] ?? 'Artist'}',
                  () => openFollowedProfile(context, a),
                  photo: a['photo_url'] as String?),
            if (_artists.isEmpty)
              _card('Find artists',
                  () => _push(context, const ArtistsScreen()),
                  icon: Icons.add_rounded),
          ],
        ),
      ),
      _SectionLabel(text: 'Remember these hits', lightning: false, tc: tc),
      if (_hits.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text('Songs you loved but have not played lately show here',
              style: werBody(fontSize: 13, color: tc.subText)),
        )
      else
        SizedBox(
          height: 100,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: _hits.length,
            itemBuilder: (_, i) => _HitCard(
                key: ValueKey(_hits[i]['id']), songs: _hits, index: i, tc: tc),
          ),
        ),
    ]);
  }
}

// Horizontal card: cover, name, artist, like, more, play
class _HitCard extends StatefulWidget {
  final List<Map<String, dynamic>> songs;
  final int index;
  final WerThemeColors tc;
  const _HitCard(
      {super.key, required this.songs, required this.index, required this.tc});
  @override
  State<_HitCard> createState() => _HitCardState();
}

class _HitCardState extends State<_HitCard> {
  bool _liked = false;

  Map<String, dynamic> get _song => widget.songs[widget.index];
  int? get _id => int.tryParse('${_song['id']}');

  @override
  void initState() {
    super.initState();
    _checkLiked();
  }

  Future<void> _checkLiked() async {
    final id = _id;
    if (id == null) return;
    try {
      final liked = await SongLikeService.isLiked(id);
      if (mounted) setState(() => _liked = liked);
    } catch (e) {
      debugPrint('Like check error: $e');
    }
  }

  Future<void> _toggleLike() async {
    final id = _id;
    if (id == null) return;
    HapticFeedback.lightImpact();
    final want = !_liked;
    setState(() => _liked = want);
    try {
      if (want) {
        await SongLikeService.like(id);
      } else {
        await SongLikeService.unlike(id);
      }
    } catch (e) {
      debugPrint('Like error: $e');
      if (mounted) setState(() => _liked = !want);
    }
  }

  void _play() {
    HapticFeedback.lightImpact();
    playSongList(context, widget.songs, widget.index);
  }

  Widget _icon(IconData icon, Color color, VoidCallback onTap) =>
      GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(0, 6, 16, 2),
          child: Icon(icon, color: color, size: 20),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final tc = widget.tc;
    final cover = '${_song['cover_url'] ?? ''}';
    final blank = Container(
        color: Colors.black,
        child: Icon(Icons.music_note, color: tc.subText, size: 32));
    return GestureDetector(
      onTap: _play,
      child: Container(
        width: 280,
        margin: const EdgeInsets.only(right: 12),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
            color: tc.cardBg, borderRadius: BorderRadius.circular(18)),
        child: Row(children: [
          SizedBox(
            width: 90,
            height: 100,
            child: cover.isNotEmpty
                ? Image.network(cover,
                    fit: BoxFit.cover, errorBuilder: (_, __, ___) => blank)
                : blank,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${_song['title'] ?? 'Unknown'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: werHeader(fontSize: 14, color: tc.text)),
                  Text('${_song['artist'] ?? ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: werBody(fontSize: 12, color: tc.subText)),
                  Row(children: [
                    _icon(
                        _liked
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        _liked ? const Color(0xFFFF4FD8) : tc.text,
                        _toggleLike),
                    _icon(Icons.more_horiz_rounded, tc.text,
                        () => showSongInfo(context, _song)),
                  ]),
                ]),
          ),
          Container(
            width: 40,
            height: 40,
            margin: const EdgeInsets.symmetric(horizontal: 10),
            decoration: const BoxDecoration(
                color: Colors.white, shape: BoxShape.circle),
            child: const Icon(Icons.play_arrow_rounded,
                color: Colors.black, size: 28),
          ),
        ]),
      ),
    );
  }
}