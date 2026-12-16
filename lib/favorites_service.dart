import 'dart:convert';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ─────────────────────────────────────────────────────────────
// FAVORITES SERVICE
// Saves favorite songs on the phone (SharedPreferences).
// `ids` is a ValueNotifier so any screen can listen and the heart
// updates everywhere at once.
// Later this can also sync to Supabase (a `favorites` table).
// ─────────────────────────────────────────────────────────────
class FavoritesService {
  static const _key = 'wer_favorite_songs_v1';

  /// Ids (stream url or local path) of every favorite song.
  static final ValueNotifier<Set<String>> ids =
      ValueNotifier<Set<String>>(<String>{});

  static List<Map<String, dynamic>> _songs = [];
  static bool _loaded = false;

  /// Call once before reading. Safe to call many times.
  static Future<void> load() async {
    if (_loaded) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList(_key) ?? <String>[];
      _songs = raw
          .map((s) => Map<String, dynamic>.from(jsonDecode(s) as Map))
          .toList();
      ids.value = _songs.map((s) => s['id'].toString()).toSet();
      _loaded = true;
    } catch (_) {}
  }

  static bool isFavorite(String id) => ids.value.contains(id);

  /// Saved songs, newest first.
  static List<Map<String, dynamic>> get songs => List.unmodifiable(_songs);

  /// Saved songs turned back into MediaItems (for a future Favorites screen).
  static List<MediaItem> get mediaItems => _songs
      .map((s) => MediaItem(
            id: s['id'].toString(),
            title: (s['title'] ?? 'Unknown').toString(),
            artist: s['artist']?.toString(),
            artUri: (s['artUri'] != null && s['artUri'].toString().isNotEmpty)
                ? Uri.parse(s['artUri'].toString())
                : null,
            extras: {
              'songId': s['songId'],
              'genre': s['genre'],
              'mood': s['mood'],
            },
          ))
      .toList();

  /// Adds or removes the song. Returns true when it is now a favorite.
  static Future<bool> toggle(MediaItem item) async {
    await load();
    final exists = ids.value.contains(item.id);
    if (exists) {
      _songs.removeWhere((s) => s['id'] == item.id);
    } else {
      _songs.insert(0, {
        'id': item.id,
        'title': item.title,
        'artist': item.artist,
        'artUri': item.artUri?.toString(),
        'songId': item.extras?['songId'] ?? item.extras?['songDocId'],
        'genre': item.extras?['genre'],
        'mood': item.extras?['mood'],
        'savedAt': DateTime.now().toIso8601String(),
      });
    }
    ids.value = _songs.map((s) => s['id'].toString()).toSet();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
          _key, _songs.map((s) => jsonEncode(s)).toList());
    } catch (_) {}
    return !exists;
  }
}