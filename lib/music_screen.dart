import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:ui';
import 'dart:typed_data';
import 'package:shimmer/shimmer.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:audio_service/audio_service.dart';
import 'music_player_screen.dart';
import 'theme.dart';
import 'globals.dart';
import 'supabase_service.dart';
import 'app_role.dart';
import 'library_register_screen.dart';

// ─────────────────────────────────────────────────────────────
// SONG ITEM MODEL — local device songs
// ─────────────────────────────────────────────────────────────
class SongItem {
  final String path;   // content URI — playback
  final String data;   // file path — album art lookup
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
// MUSIC SCREEN
// ─────────────────────────────────────────────────────────────
class MusicScreen extends StatefulWidget {
  const MusicScreen({super.key});
  @override
  State<MusicScreen> createState() => _MusicScreenState();
}

class _MusicScreenState extends State<MusicScreen>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String? _selectedGenre;

  // Local songs
  List<SongItem> _localSongs = [];
  List<SongItem> _filteredLocal = [];
  bool _loadingLocal = true;
  static const _platform = MethodChannel('com.example.wer/media');

  // Streamed songs from Supabase
  List<Map<String, dynamic>> _streamedSongs = [];
  bool _loadingStreamed = true;

  // Downloaded songs (offline, encrypted)
  final List<Map<String, dynamic>> _downloadedSongs = [];

  // Genres
  final List<String> _genres = [
    'All', 'Afrobeats', 'Bongo Flava', 'Dancehall',
    'Gospel', 'Hip Hop', 'R&B', 'Reggae', 'Afropop',
    'Traditional', 'Amapiano',
  ];

  @override
  void initState() {
    super.initState();
    _loadLocalSongs();
    _loadStreamedSongs();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // ── Load streamed songs from Supabase ─────────────────────
  Future<void> _loadStreamedSongs() async {
    setState(() => _loadingStreamed = true);
    try {
      final songs = await SongService.getTrending(limit: 100);
      if (mounted) {
        setState(() {
          _streamedSongs = songs;
          _loadingStreamed = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _loadingStreamed = false);
    }
  }

  // ── Load local songs ──────────────────────────────────────
  Future<void> _loadLocalSongs() async {
    setState(() => _loadingLocal = true);
    try {
      final List<dynamic> result = await _platform.invokeMethod('getAllSongs');
      final songs = result.map((s) => SongItem(
        path: s['path'] ?? '',
        data: s['data'] ?? '',
        title: s['title'] ?? 'Unknown',
        artist: s['artist'] ?? 'Unknown Artist',
        album: s['album'] ?? '',
        duration: s['duration'] ?? '0',
      )).toList();
      setState(() {
        _localSongs = songs;
        _filteredLocal = songs;
        _loadingLocal = false;
      });
      _loadAlbumArtsInBackground(songs);
    } catch (e) {
      setState(() => _loadingLocal = false);
    }
  }

  Future<void> _loadAlbumArtsInBackground(List<SongItem> songs) async {
    for (final song in songs.take(30)) {
      if (!mounted) return;
      if (!globalAlbumArts.containsKey(song.path)) {
        try {
          final artBytes = await _platform.invokeMethod(
            'getAlbumArt', {'path': song.data},
          ) as Uint8List?;
          globalAlbumArts[song.path] = artBytes;
        } catch (_) {
          globalAlbumArts[song.path] = null;
        }
        await Future.delayed(const Duration(milliseconds: 50));
      }
    }
    if (mounted) setState(() {});
  }

  Future<Uint8List?> _ensureAlbumArt(SongItem song) async {
    if (globalAlbumArts.containsKey(song.path)) return globalAlbumArts[song.path];
    try {
      final artBytes = await _platform.invokeMethod(
        'getAlbumArt', {'path': song.data},
      ) as Uint8List?;
      globalAlbumArts[song.path] = artBytes;
      return artBytes;
    } catch (_) {
      globalAlbumArts[song.path] = null;
      return null;
    }
  }

  void _onSearch(String query) {
    setState(() {
      _searchQuery = query.toLowerCase();
      _filteredLocal = _localSongs.where((s) =>
          s.title.toLowerCase().contains(_searchQuery) ||
          s.artist.toLowerCase().contains(_searchQuery) ||
          s.album.toLowerCase().contains(_searchQuery)).toList();
    });
  }

  List<Map<String, dynamic>> get _filteredStreamed {
    return _streamedSongs.where((song) {
      final matchesSearch = _searchQuery.isEmpty ||
          (song['title'] ?? '').toLowerCase().contains(_searchQuery) ||
          (song['artist'] ?? '').toLowerCase().contains(_searchQuery);
      final matchesGenre = _selectedGenre == null ||
          _selectedGenre == 'All' ||
          song['genre'] == _selectedGenre;
      return matchesSearch && matchesGenre;
    }).toList();
  }

  // ── Play local song ───────────────────────────────────────
  Future<void> _playSong(SongItem song, int index, List<SongItem> list) async {
    HapticFeedback.mediumImpact();
    await _ensureAlbumArt(song);
    final queue = list.map((s) => MediaItem(
      id: s.path,
      title: s.title,
      artist: s.artist,
      album: s.album,
      artUri: globalAlbumArts[s.path] != null
          ? Uri.dataFromBytes(globalAlbumArts[s.path]!, mimeType: 'image/jpeg')
          : null,
    )).toList();
    await audioHandler.updateQueue(queue);
    await audioHandler.skipToQueueItem(index);
    await audioHandler.play();
    if (mounted) {
      Navigator.push(context, PageRouteBuilder(
        pageBuilder: (_, a, __) => MusicPlayerScreen(
          songPath: song.path,
          songTitle: song.title,
          songArtist: song.artist,
        ),
        transitionsBuilder: (_, anim, __, child) => SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, 1), end: Offset.zero)
              .animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
          child: child,
        ),
      ));
    }
  }

  // ── Play streamed song ────────────────────────────────────
  Future<void> _playStreamedSong(Map<String, dynamic> song) async {
    HapticFeedback.mediumImpact();
    final url = song['url'] as String?;
    if (url == null || url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: const Text('No audio available for this song'),
        backgroundColor: Colors.red.withOpacity(0.8),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ));
      return;
    }
    final mediaItem = MediaItem(
      id: url,
      title: song['title'] ?? 'Unknown',
      artist: song['artist'] ?? 'Unknown Artist',
      artUri: song['cover_url'] != null ? Uri.parse(song['cover_url']) : null,
    );
    await audioHandler.updateQueue([mediaItem]);
    await audioHandler.skipToQueueItem(0);
    await audioHandler.play();
    // Record play for analytics
    if (song['id'] != null) {
      PlayEventService.recordPlay(songId: song['id'], genre: song['genre']);
    }
    if (mounted) {
      Navigator.push(context, PageRouteBuilder(
        pageBuilder: (_, a, __) => MusicPlayerScreen(
          songPath: url,
          songTitle: song['title'] ?? 'Unknown',
          songArtist: song['artist'] ?? 'Unknown Artist',
        ),
        transitionsBuilder: (_, anim, __, child) => SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, 1), end: Offset.zero)
              .animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
          child: child,
        ),
      ));
    }
  }

  void _openLocalFolder() {
    HapticFeedback.mediumImpact();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _LocalSongsSheet(
        songs: _filteredLocal,
        loading: _loadingLocal,
        onPlay: _playSong,
        onRefresh: _loadLocalSongs,
        onSearch: _onSearch,
        searchQuery: _searchQuery,
        searchController: _searchController,
      ),
    );
  }

  Widget _sheetHandle() => Center(child: Container(
    width: 38, height: 4,
    decoration: BoxDecoration(
        color: Colors.grey.withOpacity(0.35),
        borderRadius: BorderRadius.circular(2)),
  ));

  // ── Tip sheet ─────────────────────────────────────────────
  void _showTipSheet(BuildContext context, Map<String, dynamic> song, bool isDark) {
    final tipOptions = [5, 10, 20, 50, 100];
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
          child: Container(
            decoration: BoxDecoration(
              color: isDark ? WerColors.darkBg2.withOpacity(0.97) : Colors.white.withOpacity(0.97),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            ),
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 36),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              _sheetHandle(),
              const SizedBox(height: 16),
              Text('Tip the Artist 🎵',
                  style: GoogleFonts.manrope(fontSize: 16, fontWeight: FontWeight.w700, color: WerColors.gold)),
              const SizedBox(height: 6),
              Text('80% goes to ${song['artist'] ?? 'the artist'}',
                  style: TextStyle(fontSize: 12, color: isDark ? WerColors.darkTextSub : WerColors.lightTextSub)),
              const SizedBox(height: 20),
              Wrap(
                spacing: 10, runSpacing: 10, alignment: WrapAlignment.center,
                children: tipOptions.map((amount) => GestureDetector(
                  onTap: () {
                    Navigator.pop(context);
                    // TODO: wallet deduction + artist credit
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text('Tipped $amount Roots to ${song['artist']}! 🎉'),
                      backgroundColor: WerColors.purple,
                      behavior: SnackBarBehavior.floating,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ));
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                    decoration: goldButtonDecoration(radius: 20),
                    child: Column(children: [
                      Text('$amount', style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w800, fontSize: 16)),
                      const Text('Roots', style: TextStyle(color: Colors.black54, fontSize: 10)),
                    ]),
                  ),
                )).toList(),
              ),
              const SizedBox(height: 8),
            ]),
          ),
        ),
      ),
    );
  }

  // ── Download sheet ────────────────────────────────────────
  void _showDownloadSheet(BuildContext context, Map<String, dynamic> song, bool isDark) {
    final price = song['price'] ?? 2;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
          child: Container(
            decoration: BoxDecoration(
              color: isDark ? WerColors.darkBg2.withOpacity(0.97) : Colors.white.withOpacity(0.97),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            ),
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 36),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              _sheetHandle(),
              const SizedBox(height: 16),
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: song['cover_url'] != null
                    ? Image.network(song['cover_url'], width: 80, height: 80, fit: BoxFit.cover)
                    : Container(
                        width: 80, height: 80,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(colors: [WerColors.gold, WerColors.purple]),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const Icon(Icons.music_note, color: Colors.white, size: 36)),
              ),
              const SizedBox(height: 12),
              Text(song['title'] ?? 'Unknown',
                  style: GoogleFonts.manrope(fontSize: 16, fontWeight: FontWeight.w700,
                      color: isDark ? WerColors.darkText : Colors.black87)),
              Text(song['artist'] ?? '',
                  style: TextStyle(fontSize: 13, color: isDark ? WerColors.darkTextSub : Colors.black54)),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: WerColors.gold.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: WerColors.gold.withOpacity(0.3)),
                ),
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  Text('Download price', style: TextStyle(color: isDark ? WerColors.darkTextSub : Colors.black54)),
                  Text('$price Roots', style: const TextStyle(color: WerColors.gold, fontWeight: FontWeight.w800, fontSize: 16)),
                ]),
              ),
              const SizedBox(height: 8),
              Text('Plays offline · Encrypted · WER only',
                  style: TextStyle(fontSize: 11, color: isDark ? WerColors.darkTextSub : Colors.black45)),
              const SizedBox(height: 20),
              GestureDetector(
                onTap: () {
                  Navigator.pop(context);
                  // TODO: wallet deduction + encrypt + save locally
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text('${song['title']} downloaded!'),
                    backgroundColor: WerColors.purple,
                    behavior: SnackBarBehavior.floating,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ));
                },
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  decoration: goldButtonDecoration(radius: 20),
                  child: Center(child: Text('Download for $price Roots',
                      style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 15))),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  // Listeners: a small row that starts the "open a Studio" flow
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
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Open a Studio',
                        style: TextStyle(
                            color: WerColors.warmWhite,
                            fontWeight: FontWeight.w700,
                            fontSize: 14)),
                    Text('Upload and share your own music',
                        style: TextStyle(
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

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Column(children: [
          // ── Header ────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Library',
                    style: GoogleFonts.manrope(fontSize: 22, fontWeight: FontWeight.w800, color: WerColors.gold)),
                StreamBuilder<MediaItem?>(
                  stream: audioHandler.mediaItem,
                  builder: (context, snap) {
                    if (snap.data == null) return const SizedBox.shrink();
                    return ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: WerColors.gold.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: WerColors.gold.withOpacity(0.4)),
                          ),
                          child: Row(children: [
                            _MiniWaveform(),
                            const SizedBox(width: 6),
                            const Text('Playing', style: TextStyle(color: WerColors.gold, fontSize: 11, fontWeight: FontWeight.w700)),
                          ]),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),

          // ── Open a Studio (listeners only) ────────────────
          ValueListenableBuilder<bool>(
            valueListenable: isArtistNotifier,
            builder: (_, isArtist, __) =>
                isArtist ? const SizedBox.shrink() : _openStudioRow(),
          ),

          // ── Search bar ────────────────────────────────────
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(30),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 15, sigmaY: 15),
                child: TextField(
                  controller: _searchController,
                  onChanged: _onSearch,
                  style: TextStyle(color: isDark ? WerColors.darkText : WerColors.lightText),
                  decoration: InputDecoration(
                    hintText: 'Search songs, artists...',
                    prefixIcon: const Icon(Icons.search, color: WerColors.gold, size: 20),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: Icon(Icons.close, color: isDark ? WerColors.darkTextSub : WerColors.lightTextSub, size: 18),
                            onPressed: () { _searchController.clear(); _onSearch(''); },
                          )
                        : null,
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  ),
                ),
              ),
            ),
          ),

          // ── My Phone button + Genre filters ───────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Row(children: [
              // My Phone folder button
              GestureDetector(
                onTap: _openLocalFolder,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                        color: isDark ? Colors.white.withOpacity(0.07) : Colors.white.withOpacity(0.7),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: WerColors.gold.withOpacity(0.45)),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.folder_rounded, color: WerColors.gold, size: 14),
                        const SizedBox(width: 5),
                        const Text('My Phone', style: TextStyle(color: WerColors.gold, fontSize: 11, fontWeight: FontWeight.w700)),
                        if (_localSongs.isNotEmpty) ...[
                          const SizedBox(width: 5),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                            decoration: BoxDecoration(color: WerColors.gold.withOpacity(0.18), borderRadius: BorderRadius.circular(8)),
                            child: Text('${_localSongs.length}', style: const TextStyle(color: WerColors.gold, fontSize: 9, fontWeight: FontWeight.w800)),
                          ),
                        ],
                      ]),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              // Genre chips
              Expanded(
                child: SizedBox(
                  height: 34,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    itemCount: _genres.length,
                    itemBuilder: (_, i) {
                      final genre = _genres[i];
                      final isSelected = (_selectedGenre == null && genre == 'All') || _selectedGenre == genre;
                      return GestureDetector(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _selectedGenre = genre == 'All' ? null : genre);
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          margin: const EdgeInsets.only(right: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: isSelected
                              ? goldButtonDecoration(radius: 16)
                              : BoxDecoration(
                                  color: isDark ? Colors.white.withOpacity(0.06) : Colors.white.withOpacity(0.6),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: Colors.white.withOpacity(isDark ? 0.1 : 0.4)),
                                ),
                          child: Text(genre,
                              style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: isSelected ? Colors.black : isDark ? WerColors.darkTextSub : WerColors.lightTextSub)),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ]),
          ),

          // ── Songs list ────────────────────────────────────
          Expanded(
            child: _loadingStreamed
                ? ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 160),
                    itemCount: 6,
                    itemBuilder: (_, __) => _SkeletonSongRow(isDark: isDark),
                  )
                : RefreshIndicator(
                    onRefresh: _loadStreamedSongs,
                    color: WerColors.gold,
                    backgroundColor: isDark ? WerColors.darkBg2 : WerColors.lightBg2,
                    child: _filteredStreamed.isEmpty
                        ? ListView(physics: const AlwaysScrollableScrollPhysics(), children: [
                            const SizedBox(height: 80),
                            Center(child: Column(children: [
                              const Text('🎵', style: TextStyle(fontSize: 60)),
                              const SizedBox(height: 16),
                              Text('No songs found',
                                  style: GoogleFonts.manrope(fontSize: 18, fontWeight: FontWeight.w700,
                                      color: isDark ? WerColors.darkText : WerColors.lightText)),
                              const SizedBox(height: 8),
                              Text('Upload songs in Studio\nto see them here',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: isDark ? WerColors.darkTextSub : WerColors.lightTextSub, height: 1.6)),
                            ])),
                          ])
                        : ListView.builder(
                            physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 160),
                            itemCount: _filteredStreamed.length,
                            itemBuilder: (context, i) {
                              final song = _filteredStreamed[i];
                              return _StreamedSongCard(
                                song: song,
                                isDark: isDark,
                                isDownloaded: _downloadedSongs.any((d) => d['id'] == song['id']),
                                onPlay: () => _playStreamedSong(song),
                                onTip: () => _showTipSheet(context, song, isDark),
                                onDownload: () => _showDownloadSheet(context, song, isDark),
                              );
                            },
                          ),
                  ),
          ),
        ]),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// STREAMED SONG CARD
// ─────────────────────────────────────────────────────────────
class _StreamedSongCard extends StatelessWidget {
  final Map<String, dynamic> song;
  final bool isDark;
  final bool isDownloaded;
  final VoidCallback onPlay;
  final VoidCallback onTip;
  final VoidCallback onDownload;

  const _StreamedSongCard({
    required this.song,
    required this.isDark,
    required this.isDownloaded,
    required this.onPlay,
    required this.onTip,
    required this.onDownload,
  });

  @override
  Widget build(BuildContext context) {
    final hasUrl = song['url'] != null && song['url'].toString().isNotEmpty;
    return GestureDetector(
      onTap: onPlay,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isDark ? Colors.white.withOpacity(0.04) : Colors.white.withOpacity(0.65),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white.withOpacity(isDark ? 0.08 : 0.5)),
        ),
        child: Row(children: [
          // Cover + download badge
          Stack(children: [
            Container(
              width: 52, height: 52,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                gradient: const LinearGradient(colors: [WerColors.gold, WerColors.purple]),
              ),
              child: song['cover_url'] != null
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.network(song['cover_url'], fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const Icon(Icons.music_note, color: Colors.white)))
                  : const Icon(Icons.music_note, color: Colors.white),
            ),
            if (isDownloaded)
              Positioned(
                bottom: 0, right: 0,
                child: Container(
                  width: 18, height: 18,
                  decoration: BoxDecoration(color: WerColors.gold, borderRadius: BorderRadius.circular(9)),
                  child: const Icon(Icons.lock_rounded, color: Colors.black, size: 11),
                ),
              ),
          ]),
          const SizedBox(width: 12),
          // Info
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(song['title'] ?? 'Unknown',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14,
                    color: isDark ? WerColors.darkText : WerColors.lightText),
                maxLines: 1, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 3),
            Text(song['artist'] ?? 'Unknown Artist',
                style: TextStyle(fontSize: 12, color: isDark ? WerColors.darkTextSub : WerColors.lightTextSub),
                maxLines: 1, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 5),
            Row(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: WerColors.green.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: WerColors.green.withOpacity(0.4)),
                ),
                child: const Text('Free', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: WerColors.green)),
              ),
              if (song['genre'] != null) ...[
                const SizedBox(width: 5),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: WerColors.purple.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: WerColors.purple.withOpacity(0.3)),
                  ),
                  child: Text(song['genre'], style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w600, color: WerColors.purple)),
                ),
              ],
            ]),
          ])),
          // Actions column
          Column(children: [
            // Play
            GestureDetector(
              onTap: onPlay,
              child: Container(
                width: 36, height: 36,
                decoration: hasUrl
                    ? goldButtonDecoration(radius: 18)
                    : BoxDecoration(shape: BoxShape.circle, color: Colors.grey.withOpacity(0.2)),
                child: Icon(hasUrl ? Icons.play_arrow_rounded : Icons.error_outline,
                    color: hasUrl ? Colors.black : Colors.grey, size: 20),
              ),
            ),
            const SizedBox(height: 4),
            // Tip + Download
            Row(children: [
              GestureDetector(
                onTap: onTip,
                child: Container(
                  width: 28, height: 28,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withOpacity(isDark ? 0.08 : 0.5),
                    border: Border.all(color: Colors.white.withOpacity(isDark ? 0.12 : 0.4)),
                  ),
                  child: const Icon(Icons.volunteer_activism_rounded, color: WerColors.gold, size: 14),
                ),
              ),
              const SizedBox(width: 4),
              GestureDetector(
                onTap: onDownload,
                child: Container(
                  width: 28, height: 28,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isDownloaded ? WerColors.gold.withOpacity(0.15) : Colors.white.withOpacity(isDark ? 0.08 : 0.5),
                    border: Border.all(color: isDownloaded ? WerColors.gold.withOpacity(0.4) : Colors.white.withOpacity(isDark ? 0.12 : 0.4)),
                  ),
                  child: Icon(isDownloaded ? Icons.download_done_rounded : Icons.download_rounded,
                      color: isDownloaded ? WerColors.gold : Colors.white70, size: 14),
                ),
              ),
            ]),
          ]),
        ]),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// LOCAL SONGS BOTTOM SHEET
// ─────────────────────────────────────────────────────────────
class _LocalSongsSheet extends StatefulWidget {
  final List<SongItem> songs;
  final bool loading;
  final Future<void> Function(SongItem, int, List<SongItem>) onPlay;
  final Future<void> Function() onRefresh;
  final void Function(String) onSearch;
  final String searchQuery;
  final TextEditingController searchController;

  const _LocalSongsSheet({
    required this.songs,
    required this.loading,
    required this.onPlay,
    required this.onRefresh,
    required this.onSearch,
    required this.searchQuery,
    required this.searchController,
  });

  @override
  State<_LocalSongsSheet> createState() => _LocalSongsSheetState();
}

class _LocalSongsSheetState extends State<_LocalSongsSheet> {
  String _fmt(String ms) {
    try {
      final d = Duration(milliseconds: int.parse(ms));
      final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
      final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
      return '$m:$s';
    } catch (_) { return '--:--'; }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      height: MediaQuery.of(context).size.height * 0.88,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0D0118) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(children: [
        Container(margin: const EdgeInsets.only(top: 12), width: 40, height: 4,
            decoration: BoxDecoration(color: Colors.grey.withOpacity(0.3), borderRadius: BorderRadius.circular(2))),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
          child: Row(children: [
            Container(
              width: 36, height: 36,
              decoration: const BoxDecoration(shape: BoxShape.circle,
                  gradient: LinearGradient(colors: [WerColors.goldLight, WerColors.gold])),
              child: const Icon(Icons.folder_rounded, color: Colors.black, size: 18),
            ),
            const SizedBox(width: 12),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('My Phone', style: GoogleFonts.manrope(fontSize: 18, fontWeight: FontWeight.w800, color: WerColors.gold)),
              Text('${widget.songs.length} songs on device',
                  style: TextStyle(fontSize: 11, color: isDark ? WerColors.darkTextSub : WerColors.lightTextSub)),
            ]),
            const Spacer(),
            GestureDetector(
              onTap: () async { HapticFeedback.mediumImpact(); await widget.onRefresh(); if (mounted) setState(() {}); },
              child: Container(
                width: 36, height: 36,
                decoration: BoxDecoration(shape: BoxShape.circle,
                    color: Colors.white.withOpacity(isDark ? 0.08 : 0.6),
                    border: Border.all(color: Colors.white.withOpacity(isDark ? 0.12 : 0.4))),
                child: Icon(Icons.refresh_rounded, color: isDark ? WerColors.darkText : WerColors.lightText, size: 18),
              ),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
              child: TextField(
                controller: widget.searchController,
                onChanged: (val) { widget.onSearch(val); setState(() {}); },
                style: TextStyle(color: isDark ? WerColors.darkText : WerColors.lightText, fontSize: 14),
                decoration: InputDecoration(
                  hintText: 'Search local songs...',
                  hintStyle: TextStyle(color: isDark ? Colors.white38 : Colors.black38, fontSize: 13),
                  prefixIcon: const Icon(Icons.search, color: WerColors.gold, size: 18),
                  filled: true,
                  fillColor: isDark ? Colors.white.withOpacity(0.06) : Colors.black.withOpacity(0.04),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide.none),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Expanded(
          child: widget.loading
              ? ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
                  itemCount: 8,
                  itemBuilder: (_, __) => _SkeletonSongRow(isDark: isDark))
              : widget.songs.isEmpty
                  ? RefreshIndicator(
                      onRefresh: widget.onRefresh, color: WerColors.gold,
                      child: ListView(physics: const AlwaysScrollableScrollPhysics(), children: [
                        const SizedBox(height: 60),
                        Center(child: Column(children: [
                          const Text('📂', style: TextStyle(fontSize: 56)),
                          const SizedBox(height: 16),
                          Text('No local songs found',
                              style: GoogleFonts.manrope(fontSize: 17, fontWeight: FontWeight.w700,
                                  color: isDark ? WerColors.darkText : WerColors.lightText)),
                          const SizedBox(height: 8),
                          Text('Add music to your device\nand pull to refresh',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: isDark ? WerColors.darkTextSub : WerColors.lightTextSub, height: 1.6)),
                        ])),
                      ]))
                  : RefreshIndicator(
                      onRefresh: widget.onRefresh, color: WerColors.gold,
                      backgroundColor: isDark ? WerColors.darkBg2 : WerColors.lightBg2,
                      child: ListView.builder(
                        physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
                        itemCount: widget.songs.length,
                        itemBuilder: (context, i) {
                          final song = widget.songs[i];
                          return StreamBuilder<MediaItem?>(
                            stream: audioHandler.mediaItem,
                            builder: (context, snap) {
                              final isPlaying = snap.data?.id == song.path;
                              final albumArt = globalAlbumArts[song.path];
                              return GestureDetector(
                                onTap: () { Navigator.pop(context); widget.onPlay(song, i, widget.songs); },
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 300),
                                  margin: const EdgeInsets.only(bottom: 8),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: isPlaying ? WerColors.gold.withOpacity(0.12)
                                        : isDark ? Colors.white.withOpacity(0.04) : Colors.white.withOpacity(0.65),
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(color: isPlaying ? WerColors.gold.withOpacity(0.4)
                                        : Colors.white.withOpacity(isDark ? 0.08 : 0.5)),
                                    boxShadow: isPlaying ? [BoxShadow(color: WerColors.goldGlow, blurRadius: 16)] : [],
                                  ),
                                  child: Row(children: [
                                    Container(
                                      width: 48, height: 48,
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(12),
                                        gradient: LinearGradient(colors: [
                                          WerColors.gold.withOpacity(0.3),
                                          WerColors.purple.withOpacity(0.3),
                                        ]),
                                      ),
                                      child: albumArt != null
                                          ? ClipRRect(borderRadius: BorderRadius.circular(12),
                                              child: Image.memory(albumArt, fit: BoxFit.cover))
                                          : Center(child: isPlaying ? _MiniWaveform()
                                              : Text('${i + 1}', style: TextStyle(
                                                  color: isDark ? WerColors.darkText : WerColors.lightText,
                                                  fontWeight: FontWeight.w700, fontSize: 14))),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Text(song.title,
                                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14,
                                              color: isPlaying ? WerColors.gold : isDark ? WerColors.darkText : WerColors.lightText),
                                          maxLines: 1, overflow: TextOverflow.ellipsis),
                                      const SizedBox(height: 3),
                                      Text(song.artist,
                                          style: TextStyle(fontSize: 12,
                                              color: isDark ? WerColors.darkTextSub : WerColors.lightTextSub),
                                          maxLines: 1, overflow: TextOverflow.ellipsis),
                                    ])),
                                    Text(_fmt(song.duration),
                                        style: TextStyle(fontSize: 12,
                                            color: isDark ? WerColors.darkTextSub : WerColors.lightTextSub)),
                                    const SizedBox(width: 8),
                                    GestureDetector(
                                      onTap: () => _showSongOptions(context, song, i, isDark),
                                      child: Icon(Icons.more_vert,
                                          color: isDark ? WerColors.darkTextSub : WerColors.lightTextSub, size: 20),
                                    ),
                                  ]),
                                ),
                              );
                            },
                          );
                        },
                      )),
        ),
      ]),
    );
  }

  void _showSongOptions(BuildContext context, SongItem song, int index, bool isDark) {
    HapticFeedback.mediumImpact();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
          child: Container(
            decoration: BoxDecoration(
              color: isDark ? WerColors.darkBg2.withOpacity(0.95) : WerColors.lightBg1.withOpacity(0.97),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
              border: Border(top: BorderSide(color: Colors.white.withOpacity(isDark ? 0.1 : 0.4))),
            ),
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 36),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Center(child: Container(width: 36, height: 4,
                  decoration: BoxDecoration(color: Colors.grey.withOpacity(0.3), borderRadius: BorderRadius.circular(2)))),
              const SizedBox(height: 16),
              Row(children: [
                Container(
                  width: 50, height: 50,
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(12),
                      gradient: const LinearGradient(colors: [WerColors.gold, WerColors.purple])),
                  child: globalAlbumArts[song.path] != null
                      ? ClipRRect(borderRadius: BorderRadius.circular(12),
                          child: Image.memory(globalAlbumArts[song.path]!, fit: BoxFit.cover))
                      : const Icon(Icons.music_note, color: Colors.white),
                ),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(song.title, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15,
                      color: isDark ? WerColors.darkText : WerColors.lightText),
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text(song.artist, style: TextStyle(fontSize: 12,
                      color: isDark ? WerColors.darkTextSub : WerColors.lightTextSub)),
                ])),
              ]),
              const SizedBox(height: 20),
              Divider(color: Colors.white.withOpacity(isDark ? 0.08 : 0.3)),
              const SizedBox(height: 8),
              _optionTile(icon: Icons.play_arrow_rounded, label: 'Play Now', color: WerColors.gold, isDark: isDark,
                  onTap: () { Navigator.pop(context); Navigator.pop(context); widget.onPlay(song, index, widget.songs); }),
              _optionTile(icon: Icons.queue_music_rounded, label: 'Add to Queue',
                  color: isDark ? WerColors.darkText : WerColors.lightText, isDark: isDark,
                  onTap: () async {
                    Navigator.pop(context);
                    await audioHandler.addQueueItem(MediaItem(id: song.path, title: song.title, artist: song.artist));
                    HapticFeedback.lightImpact();
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text('${song.title} added to queue'),
                      backgroundColor: WerColors.darkBg2, behavior: SnackBarBehavior.floating,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ));
                  }),
              _optionTile(icon: Icons.share_outlined, label: 'Share',
                  color: isDark ? WerColors.darkText : WerColors.lightText, isDark: isDark,
                  onTap: () { Navigator.pop(context); HapticFeedback.lightImpact(); }),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _optionTile({required IconData icon, required String label, required Color color, required bool isDark, required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap, behavior: HitTestBehavior.opaque,
      child: Padding(padding: const EdgeInsets.symmetric(vertical: 14),
          child: Row(children: [Icon(icon, color: color, size: 22), const SizedBox(width: 16),
            Text(label, style: TextStyle(fontSize: 15, color: color, fontWeight: FontWeight.w500))])),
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

class _MiniWaveformState extends State<_MiniWaveform> with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 800))..repeat(reverse: true);
  }
  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) => Row(
        mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end,
        children: List.generate(4, (i) {
          final heights = [6.0, 10.0, 8.0, 12.0];
          final h = heights[i] * (0.4 + ((_ctrl.value + i * 0.25) % 1.0) * 0.6);
          return Container(width: 3, height: h, margin: const EdgeInsets.symmetric(horizontal: 1),
              decoration: BoxDecoration(color: WerColors.gold, borderRadius: BorderRadius.circular(2)));
        }),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// SKELETON SONG ROW
// ─────────────────────────────────────────────────────────────
class _SkeletonSongRow extends StatelessWidget {
  final bool isDark;
  const _SkeletonSongRow({required this.isDark});
  @override
  Widget build(BuildContext context) {
    return Shimmer.fromColors(
      baseColor: isDark ? Colors.white.withOpacity(0.06) : Colors.black.withOpacity(0.05),
      highlightColor: isDark ? Colors.white.withOpacity(0.14) : Colors.black.withOpacity(0.1),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
        child: Row(children: [
          Container(width: 52, height: 52, decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12))),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(height: 12, width: 150, color: Colors.white),
            const SizedBox(height: 6),
            Container(height: 10, width: 100, color: Colors.white),
          ])),
          Container(height: 36, width: 36, decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18))),
        ]),
      ),
    );
  }
}