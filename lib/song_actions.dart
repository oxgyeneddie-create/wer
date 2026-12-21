import 'package:flutter/material.dart';
import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;
import 'theme.dart';
import 'globals.dart' show audioHandler;
import 'song_cleanup.dart';
import 'schedule_service.dart';
import 'home_screen.dart' show werBody, werHeader;

// ─────────────────────────────────────────────────────────────
// SONG ACTIONS — the things a song's 3-dot menu does.
// Used by the Studio catalog (grid tiles, scheduled list).
//   Play · Rename · Info · Delete
// ─────────────────────────────────────────────────────────────

const Color _sub = Color(0xFFA39E94);
const Color _red = Color(0xFFFF0000);

/// How many songs the artist has in total. Studio sets it, the Studio
/// header reads it, so both places always show the same number.
final ValueNotifier<int?> catalogCount = ValueNotifier<int?>(null);

/// "3:35" from songs.duration_seconds (empty when the song has none).
String songDuration(Map<String, dynamic> s) {
  final raw = s['duration_seconds'];
  final secs = raw is num ? raw.toInt() : int.tryParse('$raw') ?? 0;
  if (secs <= 0) return '';
  final m = secs ~/ 60;
  final r = (secs % 60).toString().padLeft(2, '0');
  return '$m:$r';
}

void _redSnack(BuildContext context, String msg) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(msg,
        style: const TextStyle(color: _red, fontWeight: FontWeight.w600)),
    backgroundColor: WerColors.charcoalRaised,
    behavior: SnackBarBehavior.floating,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
  ));
}

/// Play a list of song rows, starting from [start].
void playSongRows(List<Map<String, dynamic>> songs, int start) {
  final items = <MediaItem>[];
  var first = 0;
  for (var i = 0; i < songs.length; i++) {
    final s = songs[i];
    final url = (s['url'] ?? '').toString();
    if (url.isEmpty) continue;
    if (i == start) first = items.length;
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
  audioHandler.playFromList(items, first);
}

/// Rename dialog. Saves to Supabase, then tells Home to refresh.
Future<void> renameSong(BuildContext context, Map<String, dynamic> song) async {
  final ctl = TextEditingController(text: (song['title'] ?? '').toString());
  final messenger = ScaffoldMessenger.of(context);
  final newTitle = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: WerColors.charcoalRaised,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text('Rename song',
          style: werHeader(fontSize: 18, color: WerColors.warmWhite)),
      content: TextField(
        controller: ctl,
        autofocus: true,
        maxLength: 80,
        textCapitalization: TextCapitalization.words,
        style: werBody(color: WerColors.warmWhite),
        cursorColor: WerColors.warmWhite,
        decoration: InputDecoration(
          hintText: 'Song title',
          hintStyle: werBody(color: _sub),
          counterStyle: werBody(color: _sub, fontSize: 11),
          enabledBorder: const UnderlineInputBorder(
              borderSide: BorderSide(color: Colors.white24)),
          focusedBorder: const UnderlineInputBorder(
              borderSide: BorderSide(color: WerColors.warmWhite)),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel', style: werBody(color: _sub))),
        TextButton(
            onPressed: () => Navigator.pop(ctx, ctl.text.trim()),
            child: Text('Save',
                style: werBody(
                    color: WerColors.warmWhite, fontWeight: FontWeight.w700))),
      ],
    ),
  );
  if (newTitle == null || newTitle.isEmpty) return;
  if (newTitle == (song['title'] ?? '').toString()) return;
  try {
    await Supabase.instance.client
        .from('songs')
        .update({'title': newTitle}).eq('id', song['id']);
    songsChanged.value++; // Home and the rest refresh
    messenger.showSnackBar(SnackBar(
      content: Text('Renamed',
          style: const TextStyle(
              color: Color(0xFF3DDC84), fontWeight: FontWeight.w600)),
      backgroundColor: WerColors.charcoalRaised,
      behavior: SnackBarBehavior.floating,
    ));
  } catch (e) {
    messenger.showSnackBar(SnackBar(
      content: Text('Could not rename: $e',
          style: const TextStyle(color: _red, fontWeight: FontWeight.w600)),
      backgroundColor: WerColors.charcoalRaised,
      behavior: SnackBarBehavior.floating,
    ));
  }
}

/// Ask, then delete the song everywhere (row, likes, plays, R2 files).
Future<void> confirmDeleteSong(
    BuildContext context, Map<String, dynamic> song) async {
  final messenger = ScaffoldMessenger.of(context);
  final confirm = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: WerColors.charcoalRaised,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text('Delete song',
          style: werHeader(fontSize: 18, color: WerColors.warmWhite)),
      content: Text(
          '"${song['title'] ?? 'This song'}" will be removed for everyone. This cannot be undone.',
          style: werBody(color: _sub, fontSize: 14)),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Cancel', style: werBody(color: _sub))),
        TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Delete',
                style: werBody(color: _red, fontWeight: FontWeight.w700))),
      ],
    ),
  );
  if (confirm != true) return;
  try {
    await deleteSongEverywhere(
        song['id'], (song['url'] ?? '').toString(), song['cover_url']);
  } catch (e) {
    messenger.showSnackBar(SnackBar(
      content: Text('Could not delete: $e',
          style: const TextStyle(color: _red, fontWeight: FontWeight.w600)),
      backgroundColor: WerColors.charcoalRaised,
      behavior: SnackBarBehavior.floating,
    ));
  }
}

// "a, b" from a list or a plain string (empty when nothing)
String _txt(dynamic v) {
  if (v == null) return '';
  if (v is List) {
    return v.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).join(', ');
  }
  return v.toString().trim();
}

String _date(dynamic raw) {
  final d = DateTime.tryParse('${raw ?? ''}')?.toLocal();
  if (d == null) return '';
  const m = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
  ];
  return '${d.day} ${m[d.month - 1]} ${d.year}';
}

/// Bottom sheet with everything about one song.
void showSongInfo(BuildContext context, Map<String, dynamic> song) {
  final at = ScheduleService.isScheduled(song) ? ScheduleService.releaseAt(song) : null;
  final rows = <MapEntry<String, String>>[
    MapEntry('Artist', _txt(song['artist'])),
    MapEntry('Type', _txt(song['release_type'])),
    MapEntry('Genre', _txt(song['genre'])),
    MapEntry('Mood', _txt(song['moods'])),
    MapEntry('Categories', _txt(song['categories'])),
    MapEntry('Regions', _txt(song['regions'])),
    MapEntry('Duration', songDuration(song)),
    MapEntry('Plays', _txt(song['plays'] ?? 0)),
    MapEntry('Likes', _txt(song['likes'] ?? 0)),
    MapEntry('Producers', _txt(song['producers'])),
    MapEntry('Songwriters', _txt(song['song_writers'])),
    MapEntry('Studio', _txt(song['studio_name'])),
    MapEntry('Uploaded', _date(song['created_at'])),
    MapEntry(
        'Status',
        at != null
            ? 'Scheduled · ${ScheduleService.label(at)}'
            : 'Live'),
    MapEntry('About', _txt(song['description'])),
  ].where((e) => e.value.isNotEmpty).toList();

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: WerColors.charcoalRaised,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.62,
      minChildSize: 0.4,
      maxChildSize: 0.92,
      builder: (_, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(22, 14, 22, 30),
        children: [
          Center(
              child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(2)))),
          const SizedBox(height: 16),
          Text((song['title'] ?? 'Unknown').toString(),
              style: werHeader(fontSize: 20, color: WerColors.warmWhite)),
          const SizedBox(height: 14),
          for (final r in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(
                    width: 100,
                    child: Text(r.key,
                        style: werBody(fontSize: 13, color: _sub))),
                Expanded(
                    child: Text(r.value,
                        style: werBody(
                            fontSize: 14,
                            color: WerColors.warmWhite,
                            fontWeight: FontWeight.w500))),
              ]),
            ),
        ],
      ),
    ),
  );
}