import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'globals.dart' show audioHandler;
import 'home_screen.dart' show werHeader, werBody;
import 'library_service.dart';
import 'mute_service.dart';
import 'schedule_service.dart';
import 'song_cleanup.dart' show songsChanged;
import 'supabase_service.dart';
import 'theme.dart';

// ─────────────────────────────────────────────────────────────
// ARTIST / LABEL PROFILE — what a listener sees when they tap an
// artist or a label anywhere in WER.
//
// Open it with:
//   openArtistProfile(context, libraryId: '...')   // from a library id
//   openArtistProfile(context, userId: '...')      // from a user id
//
// Shows: cover, photo, name, Songs / Plays / Followers, Follow,
// Mute and Block, then tabs: Songs · Albums · (Artists for a label) · About.
// Run profiles_schedule.sql in Supabase first (mute + scheduled songs).
// ─────────────────────────────────────────────────────────────
Future<void> openArtistProfile(
  BuildContext context, {
  String? libraryId,
  String? userId,
}) {
  final hasLib = libraryId != null && libraryId.isNotEmpty;
  final hasUser = userId != null && userId.isNotEmpty;
  if (!hasLib && !hasUser) return Future.value();
  return Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => ArtistProfileScreen(
      libraryId: hasLib ? libraryId : null,
      userId: hasUser ? userId : null,
    ),
  ));
}

const _errRed = Color(0xFFFF0000);

class _Album {
  final Map<String, dynamic> row;
  final List<Map<String, dynamic>> tracks;
  _Album(this.row, this.tracks);
}

class ArtistProfileScreen extends StatefulWidget {
  final String? libraryId;
  final String? userId;
  const ArtistProfileScreen({super.key, this.libraryId, this.userId});

  @override
  State<ArtistProfileScreen> createState() => _ArtistProfileScreenState();
}

class _ArtistProfileScreenState extends State<ArtistProfileScreen> {
  SupabaseClient get _db => Supabase.instance.client;
  final String? _me = fb.FirebaseAuth.instance.currentUser?.uid;

  bool _loading = true;
  bool _bodyLoading = true;
  bool _notFound = false;

  Map<String, dynamic>? _lib;
  Map<String, dynamic>? _user;
  String? _uid; // user id of the profile owner

  List<Map<String, dynamic>> _songs = [];
  List<_Album> _albums = [];
  List<Map<String, dynamic>> _roster = [];
  Map<String, dynamic>? _signedLabel;

  int _followers = 0;
  bool _following = false;
  bool _followBusy = false;
  int _tab = 0;

  bool get _isLabel => _lib?['type'] == 'label';
  bool get _isMe => _uid != null && _uid == _me;
  bool get _blocked => _uid != null && BlockService.blockedIds.contains(_uid);
  bool get _muted => MuteService.isMuted(_uid);

  String get _name {
    final s = (_lib?['stage_name'] ?? '').toString();
    if (s.isNotEmpty) return s;
    final d = (_user?['display_name'] ?? '').toString();
    return d.isNotEmpty ? d : 'Artist';
  }

  String get _photoUrl {
    final p = (_lib?['photo_url'] ?? '').toString();
    if (p.isNotEmpty) return p;
    return (_user?['photo_url'] ?? '').toString();
  }

  List<String> get _tabs => _isLabel
      ? ['Songs', 'Albums', 'Artists', 'About']
      : ['Songs', 'Albums', 'About'];

  @override
  void initState() {
    super.initState();
    _load();
  }

  // ═════════════════════════════════════════════════════════
  // LOADING
  // ═════════════════════════════════════════════════════════
  Future<void> _load() async {
    try {
      await Future.wait([BlockService.load(), MuteService.load()]);
    } catch (_) {}

    Map<String, dynamic>? lib;
    try {
      final id = widget.libraryId;
      if (id != null && id.isNotEmpty) {
        lib = await _db.from('libraries').select().eq('id', id).maybeSingle();
      } else {
        lib = await _db
            .from('libraries')
            .select()
            .eq('user_id', widget.userId ?? '')
            .maybeSingle();
      }
    } catch (_) {}

    final uid = lib?['user_id']?.toString() ?? widget.userId;
    Map<String, dynamic>? user;
    if (uid != null && uid.isNotEmpty) {
      try {
        user = await _db.from('users').select().eq('id', uid).maybeSingle();
      } catch (_) {}
    }

    if (!mounted) return;
    if (lib == null && user == null) {
      setState(() {
        _loading = false;
        _notFound = true;
      });
      return;
    }
    setState(() {
      _lib = lib;
      _user = user;
      _uid = uid;
      _loading = false;
    });
    if (_blocked) {
      setState(() => _bodyLoading = false);
      return;
    }
    await _loadBody();
  }

  Future<void> _loadBody() async {
    if (mounted) setState(() => _bodyLoading = true);
    final uid = _uid;
    final lib = _lib;

    List<Map<String, dynamic>> songs = [];
    try {
      songs = await _fetchSongs();
    } catch (e) {
      debugPrint('Profile songs error: $e');
    }

    var followers = 0;
    var following = false;
    if (uid != null) {
      try {
        followers = await FollowService.getFollowerCount(uid);
      } catch (_) {}
      if (!_isMe) {
        try {
          following = await FollowService.isFollowing(uid);
        } catch (_) {}
      }
    }

    final albums = await _buildAlbums(songs);

    var roster = <Map<String, dynamic>>[];
    Map<String, dynamic>? signed;
    if (lib != null) {
      final libId = lib['id'].toString();
      if (_isLabel) {
        try {
          final all = await LibraryService.getLabelArtists(libId);
          roster = all.where((r) => r['status'] == 'accepted').toList();
        } catch (_) {}
      } else {
        signed = await LibraryService.getMyLabel(libId);
      }
    }

    if (!mounted) return;
    setState(() {
      _songs = songs;
      _albums = albums;
      _roster = roster;
      _signedLabel = signed;
      _followers = followers;
      _following = following;
      _bodyLoading = false;
    });
  }

  Future<List<Map<String, dynamic>>> _fetchSongs() async {
    final byId = <String, Map<String, dynamic>>{};
    void add(dynamic list) {
      for (final r in List<Map<String, dynamic>>.from(list as List)) {
        byId[r['id'].toString()] = r;
      }
    }

    final lib = _lib;
    if (lib != null) {
      final id = lib['id'].toString();
      // Songs of this library, plus (for a label) songs of its artists
      final res = await _db
          .from('songs')
          .select()
          .or('library_id.eq.$id,label_library_id.eq.$id')
          .order('created_at', ascending: false)
          .limit(100);
      add(res);
      // Collabos this artist is tagged on
      try {
        final links = await _db
            .from('song_collaborators')
            .select('song_id')
            .eq('artist_library_id', id);
        final ids = (links as List).map((l) => l['song_id']).toList();
        if (ids.isNotEmpty) {
          add(await _db.from('songs').select().inFilter('id', ids));
        }
      } catch (_) {}
    } else if (_uid != null) {
      add(await _db
          .from('songs')
          .select()
          .eq('user_id', _uid!)
          .order('created_at', ascending: false)
          .limit(100));
    }

    var list = byId.values
        .where((r) => (r['url'] ?? '').toString().isNotEmpty)
        .toList();
    // Listeners only see songs that are live. The owner sees everything.
    if (!_isMe) list = list.where(ScheduleService.isLive).toList();
    list.sort((a, b) => ((b['plays'] as num?) ?? 0)
        .compareTo((a['plays'] as num?) ?? 0));
    return list;
  }

  Future<List<_Album>> _buildAlbums(List<Map<String, dynamic>> songs) async {
    final byRelease = <String, List<Map<String, dynamic>>>{};
    for (final s in songs) {
      final r = s['release_id']?.toString();
      if (r == null || r.isEmpty) continue;
      byRelease.putIfAbsent(r, () => []).add(s);
    }
    if (byRelease.isEmpty) return [];
    try {
      final res = await _db
          .from('releases')
          .select()
          .inFilter('id', byRelease.keys.toList());
      final out = <_Album>[];
      for (final r in List<Map<String, dynamic>>.from(res as List)) {
        final tracks = byRelease[r['id'].toString()] ?? [];
        tracks.sort((a, b) => ((a['track_number'] as num?) ?? 0)
            .compareTo((b['track_number'] as num?) ?? 0));
        out.add(_Album(r, tracks));
      }
      out.sort((a, b) => (b.row['created_at'] ?? '')
          .toString()
          .compareTo((a.row['created_at'] ?? '').toString()));
      return out;
    } catch (_) {
      return [];
    }
  }

  // ═════════════════════════════════════════════════════════
  // ACTIONS
  // ═════════════════════════════════════════════════════════
  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg,
          style: TextStyle(
              color: error ? _errRed : WerColors.warmWhite,
              fontWeight: FontWeight.w600)),
      backgroundColor: WerColors.charcoalRaised,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ));
  }

  Future<void> _toggleFollow() async {
    final uid = _uid;
    if (uid == null || _followBusy || _isMe) return;
    HapticFeedback.lightImpact();
    setState(() => _followBusy = true);
    final was = _following;
    try {
      if (was) {
        await FollowService.unfollow(uid);
      } else {
        await FollowService.follow(uid);
      }
      if (!mounted) return;
      setState(() {
        _following = !was;
        _followers = (_followers + (was ? -1 : 1)).clamp(0, 1 << 31).toInt();
      });
    } catch (e) {
      _snack('Could not update follow: $e', error: true);
    } finally {
      if (mounted) setState(() => _followBusy = false);
    }
  }

  Future<void> _toggleMute() async {
    final uid = _uid;
    if (uid == null || _isMe) return;
    HapticFeedback.lightImpact();
    final was = _muted;
    try {
      if (was) {
        await MuteService.unmute(uid);
      } else {
        await MuteService.mute(uid);
      }
    } catch (e) {
      _snack('Could not ${was ? 'unmute' : 'mute'}: $e', error: true);
      return;
    }
    songsChanged.value++;
    if (!mounted) return;
    setState(() {});
    _snack(was
        ? '$_name unmuted'
        : '$_name muted. You still follow them, but you will not get their alerts or see them in Home suggestions.');
  }

  Future<void> _confirmBlock() async {
    final uid = _uid;
    if (uid == null || _isMe) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: WerColors.charcoalRaised,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Block $_name?',
            style: werHeader(fontSize: 18, color: WerColors.warmWhite)),
        content: Text(
            'Their songs will be hidden everywhere in WER and you will stop following them. You can unblock them any time from this page or from Settings.',
            style: werBody(color: WerColors.darkTextSub, fontSize: 14)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('Cancel',
                  style: werBody(color: WerColors.darkTextSub))),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('Block',
                  style: werBody(
                      color: WerColors.red, fontWeight: FontWeight.w700))),
        ],
      ),
    );
    if (ok != true) return;
    HapticFeedback.mediumImpact();
    await BlockService.block(uid);
    if (!BlockService.blockedIds.contains(uid)) {
      _snack('Could not block $_name. Check your connection.', error: true);
      return;
    }
    songsChanged.value++;
    if (!mounted) return;
    setState(() {
      _following = false;
      _songs = [];
      _albums = [];
    });
    _snack('$_name blocked');
  }

  Future<void> _unblock() async {
    final uid = _uid;
    if (uid == null) return;
    HapticFeedback.lightImpact();
    await BlockService.unblock(uid);
    if (BlockService.blockedIds.contains(uid)) {
      _snack('Could not unblock $_name. Check your connection.', error: true);
      return;
    }
    songsChanged.value++;
    if (!mounted) return;
    setState(() {});
    _snack('$_name unblocked');
    await _loadBody();
  }

  void _openMore() {
    showModalBottomSheet(
      context: context,
      backgroundColor: WerColors.charcoalRaised,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 10),
          Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2))),
          const SizedBox(height: 8),
          ListTile(
            leading: Icon(
                _muted
                    ? Icons.notifications_active_outlined
                    : Icons.notifications_off_outlined,
                color: WerColors.beige),
            title: Text(_muted ? 'Unmute $_name' : 'Mute $_name',
                style: werBody(
                    color: WerColors.warmWhite, fontWeight: FontWeight.w600)),
            subtitle: Text(
                _muted
                    ? 'Alerts and Home suggestions come back'
                    : 'No alerts, and left out of Home suggestions',
                style: werBody(color: WerColors.beigeDim, fontSize: 12)),
            onTap: () {
              Navigator.pop(ctx);
              _toggleMute();
            },
          ),
          ListTile(
            leading: Icon(
                _blocked ? Icons.lock_open_rounded : Icons.block_rounded,
                color: _blocked ? WerColors.beige : WerColors.red),
            title: Text(_blocked ? 'Unblock $_name' : 'Block $_name',
                style: werBody(
                    color: _blocked ? WerColors.warmWhite : WerColors.red,
                    fontWeight: FontWeight.w600)),
            subtitle: Text(
                _blocked
                    ? 'Show their songs again'
                    : 'Hide their songs everywhere in WER',
                style: werBody(color: WerColors.beigeDim, fontSize: 12)),
            onTap: () {
              Navigator.pop(ctx);
              _blocked ? _unblock() : _confirmBlock();
            },
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  MediaItem _toItem(Map<String, dynamic> s) {
    final cover = (s['cover_url'] ?? '').toString();
    return MediaItem(
      id: (s['url'] ?? '').toString(),
      title: (s['title'] ?? 'Unknown').toString(),
      artist: (s['artist'] ?? '').toString(),
      artUri: cover.isEmpty ? null : Uri.tryParse(cover),
      extras: {'songId': s['id'], 'genre': s['genre']},
    );
  }

  void _play(List<Map<String, dynamic>> list, int start,
      {bool shuffle = false}) {
    HapticFeedback.lightImpact();
    final playable =
        list.where((s) => (s['url'] ?? '').toString().isNotEmpty).toList();
    if (playable.isEmpty) return;
    final tapped = (start >= 0 && start < list.length) ? list[start] : null;
    if (shuffle) playable.shuffle();
    var idx = shuffle || tapped == null ? 0 : playable.indexOf(tapped);
    if (idx < 0) idx = 0;
    audioHandler.playFromList(playable.map(_toItem).toList(), idx);
  }

  // ═════════════════════════════════════════════════════════
  // BUILD
  // ═════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: WerColors.charcoal,
        body: Center(
            child: CircularProgressIndicator(
                color: WerColors.beige, strokeWidth: 2)),
      );
    }
    if (_notFound) {
      return Scaffold(
        backgroundColor: WerColors.charcoal,
        appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            foregroundColor: WerColors.warmWhite),
        body: Center(
            child: Text('This profile is not available',
                style: werBody(color: WerColors.beigeDim))),
      );
    }

    final top = MediaQuery.of(context).padding.top;
    return Scaffold(
      backgroundColor: WerColors.charcoal,
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: _header(top)),
          SliverToBoxAdapter(child: _identity()),
          if (_blocked)
            SliverToBoxAdapter(child: _blockedCard())
          else ...[
            SliverToBoxAdapter(child: _tabBar()),
            ..._tabSlivers(),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 120)),
        ],
      ),
    );
  }

  Widget _header(double top) {
    const coverH = 250.0;
    const photo = 104.0;
    final cover = (_lib?['cover_url'] ?? '').toString();
    return SizedBox(
      height: top + coverH + photo / 2,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: top + coverH,
          child: Stack(fit: StackFit.expand, children: [
            cover.isNotEmpty
                ? CachedNetworkImage(
                    imageUrl: cover,
                    fit: BoxFit.cover,
                    errorWidget: (_, __, ___) => _coverFallback())
                : _coverFallback(),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withOpacity(0.35),
                    Colors.transparent,
                    WerColors.charcoal,
                  ],
                  stops: const [0, 0.45, 1],
                ),
              ),
            ),
          ]),
        ),
        Positioned(
            top: top + 8,
            left: 12,
            child: _roundBtn(
                Icons.arrow_back_rounded, () => Navigator.pop(context))),
        Positioned(
          left: 0,
          right: 0,
          top: top + coverH - photo / 2,
          child: Center(child: _photo(photo)),
        ),
      ]),
    );
  }

  Widget _coverFallback() => Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [WerColors.charcoalCard, WerColors.redDeep]),
        ),
      );

  Widget _roundBtn(IconData icon, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.45), shape: BoxShape.circle),
          child: Icon(icon, color: WerColors.warmWhite, size: 22),
        ),
      );

  Widget _photo(double size) {
    final url = _photoUrl;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: WerColors.charcoalCard,
        border: Border.all(color: WerColors.charcoal, width: 4),
      ),
      child: ClipOval(
        child: url.isNotEmpty
            ? CachedNetworkImage(
                imageUrl: url,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) => _initial())
            : _initial(),
      ),
    );
  }

  Widget _initial() => Center(
        child: Text(_name.isNotEmpty ? _name[0].toUpperCase() : 'W',
            style: werHeader(fontSize: 38, color: WerColors.beige)),
      );

  Widget _identity() {
    final town = (_lib?['based_town'] ?? '').toString();
    final genre = (_lib?['main_genre'] ?? '').toString();
    final sub = [town, genre].where((s) => s.isNotEmpty).join(' · ');
    final plays =
        _songs.fold<int>(0, (a, s) => a + ((s['plays'] as num?)?.toInt() ?? 0));

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 6, 24, 0),
      child: Column(children: [
        Text(_name,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: werHeader(fontSize: 26, color: WerColors.warmWhite)),
        const SizedBox(height: 8),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: WerColors.beige.withOpacity(0.6)),
            ),
            child: Text(_isLabel ? 'LABEL' : 'ARTIST',
                style: werBody(
                    color: WerColors.beige,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2)),
          ),
          if (sub.isNotEmpty) ...[
            const SizedBox(width: 10),
            Flexible(
              child: Text(sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: werBody(color: WerColors.beigeDim, fontSize: 13)),
            ),
          ],
        ]),
        const SizedBox(height: 22),
        if (!_blocked)
          Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            _stat(_bodyLoading ? '–' : _fmt(_songs.length), 'Songs'),
            _statDivider(),
            _stat(_bodyLoading ? '–' : _fmt(plays), 'Plays'),
            _statDivider(),
            _stat(_bodyLoading ? '–' : _fmt(_followers), 'Followers'),
          ]),
        const SizedBox(height: 20),
        if (_isMe)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
            decoration: BoxDecoration(
                color: WerColors.charcoalRaised,
                borderRadius: BorderRadius.circular(14)),
            child: Text('This is how listeners see you.',
                textAlign: TextAlign.center,
                style: werBody(color: WerColors.beigeDim, fontSize: 13)),
          )
        else if (!_blocked)
          _actionRow(),
        const SizedBox(height: 22),
      ]),
    );
  }

  Widget _stat(String value, String label) => Column(children: [
        Text(value,
            style: werHeader(fontSize: 20, color: WerColors.warmWhite)),
        const SizedBox(height: 2),
        Text(label, style: werBody(color: WerColors.beigeDim, fontSize: 12)),
      ]);

  Widget _statDivider() =>
      Container(width: 1, height: 28, color: Colors.white12);

  Widget _actionRow() {
    return Row(children: [
      Expanded(
        child: GestureDetector(
          onTap: _toggleFollow,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _following ? Colors.transparent : WerColors.warmWhite,
              borderRadius: BorderRadius.circular(23),
              border: Border.all(
                  color: _following ? WerColors.beige : WerColors.warmWhite),
            ),
            child: _followBusy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: WerColors.beige))
                : Text(_following ? 'Following' : 'Follow',
                    style: werBody(
                        color: _following
                            ? WerColors.beige
                            : WerColors.charcoal,
                        fontWeight: FontWeight.w800,
                        fontSize: 15)),
          ),
        ),
      ),
      const SizedBox(width: 10),
      _iconAction(
        _muted
            ? Icons.notifications_off_rounded
            : Icons.notifications_none_rounded,
        _toggleMute,
        active: _muted,
      ),
      const SizedBox(width: 10),
      _iconAction(Icons.more_horiz_rounded, _openMore),
    ]);
  }

  Widget _iconAction(IconData icon, VoidCallback onTap,
      {bool active = false}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: active
              ? WerColors.beige.withOpacity(0.18)
              : WerColors.charcoalRaised,
          border: Border.all(
              color: active ? WerColors.beige : Colors.white12),
        ),
        child: Icon(icon,
            color: active ? WerColors.beige : WerColors.warmWhite, size: 22),
      ),
    );
  }

  Widget _blockedCard() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
            color: WerColors.charcoalRaised,
            borderRadius: BorderRadius.circular(20)),
        child: Column(children: [
          const Icon(Icons.block_rounded, color: WerColors.red, size: 32),
          const SizedBox(height: 12),
          Text('You blocked $_name',
              textAlign: TextAlign.center,
              style: werHeader(fontSize: 17, color: WerColors.warmWhite)),
          const SizedBox(height: 8),
          Text(
              'Their songs are hidden everywhere in WER. Unblock to see their music again.',
              textAlign: TextAlign.center,
              style: werBody(color: WerColors.beigeDim, fontSize: 13)),
          const SizedBox(height: 16),
          GestureDetector(
            onTap: _unblock,
            child: Container(
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: WerColors.warmWhite,
                  borderRadius: BorderRadius.circular(23)),
              child: Text('Unblock',
                  style: werBody(
                      color: WerColors.charcoal,
                      fontWeight: FontWeight.w800,
                      fontSize: 15)),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _tabBar() {
    final tabs = _tabs;
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: tabs.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final on = i == _tab;
          return GestureDetector(
            onTap: () => setState(() => _tab = i),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on ? WerColors.beige : Colors.transparent,
                borderRadius: BorderRadius.circular(20),
                border:
                    Border.all(color: on ? WerColors.beige : Colors.white24),
              ),
              child: Text(tabs[i],
                  style: werBody(
                      color: on ? WerColors.charcoal : WerColors.warmWhite,
                      fontWeight: FontWeight.w700,
                      fontSize: 13)),
            ),
          );
        },
      ),
    );
  }

  List<Widget> _tabSlivers() {
    final name = _tabs[_tab.clamp(0, _tabs.length - 1).toInt()];
    if (_bodyLoading) {
      return [
        const SliverToBoxAdapter(
            child: Padding(
                padding: EdgeInsets.symmetric(vertical: 50),
                child: Center(
                    child: CircularProgressIndicator(
                        color: WerColors.beige, strokeWidth: 2)))),
      ];
    }
    switch (name) {
      case 'Songs':
        return _songsSlivers();
      case 'Albums':
        return _albumsSlivers();
      case 'Artists':
        return _rosterSlivers();
      default:
        return [SliverToBoxAdapter(child: _about())];
    }
  }

  Widget _empty(String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 50, horizontal: 30),
        child: Center(
            child: Text(text,
                textAlign: TextAlign.center,
                style: werBody(color: WerColors.beigeDim, fontSize: 14))),
      );

  // ── Songs ───────────────────────────────────────────────
  List<Widget> _songsSlivers() {
    if (_songs.isEmpty) {
      return [SliverToBoxAdapter(child: _empty('No songs yet'))];
    }
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
          child: Row(children: [
            Expanded(
              child: GestureDetector(
                onTap: () => _play(_songs, 0),
                child: Container(
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                      color: WerColors.warmWhite,
                      borderRadius: BorderRadius.circular(22)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.play_arrow_rounded,
                        color: WerColors.charcoal, size: 22),
                    const SizedBox(width: 4),
                    Text('Play',
                        style: werBody(
                            color: WerColors.charcoal,
                            fontWeight: FontWeight.w800,
                            fontSize: 14)),
                  ]),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: GestureDetector(
                onTap: () => _play(_songs, 0, shuffle: true),
                child: Container(
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: WerColors.beige)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.shuffle_rounded,
                        color: WerColors.beige, size: 20),
                    const SizedBox(width: 6),
                    Text('Shuffle',
                        style: werBody(
                            color: WerColors.beige,
                            fontWeight: FontWeight.w800,
                            fontSize: 14)),
                  ]),
                ),
              ),
            ),
          ]),
        ),
      ),
      SliverList(
        delegate: SliverChildBuilderDelegate(
          (context, i) => _SongRow(
            song: _songs[i],
            showSchedule: _isMe,
            onTap: () => _play(_songs, i),
          ),
          childCount: _songs.length,
        ),
      ),
    ];
  }

  // ── Albums ──────────────────────────────────────────────
  List<Widget> _albumsSlivers() {
    if (_albums.isEmpty) {
      return [SliverToBoxAdapter(child: _empty('No albums or EPs yet'))];
    }
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
        sliver: SliverGrid(
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 18,
              crossAxisSpacing: 14,
              childAspectRatio: 0.78),
          delegate: SliverChildBuilderDelegate(
            (context, i) {
              final a = _albums[i];
              final cover = (a.row['cover_url'] ?? '').toString();
              final type =
                  (a.row['release_type'] ?? 'album').toString().toUpperCase();
              return GestureDetector(
                onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => _AlbumPage(
                            album: a, artist: _name, showSchedule: _isMe))),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: SizedBox(
                            width: double.infinity,
                            child: cover.isNotEmpty
                                ? CachedNetworkImage(
                                    imageUrl: cover,
                                    fit: BoxFit.cover,
                                    errorWidget: (_, __, ___) =>
                                        _coverFallback())
                                : _coverFallback(),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text((a.row['title'] ?? 'Untitled').toString(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: werBody(
                              color: WerColors.warmWhite,
                              fontWeight: FontWeight.w700,
                              fontSize: 14)),
                      Text('$type · ${a.tracks.length} songs',
                          style: werBody(
                              color: WerColors.beigeDim, fontSize: 12)),
                    ]),
              );
            },
            childCount: _albums.length,
          ),
        ),
      ),
    ];
  }

  // ── Label roster ────────────────────────────────────────
  List<Widget> _rosterSlivers() {
    if (_roster.isEmpty) {
      return [SliverToBoxAdapter(child: _empty('No artists signed yet'))];
    }
    return [
      SliverList(
        delegate: SliverChildBuilderDelegate(
          (context, i) {
            final r = _roster[i];
            final artist = r['artist'] as Map<String, dynamic>?;
            final name =
                (artist?['stage_name'] ?? r['stage_name'] ?? 'Artist').toString();
            final photo = (artist?['photo_url'] ?? '').toString();
            final town = (artist?['based_town'] ?? '').toString();
            final libId = artist?['id']?.toString();
            return InkWell(
              onTap: libId == null
                  ? null
                  : () => openArtistProfile(context, libraryId: libId),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                child: Row(children: [
                  ClipOval(
                    child: SizedBox(
                      width: 52,
                      height: 52,
                      child: photo.isNotEmpty
                          ? CachedNetworkImage(
                              imageUrl: photo,
                              fit: BoxFit.cover,
                              errorWidget: (_, __, ___) =>
                                  _rosterInitial(name))
                          : _rosterInitial(name),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: werBody(
                                  color: WerColors.warmWhite,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15)),
                          Text(
                              libId == null
                                  ? 'Managed by this label'
                                  : (town.isEmpty ? 'Artist' : town),
                              style: werBody(
                                  color: WerColors.beigeDim, fontSize: 12)),
                        ]),
                  ),
                  if (libId != null)
                    const Icon(Icons.chevron_right_rounded,
                        color: WerColors.beigeDim),
                ]),
              ),
            );
          },
          childCount: _roster.length,
        ),
      ),
    ];
  }

  Widget _rosterInitial(String name) => Container(
        color: WerColors.charcoalCard,
        child: Center(
            child: Text(name.isNotEmpty ? name[0].toUpperCase() : 'W',
                style: werHeader(fontSize: 20, color: WerColors.beige))),
      );

  // ── About ───────────────────────────────────────────────
  Widget _about() {
    final lib = _lib;
    final bio = (lib?['bio'] ?? '').toString();
    final rows = <MapEntry<String, String>>[];
    void add(String k, dynamic v) {
      final s = (v ?? '').toString().trim();
      if (s.isNotEmpty) rows.add(MapEntry(k, s));
    }

    final town = (lib?['based_town'] ?? '').toString();
    final district = (lib?['based_district'] ?? '').toString();
    add('Based in',
        [town, district].where((s) => s.isNotEmpty).join(', '));
    add('From', lib?['from_label']);
    add('Country', lib?['country']);
    add('Main genre', lib?['main_genre']);
    if (!_isLabel) add('Label', lib?['label_name']);
    final created = DateTime.tryParse((lib?['created_at'] ?? '').toString());
    if (created != null) {
      const m = [
        'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
        'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
      ];
      add('On WER since', '${m[created.month - 1]} ${created.year}');
    }

    if (bio.isEmpty && rows.isEmpty && _signedLabel == null) {
      return _empty('Nothing here yet');
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (bio.isNotEmpty) ...[
          Text(bio,
              style: werBody(
                  color: WerColors.warmWhite, fontSize: 14.5)),
          const SizedBox(height: 22),
        ],
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                  width: 110,
                  child: Text(r.key,
                      style:
                          werBody(color: WerColors.beigeDim, fontSize: 13))),
              Expanded(
                  child: Text(r.value,
                      style: werBody(
                          color: WerColors.warmWhite,
                          fontSize: 14,
                          fontWeight: FontWeight.w600))),
            ]),
          ),
        if (_signedLabel != null)
          GestureDetector(
            onTap: () => openArtistProfile(context,
                libraryId: _signedLabel!['id']?.toString()),
            child: Container(
              margin: const EdgeInsets.only(top: 16),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                  color: WerColors.charcoalRaised,
                  borderRadius: BorderRadius.circular(16)),
              child: Row(children: [
                const Icon(Icons.album_rounded, color: WerColors.beige),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Signed to',
                            style: werBody(
                                color: WerColors.beigeDim, fontSize: 12)),
                        Text((_signedLabel!['stage_name'] ?? '').toString(),
                            style: werBody(
                                color: WerColors.warmWhite,
                                fontWeight: FontWeight.w700,
                                fontSize: 15)),
                      ]),
                ),
                const Icon(Icons.chevron_right_rounded,
                    color: WerColors.beigeDim),
              ]),
            ),
          ),
      ]),
    );
  }

  String _fmt(int n) {
    if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(1)}M';
    if (n >= 10000) return '${(n / 1000).toStringAsFixed(0)}K';
    if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}K';
    return '$n';
  }
}

// ─────────────────────────────────────────────────────────────
// One song row: thin line underneath, no card (same as My Catalog)
// ─────────────────────────────────────────────────────────────
class _SongRow extends StatelessWidget {
  final Map<String, dynamic> song;
  final bool showSchedule;
  final VoidCallback onTap;
  const _SongRow(
      {required this.song, required this.onTap, this.showSchedule = false});

  @override
  Widget build(BuildContext context) {
    final cover = (song['cover_url'] ?? '').toString();
    final genre = (song['genre'] ?? '').toString();
    final artist = (song['artist'] ?? '').toString();
    final plays = song['plays'] ?? 0;
    final at = ScheduleService.releaseAt(song);
    final scheduled = showSchedule && ScheduleService.isScheduled(song);
    final subtitle = scheduled
        ? 'Scheduled · ${ScheduleService.label(at!)}'
        : (genre.isEmpty ? artist : '$artist · $genre');

    return Column(mainAxisSize: MainAxisSize.min, children: [
      InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 54,
                height: 54,
                child: cover.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: cover,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => _ph())
                    : _ph(),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text((song['title'] ?? 'Unknown').toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: werBody(
                            color: WerColors.warmWhite,
                            fontWeight: FontWeight.w700,
                            fontSize: 15)),
                    const SizedBox(height: 2),
                    Text(subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: werBody(
                            color: scheduled
                                ? WerColors.beige
                                : WerColors.beigeDim,
                            fontSize: 12)),
                    const SizedBox(height: 2),
                    Row(children: [
                      const Icon(Icons.play_arrow_rounded,
                          color: WerColors.beigeDim, size: 14),
                      const SizedBox(width: 2),
                      Text('$plays',
                          style: werBody(
                              color: WerColors.beigeDim, fontSize: 11)),
                    ]),
                  ]),
            ),
          ]),
        ),
      ),
      const Divider(
          height: 1,
          thickness: 0.6,
          indent: 86,
          endIndent: 20,
          color: Colors.white12),
    ]);
  }

  Widget _ph() => Container(
      color: WerColors.charcoalCard,
      child: const Icon(Icons.music_note_rounded, color: WerColors.beige));
}

// ─────────────────────────────────────────────────────────────
// Album / EP page
// ─────────────────────────────────────────────────────────────
class _AlbumPage extends StatelessWidget {
  final _Album album;
  final String artist;
  final bool showSchedule;
  const _AlbumPage(
      {required this.album, required this.artist, this.showSchedule = false});

  MediaItem _item(Map<String, dynamic> s) {
    final cover = (s['cover_url'] ?? '').toString();
    return MediaItem(
      id: (s['url'] ?? '').toString(),
      title: (s['title'] ?? 'Unknown').toString(),
      artist: (s['artist'] ?? '').toString(),
      artUri: cover.isEmpty ? null : Uri.tryParse(cover),
      extras: {'songId': s['id'], 'genre': s['genre']},
    );
  }

  void _play(int start) {
    HapticFeedback.lightImpact();
    final playable = album.tracks
        .where((s) => (s['url'] ?? '').toString().isNotEmpty)
        .toList();
    if (playable.isEmpty) return;
    final tapped = album.tracks[start];
    var idx = playable.indexOf(tapped);
    if (idx < 0) idx = 0;
    audioHandler.playFromList(playable.map(_item).toList(), idx);
  }

  @override
  Widget build(BuildContext context) {
    final cover = (album.row['cover_url'] ?? '').toString();
    final type = (album.row['release_type'] ?? 'album').toString();
    final title = (album.row['title'] ?? 'Untitled').toString();
    return Scaffold(
      backgroundColor: WerColors.charcoal,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: WerColors.warmWhite,
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 120),
        children: [
          Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                width: 220,
                height: 220,
                child: cover.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: cover,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => Container(
                            color: WerColors.charcoalCard))
                    : Container(color: WerColors.charcoalCard),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(title,
              textAlign: TextAlign.center,
              style: werHeader(fontSize: 22, color: WerColors.warmWhite)),
          const SizedBox(height: 4),
          Text('${type[0].toUpperCase()}${type.substring(1)} · $artist',
              textAlign: TextAlign.center,
              style: werBody(color: WerColors.beigeDim, fontSize: 13)),
          const SizedBox(height: 18),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 60),
            child: GestureDetector(
              onTap: () => _play(0),
              child: Container(
                height: 46,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                    color: WerColors.warmWhite,
                    borderRadius: BorderRadius.circular(23)),
                child: Text('Play',
                    style: werBody(
                        color: WerColors.charcoal,
                        fontWeight: FontWeight.w800,
                        fontSize: 15)),
              ),
            ),
          ),
          const SizedBox(height: 14),
          for (var i = 0; i < album.tracks.length; i++)
            _SongRow(
                song: album.tracks[i],
                showSchedule: showSchedule,
                onTap: () => _play(i)),
        ],
      ),
    );
  }
}