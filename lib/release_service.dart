import 'package:supabase_flutter/supabase_flutter.dart';

// ─────────────────────────────────────────────────────────────
// RELEASE SERVICE — albums/EPs (releases table), tagged artists
// on collabos (song_collaborators) and the extra song fields.
// Run the phase 2 SQL (releases, song_collaborators, songs.credits)
// in Supabase before using this.
// ─────────────────────────────────────────────────────────────
class ReleaseService {
  static SupabaseClient get _db => Supabase.instance.client;

  /// Search registered artists by stage name (for tagging on a collabo).
  static Future<List<Map<String, dynamic>>> searchArtists(
    String query, {
    String? excludeLibraryId,
    int limit = 10,
  }) async {
    try {
      final q = query.trim();
      if (q.length < 2) return [];
      final safe = q
          .replaceAll(r'\', r'\\')
          .replaceAll('%', r'\%')
          .replaceAll('_', r'\_');
      final res = await _db
          .from('libraries')
          .select('id, stage_name, photo_url, based_town')
          .eq('status', 'approved')
          .eq('type', 'artist')
          .ilike('stage_name', '%$safe%')
          .limit(limit);
      var list = List<Map<String, dynamic>>.from(res as List);
      if (excludeLibraryId != null) {
        list = list
            .where((a) => a['id'].toString() != excludeLibraryId)
            .toList();
      }
      return list;
    } catch (_) {
      return [];
    }
  }

  /// Creates the album / EP row and returns its id.
  static Future<String> createRelease({
    required String uid,
    required String releaseType, // 'album' or 'ep'
    required String title,
    String? libraryId,
    String? labelLibraryId,
    String? coverUrl,
  }) async {
    try {
      final row = await _db
          .from('releases')
          .insert({
            'user_id': uid,
            'library_id': libraryId,
            'label_library_id': labelLibraryId,
            'release_type': releaseType,
            'title': title.trim(),
            'cover_url': coverUrl,
          })
          .select('id')
          .single();
      return row['id'].toString();
    } on PostgrestException catch (e) {
      throw Exception(e.message);
    }
  }

  /// After a song is saved: link it to its release, add credits and
  /// tag collaborating artists.
  static Future<void> finishSong({
    required dynamic songId,
    String? releaseId,
    int? trackNumber,
    String? credits,
    List<String> collaboratorLibraryIds = const [],
  }) async {
    try {
      final update = <String, dynamic>{};
      if (releaseId != null) update['release_id'] = releaseId;
      if (trackNumber != null) update['track_number'] = trackNumber;
      if (credits != null && credits.trim().isNotEmpty) {
        update['credits'] = credits.trim();
      }
      if (update.isNotEmpty) {
        await _db.from('songs').update(update).eq('id', songId);
      }
      if (collaboratorLibraryIds.isNotEmpty) {
        await _db.from('song_collaborators').upsert(
          collaboratorLibraryIds
              .map((id) => {'song_id': songId, 'artist_library_id': id})
              .toList(),
          onConflict: 'song_id,artist_library_id',
        );
      }
    } on PostgrestException catch (e) {
      throw Exception(e.message);
    }
  }

  /// Artists tagged on a song (for the player: tap a name → their profile).
  static Future<List<Map<String, dynamic>>> getSongCollaborators(
      dynamic songId) async {
    try {
      final links = await _db
          .from('song_collaborators')
          .select('artist_library_id')
          .eq('song_id', songId);
      final ids = (links as List)
          .map((l) => l['artist_library_id'].toString())
          .toList();
      if (ids.isEmpty) return [];
      final libs = await _db
          .from('libraries')
          .select('id, user_id, stage_name, photo_url')
          .or(ids.map((id) => 'id.eq.$id').join(','));
      return List<Map<String, dynamic>>.from(libs as List);
    } catch (_) {
      return [];
    }
  }
}