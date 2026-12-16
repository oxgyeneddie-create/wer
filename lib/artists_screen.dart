import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;
import 'theme.dart';
import 'globals.dart' show audioHandler;
import 'supabase_service.dart';
import 'library_service.dart';
import 'song_card.dart';
import 'home_screen.dart' show werHeader, werBody;

const Color _sub = Color(0xFFA39E94);

// ─────────────────────────────────────────────────────────────
// ARTISTS — find artists to follow. Tap an artist to see their
// songs. Opened from "Start following" on the Studio screen.
// ─────────────────────────────────────────────────────────────
class ArtistsScreen extends StatefulWidget {
  const ArtistsScreen({super.key});
  @override
  State<ArtistsScreen> createState() => _ArtistsScreenState();
}

class _ArtistsScreenState extends State<ArtistsScreen> {
  List<Map<String, dynamic>> _artists = [];
  final Set<String> _following = {};
  bool _loading = true;
  String _query = '';

  String get _me => FirebaseAuth.instance.currentUser?.uid ?? '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final all = await UserService.getArtists();
      final followed = await FollowService.getFollowedArtists(_me);
      var artists = List<Map<String, dynamic>>.from(all)
          .where((a) => a['id']?.toString() != _me)
          .toList();

      // Use the stage name and photo from the artist's library when there is one
      final ids = artists.map((a) => a['id'].toString()).toList();
      if (ids.isNotEmpty) {
        try {
          final libs = await Supabase.instance.client
              .from('libraries')
              .select('user_id, stage_name, photo_url')
              .inFilter('user_id', ids);
          final byUser = {
            for (final l in (libs as List)) l['user_id'].toString(): l
          };
          artists = artists.map((a) {
            final l = byUser[a['id'].toString()];
            if (l == null) return a;
            return {
              ...a,
              if ((l['stage_name'] ?? '').toString().isNotEmpty)
                'display_name': l['stage_name'],
              if ((l['photo_url'] ?? '').toString().isNotEmpty)
                'photo_url': l['photo_url'],
            };
          }).toList();
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _artists = artists;
        _following
          ..clear()
          ..addAll(followed.map((a) => a['id'].toString()));
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggleFollow(String id) async {
    HapticFeedback.selectionClick();
    final wasFollowing = _following.contains(id);
    setState(() => wasFollowing ? _following.remove(id) : _following.add(id));
    try {
      if (wasFollowing) {
        await FollowService.unfollow(id);
      } else {
        await FollowService.follow(id);
      }
    } catch (_) {
      if (mounted) {
        setState(() => wasFollowing ? _following.add(id) : _following.remove(id));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _query.isEmpty
        ? _artists
        : _artists
            .where((a) => (a['display_name'] ?? '')
                .toString()
                .toLowerCase()
                .contains(_query))
            .toList();
    return Scaffold(
      backgroundColor: WerColors.charcoal,
      appBar: AppBar(
        backgroundColor: WerColors.charcoal,
        elevation: 0,
        iconTheme: const IconThemeData(color: WerColors.warmWhite),
        title: Text('Artists',
            style: werHeader(fontSize: 18, color: WerColors.warmWhite)),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: TextField(
            onChanged: (v) => setState(() => _query = v.toLowerCase()),
            style: werBody(color: WerColors.warmWhite),
            decoration: InputDecoration(
              hintText: 'Search artists',
              hintStyle: werBody(color: Colors.white38, fontSize: 14),
              prefixIcon: const Icon(Icons.search_rounded,
                  color: WerColors.gold, size: 20),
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
        Expanded(
          child: _loading
              ? const Center(
                  child: CircularProgressIndicator(
                      color: WerColors.gold, strokeWidth: 2))
              : list.isEmpty
                  ? Center(
                      child: Text('No artists found',
                          style: werBody(color: _sub)))
                  : ListView.builder(
                      padding: const EdgeInsets.only(bottom: 160),
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final a = list[i];
                        final id = a['id'].toString();
                        final name = (a['display_name'] ?? 'Artist').toString();
                        final photo = (a['photo_url'] ?? '').toString();
                        final isF = _following.contains(id);
                        return InkWell(
                          onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => ArtistSongsScreen(
                                      artistId: id,
                                      name: name,
                                      photoUrl: photo))),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 8),
                            child: Row(children: [
                              _avatar(photo, name, 48),
                              const SizedBox(width: 12),
                              Expanded(
                                  child: Text(name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: werBody(
                                          fontSize: 15,
                                          color: WerColors.warmWhite,
                                          fontWeight: FontWeight.w600))),
                              GestureDetector(
                                onTap: () => _toggleFollow(id),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 16, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: isF
                                        ? Colors.transparent
                                        : WerColors.warmWhite,
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                        color: isF
                                            ? Colors.white30
                                            : WerColors.warmWhite),
                                  ),
                                  child: Text(isF ? 'Following' : 'Follow',
                                      style: werBody(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: isF
                                              ? WerColors.warmWhite
                                              : WerColors.charcoal)),
                                ),
                              ),
                            ]),
                          ),
                        );
                      },
                    ),
        ),
      ]),
    );
  }
}

Widget _avatar(String photo, String name, double size) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: WerColors.charcoalCard,
        image: photo.isNotEmpty
            ? DecorationImage(image: NetworkImage(photo), fit: BoxFit.cover)
            : null,
      ),
      child: photo.isEmpty
          ? Center(
              child: Text(name.isNotEmpty ? name[0].toUpperCase() : 'W',
                  style: werBody(
                      color: WerColors.warmWhite,
                      fontWeight: FontWeight.w800,
                      fontSize: size * 0.4)))
          : null,
    );

// ─────────────────────────────────────────────────────────────
// ARTIST SONGS — one artist's songs, two cards per row
// ─────────────────────────────────────────────────────────────
class ArtistSongsScreen extends StatefulWidget {
  final String artistId;
  final String name;
  final String? photoUrl;
  const ArtistSongsScreen(
      {super.key, required this.artistId, required this.name, this.photoUrl});
  @override
  State<ArtistSongsScreen> createState() => _ArtistSongsScreenState();
}

class _ArtistSongsScreenState extends State<ArtistSongsScreen> {
  List<Map<String, dynamic>> _songs = [];
  bool _loading = true;
  bool _following = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    List<Map<String, dynamic>> songs = [];
    bool following = false;
    try {
      following = await FollowService.isFollowing(widget.artistId);
      final lib = await LibraryService.getMyLibrary(widget.artistId);
      if (lib != null) {
        songs = List<Map<String, dynamic>>.from(
            await SongService.getSongsByLibrary(lib['id'].toString()));
      }
      if (songs.isEmpty) {
        songs = List<Map<String, dynamic>>.from(
            await SongService.getSongsByArtist(widget.name));
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _songs = songs.where((s) => (s['url'] ?? '').toString().isNotEmpty).toList();
      _following = following;
      _loading = false;
    });
  }

  Future<void> _toggleFollow() async {
    HapticFeedback.selectionClick();
    final was = _following;
    setState(() => _following = !was);
    try {
      if (was) {
        await FollowService.unfollow(widget.artistId);
      } else {
        await FollowService.follow(widget.artistId);
      }
    } catch (_) {
      if (mounted) setState(() => _following = was);
    }
  }

  void _play(int index) {
    final items = <MediaItem>[];
    var start = 0;
    for (var i = 0; i < _songs.length; i++) {
      final s = _songs[i];
      if (i == index) start = items.length;
      final cover = (s['cover_url'] ?? '').toString();
      items.add(MediaItem(
        id: s['url'].toString(),
        title: (s['title'] ?? 'Unknown').toString(),
        artist: (s['artist'] ?? widget.name).toString(),
        artUri: cover.isEmpty ? null : Uri.tryParse(cover),
        extras: {'songId': s['id'], 'genre': s['genre']},
      ));
    }
    HapticFeedback.selectionClick();
    audioHandler.playFromList(items, start);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: WerColors.charcoal,
      appBar: AppBar(
        backgroundColor: WerColors.charcoal,
        elevation: 0,
        iconTheme: const IconThemeData(color: WerColors.warmWhite),
        title: Text(widget.name,
            style: werHeader(fontSize: 18, color: WerColors.warmWhite)),
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(
                  color: WerColors.gold, strokeWidth: 2))
          : CustomScrollView(slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                  child: Row(children: [
                    _avatar(widget.photoUrl ?? '', widget.name, 64),
                    const SizedBox(width: 14),
                    Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          Text(widget.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: werHeader(
                                  fontSize: 20, color: WerColors.warmWhite)),
                          Text('${_songs.length} songs',
                              style: werBody(fontSize: 12, color: _sub)),
                        ])),
                    GestureDetector(
                      onTap: _toggleFollow,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 9),
                        decoration: BoxDecoration(
                          color: _following
                              ? Colors.transparent
                              : WerColors.warmWhite,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                              color: _following
                                  ? Colors.white30
                                  : WerColors.warmWhite),
                        ),
                        child: Text(_following ? 'Following' : 'Follow',
                            style: werBody(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: _following
                                    ? WerColors.warmWhite
                                    : WerColors.charcoal)),
                      ),
                    ),
                  ]),
                ),
              ),
              if (_songs.isEmpty)
                SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                        child: Text('No songs yet',
                            style: werBody(color: _sub))))
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 160),
                  sliver: SliverGrid(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisSpacing: 12,
                            crossAxisSpacing: 12,
                            childAspectRatio: 0.92),
                    delegate: SliverChildBuilderDelegate((_, i) {
                      final s = _songs[i];
                      final plays = ((s['plays'] ?? 0) as num);
                      return WerSongCard(
                        title: (s['title'] ?? 'Unknown').toString(),
                        artist: (s['artist'] ?? widget.name).toString(),
                        imageUrl: s['cover_url']?.toString(),
                        pillText: '${formatPlays(plays)} plays',
                        onTap: () => _play(i),
                      );
                    }, childCount: _songs.length),
                  ),
                ),
            ]),
    );
  }
}