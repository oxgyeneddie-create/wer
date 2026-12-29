import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'search_card_service.dart';
import 'theme.dart';
import 'supabase_service.dart';
import 'library_service.dart';
import 'east_africa_places.dart';
import 'genre_screen.dart';
import 'globals.dart' show audioHandler;
import 'home_screen.dart' show werHeader, werBody;
import 'artist_profile_screen.dart';

// ─────────────────────────────────────────────────────────────
// SEARCH TAB
//  • Empty: recent searches, artists near you, trending now,
//    browse by region, browse by genre
//  • Typing: filter chips (All / Songs / Artists / Albums),
//    songs, "in lyrics" matches, artists with Follow, albums
// ─────────────────────────────────────────────────────────────

SupabaseClient get _db => Supabase.instance.client;
String? get _myUid => fb.FirebaseAuth.instance.currentUser?.uid;

const _genres = [
  'Afrobeats', 'Dancehall', 'Gospel', 'Hip Hop', 'R&B',
  'Reggae', 'Afropop', 'Amapiano', 'Kadongo Kamu',
  'Band Music', 'Acapella', 'Cover Songs', 'Podcast',
];

const _regions = [
  ['central', 'Central region'],
  ['eastern', 'Eastern region'],
  ['western', 'Western region'],
  ['northern', 'Northern region'],
  ['southern', 'Southern region'],
];

// Mood categories: [label, mood key saved on songs, icon, colour]
final _moodCards = <List<Object>>[
  ['Love songs', 'romantic', const Color(0xFF8E4A5A)],
  ['Party', 'party', const Color(0xFF9A6A2E)],
  ['Chill', 'chill', const Color(0xFF3F6F68)],
  ['Hype', 'hype', const Color(0xFF9A4A2E)],
  ['Worship', 'spiritual', const Color(0xFF5A4E8E)],
  ['Throwback', 'nostalgic', const Color(0xFF7A6A3E)],
  ['Motivation', 'motivational', const Color(0xFF3E6A8E)],
  ['Happy', 'happy', const Color(0xFF8E7A2E)],
  ['Late night', 'late night', const Color(0xFF3E4A7A)],
  ['Sad', 'sad', const Color(0xFF4A5A6A)],
  ['Focus', 'focus', const Color(0xFF4A6A4A)],
];

const _regionColors = [
  Color(0xFF6A4A3E), Color(0xFF4A6A5A), Color(0xFF5A4A6A),
  Color(0xFF6A5A3E), Color(0xFF3E5A6A),
];
const _genreColors = [
  Color(0xFF5E4A3A), Color(0xFF3A5E54), Color(0xFF4E3A5E), Color(0xFF5E563A),
];

// Play a list of song rows from [start]
void _playSongs(List<Map<String, dynamic>> songs, int start) {
  HapticFeedback.lightImpact();
  final items = <MediaItem>[];
  var startIdx = 0;
  for (var i = 0; i < songs.length; i++) {
    final s = songs[i];
    final url = (s['url'] ?? '').toString();
    if (url.isEmpty) continue;
    if (i == start) startIdx = items.length;
    final cover = (s['cover_url'] ?? '').toString();
    items.add(MediaItem(
      id: url,
      title: (s['title'] ?? 'Unknown').toString(),
      artist: (s['artist'] ?? '').toString(),
      artUri: cover.isEmpty ? null : Uri.tryParse(cover),
      extras: {'songId': s['id'], 'genre': s['genre']},
    ));
  }
  if (items.isEmpty) return;
  audioHandler.playFromList(items, startIdx);
}

bool _hasUrl(Map<String, dynamic> r) =>
    r['url'] != null && r['url'].toString().isNotEmpty;

String _esc(String s) => s
    .replaceAll(r'\', r'\\')
    .replaceAll('%', r'\%')
    .replaceAll('_', r'\_');

Widget _thumb(String? url, String name,
    {required bool round, double size = 48}) {
  return ClipRRect(
    borderRadius: BorderRadius.circular(round ? size / 2 : 10),
    child: Container(
      width: size,
      height: size,
      color: WerColors.charcoalCard,
      child: (url != null && url.isNotEmpty)
          ? Image.network(url,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => _initial(name, round, size))
          : _initial(name, round, size),
    ),
  );
}

Widget _initial(String name, bool round, double size) => Center(
    child: round
        ? Text(name.isNotEmpty ? name[0].toUpperCase() : 'W',
            style: werBody(
                color: WerColors.warmWhite,
                fontWeight: FontWeight.w800,
                fontSize: size * 0.34))
        : const Icon(Icons.music_note_rounded,
            color: WerColors.beigeDim, size: 22));

// ═════════════════════════════════════════════════════════════
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  final _ctrl = TextEditingController();
  Timer? _debounce;

  // results
  List<Map<String, dynamic>> _songs = [];
  List<Map<String, dynamic>> _lyricSongs = []; // has '_snippet'
  List<Map<String, dynamic>> _artists = [];
  List<Map<String, dynamic>> _albums = []; // has '_artist'
  bool _searching = false;
  String _lastQuery = '';
  String _filter = 'all'; // all | songs | artists | albums

  // browse state
  List<String> _recent = [];
  List<Map<String, dynamic>> _popular = [];
  Map<String, String> _photos = {}; // card key -> R2 photo link
  List<Map<String, dynamic>> _near = [];
  String? _town;
  String? _district;
  bool _nearLoaded = false;
  final Set<String> _following = {};

  static const _recentKey = 'wer_recent_searches';
  static const _townKey = 'wer_search_town';
  static const _districtKey = 'wer_search_district';

  @override
  void initState() {
    super.initState();
    _loadBrowse();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  // ── browse data ────────────────────────────────────────────
  Future<void> _loadBrowse() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() => _recent = prefs.getStringList(_recentKey) ?? []);
    }
    _loadPopular();
    SearchCardService.load().then((m) {
      if (mounted) setState(() => _photos = m);
    });
    _loadFollowing();
    await _loadNear(prefs);
  }

  Future<void> _loadPopular() async {
    try {
      final res = await _db
          .from('libraries')
          .select()
          .eq('status', 'approved')
          .limit(12);
      if (mounted) {
        setState(() => _popular = List<Map<String, dynamic>>.from(res as List));
      }
    } catch (_) {}
  }

  Future<void> _loadFollowing() async {
    final uid = _myUid;
    if (uid == null) return;
    final list = await FollowService.getFollowedArtists(uid);
    if (mounted) {
      setState(() {
        _following
          ..clear()
          ..addAll(list.map((a) => a['id'].toString()));
      });
    }
  }

  Future<void> _loadNear([SharedPreferences? p]) async {
    final prefs = p ?? await SharedPreferences.getInstance();
    var town = prefs.getString(_townKey);
    var district = prefs.getString(_districtKey);
    // Artists / labels with a library use the town they set there
    if (town == null && _myUid != null) {
      final lib = await LibraryService.getMyLibrary(_myUid!);
      final t = (lib?['based_town'] ?? '').toString();
      if (t.isNotEmpty) {
        town = t;
        district = (lib?['based_district'] ?? '').toString();
      }
    }
    List<Map<String, dynamic>> near = [];
    if (town != null) {
      near = await LibraryService.getNearby(
          town: town, district: district, excludeUid: _myUid);
    }
    if (!mounted) return;
    setState(() {
      _town = town;
      _district = district;
      _near = near;
      _nearLoaded = true;
    });
  }

  Future<void> _pickTown() async {
    final place = await showModalBottomSheet<WerPlace>(
      context: context,
      isScrollControlled: true,
      backgroundColor: WerColors.charcoalRaised,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => const _TownPicker(),
    );
    if (place == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_townKey, place.name);
    await prefs.setString(_districtKey, place.district);
    await _loadNear(prefs);
  }

  // ── recent searches ────────────────────────────────────────
  Future<void> _saveRecent(String q) async {
    q = q.trim();
    if (q.length < 2) return;
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_recentKey) ?? [];
    list.removeWhere((e) => e.toLowerCase() == q.toLowerCase());
    list.insert(0, q);
    final trimmed = list.take(8).toList();
    await prefs.setStringList(_recentKey, trimmed);
    if (mounted) setState(() => _recent = trimmed);
  }

  Future<void> _removeRecent(String q) async {
    final prefs = await SharedPreferences.getInstance();
    final list = (prefs.getStringList(_recentKey) ?? [])..remove(q);
    await prefs.setStringList(_recentKey, list);
    if (mounted) setState(() => _recent = list);
  }

  Future<void> _clearRecent() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_recentKey);
    if (mounted) setState(() => _recent = []);
  }

  // ── searching ──────────────────────────────────────────────
  void _setQuery(String q) {
    _ctrl.text = q;
    _ctrl.selection = TextSelection.fromPosition(
        TextPosition(offset: _ctrl.text.length));
    setState(() {});
    _saveRecent(q);
    _run(q.trim());
  }

  void _onChanged(String q) {
    _debounce?.cancel();
    if (q.trim().isEmpty) {
      setState(() {
        _songs = [];
        _lyricSongs = [];
        _artists = [];
        _albums = [];
        _searching = false;
        _lastQuery = '';
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () => _run(q.trim()));
  }

  Future<void> _run(String q) async {
    setState(() => _searching = true);
    try {
      final safe = _esc(q);
      final results = await Future.wait([
        SongService.searchSongs(q),
        _searchLyrics(q, safe),
        _searchArtists(safe),
        _searchAlbums(safe),
      ]);
      if (!mounted || _ctrl.text.trim() != q) return;
      final songs = results[0];
      final songIds = songs.map((s) => s['id'].toString()).toSet();
      setState(() {
        _songs = songs;
        _lyricSongs = results[1]
            .where((s) => !songIds.contains(s['id'].toString()))
            .toList();
        _artists = results[2];
        _albums = results[3];
        _lastQuery = q;
        _searching = false;
      });
    } catch (_) {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<List<Map<String, dynamic>>> _searchLyrics(String q, String safe) async {
    try {
      if (q.length < 3) return [];
      final res = await _db
          .from('songs')
          .select()
          .ilike('lyrics', '%$safe%')
          .limit(10);
      final lower = q.toLowerCase();
      final out = <Map<String, dynamic>>[];
      for (final r in List<Map<String, dynamic>>.from(res as List)) {
        if (!_hasUrl(r) || !BlockService.allows(r)) continue;
        final lyrics = (r['lyrics'] ?? '').toString();
        final i = lyrics.toLowerCase().indexOf(lower);
        var snippet = '';
        if (i >= 0) {
          final from = (i - 30).clamp(0, lyrics.length).toInt();
          final to = (i + q.length + 40).clamp(0, lyrics.length).toInt();
          snippet = lyrics
              .substring(from, to)
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
          if (from > 0) snippet = '…$snippet';
          if (to < lyrics.length) snippet = '$snippet…';
        }
        out.add({...r, '_snippet': snippet});
      }
      return out;
    } catch (_) {
      return [];
    }
  }

  Future<List<Map<String, dynamic>>> _searchArtists(String safe) async {
    try {
      final res = await _db
          .from('libraries')
          .select()
          .eq('status', 'approved')
          .ilike('stage_name', '%$safe%')
          .limit(10);
      return List<Map<String, dynamic>>.from(res as List);
    } catch (_) {
      return [];
    }
  }

  Future<List<Map<String, dynamic>>> _searchAlbums(String safe) async {
    try {
      final res = await _db
          .from('releases')
          .select()
          .ilike('title', '%$safe%')
          .limit(10);
      final list = List<Map<String, dynamic>>.from(res as List);
      if (list.isEmpty) return list;
      final ids = list
          .map((r) => r['library_id']?.toString())
          .whereType<String>()
          .toSet()
          .toList();
      final names = <String, String>{};
      if (ids.isNotEmpty) {
        final libs = await _db
            .from('libraries')
            .select('id, stage_name')
            .inFilter('id', ids);
        for (final l in (libs as List)) {
          names[l['id'].toString()] = (l['stage_name'] ?? '').toString();
        }
      }
      return list
          .map((r) => {...r, '_artist': names[r['library_id']?.toString()] ?? ''})
          .toList();
    } catch (_) {
      return [];
    }
  }

  // ── follow ─────────────────────────────────────────────────
  Future<void> _toggleFollow(String artistUid) async {
    HapticFeedback.selectionClick();
    final wasFollowing = _following.contains(artistUid);
    setState(() =>
        wasFollowing ? _following.remove(artistUid) : _following.add(artistUid));
    try {
      wasFollowing
          ? await FollowService.unfollow(artistUid)
          : await FollowService.follow(artistUid);
    } catch (_) {
      if (mounted) {
        setState(() => wasFollowing
            ? _following.add(artistUid)
            : _following.remove(artistUid));
      }
    }
  }

  // Opens the full artist / label profile (songs, Follow, Mute, Block)
  void _openArtist(Map<String, dynamic> lib) {
    _saveRecent((lib['stage_name'] ?? '').toString());
    openArtistProfile(context, libraryId: lib['id']?.toString())
        .then((_) => _loadFollowing());
  }

  void _openAlbum(Map<String, dynamic> rel) {
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => _SongListPage(
              title: (rel['title'] ?? 'Album').toString(),
              subtitle: [
                (rel['release_type'] ?? '').toString().toUpperCase(),
                (rel['_artist'] ?? '').toString(),
              ].where((e) => e.isNotEmpty).join(' · '),
              imageUrl: rel['cover_url'] as String?,
              load: () async {
                final res = await _db
                    .from('songs')
                    .select()
                    .eq('release_id', rel['id'])
                    .order('track_number', ascending: true);
                return List<Map<String, dynamic>>.from(res as List)
                    .where((r) => _hasUrl(r) && BlockService.allows(r))
                    .toList();
              },
            )));
  }

  void _openRegion(List<String> r) {
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => _SongListPage(
              title: r[1],
              subtitle: 'Top songs from the ${r[1].toLowerCase()}',
              load: () async {
                final res = await _db
                    .from('songs')
                    .select()
                    .order('plays', ascending: false)
                    .limit(300);
                final key = r[0];
                return List<Map<String, dynamic>>.from(res as List).where((s) {
                  if (!_hasUrl(s) || !BlockService.allows(s)) return false;
                  final tags = <String>[];
                  final regs = s['regions'];
                  if (regs is List) tags.addAll(regs.map((e) => e.toString()));
                  if (s['region'] != null) tags.add(s['region'].toString());
                  return tags.any((t) => t.toLowerCase().contains(key));
                }).take(50).toList();
              },
            )));
  }

  void _openMood(List<Object> m) {
    final key = m[1] as String;
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => _SongListPage(
              title: m[0] as String,
              subtitle: 'Top ${(m[0] as String).toLowerCase()} on WER',
              load: () async {
                final res = await _db
                    .from('songs')
                    .select()
                    .order('plays', ascending: false)
                    .limit(300);
                return List<Map<String, dynamic>>.from(res as List).where((s) {
                  if (!_hasUrl(s) || !BlockService.allows(s)) return false;
                  final moods = s['moods'];
                  if (moods is! List) return false;
                  return moods
                      .any((x) => x.toString().toLowerCase().contains(key));
                }).take(50).toList();
              },
            )));
  }

  void _openTrending() {
    final ids = _near.map((a) => a['id'].toString()).toList();
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => _SongListPage(
              title: _town == null ? 'Trending now' : 'Trending in $_town',
              subtitle: _near.isNotEmpty
                  ? 'Most played from artists around $_town'
                  : 'Most played on WER',
              load: () async {
                if (ids.isNotEmpty) {
                  final res = await _db
                      .from('songs')
                      .select()
                      .inFilter('library_id', ids)
                      .order('plays', ascending: false)
                      .limit(30);
                  final local = List<Map<String, dynamic>>.from(res as List)
                      .where((r) => _hasUrl(r) && BlockService.allows(r))
                      .toList();
                  if (local.isNotEmpty) return local;
                }
                final all = await SongService.getTrending(limit: 30);
                return all.where(_hasUrl).toList();
              },
            )));
  }

  void _openGenre(String g) {
    Navigator.of(context).push(PageRouteBuilder(
        pageBuilder: (_, a, __) => GenreScreen(genre: g),
        transitionsBuilder: (_, a, __, child) =>
            FadeTransition(opacity: a, child: child)));
  }

  // ── small widgets ──────────────────────────────────────────
  Widget _label(String t, {Widget? trailing}) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 10),
        child: Row(children: [
          Expanded(
            child: Text(t,
                style: werBody(
                    fontSize: 17,
                    color: WerColors.warmWhite,
                    fontWeight: FontWeight.w700)),
          ),
          if (trailing != null) trailing,
        ]),
      );

  Widget _chip(String text, VoidCallback onTap,
      {bool selected = false, VoidCallback? onRemove}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.fromLTRB(14, 8, onRemove == null ? 14 : 8, 8),
        decoration: BoxDecoration(
          color: selected ? WerColors.warmWhite : WerColors.charcoalCard,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(text,
              style: werBody(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: selected ? WerColors.charcoal : WerColors.warmWhite)),
          if (onRemove != null) ...[
            const SizedBox(width: 4),
            GestureDetector(
              onTap: onRemove,
              child: const Icon(Icons.close_rounded,
                  size: 14, color: WerColors.beigeDim),
            ),
          ],
        ]),
      ),
    );
  }

  Widget _followBtn(String? uid) {
    if (uid == null || uid == _myUid) return const SizedBox.shrink();
    final on = _following.contains(uid);
    return GestureDetector(
      onTap: () => _toggleFollow(uid),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: on ? Colors.transparent : WerColors.warmWhite,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
              color: on ? WerColors.beigeDim : WerColors.warmWhite),
        ),
        child: Text(on ? 'Following' : 'Follow',
            style: werBody(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: on ? WerColors.warmWhite : WerColors.charcoal)),
      ),
    );
  }

  Widget _songTile(List<Map<String, dynamic>> list, int i, {String? sub}) {
    final s = list[i];
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading: _thumb(s['cover_url'] as String?, (s['title'] ?? '').toString(),
          round: false),
      title: Text((s['title'] ?? 'Unknown').toString(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: werBody(
              color: WerColors.warmWhite,
              fontWeight: FontWeight.w600,
              fontSize: 15)),
      subtitle: Text(sub ?? (s['artist'] ?? '').toString(),
          maxLines: sub == null ? 1 : 2,
          overflow: TextOverflow.ellipsis,
          style: werBody(color: WerColors.beigeDim, fontSize: 12)),
      onTap: () {
        _saveRecent(_lastQuery);
        _playSongs(list, i);
      },
    );
  }

  // ── sections ───────────────────────────────────────────────
  // Photos come from R2 via the `search_cards` table (key = slug, e.g.
  // central, hip_hop, love_songs, trending). No link = the colour shows.
  static String _slug(String t) => t
      .toLowerCase()
      .replaceAll(' region', '')
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');

  Widget _tile(String title, Color color, VoidCallback onTap,
      {String? sub, double height = 84, String? photo}) {
    final slug = photo ?? _slug(title);
    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Container(
          height: height,
          color: color,
          child: Stack(fit: StackFit.expand, children: [
            if (_photos[slug] != null)
              CachedNetworkImage(
                imageUrl: _photos[slug]!,
                fit: BoxFit.cover,
                fadeInDuration: const Duration(milliseconds: 200),
                imageBuilder: (_, img) => Stack(fit: StackFit.expand, children: [
                  Image(image: img, fit: BoxFit.cover),
                  Container(color: Colors.black38),
                ]),
                placeholder: (_, __) => const SizedBox.shrink(),
                errorWidget: (_, __, ___) => const SizedBox.shrink(),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(title,
                      maxLines: 2,
                      style: werBody(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: WerColors.warmWhite)),
                  if (sub != null)
                    Text(sub,
                        style: werBody(
                            fontSize: 11,
                            color: WerColors.warmWhite.withOpacity(0.75))),
                ],
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _grid(List<Widget> tiles) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: GridView.count(
          crossAxisCount: 2,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 1.9,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: tiles,
        ),
      );

  Widget _avatarRow(List<Map<String, dynamic>> list) {
    return SizedBox(
      height: 182,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: list.length,
        separatorBuilder: (_, __) => const SizedBox(width: 14),
        itemBuilder: (_, i) {
          final a = list[i];
          final name = (a['stage_name'] ?? '').toString();
          final uid = a['user_id']?.toString();
          final on = uid != null && _following.contains(uid);
          return SizedBox(
            width: 120,
            child: Column(children: [
              GestureDetector(
                onTap: () => _openArtist(a),
                child: _thumb(a['photo_url'] as String?, name,
                    round: true, size: 116),
              ),
              const SizedBox(height: 7),
              Text(name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: werBody(
                      fontSize: 12,
                      color: WerColors.warmWhite,
                      fontWeight: FontWeight.w600)),
              if (uid != null && uid != _myUid)
                GestureDetector(
                  onTap: () => _toggleFollow(uid),
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(on ? 'Following' : 'Follow',
                        style: werBody(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: on
                                ? WerColors.beigeDim
                                : WerColors.beige)),
                  ),
                ),
            ]),
          );
        },
      ),
    );
  }

  List<Widget> _browse() {
    final artists = _near.isNotEmpty ? _near : _popular;
    return [
      if (_recent.isNotEmpty) ...[
        _label('Recents',
            trailing: GestureDetector(
              onTap: _clearRecent,
              child: Text('Clear',
                  style: werBody(
                      fontSize: 12,
                      color: WerColors.beige,
                      fontWeight: FontWeight.w600)),
            )),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (final r in _recent)
              _chip(r, () => _setQuery(r), onRemove: () => _removeRecent(r)),
          ]),
        ),
      ],
      if (_nearLoaded && artists.isNotEmpty) ...[
        _label(_near.isNotEmpty && _town != null
            ? 'Artists near $_town'
            : 'Artists',
            trailing: GestureDetector(
              onTap: _pickTown,
              child: Text(_town == null ? 'Set town' : 'Change',
                  style: werBody(
                      fontSize: 12,
                      color: WerColors.beige,
                      fontWeight: FontWeight.w600)),
            )),
        _avatarRow(artists),
      ] else if (_nearLoaded)
        _label('Artists',
            trailing: GestureDetector(
              onTap: _pickTown,
              child: Text('Set town',
                  style: werBody(
                      fontSize: 12,
                      color: WerColors.beige,
                      fontWeight: FontWeight.w600)),
            )),
      _label('Quick pick'),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: _tile(
            _town == null ? 'Trending now' : '$_town trends',
            WerColors.charcoalCard,
            _openTrending,
            sub: 'Most played',
            height: 110,
            photo: 'trending'),
      ),
      const SizedBox(height: 12),
      _grid([
        for (var i = 0; i < _regions.length; i++)
          _tile(_regions[i][1], _regionColors[i % _regionColors.length],
              () => _openRegion(_regions[i])),
      ]),
      _label('Genre ku Genre'),
      _grid([
        for (var i = 0; i < _genres.length; i++)
          _tile(_genres[i], _genreColors[i % _genreColors.length],
              () => _openGenre(_genres[i])),
      ]),
      _label('More to vibe'),
      _grid([
        for (final m in _moodCards)
          _tile(m[0] as String, m[2] as Color, () => _openMood(m)),
      ]),
    ];
  }

  List<Widget> _results() {
    final showSongs = _filter == 'all' || _filter == 'songs';
    final showArtists = _filter == 'all' || _filter == 'artists';
    final showAlbums = _filter == 'all' || _filter == 'albums';
    return [
      if (showSongs && _songs.isNotEmpty) ...[
        _label('Songs'),
        for (var i = 0; i < _songs.length; i++) _songTile(_songs, i),
      ],
      if (showArtists && _artists.isNotEmpty) ...[
        _label('Artists'),
        for (final a in _artists)
          InkWell(
            onTap: () => _openArtist(a),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Row(children: [
                _thumb(a['photo_url'] as String?,
                    (a['stage_name'] ?? '').toString(),
                    round: true, size: 80),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text((a['stage_name'] ?? 'Unknown').toString(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: werBody(
                              color: WerColors.warmWhite,
                              fontWeight: FontWeight.w600,
                              fontSize: 16)),
                      Text(
                          [
                            a['type'] == 'label' ? 'Label' : 'Artist',
                            (a['based_town'] ?? '').toString(),
                          ].where((e) => e.isNotEmpty).join(' · '),
                          style: werBody(
                              color: WerColors.beigeDim, fontSize: 13)),
                    ],
                  ),
                ),
                _followBtn(a['user_id']?.toString()),
              ]),
            ),
          ),
      ],
      if (showAlbums && _albums.isNotEmpty) ...[
        _label('Albums & EPs'),
        for (final r in _albums)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            leading: _thumb(
                r['cover_url'] as String?, (r['title'] ?? '').toString(),
                round: false),
            title: Text((r['title'] ?? 'Untitled').toString(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: werBody(
                    color: WerColors.warmWhite,
                    fontWeight: FontWeight.w600,
                    fontSize: 15)),
            subtitle: Text(
                [
                  (r['release_type'] ?? '').toString().toUpperCase(),
                  (r['_artist'] ?? '').toString(),
                ].where((e) => e.isNotEmpty).join(' · '),
                style: werBody(color: WerColors.beigeDim, fontSize: 12)),
            onTap: () => _openAlbum(r),
          ),
      ],
      if (showSongs && _lyricSongs.isNotEmpty) ...[
        _label('In lyrics'),
        for (var i = 0; i < _lyricSongs.length; i++)
          _songTile(_lyricSongs, i,
              sub:
                  '${_lyricSongs[i]['artist'] ?? ''}\n${_lyricSongs[i]['_snippet'] ?? ''}'),
      ],
    ];
  }

  bool get _noResults {
    final s = _filter == 'all' || _filter == 'songs';
    final a = _filter == 'all' || _filter == 'artists';
    final b = _filter == 'all' || _filter == 'albums';
    return !((s && (_songs.isNotEmpty || _lyricSongs.isNotEmpty)) ||
        (a && _artists.isNotEmpty) ||
        (b && _albums.isNotEmpty));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final topInset = MediaQuery.of(context).padding.top;
    final hasQuery = _ctrl.text.trim().isNotEmpty;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(children: [
        SizedBox(height: topInset + 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Container(
            decoration: BoxDecoration(
              color: WerColors.charcoalRaised,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: WerColors.beige.withOpacity(0.35)),
            ),
            child: TextField(
              controller: _ctrl,
              onChanged: (q) {
                setState(() {});
                _onChanged(q);
              },
              onSubmitted: _saveRecent,
              style: werBody(color: WerColors.warmWhite, fontSize: 15),
              cursorColor: WerColors.beige,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Songs, artists, albums, lyrics',
                hintStyle: werBody(color: WerColors.beigeDim),
                prefixIcon:
                    const Icon(Icons.search_rounded, color: WerColors.beige),
                suffixIcon: hasQuery
                    ? IconButton(
                        icon: const Icon(Icons.close_rounded,
                            color: WerColors.beigeDim, size: 20),
                        onPressed: () {
                          _ctrl.clear();
                          _onChanged('');
                          setState(() {});
                        })
                    : null,
                border: InputBorder.none,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              ),
            ),
          ),
        ),
        if (hasQuery)
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              children: [
                for (final f in const [
                  ['all', 'All'],
                  ['songs', 'Songs'],
                  ['artists', 'Artists'],
                  ['albums', 'Albums'],
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _chip(f[1], () => setState(() => _filter = f[0]),
                        selected: _filter == f[0]),
                  ),
              ],
            ),
          ),
        Expanded(
          child: _searching
              ? const Center(
                  child: CircularProgressIndicator(
                      color: WerColors.beige, strokeWidth: 2))
              : !hasQuery
                  ? ListView(
                      padding: const EdgeInsets.only(bottom: 200),
                      children: _browse())
                  : (_noResults && _lastQuery.isNotEmpty)
                      ? Center(
                          child: Text('No results for "$_lastQuery"',
                              style: werBody(color: WerColors.beigeDim)))
                      : ListView(
                          padding: const EdgeInsets.only(bottom: 200),
                          children: _results()),
        ),
      ]),
    );
  }
}

// ═════════════════════════════════════════════════════════════
// Town picker (for "Artists near you")
// ═════════════════════════════════════════════════════════════
class _TownPicker extends StatefulWidget {
  const _TownPicker();
  @override
  State<_TownPicker> createState() => _TownPickerState();
}

class _TownPickerState extends State<_TownPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final places = searchPlaces(_q, limit: 30);
    return Padding(
      padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom, top: 16),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.6,
        child: Column(children: [
          Text('Where are you?', style: werHeader(fontSize: 18, color: WerColors.warmWhite)),
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              autofocus: true,
              onChanged: (v) => setState(() => _q = v),
              style: werBody(color: WerColors.warmWhite),
              cursorColor: WerColors.beige,
              decoration: InputDecoration(
                hintText: 'Search your town',
                hintStyle: werBody(color: WerColors.beigeDim),
                filled: true,
                fillColor: WerColors.charcoalCard,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none),
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: places.length,
              itemBuilder: (_, i) => ListTile(
                title: Text(places[i].label,
                    style: werBody(color: WerColors.warmWhite)),
                onTap: () => Navigator.pop(context, places[i]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════
// Generic song list page: album, region, mood and trending pages
// ═════════════════════════════════════════════════════════════
class _SongListPage extends StatefulWidget {
  final String title;
  final String? subtitle;
  final String? imageUrl;
  final Future<List<Map<String, dynamic>>> Function() load;
  final String? followUid;
  final bool startFollowing;
  final void Function(String uid, bool following)? onFollowChanged;

  const _SongListPage({
    required this.title,
    required this.load,
    this.subtitle,
    this.imageUrl,
    this.followUid,
    this.startFollowing = false,
    this.onFollowChanged,
  });

  @override
  State<_SongListPage> createState() => _SongListPageState();
}

class _SongListPageState extends State<_SongListPage> {
  List<Map<String, dynamic>>? _songs;
  late bool _following = widget.startFollowing;

  @override
  void initState() {
    super.initState();
    widget.load().then((s) {
      if (mounted) setState(() => _songs = s);
    }).catchError((_) {
      if (mounted) setState(() => _songs = []);
    });
  }

  Future<void> _toggle() async {
    final uid = widget.followUid;
    if (uid == null) return;
    HapticFeedback.selectionClick();
    final was = _following;
    setState(() => _following = !was);
    widget.onFollowChanged?.call(uid, !was);
    try {
      was ? await FollowService.unfollow(uid) : await FollowService.follow(uid);
    } catch (_) {
      if (mounted) setState(() => _following = was);
      widget.onFollowChanged?.call(uid, was);
    }
  }

  @override
  Widget build(BuildContext context) {
    final songs = _songs;
    final canFollow = widget.followUid != null && widget.followUid != _myUid;
    return Scaffold(
      backgroundColor: WerColors.charcoal,
      appBar: AppBar(
        backgroundColor: WerColors.charcoal,
        elevation: 0,
        iconTheme: const IconThemeData(color: WerColors.warmWhite),
        title: Text(widget.title,
            style: werHeader(fontSize: 18, color: WerColors.warmWhite)),
        actions: [
          if (canFollow)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: GestureDetector(
                  onTap: _toggle,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(
                      color: _following
                          ? Colors.transparent
                          : WerColors.warmWhite,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                          color: _following
                              ? WerColors.beigeDim
                              : WerColors.warmWhite),
                    ),
                    child: Text(_following ? 'Following' : 'Follow',
                        style: werBody(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: _following
                                ? WerColors.warmWhite
                                : WerColors.charcoal)),
                  ),
                ),
              ),
            ),
        ],
      ),
      body: songs == null
          ? const Center(
              child: CircularProgressIndicator(
                  color: WerColors.beige, strokeWidth: 2))
          : ListView(
              padding: const EdgeInsets.only(bottom: 200),
              children: [
                if ((widget.subtitle ?? '').isNotEmpty ||
                    widget.imageUrl != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                    child: Row(children: [
                      if (widget.imageUrl != null) ...[
                        _thumb(widget.imageUrl, widget.title,
                            round: false, size: 64),
                        const SizedBox(width: 14),
                      ],
                      Expanded(
                        child: Text(widget.subtitle ?? '',
                            style: werBody(
                                fontSize: 13, color: WerColors.beigeDim)),
                      ),
                    ]),
                  ),
                if (songs.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 80),
                    child: Center(
                      child: Text('No songs yet',
                          style: werBody(color: WerColors.beigeDim)),
                    ),
                  ),
                for (var i = 0; i < songs.length; i++)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                    leading: _thumb(songs[i]['cover_url'] as String?,
                        (songs[i]['title'] ?? '').toString(),
                        round: false),
                    title: Text((songs[i]['title'] ?? 'Unknown').toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: werBody(
                            color: WerColors.warmWhite,
                            fontWeight: FontWeight.w600,
                            fontSize: 15)),
                    subtitle: Text((songs[i]['artist'] ?? '').toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            werBody(color: WerColors.beigeDim, fontSize: 12)),
                    onTap: () => _playSongs(songs, i),
                  ),
              ],
            ),
    );
  }
}