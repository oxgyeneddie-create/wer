import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:ui';
import 'dart:typed_data';
import 'package:shimmer/shimmer.dart';
import 'package:audio_service/audio_service.dart';
import 'package:permission_handler/permission_handler.dart';
import 'music_player_screen.dart';
import 'theme.dart';
import 'globals.dart';
import 'app_role.dart';
import 'favorites_service.dart';
import 'library_register_screen.dart';
import 'song_card.dart';
import 'profile_screen.dart' show SongsListBody, loadLikedSongs, loadPlayHistory;
import 'home_screen.dart' show werHeader, werBody;

// ─────────────────────────────────────────────────────────────
// SONG ITEM MODEL — local device songs
// ─────────────────────────────────────────────────────────────
class SongItem {
  final String path; // content URI — playback
  final String data; // file path — album art lookup
  final String title;
  final String artist;
  final String album;
  final String duration;
  const SongItem({
    required this.path,
    required this.data,
    required this.title,
    required this.artist,
    required this.album,
    this.duration = '0',
  });
}

// ─────────────────────────────────────────────────────────────
// LIBRARY SCREEN
// Three sections: My Phone (songs on the device), Favourites,
// and Offline (songs bought with Roots, later). Song cards sit
// two per row and are grouped by month.
// ─────────────────────────────────────────────────────────────
enum _LibTab { phone, favourites, offline, liked, history }

const Color _sub = Color(0xFFA39E94);

class MusicScreen extends StatefulWidget {
  const MusicScreen({super.key});
  @override
  State<MusicScreen> createState() => _MusicScreenState();
}

class _MusicScreenState extends State<MusicScreen>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  static const _platform = MethodChannel('com.example.wer/media');

  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  _LibTab _tab = _LibTab.favourites;

  // Device songs (load only when My Phone is tapped)
  List<SongItem> _localSongs = [];
  bool _loadingLocal = false;
  bool _localLoaded = false;
  bool _needsPermission = false;

  // Songs bought with Roots for offline play. Nothing yet: Roots are not
  // live. When they are, fill this list with rows that have a `bought_at`
  // date and they are grouped by month automatically.
  final List<Map<String, dynamic>> _boughtSongs = [];

  @override
  void initState() {
    super.initState();
    FavoritesService.load().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // ── Tabs ─────────────────────────────────────────────────
  Future<void> _selectTab(_LibTab t) async {
    HapticFeedback.selectionClick();
    setState(() => _tab = t);
    if (t == _LibTab.phone && !_localLoaded && !_loadingLocal) {
      await _loadLocalSongs();
    }
  }

  // ── Device songs ─────────────────────────────────────────
  Future<bool> _ensureAudioPermission() async {
    try {
      var s = await Permission.audio.status;
      if (s.isGranted) return true;
      s = await Permission.audio.request();
      if (s.isGranted) return true;
      var st = await Permission.storage.status;
      if (st.isGranted) return true;
      st = await Permission.storage.request();
      return st.isGranted;
    } catch (_) {
      return false;
    }
  }

  Future<void> _loadLocalSongs() async {
    setState(() {
      _loadingLocal = true;
      _needsPermission = false;
    });
    final ok = await _ensureAudioPermission();
    if (!ok) {
      if (mounted) {
        setState(() {
          _loadingLocal = false;
          _needsPermission = true;
        });
      }
      return;
    }
    try {
      final List<dynamic> result = await _platform.invokeMethod('getAllSongs');
      final songs = result
          .map((s) => SongItem(
                path: s['path'] ?? '',
                data: s['data'] ?? '',
                title: s['title'] ?? 'Unknown',
                artist: s['artist'] ?? 'Unknown Artist',
                album: s['album'] ?? '',
                duration: s['duration'] ?? '0',
              ))
          .toList();
      if (!mounted) return;
      setState(() {
        _localSongs = songs;
        _loadingLocal = false;
        _localLoaded = true;
      });
      _loadAlbumArtsInBackground(songs);
    } catch (_) {
      if (mounted) {
        setState(() {
          _loadingLocal = false;
          _localLoaded = true;
        });
      }
    }
  }

  Future<void> _loadAlbumArtsInBackground(List<SongItem> songs) async {
    var n = 0;
    for (final song in songs.take(80)) {
      if (!mounted) return;
      if (!globalAlbumArts.containsKey(song.path)) {
        try {
          final artBytes = await _platform
              .invokeMethod('getAlbumArt', {'path': song.data}) as Uint8List?;
          globalAlbumArts[song.path] = artBytes;
        } catch (_) {
          globalAlbumArts[song.path] = null;
        }
        n++;
        if (n % 8 == 0 && mounted) setState(() {});
        await Future.delayed(const Duration(milliseconds: 30));
      }
    }
    if (mounted) setState(() {});
  }

  Future<Uint8List?> _ensureAlbumArt(SongItem song) async {
    if (globalAlbumArts.containsKey(song.path)) {
      return globalAlbumArts[song.path];
    }
    try {
      final artBytes = await _platform
          .invokeMethod('getAlbumArt', {'path': song.data}) as Uint8List?;
      globalAlbumArts[song.path] = artBytes;
      return artBytes;
    } catch (_) {
      globalAlbumArts[song.path] = null;
      return null;
    }
  }

  // ── Play a device song ───────────────────────────────────
  Future<void> _playSong(SongItem song, int index, List<SongItem> list) async {
    HapticFeedback.mediumImpact();
    await _ensureAlbumArt(song);
    final queue = list
        .map((s) => MediaItem(
              id: s.path,
              title: s.title,
              artist: s.artist,
              album: s.album,
              artUri: globalAlbumArts[s.path] != null
                  ? Uri.dataFromBytes(globalAlbumArts[s.path]!,
                      mimeType: 'image/jpeg')
                  : null,
            ))
        .toList();
    await audioHandler.updateQueue(queue);
    await audioHandler.skipToQueueItem(index);
    await audioHandler.play();
    if (mounted) {
      Navigator.push(
          context,
          PageRouteBuilder(
            pageBuilder: (_, a, __) => MusicPlayerScreen(
              songPath: song.path,
              songTitle: song.title,
              songArtist: song.artist,
            ),
            transitionsBuilder: (_, anim, __, child) => SlideTransition(
              position: Tween<Offset>(
                      begin: const Offset(0, 1), end: Offset.zero)
                  .animate(CurvedAnimation(
                      parent: anim, curve: Curves.easeOutCubic)),
              child: child,
            ),
          ));
    }
  }

  // ── Month grouping ───────────────────────────────────────
  static const _months = [
    'January', 'February', 'March', 'April', 'May', 'June', 'July',
    'August', 'September', 'October', 'November', 'December'
  ];

  /// "December 2026", or "Earlier" when there is no date.
  String _monthLabel(String? iso) {
    final d = iso == null ? null : DateTime.tryParse(iso);
    if (d == null) return 'Earlier';
    return '${_months[d.month - 1]} ${d.year}';
  }

  /// Groups rows by month, newest month first. Rows keep their order inside
  /// a month. `dateKey` is the field holding an ISO date.
  List<MapEntry<String, List<Map<String, dynamic>>>> _groupByMonth(
      List<Map<String, dynamic>> rows, String dateKey) {
    final sorted = [...rows];
    sorted.sort((a, b) {
      final da = DateTime.tryParse((a[dateKey] ?? '').toString());
      final db = DateTime.tryParse((b[dateKey] ?? '').toString());
      if (da == null && db == null) return 0;
      if (da == null) return 1;
      if (db == null) return -1;
      return db.compareTo(da);
    });
    final map = <String, List<Map<String, dynamic>>>{};
    for (final r in sorted) {
      map.putIfAbsent(_monthLabel(r[dateKey]?.toString()), () => []).add(r);
    }
    return map.entries.toList();
  }

  // ── Small widgets ────────────────────────────────────────
  Widget _openStudioRow() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () async {
          HapticFeedback.mediumImpact();
          final created = await Navigator.push<bool>(
              context,
              MaterialPageRoute(
                  builder: (_) => const LibraryRegisterScreen()));
          if (created == true) await refreshArtistRole();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: WerColors.charcoalRaised,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: WerColors.gold.withOpacity(0.35)),
          ),
          child: Row(children: [
            const Icon(Icons.mic_rounded, color: WerColors.gold, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child:
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Open a Studio',
                    style: werBody(
                        color: WerColors.warmWhite,
                        fontWeight: FontWeight.w700,
                        fontSize: 14)),
                Text('Upload and share your own music',
                    style: werBody(
                        color: WerColors.warmWhite.withOpacity(0.6),
                        fontSize: 12)),
              ]),
            ),
            const Icon(Icons.chevron_right_rounded,
                color: Colors.white38, size: 20),
          ]),
        ),
      ),
    );
  }

  Widget _chip(String label, _LibTab t, {int? count}) {
    final selected = _tab == t;
    return GestureDetector(
      onTap: () => _selectTab(t),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? WerColors.warmWhite : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
              color: selected ? WerColors.warmWhite : Colors.white24),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(label,
              style: werBody(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: selected ? WerColors.charcoal : WerColors.warmWhite)),
          if (count != null && count > 0) ...[
            const SizedBox(width: 6),
            Text('$count',
                style: werBody(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: selected ? WerColors.charcoal : _sub)),
          ],
        ]),
      ),
    );
  }

  Widget _message(IconData icon, String title, String body,
      {List<Widget> actions = const []}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 46, color: Colors.white24),
          const SizedBox(height: 14),
          Text(title,
              textAlign: TextAlign.center,
              style: werHeader(fontSize: 16, color: WerColors.warmWhite)),
          const SizedBox(height: 6),
          Text(body,
              textAlign: TextAlign.center,
              style: werBody(fontSize: 13, color: _sub)),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 16),
            Wrap(spacing: 10, runSpacing: 8, children: actions),
          ],
        ]),
      ),
    );
  }

  Widget _pillButton(String label, VoidCallback onTap, {bool filled = true}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        decoration: BoxDecoration(
          color: filled ? WerColors.warmWhite : Colors.transparent,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
              color: filled ? WerColors.warmWhite : Colors.white30),
        ),
        child: Text(label,
            style: werBody(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: filled ? WerColors.charcoal : WerColors.warmWhite)),
      ),
    );
  }

  Widget _skeletonGrid() {
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 160),
      gridDelegate: _gridDelegate,
      itemCount: 6,
      itemBuilder: (_, __) => Shimmer.fromColors(
        baseColor: Colors.white.withOpacity(0.06),
        highlightColor: Colors.white.withOpacity(0.14),
        child: Container(
            decoration: BoxDecoration(
                color: Colors.white, borderRadius: BorderRadius.circular(18))),
      ),
    );
  }

  static const SliverGridDelegate _gridDelegate =
      SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: 2,
    mainAxisSpacing: 12,
    crossAxisSpacing: 12,
    childAspectRatio: 0.92,
  );

  Widget _monthHeader(String label) => SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
          child: Text(label,
              style: werBody(
                  fontSize: 12.5, color: _sub, fontWeight: FontWeight.w600)),
        ),
      );

  Widget _cardsSliver(int count, Widget Function(int) builder) => SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverGrid(
          gridDelegate: _gridDelegate,
          delegate: SliverChildBuilderDelegate(
              (_, i) => builder(i),
              childCount: count),
        ),
      );

  // ── Section: My Phone ────────────────────────────────────
  Widget _phoneSection(String? playingId) {
    if (_loadingLocal) return _skeletonGrid();
    if (_needsPermission) {
      return _message(Icons.lock_outline_rounded, 'Allow access to your music',
          'WeR needs permission to see the songs on your phone.',
          actions: [
            _pillButton('Allow', _loadLocalSongs),
            _pillButton('Open settings', () => openAppSettings(),
                filled: false),
          ]);
    }
    final list = _query.isEmpty
        ? _localSongs
        : _localSongs
            .where((s) =>
                s.title.toLowerCase().contains(_query) ||
                s.artist.toLowerCase().contains(_query) ||
                s.album.toLowerCase().contains(_query))
            .toList();
    if (list.isEmpty) {
      return _message(
          Icons.folder_open_rounded,
          _query.isEmpty ? 'No songs found' : 'No match',
          _query.isEmpty
              ? 'Add music to your phone and pull down to refresh.'
              : 'Try another name.',
          actions: _query.isEmpty
              ? [_pillButton('Refresh', _loadLocalSongs, filled: false)]
              : const []);
    }
    return RefreshIndicator(
      onRefresh: _loadLocalSongs,
      color: WerColors.gold,
      backgroundColor: WerColors.charcoalRaised,
      child: ValueListenableBuilder<Set<String>>(
        valueListenable: FavoritesService.ids,
        builder: (_, favs, __) => CustomScrollView(
          physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics()),
          slivers: [
            const SliverToBoxAdapter(child: SizedBox(height: 8)),
            _cardsSliver(list.length, (i) {
              final s = list[i];
              return WerSongCard(
                title: s.title,
                artist: s.artist,
                imageBytes: globalAlbumArts[s.path],
                pillText: _fmt(s.duration),
                pillIcon: Icons.access_time_rounded,
                playing: playingId == s.path,
                saved: favs.contains(s.path),
                onTap: () => _playSong(s, i, list),
                onSave: () => FavoritesService.toggle(MediaItem(
                  id: s.path,
                  title: s.title,
                  artist: s.artist,
                )),
              );
            }),
            const SliverToBoxAdapter(child: SizedBox(height: 160)),
          ],
        ),
      ),
    );
  }

  String _fmt(String ms) {
    try {
      final d = Duration(milliseconds: int.parse(ms));
      final m = d.inMinutes.toString();
      final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
      return '$m:$s';
    } catch (_) {
      return '--:--';
    }
  }

  // ── Section: Favourites ──────────────────────────────────
  Widget _favouritesSection(String? playingId) {
    return ValueListenableBuilder<Set<String>>(
      valueListenable: FavoritesService.ids,
      builder: (_, __, ___) {
        final all = FavoritesService.mediaItems;
        final rows = FavoritesService.songs;
        var songs = rows;
        if (_query.isNotEmpty) {
          songs = rows
              .where((s) =>
                  (s['title'] ?? '').toString().toLowerCase().contains(_query) ||
                  (s['artist'] ?? '').toString().toLowerCase().contains(_query))
              .toList();
        }
        if (songs.isEmpty) {
          return _message(
              Icons.bookmark_border_rounded,
              _query.isEmpty ? 'No favourites yet' : 'No match',
              _query.isEmpty
                  ? 'Tap the bookmark on a song to keep it here.'
                  : 'Try another name.');
        }
        final groups = _groupByMonth(songs, 'savedAt');
        return CustomScrollView(
          physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics()),
          slivers: [
            for (final g in groups) ...[
              _monthHeader(g.key),
              _cardsSliver(g.value.length, (i) {
                final s = g.value[i];
                final id = s['id'].toString();
                final cover = (s['artUri'] ?? '').toString();
                return WerSongCard(
                  title: (s['title'] ?? 'Unknown').toString(),
                  artist: (s['artist'] ?? '').toString(),
                  imageUrl: cover.startsWith('http') ? cover : null,
                  pillText: 'Saved',
                  pillIcon: Icons.bookmark_rounded,
                  playing: playingId == id,
                  saved: true,
                  onTap: () {
                    final idx = all.indexWhere((m) => m.id == id);
                    if (idx >= 0) {
                      HapticFeedback.selectionClick();
                      audioHandler.playFromList(all, idx);
                    }
                  },
                  onSave: () {
                    final idx = all.indexWhere((m) => m.id == id);
                    if (idx >= 0) FavoritesService.toggle(all[idx]);
                  },
                );
              }),
            ],
            const SliverToBoxAdapter(child: SizedBox(height: 160)),
          ],
        );
      },
    );
  }

  // ── Section: Offline (bought with Roots) ─────────────────
  Widget _offlineSection(String? playingId) {
    final rows = _query.isEmpty
        ? _boughtSongs
        : _boughtSongs
            .where((s) =>
                (s['title'] ?? '').toString().toLowerCase().contains(_query) ||
                (s['artist'] ?? '').toString().toLowerCase().contains(_query))
            .toList();
    if (rows.isEmpty) {
      return _message(
          Icons.download_for_offline_outlined,
          'No offline songs yet',
          'Songs you buy with Roots to play offline will show here, grouped by the month you bought them.');
    }
    final groups = _groupByMonth(rows, 'bought_at');
    return CustomScrollView(
      physics:
          const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      slivers: [
        for (final g in groups) ...[
          _monthHeader(g.key),
          _cardsSliver(g.value.length, (i) {
            final s = g.value[i];
            final plays = ((s['plays'] ?? 0) as num);
            return WerSongCard(
              title: (s['title'] ?? 'Unknown').toString(),
              artist: (s['artist'] ?? '').toString(),
              imageUrl: s['cover_url']?.toString(),
              pillText: '${formatPlays(plays)} plays',
              playing: playingId == s['url']?.toString(),
              onTap: () {},
            );
          }),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 160)),
      ],
    );
  }

  // ── Build ────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Column(children: [
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Library',
                    style: werHeader(fontSize: 22, color: WerColors.gold)),
                StreamBuilder<MediaItem?>(
                  stream: audioHandler.mediaItem,
                  builder: (context, snap) {
                    if (snap.data == null) return const SizedBox.shrink();
                    return ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: WerColors.gold.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                                color: WerColors.gold.withOpacity(0.4)),
                          ),
                          child: Row(children: [
                            _MiniWaveform(),
                            const SizedBox(width: 6),
                            Text('Playing',
                                style: werBody(
                                    color: WerColors.gold,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700)),
                          ]),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),

          // Open a Studio (listeners only)
          ValueListenableBuilder<bool>(
            valueListenable: isArtistNotifier,
            builder: (_, isArtist, __) =>
                isArtist ? const SizedBox.shrink() : _openStudioRow(),
          ),

          // Search
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: TextField(
              controller: _searchController,
              onChanged: (v) => setState(() => _query = v.toLowerCase()),
              style: werBody(color: WerColors.warmWhite),
              decoration: InputDecoration(
                hintText: 'Search songs, artists...',
                hintStyle: werBody(color: Colors.white38, fontSize: 14),
                prefixIcon: const Icon(Icons.search_rounded,
                    color: WerColors.gold, size: 20),
                suffixIcon: _query.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close,
                            color: Colors.white54, size: 18),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _query = '');
                        })
                    : null,
                filled: true,
                fillColor: Colors.white.withOpacity(0.06),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(30),
                    borderSide: BorderSide.none),
              ),
            ),
          ),

          // My Phone | Favourites | Offline
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                _chip('My Phone', _LibTab.phone,
                    count: _localLoaded ? _localSongs.length : null),
                _chip('Favourites', _LibTab.favourites,
                    count: FavoritesService.ids.value.length),
                _chip('Offline', _LibTab.offline,
                    count: _boughtSongs.length),
                _chip('Liked', _LibTab.liked),
                _chip('History', _LibTab.history),
              ]),
            ),
          ),

          // Content
          Expanded(
            child: StreamBuilder<MediaItem?>(
              stream: audioHandler.mediaItem,
              builder: (context, snap) {
                final playingId = snap.data?.id;
                switch (_tab) {
                  case _LibTab.phone:
                    return _phoneSection(playingId);
                  case _LibTab.favourites:
                    return _favouritesSection(playingId);
                  case _LibTab.offline:
                    return _offlineSection(playingId);
                  case _LibTab.liked:
                    return SongsListBody(
                        key: const ValueKey('lib-liked'),
                        emptyText: 'Songs you like will show here',
                        loader: loadLikedSongs);
                  case _LibTab.history:
                    return SongsListBody(
                        key: const ValueKey('lib-history'),
                        emptyText: 'Songs you play will show here',
                        loader: loadPlayHistory);
                }
              },
            ),
          ),
        ]),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// MINI WAVEFORM
// ─────────────────────────────────────────────────────────────
class _MiniWaveform extends StatefulWidget {
  @override
  State<_MiniWaveform> createState() => _MiniWaveformState();
}

class _MiniWaveformState extends State<_MiniWaveform>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 800))
      ..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) => Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: List.generate(4, (i) {
          final heights = [6.0, 10.0, 8.0, 12.0];
          final h = heights[i] * (0.4 + ((_ctrl.value + i * 0.25) % 1.0) * 0.6);
          return Container(
              width: 3,
              height: h,
              margin: const EdgeInsets.symmetric(horizontal: 1),
              decoration: BoxDecoration(
                  color: WerColors.gold,
                  borderRadius: BorderRadius.circular(2)));
        }),
      ),
    );
  }
}