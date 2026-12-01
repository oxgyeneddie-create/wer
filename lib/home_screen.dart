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
import 'package:path_provider/path_provider.dart';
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
import 'genre_screen.dart'; // 3a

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
    loadWerTheme();
    BlockService.load();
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
              IndexedStack(index: _currentIndex, children: _screens),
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
          bottomNavigationBar: _GlassNavBar(
              currentIndex: _currentIndex, onTap: _onNavTap, tc: tc),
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
  const _GlassNavBar(
      {required this.currentIndex, required this.onTap, required this.tc});

  @override
  Widget build(BuildContext context) {
    final items = [
      (Icons.home_rounded, 'Home'),
      (Icons.people_rounded, 'Community'),
      (Icons.music_note_rounded, 'Music'),
      (Icons.mic_rounded, 'Studio'),
      (Icons.person_rounded, 'Profile'),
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
                    SliverToBoxAdapter(child: _Billboard(tc: tc, height: 200)),

                    // ── 3-PHASE (first content section) ─────────────
                    SliverToBoxAdapter(
                        child: _SectionLabel(
                            text: '3-Phase',
                            lightning: true,
                            tc: tc,
                            onTap: () => _openSeeAll('3-Phase',
                                () => SongService.streamTrending(limit: 100), tc))),
                    SliverToBoxAdapter(
                        child: _ThreePhaseList(
                            key: ValueKey(_refreshTick), tc: tc)),

                    // ── FOR YOU ──────────────────────────────────────
                    SliverToBoxAdapter(
                        child: _SectionLabel(
                            text: 'For You',
                            lightning: false,
                            tc: tc,
                            onTap: () => _openSeeAll(
                                'For You',
                                () => Stream.fromFuture(
                                    RecommendationService.fetchForYou(limit: 50)),
                                tc))),
                    SliverToBoxAdapter(child: _ForYouList(tc: tc)),

                    // ── FEATURED ARTISTS ─────────────────────────────
                    SliverToBoxAdapter(
                        child: _SectionLabel(
                            text: 'Featured Artists',
                            lightning: false,
                            tc: tc,
                            onTap: _openFollowedArtists)),
                    SliverToBoxAdapter(child: _FollowedArtistsRow(tc: tc)),

                    // ── GENRE GRID (4 per row) ────────────────────────
                    SliverToBoxAdapter(
                        child: _SectionLabel(text: 'Genres', lightning: false, tc: tc)),
                    SliverToBoxAdapter(child: _GenreGrid(genres: _genres, tc: tc)),

                    // ── REGIONAL ─────────────────────────────────────
                    SliverToBoxAdapter(
                        child: _SectionLabel(text: 'Regional', lightning: false, tc: tc)),
                    SliverToBoxAdapter(child: _RegionalGrid(tc: tc)),

                    // ── NEW RELEASE ──────────────────────────────────
                    SliverToBoxAdapter(
                        child: _SectionLabel(
                            text: 'New Release',
                            lightning: false,
                            tc: tc,
                            onTap: () => _openSeeAll('New Release',
                                () => SongService.streamNewReleases(limit: 100), tc))),
                    SliverToBoxAdapter(child: _NewReleaseList(tc: tc)),

                    // ── AUTO GENRE SECTIONS ──────────────────────────
                    if (_liveGenres.isNotEmpty)
                      SliverList(
                        delegate: SliverChildBuilderDelegate(
                          (_, i) => AutoGenreSection(
                              genre: _liveGenres[i], tc: tc),
                          childCount: _liveGenres.length,
                        ),
                      ),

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

  const _SongListItem(
      {required this.song,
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
    final isFree = song['is_free'] == true;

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
                      width: 56, height: 56,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => _placeholder(),
                    )
                  : _placeholder(),
            ),
            const SizedBox(width: 12),

            // Title + artist
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: werBody(
                      fontSize: 14,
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

            // Free / Price badge
            Container(
              margin: const EdgeInsets.only(right: 8),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              decoration: BoxDecoration(
                color: isFree
                    ? WerColors.green.withOpacity(0.15)
                    : WerColors.gold.withOpacity(0.15),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                    color: isFree
                        ? WerColors.green.withOpacity(0.5)
                        : WerColors.gold.withOpacity(0.5)),
              ),
              child: Text(
                isFree ? 'Free' : '${song['price']} R',
                style: werBody(
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    color: isFree ? WerColors.green : WerColors.gold),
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
      width: 56, height: 56,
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
// BILLBOARD
// ─────────────────────────────────────────────────────────────
class _Billboard extends StatefulWidget {
  final WerThemeColors tc;
  final double height;
  const _Billboard({required this.tc, required this.height});
  @override
  State<_Billboard> createState() => _BillboardState();
}

class _BillboardState extends State<_Billboard>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _glow;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(seconds: 3))
      ..repeat(reverse: true);
    _glow = Tween<double>(begin: 0.06, end: 0.22)
        .animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut));
  }

  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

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
            child: Stack(children: [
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
                right: 20, bottom: 20,
                child: Container(
                  width: 48, height: 48,
                  decoration: goldButtonDecoration(radius: 24),
                  child: const Icon(Icons.play_arrow_rounded,
                      color: Colors.black, size: 28),
                ),
              ),
            ]),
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
                onTap: () => HapticFeedback.lightImpact(),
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
// PROFILE PAGE — trimmed: real data only, accounts + settings + logout
// ─────────────────────────────────────────────────────────────
class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage>
    with TickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  bool _isArtist = false;
  File? _profileImage;
  File? _coverImage;
  String _displayName = '';
  String _username = '';
  String _bio = '';
  String _email = '';
  String? _photoUrl;
  String? _coverUrl;
  bool _isUploading = false;
  int _rootsBalance = 0, _followersCount = 0, _followingCount = 0;
  List<SavedAccount> _savedAccounts = [];
  bool _switchingUid = false;
  String? _activeSwitchUid;
  late AnimationController _switcherCtrl;
  late Animation<double> _switcherAnim;
  List<Map<String, dynamic>> _followingArtists = [];
  bool _followingLoaded = false;

  @override
  void initState() {
    super.initState();
    _switcherCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 400));
    _switcherAnim = CurvedAnimation(parent: _switcherCtrl, curve: Curves.easeOut);
    _loadUserData();
    _loadSavedAccounts();
    _loadFollowing();
  }

  @override
  void dispose() { _switcherCtrl.dispose(); super.dispose(); }

  void _loadUserData() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    SharedPreferences.getInstance().then((prefs) {
      if (!mounted) return;
      setState(() {
        _displayName = prefs.getString('wer_name_${user.uid}') ?? user.displayName ?? user.email?.split('@')[0] ?? 'User';
        _photoUrl = prefs.getString('wer_photo_${user.uid}') ?? user.photoURL;
        _coverUrl = prefs.getString('wer_cover_${user.uid}');
        _username = prefs.getString('wer_username_${user.uid}') ?? '';
        _bio = prefs.getString('wer_bio_${user.uid}') ?? '';
        _email = user.email ?? '';
      });
    });
    UserService.getUser(user.uid).then((data) async {
      if (data == null || !mounted) return;
      final name = data['display_name'] as String?;
      final photo = data['photo_url'] as String?;
      final cover = data['cover_url'] as String?;
      final username = (data['username'] as String?) ?? '';
      final bio = (data['bio'] as String?) ?? '';
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        if (name != null && name.isNotEmpty) _displayName = name;
        if (photo != null && photo.isNotEmpty) _photoUrl = photo;
        if (cover != null && cover.isNotEmpty) _coverUrl = cover;
        _username = username; _bio = bio;
        _isArtist = data['is_artist'] ?? false;
        _rootsBalance = data['roots_balance'] ?? 0;
        _followersCount = data['followers_count'] ?? 0;
        _followingCount = data['following_count'] ?? 0;
      });
      if (name != null && name.isNotEmpty) prefs.setString('wer_name_${user.uid}', name);
      if (photo != null && photo.isNotEmpty) prefs.setString('wer_photo_${user.uid}', photo);
      if (cover != null && cover.isNotEmpty) prefs.setString('wer_cover_${user.uid}', cover);
      if (username.isNotEmpty) prefs.setString('wer_username_${user.uid}', username);
      if (bio.isNotEmpty) prefs.setString('wer_bio_${user.uid}', bio);
    });
  }

  Future<void> _loadSavedAccounts() async {
    final all = await AccountStorage.loadAll();
    final currentUid = FirebaseAuth.instance.currentUser?.uid;
    if (!mounted) return;
    setState(() { _savedAccounts = all.where((a) => a.uid != currentUid).toList(); });
    if (_savedAccounts.isNotEmpty) _switcherCtrl.forward();
  }

  // Real data: the artists this user actually follows
  Future<void> _loadFollowing() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    try {
      final artists = await FollowService.getFollowedArtists(user.uid);
      if (!mounted) return;
      setState(() { _followingArtists = artists; _followingLoaded = true; });
    } catch (_) {
      if (mounted) setState(() => _followingLoaded = true);
    }
  }

  void _openPhotoOptions() {
    HapticFeedback.mediumImpact();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet(context: context, backgroundColor: Colors.transparent, builder: (_) => Container(
      decoration: BoxDecoration(color: isDark ? WerColors.darkBg3 : Colors.white, borderRadius: const BorderRadius.vertical(top: Radius.circular(28)), border: Border.all(color: Colors.white.withOpacity(isDark ? 0.1 : 0.3))),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 40),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 36, height: 4, decoration: BoxDecoration(color: isDark ? Colors.white24 : Colors.black12, borderRadius: BorderRadius.circular(2))),
        const SizedBox(height: 18),
        Text('Change Photo', style: werHeader(fontSize: 17, color: WerColors.gold)),
        const SizedBox(height: 22),
        GestureDetector(onTap: () { Navigator.pop(context); _pickProfileImage(); }, child: Container(width: double.infinity, padding: const EdgeInsets.all(16), decoration: BoxDecoration(gradient: LinearGradient(colors: [WerColors.gold.withOpacity(0.18), WerColors.purple.withOpacity(0.12)]), borderRadius: BorderRadius.circular(18), border: Border.all(color: WerColors.gold.withOpacity(0.45))),
          child: Row(children: [Container(width: 52, height: 52, decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [WerColors.goldLight, WerColors.purple])), child: ClipOval(child: _profileImage != null ? Image.file(_profileImage!, fit: BoxFit.cover) : _photoUrl != null ? Image.network(_photoUrl!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.person, color: Colors.white, size: 26)) : const Icon(Icons.person, color: Colors.white, size: 26))), const SizedBox(width: 14), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Profile Picture', style: werBody(color: isDark ? Colors.white : Colors.black87, fontWeight: FontWeight.w700, fontSize: 15)), Text('Square crop', style: werBody(color: isDark ? Colors.white54 : Colors.black45, fontSize: 12))])), const Icon(Icons.chevron_right_rounded, color: WerColors.gold, size: 22)]))),
        const SizedBox(height: 12),
        GestureDetector(onTap: () { Navigator.pop(context); _pickCoverImage(); }, child: Container(width: double.infinity, padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: isDark ? Colors.white.withOpacity(0.05) : Colors.black.withOpacity(0.04), borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white.withOpacity(isDark ? 0.1 : 0.25))),
          child: Row(children: [Container(width: 52, height: 52, decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), image: _coverImage != null ? DecorationImage(image: FileImage(_coverImage!), fit: BoxFit.cover) : _coverUrl != null ? DecorationImage(image: NetworkImage(_coverUrl!), fit: BoxFit.cover) : null, gradient: (_coverImage == null && _coverUrl == null) ? const LinearGradient(colors: [WerColors.darkBg2, WerColors.purple], begin: Alignment.topLeft, end: Alignment.bottomRight) : null), child: (_coverImage == null && _coverUrl == null) ? const Center(child: Icon(Icons.image_outlined, color: Colors.white60, size: 24)) : null), const SizedBox(width: 14), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Cover Photo', style: werBody(color: isDark ? Colors.white : Colors.black87, fontWeight: FontWeight.w700, fontSize: 15)), Text('Profile banner', style: werBody(color: isDark ? Colors.white54 : Colors.black45, fontSize: 12))])), Icon(Icons.chevron_right_rounded, color: isDark ? Colors.white38 : Colors.black26, size: 22)])),
        ),
      ]),
    ));
  }

  Future<void> _pickProfileImage() async {
    try {
      final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (picked == null || !mounted) return;
      final cropped = await ImageCropper().cropImage(sourcePath: picked.path, aspectRatio: const CropAspectRatio(ratioX: 1, ratioY: 1), uiSettings: [AndroidUiSettings(toolbarTitle: 'Crop Profile Photo', toolbarColor: Colors.black, toolbarWidgetColor: Colors.white, lockAspectRatio: true), IOSUiSettings(title: 'Crop Profile Photo', aspectRatioLockEnabled: true, resetAspectRatioEnabled: false)]);
      if (cropped == null || !mounted) return;
      final preview = await showDialog<bool>(context: context, builder: (_) => _AvatarPreviewDialog(file: File(cropped.path)));
      if (preview != true || !mounted) return;
      final file = File(cropped.path);
      setState(() { _profileImage = file; _isUploading = true; });
      final user = FirebaseAuth.instance.currentUser!;
      final url = await R2Service.upload(file: file, folder: 'profiles', fileName: '${user.uid}_profile.jpg', contentType: 'image/jpeg');
      if (url == null) throw Exception('R2 upload returned null.');
      await user.updatePhotoURL(url);
      await UserService.updatePhotoUrl(user.uid, url);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('wer_photo_${user.uid}', url);
      if (mounted) { setState(() { _photoUrl = url; _isUploading = false; }); _showSnack('Profile photo updated'); }
    } catch (e) {
      if (mounted) { setState(() => _isUploading = false); _showSnack('Upload failed: $e'); }
    }
  }

  Future<void> _pickCoverImage() async {
    try {
      final picked = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85);
      if (picked == null || !mounted) return;
      final file = File(picked.path);
      setState(() { _coverImage = file; _isUploading = true; });
      final user = FirebaseAuth.instance.currentUser!;
      final url = await R2Service.upload(file: file, folder: 'covers', fileName: '${user.uid}_cover.jpg', contentType: 'image/jpeg');
      if (url == null) throw Exception('R2 upload returned null.');
      await UserService.updateCoverUrl(user.uid, url);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('wer_cover_${user.uid}', url);
      if (mounted) { setState(() { _coverUrl = url; _isUploading = false; }); _showSnack('Cover photo updated'); }
    } catch (e) {
      if (mounted) { setState(() => _isUploading = false); _showSnack('Upload failed: $e'); }
    }
  }

  Future<void> _logOut() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final confirmed = await showDialog<bool>(context: context, builder: (_) => AlertDialog(backgroundColor: isDark ? WerColors.darkBg2 : Colors.grey[100], shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)), title: Text('Logout', style: werHeader(fontSize: 16, color: isDark ? Colors.white : Colors.black87)), content: Text('Are you sure?', style: werBody(color: isDark ? Colors.white70 : Colors.black54)), actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: Text('Cancel', style: werBody(color: isDark ? Colors.grey : Colors.black54))), TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Logout', style: TextStyle(color: Colors.redAccent)))]));
    if (confirmed != true) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) await UserService.setOnline(false);
    await FirebaseAuth.instance.signOut();
    if (mounted) Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (_) => LoginScreen()), (r) => false);
  }

  Future<void> _switchToAccount(SavedAccount account) async {
    setState(() { _switchingUid = true; _activeSwitchUid = account.uid; });
    HapticFeedback.mediumImpact();
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedPw = prefs.getString('pw_${account.uid}');
      if (savedPw == null) { _showPasswordPrompt(account); setState(() { _switchingUid = false; _activeSwitchUid = null; }); return; }
      await FirebaseAuth.instance.signOut();
      await FirebaseAuth.instance.signInWithEmailAndPassword(email: account.email, password: savedPw);
      await AccountStorage.upsert(account);
      if (mounted) Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (_) => HomeScreen()), (r) => false);
    } catch (e) {
      if (mounted) _showSnack('Switch failed: $e');
      setState(() { _switchingUid = false; _activeSwitchUid = null; });
    }
  }

  void _showPasswordPrompt(SavedAccount account) {
    final pwCtrl = TextEditingController();
    showModalBottomSheet(context: context, backgroundColor: Colors.transparent, isScrollControlled: true, builder: (_) => _PasswordPromptSheet(account: account, controller: pwCtrl, onConfirm: (pw) async {
      Navigator.pop(context);
      setState(() { _switchingUid = true; _activeSwitchUid = account.uid; });
      try {
        await FirebaseAuth.instance.signOut();
        await FirebaseAuth.instance.signInWithEmailAndPassword(email: account.email, password: pw);
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('pw_${account.uid}', pw);
        await AccountStorage.upsert(account);
        if (mounted) Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (_) => HomeScreen()), (r) => false);
      } catch (e) {
        if (mounted) _showSnack('Wrong password: $e');
        setState(() { _switchingUid = false; _activeSwitchUid = null; });
      }
    }));
  }

  void _showSnack(String msg) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg, style: werBody(color: Colors.white)), backgroundColor: WerColors.darkBg2, behavior: SnackBarBehavior.floating, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))));
  void _openWallet() => _showSnack('Roots Wallet coming soon');
  void _showQR() { final user = FirebaseAuth.instance.currentUser; if (user == null) return; showModalBottomSheet(context: context, backgroundColor: Colors.transparent, builder: (_) => _QRSheet(uid: user.uid, name: _displayName, username: _username.isNotEmpty ? _username : _displayName)); }
  void _openFollowing() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    Navigator.push(context, MaterialPageRoute(builder: (_) => _FollowingListScreen(uid: user.uid)));
  }

  void _openEditProfile() {
    showModalBottomSheet(context: context, isScrollControlled: true, backgroundColor: Colors.transparent, builder: (_) => _EditProfileSheet(displayName: _displayName, username: _username, bio: _bio, onSave: (name, username, bio) async {
      setState(() { _displayName = name; _username = username; _bio = bio; });
      final user = FirebaseAuth.instance.currentUser; if (user == null) return;
      await user.updateDisplayName(name);
      await UserService.updateProfile(uid: user.uid, displayName: name, username: username, bio: bio);
      final prefs = await SharedPreferences.getInstance();
      prefs.setString('wer_name_${user.uid}', name);
      prefs.setString('wer_username_${user.uid}', username);
      prefs.setString('wer_bio_${user.uid}', bio);
    }));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sh = MediaQuery.of(context).size.height;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(children: [
        Positioned(top: 0, left: 0, right: 0, height: sh * 0.42, child: _buildCoverImage()),
        Positioned(top: 0, left: 0, right: 0, height: sh * 0.55, child: IgnorePointer(child: Container(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: const [0.0, 0.25, 0.48, 1.0], colors: [Colors.transparent, Colors.black.withOpacity(0.25), isDark ? WerColors.darkBg1.withOpacity(0.88) : WerColors.lightBg1.withOpacity(0.90), isDark ? WerColors.darkBg1 : WerColors.lightBg1]))))),
        SafeArea(child: SingleChildScrollView(physics: const BouncingScrollPhysics(), padding: const EdgeInsets.fromLTRB(16, 12, 16, 180), child: Column(children: [
          _buildTopBar(isDark), SizedBox(height: sh * 0.22),
          _buildProfileSection(isDark), const SizedBox(height: 16),
          _buildFollowRow(isDark), const SizedBox(height: 20),
          _buildFollowingBubbles(isDark), const SizedBox(height: 28),
          _buildAccountCard(isDark),
        ]))),
      ]),
    );
  }

  Widget _buildCoverImage() {
    if (_coverImage != null) return Image.file(_coverImage!, fit: BoxFit.cover, width: double.infinity, height: double.infinity);
    if (_coverUrl != null) return Image.network(_coverUrl!, fit: BoxFit.cover, width: double.infinity, height: double.infinity, errorBuilder: (_, __, ___) => _defaultCover());
    return _defaultCover();
  }
  Widget _defaultCover() => Container(decoration: const BoxDecoration(gradient: LinearGradient(colors: [WerColors.darkBg2, WerColors.darkBg3, WerColors.purple], begin: Alignment.topLeft, end: Alignment.bottomRight)));

  Widget _buildTopBar(bool isDark) => Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
    Text('WER PROFILE', style: werHeader(fontSize: 22, color: Colors.white, letterSpacing: 1)),
    GestureDetector(onTap: _openWallet, child: Container(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8), decoration: BoxDecoration(color: Colors.black.withOpacity(0.4), borderRadius: BorderRadius.circular(20), border: Border.all(color: WerColors.gold.withOpacity(0.6))), child: Row(children: [const Text('🐚', style: TextStyle(fontSize: 13)), const SizedBox(width: 5), Text('$_rootsBalance Roots', style: werBody(color: WerColors.gold, fontWeight: FontWeight.w700, fontSize: 12))]))),
  ]);

  Widget _buildProfileSection(bool isDark) {
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Column(mainAxisSize: MainAxisSize.min, children: [
        GestureDetector(onTap: () { if (_profileImage != null || _photoUrl != null) Navigator.push(context, MaterialPageRoute(builder: (_) => _FullscreenAvatarView(file: _profileImage, url: _photoUrl))); },
          child: Hero(tag: 'profile_avatar', child: Container(width: 100, height: 100, decoration: BoxDecoration(shape: BoxShape.circle, gradient: const LinearGradient(colors: [WerColors.goldLight, WerColors.purple]), boxShadow: [BoxShadow(color: WerColors.goldGlow, blurRadius: 20)]),
            child: _isUploading ? const CircleAvatar(backgroundColor: Colors.black54, child: SizedBox(width: 26, height: 26, child: CircularProgressIndicator(color: WerColors.gold, strokeWidth: 2)))
                : CircleAvatar(radius: 48, backgroundColor: Colors.transparent, backgroundImage: _profileImage != null ? FileImage(_profileImage!) as ImageProvider : _photoUrl != null ? NetworkImage(_photoUrl!) : null, child: _profileImage == null && _photoUrl == null ? const Icon(Icons.person, size: 42, color: Colors.white) : null)))),
        const SizedBox(height: 8),
        GestureDetector(onTap: _openPhotoOptions, child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5), decoration: BoxDecoration(color: Colors.black.withOpacity(0.55), borderRadius: BorderRadius.circular(20), border: Border.all(color: WerColors.gold.withOpacity(0.6))), child: Row(mainAxisSize: MainAxisSize.min, children: [const Text('💿', style: TextStyle(fontSize: 13)), const SizedBox(width: 4), Text('Edit', style: werBody(color: WerColors.gold, fontSize: 11, fontWeight: FontWeight.w600))]))),
      ]),
      const SizedBox(width: 14),
      Expanded(child: GestureDetector(onTap: _openEditProfile, child: Container(padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: Colors.black.withOpacity(0.45), borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white.withOpacity(0.2))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_displayName.isEmpty ? 'Loading...' : _displayName, style: werHeader(fontSize: 15, color: Colors.white)),
            if (_username.isNotEmpty) Text('@$_username', style: werBody(color: WerColors.gold, fontSize: 12, fontWeight: FontWeight.w500)),
            const SizedBox(height: 4),
            if (_bio.isNotEmpty) Text(_bio, style: werBody(color: Colors.white70, fontSize: 12), maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 4),
            Text(_email, style: werBody(color: Colors.white38, fontSize: 11), maxLines: 1, overflow: TextOverflow.ellipsis),
          ])),
          const SizedBox(width: 8),
          GestureDetector(onTap: _showQR, child: const Icon(Icons.qr_code_2_rounded, color: Colors.white70, size: 36)),
        ]),
      ))),
    ]);
  }

  // Following opens the real list; Followers has no list screen yet
  Widget _buildFollowRow(bool isDark) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
    _followStat('$_followingCount', 'Following', _openFollowing), Container(height: 24, width: 1, color: Colors.white24),
    _followStat('$_followersCount', 'Followers', null),
  ]);

  Widget _followStat(String count, String label, VoidCallback? onTap) => GestureDetector(onTap: onTap, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 24), child: Column(children: [if (count.isNotEmpty) Text(count, style: werHeader(fontSize: 16, color: WerColors.gold)), Text(label, style: werBody(color: Colors.white70, fontSize: 12))])));

  Widget _buildFollowingBubbles(bool isDark) {
    if (!_followingLoaded) return const SizedBox(height: 90);
    if (_followingArtists.isEmpty) {
      return Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text('Follow artists to see them here', style: werBody(color: Colors.white54, fontSize: 13)));
    }
    return SizedBox(height: 90, child: ListView.separated(scrollDirection: Axis.horizontal, itemCount: _followingArtists.length, separatorBuilder: (_, __) => const SizedBox(width: 12), itemBuilder: (_, i) {
      final a = _followingArtists[i]; final pUrl = a['photo_url'] as String?; final name = (a['display_name'] as String?) ?? 'Artist';
      return Column(children: [
        Container(width: 60, height: 60, decoration: BoxDecoration(shape: BoxShape.circle, gradient: const LinearGradient(colors: [WerColors.goldLight, WerColors.purple]), border: Border.all(color: WerColors.gold.withOpacity(0.4), width: 1.5), image: pUrl != null ? DecorationImage(image: NetworkImage(pUrl), fit: BoxFit.cover) : null), child: pUrl == null ? Center(child: Text(name.isNotEmpty ? name[0].toUpperCase() : 'W', style: werBody(color: Colors.black, fontWeight: FontWeight.w800, fontSize: 18))) : null),
        const SizedBox(height: 4),
        SizedBox(width: 60, child: Text(name.split(' ').first, style: werBody(color: Colors.white70, fontSize: 10), maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center)),
      ]);
    }));
  }

  // Accounts + settings (storage, privacy, blocked artists) + logout
  Widget _buildAccountCard(bool isDark) {
    final cardBg = isDark ? Colors.white.withOpacity(0.06) : Colors.black.withOpacity(0.04);
    final cardBorder = isDark ? Colors.white.withOpacity(0.1) : Colors.black.withOpacity(0.08);
    final divColor = isDark ? Colors.white.withOpacity(0.06) : Colors.black.withOpacity(0.06);
    final textColor = isDark ? Colors.white : Colors.black87;
    final subColor = isDark ? Colors.white54 : Colors.black45;
    final chevronColor = isDark ? Colors.white24 : Colors.black26;

    return Container(
      decoration: BoxDecoration(color: cardBg, borderRadius: BorderRadius.circular(24), border: Border.all(color: cardBorder)),
      child: Column(children: [
        const SizedBox(height: 12),
        Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Row(children: [Icon(Icons.people_outline, color: subColor, size: 18), const SizedBox(width: 10), Text('Accounts', style: werBody(color: textColor, fontSize: 14))]),
          GestureDetector(onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SignupScreen())).then((_) => _loadSavedAccounts()), child: Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5), decoration: BoxDecoration(color: WerColors.gold.withOpacity(0.1), borderRadius: BorderRadius.circular(20), border: Border.all(color: WerColors.gold.withOpacity(0.4))), child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.add_circle_outline, color: WerColors.gold, size: 13), const SizedBox(width: 4), Text('Add Account', style: werBody(color: WerColors.gold, fontSize: 11, fontWeight: FontWeight.w600))]))),
        ])),
        if (_savedAccounts.isEmpty)
          Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12), child: Text('No other accounts saved.', style: werBody(color: subColor, fontSize: 12)))
        else
          SizedBox(height: 120, child: FadeTransition(opacity: _switcherAnim, child: ListView.builder(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), physics: const BouncingScrollPhysics(), itemCount: _savedAccounts.length, itemBuilder: (_, i) {
            final account = _savedAccounts[i]; final isSwitching = _activeSwitchUid == account.uid;
            return Padding(padding: EdgeInsets.only(right: i < _savedAccounts.length - 1 ? 10 : 0), child: _SwitcherCard(account: account, isDark: isDark, isSwitching: isSwitching, onTap: _switchingUid ? null : () => _switchToAccount(account), onRemove: () async { await AccountStorage.remove(account.uid); _loadSavedAccounts(); }));
          }))),
        Divider(color: divColor, height: 1),
        ListTile(leading: Icon(Icons.cleaning_services_outlined, color: subColor, size: 20), title: Text('Storage & Cache', style: werBody(color: textColor, fontSize: 14)), trailing: Icon(Icons.chevron_right, color: chevronColor, size: 18), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const _StorageScreen()))),
        Divider(color: divColor, height: 1),
        ListTile(leading: Icon(Icons.privacy_tip_outlined, color: subColor, size: 20), title: Text('Privacy Policy', style: werBody(color: textColor, fontSize: 14)), trailing: Icon(Icons.chevron_right, color: chevronColor, size: 18), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const _PrivacyPolicyScreen()))),
        Divider(color: divColor, height: 1),
        ListTile(leading: Icon(Icons.block_outlined, color: subColor, size: 20), title: Text('Blocked Artists', style: werBody(color: textColor, fontSize: 14)), trailing: Icon(Icons.chevron_right, color: chevronColor, size: 18), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const _BlockedArtistsScreen()))),
        Divider(color: divColor, height: 1),
        ListTile(leading: const Icon(Icons.logout_outlined, color: Colors.redAccent, size: 20), title: Text('Logout', style: werBody(color: Colors.redAccent, fontSize: 14)), trailing: Icon(Icons.chevron_right, color: chevronColor, size: 18), onTap: _logOut),
        const SizedBox(height: 8),
      ]),
    );
  }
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
              );
            },
          );
        },
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// REMAINING WIDGETS — unchanged
// ─────────────────────────────────────────────────────────────
class _FullscreenAvatarView extends StatelessWidget {
  final File? file; final String? url;
  const _FullscreenAvatarView({this.file, this.url});
  @override
  Widget build(BuildContext context) => Scaffold(backgroundColor: Colors.black, body: GestureDetector(onTap: () => Navigator.pop(context), child: Center(child: Hero(tag: 'profile_avatar', child: file != null ? Image.file(file!, fit: BoxFit.contain) : url != null ? Image.network(url!, fit: BoxFit.contain, loadingBuilder: (_, child, p) { if (p == null) return child; return const CircularProgressIndicator(color: WerColors.gold); }, errorBuilder: (_, __, ___) => const Icon(Icons.person, color: Colors.white, size: 120)) : const Icon(Icons.person, color: Colors.white, size: 120)))));
}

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

class _AvatarPreviewDialog extends StatelessWidget {
  final File file;
  const _AvatarPreviewDialog({required this.file});
  @override
  Widget build(BuildContext context) => AlertDialog(backgroundColor: Theme.of(context).brightness == Brightness.dark ? WerColors.darkBg2 : Colors.grey[100], shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)), title: Text('Preview Photo', style: werHeader(fontSize: 16, color: WerColors.gold)), content: ClipOval(child: Image.file(file, width: 180, height: 180, fit: BoxFit.cover)), actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: Text('Retake', style: werBody(color: Colors.grey))), GestureDetector(onTap: () => Navigator.pop(context, true), child: Container(padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8), decoration: goldButtonDecoration(radius: 20), child: Text('Save', style: werBody(color: Colors.black, fontWeight: FontWeight.w700))))]);
}

class _QRSheet extends StatelessWidget {
  final String uid, name, username;
  const _QRSheet({required this.uid, required this.name, required this.username});
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(padding: const EdgeInsets.all(28), decoration: BoxDecoration(color: isDark ? WerColors.darkBg2 : Colors.grey[100]!, borderRadius: const BorderRadius.vertical(top: Radius.circular(28))), child: Column(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 40, height: 4, decoration: BoxDecoration(color: isDark ? Colors.white24 : Colors.black12, borderRadius: BorderRadius.circular(2))), const SizedBox(height: 20),
      Text('Scan to follow $name', style: werHeader(fontSize: 16, color: WerColors.gold)), const SizedBox(height: 20),
      Container(padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)), child: QrImageView(data: 'wer://profile/$uid?name=$name&username=$username', size: 180, version: QrVersions.auto)),
      const SizedBox(height: 14), Text('@$username', style: werBody(color: isDark ? Colors.white54 : Colors.black45, fontSize: 13)), const SizedBox(height: 16),
      GestureDetector(onTap: () { Clipboard.setData(ClipboardData(text: 'https://wer.app/profile/$uid')); Navigator.pop(context); ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Profile link copied'), behavior: SnackBarBehavior.floating)); }, child: Container(width: double.infinity, height: 46, decoration: BoxDecoration(color: isDark ? Colors.white.withOpacity(0.07) : Colors.black.withOpacity(0.06), borderRadius: BorderRadius.circular(30), border: Border.all(color: isDark ? Colors.white24 : Colors.black12)), child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.copy, color: isDark ? Colors.white : Colors.black87, size: 16), const SizedBox(width: 8), Text('Copy Profile Link', style: werBody(color: isDark ? Colors.white : Colors.black87, fontWeight: FontWeight.w600))]))),
      const SizedBox(height: 8),
    ]));
  }
}

class _EditProfileSheet extends StatefulWidget {
  final String displayName, username, bio;
  final Future<void> Function(String, String, String) onSave;
  const _EditProfileSheet({required this.displayName, required this.username, required this.bio, required this.onSave});
  @override State<_EditProfileSheet> createState() => _EditProfileSheetState();
}
class _EditProfileSheetState extends State<_EditProfileSheet> {
  late final TextEditingController _name, _username, _bio;
  bool _saving = false;
  @override void initState() { super.initState(); _name = TextEditingController(text: widget.displayName); _username = TextEditingController(text: widget.username); _bio = TextEditingController(text: widget.bio); }
  @override void dispose() { _name.dispose(); _username.dispose(); _bio.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? WerColors.darkBg2 : Colors.grey[100]!;
    final tc = isDark ? Colors.white : Colors.black87;
    final hc = isDark ? Colors.white38 : Colors.black38;
    final fc = isDark ? Colors.white.withOpacity(0.07) : Colors.black.withOpacity(0.05);
    return Padding(padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom), child: Container(padding: const EdgeInsets.all(20), decoration: BoxDecoration(color: bg, borderRadius: const BorderRadius.vertical(top: Radius.circular(28))), child: Column(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 40, height: 4, decoration: BoxDecoration(color: isDark ? Colors.white24 : Colors.black12, borderRadius: BorderRadius.circular(2))), const SizedBox(height: 16),
      Text('Edit Profile', style: werHeader(fontSize: 16, color: WerColors.gold)), const SizedBox(height: 16),
      _f('Display Name', _name, tc, hc, fc), const SizedBox(height: 10),
      _f('Username', _username, tc, hc, fc), const SizedBox(height: 10),
      _f('Bio', _bio, tc, hc, fc, maxLines: 3), const SizedBox(height: 16),
      GestureDetector(onTap: _saving ? null : () async { setState(() => _saving = true); await widget.onSave(_name.text, _username.text, _bio.text); if (mounted) Navigator.pop(context); }, child: Container(height: 50, width: double.infinity, decoration: goldButtonDecoration(radius: 30), child: Center(child: _saving ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2)) : Text('Save', style: werBody(color: Colors.black, fontWeight: FontWeight.w700, fontSize: 15))))),
      const SizedBox(height: 8),
    ])));
  }
  Widget _f(String hint, TextEditingController ctrl, Color tc, Color hc, Color fc, {int maxLines = 1}) => TextField(controller: ctrl, maxLines: maxLines, style: werBody(color: tc), decoration: InputDecoration(hintText: hint, hintStyle: werBody(color: hc), filled: true, fillColor: fc, border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none), focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: WerColors.gold.withOpacity(0.5)))));
}

class _SwitcherCard extends StatelessWidget {
  final SavedAccount account; final bool isDark; final bool isSwitching; final VoidCallback? onTap; final VoidCallback onRemove;
  const _SwitcherCard({required this.account, required this.isDark, required this.isSwitching, required this.onTap, required this.onRemove});
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    onLongPress: () { HapticFeedback.mediumImpact(); showModalBottomSheet(context: context, backgroundColor: Colors.transparent, builder: (_) => _RemoveAccountSheet(account: account, onRemove: onRemove)); },
    child: ClipRRect(borderRadius: BorderRadius.circular(18), child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14), child: AnimatedContainer(duration: const Duration(milliseconds: 200), width: 100, padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      decoration: BoxDecoration(color: Colors.white.withOpacity(isSwitching?0.12:(isDark?0.06:0.5)), borderRadius: BorderRadius.circular(18), border: Border.all(color: WerColors.gold.withOpacity(isSwitching?0.7:0.25), width: isSwitching?1.5:1), boxShadow: isSwitching?[BoxShadow(color: WerColors.gold.withOpacity(0.2), blurRadius: 16)]:[]),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Stack(alignment: Alignment.center, children: [
          Container(width: 46, height: 46, decoration: BoxDecoration(shape: BoxShape.circle, gradient: const LinearGradient(colors: [WerColors.goldLight, WerColors.purple]), border: Border.all(color: WerColors.gold.withOpacity(0.5), width: 1.5)),
            child: account.avatarUrl!=null?ClipOval(child: Image.network(account.avatarUrl!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => _initials(account.displayName))):_initials(account.displayName)),
          if (isSwitching) Container(width: 46, height: 46, decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withOpacity(0.45)), child: const Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: WerColors.gold, strokeWidth: 2)))),
        ]),
        const SizedBox(height: 7),
        Text(account.displayName.split(' ').first, style: werBody(fontSize: 11, fontWeight: FontWeight.w700, color: isDark?Colors.white:Colors.black87), maxLines: 1, overflow: TextOverflow.ellipsis),
        if (account.isArtist) const Text('🎤', style: TextStyle(fontSize: 9)),
      ])))),
  );
  Widget _initials(String name) => Center(child: Text(name.isNotEmpty?name[0].toUpperCase():'W', style: werBody(color: Colors.black, fontWeight: FontWeight.w800, fontSize: 18)));
}

class _RemoveAccountSheet extends StatelessWidget {
  final SavedAccount account; final VoidCallback onRemove;
  const _RemoveAccountSheet({required this.account, required this.onRemove});
  @override Widget build(BuildContext context) => ClipRRect(borderRadius: const BorderRadius.vertical(top: Radius.circular(28)), child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30), child: Container(padding: const EdgeInsets.fromLTRB(24,16,24,36), decoration: BoxDecoration(color: Colors.white.withOpacity(0.08), borderRadius: const BorderRadius.vertical(top: Radius.circular(28)), border: Border.all(color: Colors.white.withOpacity(0.12))), child: Column(mainAxisSize: MainAxisSize.min, children: [
    Container(width:40,height:4,decoration:BoxDecoration(color:Colors.white24,borderRadius:BorderRadius.circular(2))), const SizedBox(height:20),
    Text(account.displayName,style:werHeader(fontSize:16,color:WerColors.gold)), const SizedBox(height:4),
    Text(account.email,style:werBody(color:WerColors.beigeDim,fontSize:12)), const SizedBox(height:20),
    GestureDetector(onTap:(){Navigator.pop(context);onRemove();},child:Container(width:double.infinity,height:50,decoration:BoxDecoration(color:Colors.red.withOpacity(0.15),borderRadius:BorderRadius.circular(30),border:Border.all(color:Colors.red.withOpacity(0.4))),child:Center(child:Text('Remove from switcher',style:werBody(color:Colors.redAccent,fontWeight:FontWeight.w700,fontSize:14))))),
    const SizedBox(height:10),
    GestureDetector(onTap:()=>Navigator.pop(context),child:Container(width:double.infinity,height:46,decoration:BoxDecoration(color:Colors.white.withOpacity(0.07),borderRadius:BorderRadius.circular(30),border:Border.all(color:Colors.white.withOpacity(0.15))),child:Center(child:Text('Cancel',style:werBody(color:Colors.white70,fontWeight:FontWeight.w500,fontSize:14))))),
  ]))));
}

class _PasswordPromptSheet extends StatelessWidget {
  final SavedAccount account; final TextEditingController controller; final Function(String) onConfirm;
  const _PasswordPromptSheet({required this.account, required this.controller, required this.onConfirm});
  @override Widget build(BuildContext context) => ClipRRect(borderRadius: const BorderRadius.vertical(top: Radius.circular(28)), child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30), child: Container(padding: EdgeInsets.fromLTRB(24,16,24,MediaQuery.of(context).viewInsets.bottom+36), decoration: BoxDecoration(color: Colors.white.withOpacity(0.08), borderRadius: const BorderRadius.vertical(top: Radius.circular(28)), border: Border.all(color: Colors.white.withOpacity(0.12))), child: Column(mainAxisSize: MainAxisSize.min, children: [
    Container(width:40,height:4,decoration:BoxDecoration(color:Colors.white24,borderRadius:BorderRadius.circular(2))), const SizedBox(height:20),
    Text('Switch to ${account.displayName}',style:werHeader(fontSize:16,color:WerColors.gold)), const SizedBox(height:4),
    Text(account.email,style:werBody(color:WerColors.beigeDim,fontSize:12)), const SizedBox(height:20),
    TextField(controller:controller,obscureText:true,style:werBody(color:Colors.white),decoration:InputDecoration(hintText:'Enter password',hintStyle:werBody(color:Colors.white38),filled:true,fillColor:Colors.white.withOpacity(0.07),border:OutlineInputBorder(borderRadius:BorderRadius.circular(16),borderSide:BorderSide(color:WerColors.gold.withOpacity(0.3))),enabledBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(16),borderSide:BorderSide(color:WerColors.gold.withOpacity(0.3))),focusedBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(16),borderSide:const BorderSide(color:WerColors.gold)))),
    const SizedBox(height:16),
    GestureDetector(onTap:()=>onConfirm(controller.text),child:Container(width:double.infinity,height:50,decoration:goldButtonDecoration(radius:30),child:Center(child:Text('Switch Account',style:werBody(color:Colors.black,fontWeight:FontWeight.w700,fontSize:14))))),
    const SizedBox(height:10),
    GestureDetector(onTap:()=>Navigator.pop(context),child:Container(width:double.infinity,height:46,decoration:BoxDecoration(color:Colors.white.withOpacity(0.07),borderRadius:BorderRadius.circular(30),border:Border.all(color:Colors.white.withOpacity(0.15))),child:Center(child:Text('Cancel',style:werBody(color:Colors.white70,fontWeight:FontWeight.w500,fontSize:14))))),
  ]))));
}

// ─────────────────────────────────────────────────────────────
// STORAGE & CACHE
// ─────────────────────────────────────────────────────────────
class _StorageScreen extends StatefulWidget {
  const _StorageScreen();
  @override
  State<_StorageScreen> createState() => _StorageScreenState();
}

class _StorageScreenState extends State<_StorageScreen> {
  int _bytes = 0;
  bool _loading = true;
  bool _clearing = false;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  Future<void> _measure() async {
    int total = 0;
    try {
      final dir = await getTemporaryDirectory();
      if (await dir.exists()) {
        await for (final e in dir.list(recursive: true, followLinks: false)) {
          if (e is File) {
            try { total += await e.length(); } catch (_) {}
          }
        }
      }
    } catch (_) {}
    if (mounted) setState(() { _bytes = total; _loading = false; });
  }

  Future<void> _clear() async {
    HapticFeedback.mediumImpact();
    setState(() => _clearing = true);
    try {
      final dir = await getTemporaryDirectory();
      if (await dir.exists()) {
        await for (final e in dir.list(followLinks: false)) {
          try { await e.delete(recursive: true); } catch (_) {}
        }
      }
      imageCache.clear();
      imageCache.clearLiveImages();
    } catch (_) {}
    await _measure();
    if (!mounted) return;
    setState(() => _clearing = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: const Text('Cache cleared'),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ));
  }

  String _fmt(int b) {
    if (b < 1024) return '$b B';
    if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(1)} KB';
    return '${(b / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? Colors.black : Colors.white;
    final tc = isDark ? Colors.white : Colors.black87;
    final sc = isDark ? Colors.white54 : Colors.black45;
    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        title: Text('Storage & Cache', style: werHeader(fontSize: 16, color: WerColors.gold)),
        iconTheme: IconThemeData(color: tc),
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: isDark ? Colors.white.withOpacity(0.06) : Colors.black.withOpacity(0.04),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: WerColors.gold.withOpacity(0.25)),
            ),
            child: Column(children: [
              Text('Cache size', style: werBody(color: sc, fontSize: 13)),
              const SizedBox(height: 8),
              _loading
                  ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(color: WerColors.gold, strokeWidth: 2))
                  : Text(_fmt(_bytes), style: werHeader(fontSize: 30, color: WerColors.gold)),
              const SizedBox(height: 8),
              Text('Temporary images and files. Clearing is safe. Your account, songs and Roots are not touched.',
                  textAlign: TextAlign.center, style: werBody(color: sc, fontSize: 12)),
            ]),
          ),
          const SizedBox(height: 20),
          GestureDetector(
            onTap: _clearing ? null : _clear,
            child: Container(
              width: double.infinity,
              height: 50,
              decoration: goldButtonDecoration(radius: 30),
              child: Center(
                child: _clearing
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2))
                    : Text('Clear Cache', style: werBody(color: Colors.black, fontWeight: FontWeight.w700, fontSize: 15)),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// PRIVACY POLICY (draft: have it reviewed before public launch)
// ─────────────────────────────────────────────────────────────
class _PrivacyPolicyScreen extends StatelessWidget {
  const _PrivacyPolicyScreen();

  static const String _text = '''WER PRIVACY POLICY

1. WHAT WE COLLECT
Account details (email, name, username, photo, bio), content you upload (songs, covers, lyrics), your activity in the app (plays, follows, likes, comments, Roots transactions), and basic device information needed to run the app.

2. HOW WE USE IT
To run your account, stream and deliver music, personalise recommendations, process Roots, keep WER safe from abuse and fraud, and improve the app.

3. WHO SEES WHAT
Your name, username, photo, bio and uploaded music are public. Your email and private details are not shown to other users.

4. SERVICES WE USE
WER relies on trusted providers to operate, including Firebase (sign-in), Supabase (database) and Cloudflare (file storage and delivery). They process data only to provide these services.

5. WE DO NOT SELL YOUR DATA
We do not sell your personal information to third parties.

6. YOUR CHOICES
You can edit your profile, clear your cache, and log out at any time. You can ask us to delete your account and data by emailing us.

7. SECURITY
We take reasonable steps to protect your data, but no system is completely secure.

8. CHANGES
We may update this policy. Continued use of WER means you accept the updated version.

9. CONTACT
jostarsociety@gmail.com''';

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? Colors.black : Colors.white;
    final tc = isDark ? Colors.white : Colors.black87;
    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        title: Text('Privacy Policy', style: werHeader(fontSize: 16, color: WerColors.gold)),
        iconTheme: IconThemeData(color: tc),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        child: Text(_text, style: werBody(color: tc, fontSize: 13).copyWith(height: 1.7)),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// BLOCKED ARTISTS SCREEN
// ─────────────────────────────────────────────────────────────
class _BlockedArtistsScreen extends StatefulWidget {
  const _BlockedArtistsScreen();
  @override
  State<_BlockedArtistsScreen> createState() => _BlockedArtistsScreenState();
}

class _BlockedArtistsScreenState extends State<_BlockedArtistsScreen> {
  final _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _blocked = [];
  List<Map<String, dynamic>> _results = [];
  bool _loading = true;
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    _loadBlocked();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadBlocked() async {
    final list = await BlockService.getBlockedArtists();
    if (mounted) setState(() { _blocked = list; _loading = false; });
  }

  Future<void> _search(String q) async {
    if (q.trim().isEmpty) {
      setState(() => _results = []);
      return;
    }
    setState(() => _searching = true);
    final res = await UserService.searchUsers(q.trim());
    final me = FirebaseAuth.instance.currentUser?.uid;
    if (!mounted) return;
    setState(() {
      _results = res
          .where((u) =>
              u['is_artist'] == true &&
              u['id'] != me &&
              !BlockService.blockedIds.contains(u['id']))
          .toList();
      _searching = false;
    });
  }

  void _snack(String msg) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ));

  Future<void> _block(Map<String, dynamic> a) async {
    HapticFeedback.mediumImpact();
    await BlockService.block(a['id'] as String);
    _searchCtrl.clear();
    setState(() => _results = []);
    await _loadBlocked();
    _snack('${a['display_name'] ?? 'Artist'} blocked');
  }

  Future<void> _unblock(Map<String, dynamic> a) async {
    HapticFeedback.lightImpact();
    await BlockService.unblock(a['id'] as String);
    await _loadBlocked();
    _snack('${a['display_name'] ?? 'Artist'} unblocked');
  }

  Widget _tile(Map<String, dynamic> a, String label, VoidCallback onTap,
      Color tc, Color sc, {bool danger = false}) {
    final name = (a['display_name'] as String?) ?? 'Artist';
    final photo = a['photo_url'] as String?;
    final color = danger ? Colors.redAccent : WerColors.gold;
    return ListTile(
      leading: Container(
        width: 46, height: 46,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const LinearGradient(colors: [WerColors.goldLight, WerColors.purple]),
          image: photo != null ? DecorationImage(image: NetworkImage(photo), fit: BoxFit.cover) : null,
        ),
        child: photo == null
            ? Center(child: Text(name.isNotEmpty ? name[0].toUpperCase() : 'W',
                style: werBody(color: Colors.black, fontWeight: FontWeight.w800, fontSize: 16)))
            : null,
      ),
      title: Text(name, style: werBody(color: tc, fontWeight: FontWeight.w600)),
      subtitle: Text('Artist', style: werBody(color: sc, fontSize: 12)),
      trailing: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: color.withOpacity(0.1),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: color.withOpacity(0.5)),
          ),
          child: Text(label, style: werBody(color: color, fontSize: 12, fontWeight: FontWeight.w700)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? Colors.black : Colors.white;
    final tc = isDark ? Colors.white : Colors.black87;
    final sc = isDark ? Colors.white54 : Colors.black45;
    final searchingMode = _searchCtrl.text.trim().isNotEmpty;

    Widget body;
    if (searchingMode) {
      body = _searching
          ? const Center(child: CircularProgressIndicator(color: WerColors.gold, strokeWidth: 2))
          : _results.isEmpty
              ? Center(child: Text('No artists found', style: werBody(color: sc)))
              : ListView(children: _results.map((a) => _tile(a, 'Block', () => _block(a), tc, sc, danger: true)).toList());
    } else if (_loading) {
      body = const Center(child: CircularProgressIndicator(color: WerColors.gold, strokeWidth: 2));
    } else if (_blocked.isEmpty) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text("You haven't blocked any artists.\nSearch above to block one.",
              textAlign: TextAlign.center, style: werBody(color: sc, fontSize: 13)),
        ),
      );
    } else {
      body = ListView(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
          child: Text('Blocked (${_blocked.length})', style: werBody(color: sc, fontSize: 12, fontWeight: FontWeight.w600)),
        ),
        ..._blocked.map((a) => _tile(a, 'Unblock', () => _unblock(a), tc, sc)),
      ]);
    }

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        title: Text('Blocked Artists', style: werHeader(fontSize: 16, color: WerColors.gold)),
        iconTheme: IconThemeData(color: tc),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: TextField(
            controller: _searchCtrl,
            onChanged: _search,
            style: werBody(color: tc),
            cursorColor: WerColors.gold,
            decoration: InputDecoration(
              hintText: 'Search an artist to block...',
              hintStyle: werBody(color: sc),
              prefixIcon: const Icon(Icons.search_rounded, color: WerColors.gold),
              filled: true,
              fillColor: isDark ? Colors.white.withOpacity(0.07) : Colors.black.withOpacity(0.05),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
              focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: WerColors.gold.withOpacity(0.5))),
            ),
          ),
        ),
        Expanded(child: body),
      ]),
    );
  }
}