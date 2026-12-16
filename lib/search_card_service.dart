import 'package:supabase_flutter/supabase_flutter.dart';

// ─────────────────────────────────────────────────────────────
// SEARCH CARD PHOTOS — photos for the cards on the Search tab.
// Photos live in R2; the `search_cards` table stores their links,
// one row per card (key = central, hip_hop, love_songs, ...).
// If a row has no link, or the call fails, the card simply
// shows its colour.
// ─────────────────────────────────────────────────────────────
class SearchCardService {
  static Map<String, String>? _cache;

  /// key -> photo link (only cards that have a photo)
  static Future<Map<String, String>> load({bool refresh = false}) async {
    if (_cache != null && !refresh) return _cache!;
    try {
      final rows = await Supabase.instance.client
          .from('search_cards')
          .select('key, image_url');
      final map = <String, String>{};
      for (final r in (rows as List)) {
        final url = (r['image_url'] ?? '').toString().trim();
        if (url.isNotEmpty) map[r['key'].toString()] = url;
      }
      _cache = map;
      return map;
    } catch (_) {
      return {};
    }
  }
}