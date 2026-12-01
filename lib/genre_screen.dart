// ─────────────────────────────────────────────────────────────
// GENRE SCREEN — full page shown when tapping a genre card
// or "See all" on an auto-genre section
// ─────────────────────────────────────────────────────────────
// Add this file as genre_screen.dart in your lib/ folder.
// Import it in home_screen.dart:
//   import 'genre_screen.dart';
// ─────────────────────────────────────────────────────────────

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:ui';
import 'package:audio_service/audio_service.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shimmer/shimmer.dart';
import 'music_player_screen.dart';
import 'supabase_service.dart';
import 'theme.dart';
import 'globals.dart';
import 'home_screen.dart'; // for werHeader, werBody, WerThemeColors etc.

// ─────────────────────────────────────────────────────────────
// GENRE EMOJIS & GRADIENTS (copied from home_screen.dart)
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
  'Bongo Flava':  '🎶',
  'Traditional':  '🪗',
  'Luganda':      '🇺🇬',
  'Swahili':      '🌊',
  'Spoken Word':  '🗣️',
  'Educational':  '📚',
};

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
  'Bongo Flava':  [Color(0xFF1DB954), Color(0xFF006400)],
  'Traditional':  [Color(0xFF8B4513), Color(0xFFD2691E)],
  'Luganda':      [Color(0xFF000000), Color(0xFFFFD700)],
  'Swahili':      [Color(0xFF006994), Color(0xFF00CED1)],
  'Spoken Word':  [Color(0xFF4A0E8F), Color(0xFF9B59B6)],
  'Educational':  [Color(0xFF2E4057), Color(0xFF048A81)],
};

// ─────────────────────────────────────────────────────────────
// SKELETON LIST ITEM (copied from home_screen.dart)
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
// GENRE SCREEN
// ─────────────────────────────────────────────────────────────
class GenreScreen extends StatefulWidget {
  final String genre;
  const GenreScreen({super.key, required this.genre});

  @override
  State<GenreScreen> createState() => _GenreScreenState();
}

class _GenreScreenState extends State<GenreScreen> {
  List<Map<String, dynamic>> _artists = [];
  List<Map<String, dynamic>> _songs = [];
  bool _loadingArtists = true;
  bool _loadingSongs = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final artists = await SongService.getArtistsByGenre(genre: widget.genre);
    if (mounted) setState(() { _artists = artists; _loadingArtists = false; });

    SongService.streamByGenre(genre: widget.genre, limit: 50).listen((songs) {
      if (mounted) setState(() { _songs = songs; _loadingSongs = false; });
    });
  }

  @override
  Widget build(BuildContext context) {
    final mode = werThemeNotifier.value;
    final tc = WerThemeColors.of(mode);
    final emoji = _genreEmojis[widget.genre] ?? '🎵';
    final colors = _genreGradients[widget.genre] ??
        [const Color(0xFF2C2C2C), const Color(0xFF1A1A1A)];

    return Scaffold(
      backgroundColor: tc.bg1,
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          // ── Header ──────────────────────────────────────────
          SliverAppBar(
            expandedHeight: 180,
            pinned: true,
            backgroundColor: tc.bg1,
            leading: GestureDetector(
              onTap: () => Navigator.pop(context),
              child: Container(
                margin: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: tc.cardBg,
                  border: Border.all(color: tc.cardBorder),
                ),
                child: Icon(Icons.arrow_back_rounded, color: tc.text, size: 20),
              ),
            ),
            flexibleSpace: FlexibleSpaceBar(
              background: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: colors,
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              tc.bg1.withOpacity(0.9),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 20, bottom: 20,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(emoji, style: const TextStyle(fontSize: 36)),
                          const SizedBox(height: 6),
                          Text(widget.genre,
                              style: werHeader(fontSize: 28, color: Colors.white)),
                          Text('${_songs.length} songs · ${_artists.length} artists',
                              style: werBody(fontSize: 12, color: Colors.white70)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // ── Artists section ──────────────────────────────────
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
              child: Text('Artists', style: werHeader(fontSize: 16, color: tc.text)),
            ),
          ),
          SliverToBoxAdapter(
            child: _loadingArtists
                ? SizedBox(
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
                  )
                : _artists.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Text('No artists yet',
                            style: werBody(color: tc.subText)),
                      )
                    : SizedBox(
                        height: 100,
                        child: ListView.builder(
                          scrollDirection: Axis.horizontal,
                          physics: const BouncingScrollPhysics(),
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          itemCount: _artists.length,
                          itemBuilder: (_, i) {
                            final a = _artists[i];
                            final name = (a['display_name'] as String?) ?? 'Artist';
                            final photo = a['photo_url'] as String?;
                            return Container(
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
                                    image: photo != null
                                        ? DecorationImage(
                                            image: NetworkImage(photo),
                                            fit: BoxFit.cover)
                                        : null,
                                  ),
                                  child: photo == null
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
                            );
                          },
                        ),
                      ),
          ),

          // ── Songs section ────────────────────────────────────
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
              child: Text('Songs', style: werHeader(fontSize: 16, color: tc.text)),
            ),
          ),

          if (_loadingSongs)
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (_, __) => _SkeletonListItem(tc: tc),
                childCount: 6,
              ),
            )
          else if (_songs.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text('No songs yet', style: werBody(color: tc.subText)),
              ),
            )
          else
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (_, i) => _GenreSongTile(song: _songs[i], tc: tc),
                childCount: _songs.length,
              ),
            ),

          const SliverToBoxAdapter(child: SizedBox(height: 120)),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// SONG TILE FOR GENRE SCREEN
// ─────────────────────────────────────────────────────────────
class _GenreSongTile extends StatelessWidget {
  final Map<String, dynamic> song;
  final WerThemeColors tc;
  const _GenreSongTile({required this.song, required this.tc});

  @override
  Widget build(BuildContext context) {
    final coverUrl = song['cover_url'] as String?;
    final title = (song['title'] ?? 'Unknown') as String;
    final artist = (song['artist'] ?? '') as String;
    final isFree = song['is_free'] == true;
    final url = song['url'] as String?;

    return GestureDetector(
      onTap: () async {
        if (url == null || url.isEmpty) return;
        HapticFeedback.lightImpact();
        final mi = MediaItem(
            id: url, title: title, artist: artist,
            artUri: coverUrl != null ? Uri.parse(coverUrl) : null);
        await audioHandler.updateQueue([mi]);
        await audioHandler.skipToQueueItem(0);
        await audioHandler.play();
        if (context.mounted) {
          Navigator.push(context, PageRouteBuilder(
            pageBuilder: (_, a, __) => MusicPlayerScreen(
                songPath: url, songTitle: title, songArtist: artist),
            transitionsBuilder: (_, anim, __, child) => SlideTransition(
                position: Tween<Offset>(
                        begin: const Offset(0, 1), end: Offset.zero)
                    .animate(CurvedAnimation(
                        parent: anim, curve: Curves.easeOutCubic)),
                child: child),
          ));
        }
      },
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Row(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: coverUrl != null
                ? Image.network(coverUrl, width: 56, height: 56,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => _placeholder())
                : _placeholder(),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title,
                  style: werBody(fontSize: 14, fontWeight: FontWeight.w700, color: tc.text),
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(artist,
                  style: werBody(fontSize: 12, color: tc.subText),
                  maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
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
          GestureDetector(
            onTap: () => HapticFeedback.lightImpact(),
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Icon(Icons.more_vert_rounded, color: tc.subText, size: 20),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _placeholder() => Container(
      width: 56, height: 56,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        gradient: LinearGradient(
          colors: [WerColors.gold.withOpacity(0.4), WerColors.purple.withOpacity(0.6)],
        ),
      ),
      child: const Icon(Icons.music_note, color: WerColors.gold, size: 26));
}

// ─────────────────────────────────────────────────────────────
// AUTO GENRE SECTION — shown on home screen per live genre
// Layout: section header → artist avatars row → song cards row
// ─────────────────────────────────────────────────────────────
class AutoGenreSection extends StatefulWidget {
  final String genre;
  final WerThemeColors tc;
  const AutoGenreSection({super.key, required this.genre, required this.tc});

  @override
  State<AutoGenreSection> createState() => _AutoGenreSectionState();
}

class _AutoGenreSectionState extends State<AutoGenreSection> {
  List<Map<String, dynamic>> _artists = [];
  List<Map<String, dynamic>> _songs = [];
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final artists = await SongService.getArtistsByGenre(genre: widget.genre, limit: 10);
    SongService.streamByGenre(genre: widget.genre, limit: 5).first.then((songs) {
      if (mounted) setState(() { _artists = artists; _songs = songs; _loaded = true; });
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return _buildSkeleton();
    }
    if (_songs.isEmpty) return const SizedBox.shrink();

    final tc = widget.tc;
    final emoji = _genreEmojis[widget.genre] ?? '🎵';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Section header ──────────────────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 26, 20, 12),
          child: Row(children: [
            Text(emoji, style: const TextStyle(fontSize: 18)),
            const SizedBox(width: 8),
            Text(widget.genre, style: werHeader(fontSize: 17, color: tc.text)),
            const Spacer(),
            GestureDetector(
              onTap: () => Navigator.push(context, PageRouteBuilder(
                pageBuilder: (_, a, __) => GenreScreen(genre: widget.genre),
                transitionsBuilder: (_, anim, __, child) => SlideTransition(
                    position: Tween<Offset>(
                            begin: const Offset(1, 0), end: Offset.zero)
                        .animate(CurvedAnimation(
                            parent: anim, curve: Curves.easeOutCubic)),
                    child: child),
              )),
              child: Text('See all',
                  style: werBody(
                      fontSize: 12,
                      color: WerColors.gold,
                      fontWeight: FontWeight.w600)),
            ),
          ]),
        ),

        // ── Artists row ──────────────────────────────────────
        if (_artists.isNotEmpty)
          SizedBox(
            height: 88,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: _artists.length,
              itemBuilder: (_, i) {
                final a = _artists[i];
                final name = (a['display_name'] as String?) ?? 'Artist';
                final photo = a['photo_url'] as String?;
                return Container(
                  margin: const EdgeInsets.only(right: 14),
                  child: Column(children: [
                    Container(
                      width: 54, height: 54,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(
                            colors: [WerColors.goldLight, WerColors.purple]),
                        border: Border.all(
                            color: WerColors.gold.withOpacity(0.5), width: 1.5),
                        image: photo != null
                            ? DecorationImage(
                                image: NetworkImage(photo), fit: BoxFit.cover)
                            : null,
                      ),
                      child: photo == null
                          ? Center(
                              child: Text(name[0].toUpperCase(),
                                  style: werBody(
                                      color: Colors.black,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 17)))
                          : null,
                    ),
                    const SizedBox(height: 5),
                    SizedBox(
                      width: 54,
                      child: Text(name.split(' ').first,
                          style: werBody(fontSize: 10, color: tc.subText),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center),
                    ),
                  ]),
                );
              },
            ),
          ),

        const SizedBox(height: 12),

        // ── Song cards row (Telegram post style) ─────────────
        SizedBox(
          height: 230,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: _songs.length,
            itemBuilder: (_, i) => _GenreSongCard(
                song: _songs[i], tc: tc),
          ),
        ),
      ],
    );
  }

  Widget _buildSkeleton() {
    final tc = widget.tc;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 26, 20, 12),
          child: Shimmer.fromColors(
            baseColor: tc.cardBg.withOpacity(0.3),
            highlightColor: tc.cardBg.withOpacity(0.8),
            child: Container(height: 18, width: 120, color: Colors.white),
          ),
        ),
        SizedBox(
          height: 88,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: 4,
            itemBuilder: (_, __) => Shimmer.fromColors(
              baseColor: tc.cardBg.withOpacity(0.3),
              highlightColor: tc.cardBg.withOpacity(0.8),
              child: Container(
                width: 54, height: 54,
                margin: const EdgeInsets.only(right: 14),
                decoration: const BoxDecoration(
                    color: Colors.white, shape: BoxShape.circle),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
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
                    color: Colors.white, borderRadius: BorderRadius.circular(16)),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────
// GENRE SONG CARD — Telegram post style
// Title → Artist → Duration → Square art (Audiomack size)
// No icons, no badges, no buttons — tap whole card to play
// ─────────────────────────────────────────────────────────────
class _GenreSongCard extends StatelessWidget {
  final Map<String, dynamic> song;
  final WerThemeColors tc;
  const _GenreSongCard({required this.song, required this.tc});

  String _formatDuration(dynamic raw) {
    if (raw == null) return '';
    final secs = raw is int ? raw : int.tryParse(raw.toString()) ?? 0;
    final m = secs ~/ 60;
    final s = secs % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final coverUrl = song['cover_url'] as String?;
    final title = (song['title'] ?? 'Unknown') as String;
    final artist = (song['artist'] ?? '') as String;
    final duration = _formatDuration(song['duration']);
    final url = song['url'] as String?;

    // Card width — Audiomack style, not too big
    const double cardW = 155;

    return GestureDetector(
      onTap: () async {
        if (url == null || url.isEmpty) return;
        HapticFeedback.lightImpact();
        final mi = MediaItem(
            id: url,
            title: title,
            artist: artist,
            artUri: coverUrl != null ? Uri.parse(coverUrl) : null);
        await audioHandler.updateQueue([mi]);
        await audioHandler.skipToQueueItem(0);
        await audioHandler.play();
        if (context.mounted) {
          Navigator.push(
              context,
              PageRouteBuilder(
                pageBuilder: (_, a, __) => MusicPlayerScreen(
                    songPath: url, songTitle: title, songArtist: artist),
                transitionsBuilder: (_, anim, __, child) => SlideTransition(
                    position: Tween<Offset>(
                            begin: const Offset(0, 1), end: Offset.zero)
                        .animate(CurvedAnimation(
                            parent: anim, curve: Curves.easeOutCubic)),
                    child: child),
              ));
        }
      },
      child: Container(
        width: cardW,
        margin: const EdgeInsets.only(right: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            // ── Title ──────────────────────────────────────────
            Text(
              title,
              style: werBody(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: tc.text,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),

            // ── Artist ─────────────────────────────────────────
            Text(
              artist,
              style: werBody(fontSize: 11, color: tc.subText),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),

            // ── Duration ───────────────────────────────────────
            if (duration.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                duration,
                style: werBody(
                  fontSize: 10,
                  color: tc.subText.withOpacity(0.6),
                ),
              ),
            ],

            const SizedBox(height: 8),

            // ── Square album art ───────────────────────────────
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: AspectRatio(
                aspectRatio: 1.0,
                child: coverUrl != null
                    ? Image.network(
                        coverUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => _placeholder(),
                      )
                    : _placeholder(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _placeholder() => Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            WerColors.gold.withOpacity(0.4),
            WerColors.purple.withOpacity(0.6),
          ],
        ),
      ),
      child: const Icon(Icons.music_note, color: WerColors.gold, size: 32));
}