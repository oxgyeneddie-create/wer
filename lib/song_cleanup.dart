import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'supabase_service.dart';

// ─────────────────────────────────────────────────────────────
// Goes up by one every time a song is deleted.
// Home listens to this and reloads, so a deleted song disappears
// from every list straight away.
// ─────────────────────────────────────────────────────────────
final ValueNotifier<int> songsChanged = ValueNotifier<int>(0);

// ─────────────────────────────────────────────────────────────
// DELETE A SONG EVERYWHERE
// 1. the song row   2. likes / plays / signals that point at it
// 3. tell Home to refresh   4. the audio + cover files in R2
// ─────────────────────────────────────────────────────────────
Future<void> deleteSongEverywhere(
    int songId, String audioUrl, String? coverUrl) async {
  final db = Supabase.instance.client;

  // 1. The song itself
  await db.from('songs').delete().eq('id', songId);

  // 2. Everything that points at it (errors ignored)
  for (final table in ['song_likes', 'play_events', 'user_signals']) {
    try {
      await db.from(table).delete().eq('song_id', songId);
    } catch (_) {}
  }

  // 3. Tell Home to refresh right away
  songsChanged.value++;

  // 4. The files in R2
  String keyOf(String url) {
    final path = Uri.tryParse(url)?.path ?? url;
    return path.startsWith('/') ? path.substring(1) : path;
  }

  if (audioUrl.isNotEmpty) await R2Service.delete(keyOf(audioUrl));

  if (coverUrl != null && coverUrl.isNotEmpty) {
    // Album songs share one cover: only delete it when no song uses it
    try {
      final others =
          await db.from('songs').select('id').eq('cover_url', coverUrl).limit(1);
      if ((others as List).isEmpty) {
        await R2Service.delete(keyOf(coverUrl));
      }
    } catch (_) {}
  }
}