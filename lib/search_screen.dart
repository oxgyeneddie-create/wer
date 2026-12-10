import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:audio_service/audio_service.dart' show MediaItem;
import 'theme.dart';
import 'supabase_service.dart';
import 'globals.dart' show audioHandler;
import 'home_screen.dart' show werHeader, werBody;

// ─────────────────────────────────────────────────────────────
// SEARCH TAB — songs and people. Tap a song to play it.
// ─────────────────────────────────────────────────────────────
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
  List<Map<String, dynamic>> _songs = [];
  List<Map<String, dynamic>> _people = [];
  bool _searching = false;
  String _lastQuery = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  void _onChanged(String q) {
    _debounce?.cancel();
    if (q.trim().isEmpty) {
      setState(() {
        _songs = [];
        _people = [];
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
      final songs = await SongService.searchSongs(q);
      final people = await UserService.searchUsers(q);
      if (!mounted || _ctrl.text.trim() != q) return;
      setState(() {
        _songs = songs;
        _people = people;
        _lastQuery = q;
        _searching = false;
      });
    } catch (_) {
      if (mounted) setState(() => _searching = false);
    }
  }

  void _play(int tapped) {
    HapticFeedback.lightImpact();
    final items = <MediaItem>[];
    var start = 0;
    for (var i = 0; i < _songs.length; i++) {
      final s = _songs[i];
      final url = (s['url'] ?? '').toString();
      if (url.isEmpty) continue;
      if (i == tapped) start = items.length;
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
    audioHandler.playFromList(items, start);
  }

  Widget _thumb(String? url, String name, {required bool round}) {
    final r = BorderRadius.circular(round ? 24 : 10);
    return ClipRRect(
      borderRadius: r,
      child: Container(
        width: 48,
        height: 48,
        color: WerColors.charcoalCard,
        child: (url != null && url.isNotEmpty)
            ? Image.network(url,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _initial(name, round))
            : _initial(name, round),
      ),
    );
  }

  Widget _initial(String name, bool round) => Center(
      child: round
          ? Text(name.isNotEmpty ? name[0].toUpperCase() : 'W',
              style: werBody(
                  color: WerColors.warmWhite,
                  fontWeight: FontWeight.w800,
                  fontSize: 18))
          : const Icon(Icons.music_note_rounded,
              color: WerColors.beigeDim, size: 22));

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
        child: Text(t.toUpperCase(),
            style: werBody(
                fontSize: 11,
                color: WerColors.beigeDim,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2)),
      );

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
              style: werBody(color: WerColors.warmWhite, fontSize: 15),
              cursorColor: WerColors.beige,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Search songs and artists',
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
                        })
                    : null,
                border: InputBorder.none,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              ),
            ),
          ),
        ),
        Expanded(
          child: _searching
              ? const Center(
                  child: CircularProgressIndicator(
                      color: WerColors.beige, strokeWidth: 2))
              : !hasQuery
                  ? Center(
                      child: Text('Type to search WER',
                          style: werBody(color: WerColors.beigeDim)))
                  : (_songs.isEmpty && _people.isEmpty && _lastQuery.isNotEmpty)
                      ? Center(
                          child: Text('No results for "$_lastQuery"',
                              style: werBody(color: WerColors.beigeDim)))
                      : ListView(
                          padding: const EdgeInsets.only(bottom: 200),
                          children: [
                            if (_songs.isNotEmpty) _label('Songs'),
                            for (var i = 0; i < _songs.length; i++)
                              ListTile(
                                contentPadding:
                                    const EdgeInsets.symmetric(horizontal: 20),
                                leading: _thumb(
                                    _songs[i]['cover_url'] as String?,
                                    (_songs[i]['title'] ?? '').toString(),
                                    round: false),
                                title: Text(
                                    (_songs[i]['title'] ?? 'Unknown')
                                        .toString(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: werBody(
                                        color: WerColors.warmWhite,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 15)),
                                subtitle: Text(
                                    (_songs[i]['artist'] ?? '').toString(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: werBody(
                                        color: WerColors.beigeDim,
                                        fontSize: 12)),
                                onTap: () => _play(i),
                              ),
                            if (_people.isNotEmpty) _label('People'),
                            for (final p in _people)
                              ListTile(
                                contentPadding:
                                    const EdgeInsets.symmetric(horizontal: 20),
                                leading: _thumb(p['photo_url'] as String?,
                                    (p['display_name'] ?? '').toString(),
                                    round: true),
                                title: Text(
                                    (p['display_name'] ?? 'Unknown')
                                        .toString(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: werBody(
                                        color: WerColors.warmWhite,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 15)),
                                subtitle: Text(
                                    p['is_artist'] == true
                                        ? 'Artist'
                                        : 'Listener',
                                    style: werBody(
                                        color: WerColors.beigeDim,
                                        fontSize: 12)),
                              ),
                          ],
                        ),
        ),
      ]),
    );
  }
}