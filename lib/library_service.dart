import 'package:supabase_flutter/supabase_flutter.dart';

// ─────────────────────────────────────────────────────────────
// LIBRARY SERVICE — artist / label registration (libraries table)
// WER signs users in with Firebase, so user_id is the Firebase uid (text).
// ─────────────────────────────────────────────────────────────
class LibraryService {
  static SupabaseClient get _db => Supabase.instance.client;

  /// The library this user registered, or null if they have none yet.
  static Future<Map<String, dynamic>?> getMyLibrary(String uid) async {
    try {
      final res = await _db
          .from('libraries')
          .select()
          .eq('user_id', uid)
          .maybeSingle();
      return res;
    } catch (_) {
      return null;
    }
  }

  /// True if another library already uses this stage / label name.
  /// Capital letters are ignored (Kyuma = kyuma).
  static Future<bool> isNameTaken(String name) async {
    final safe = name
        .trim()
        .replaceAll(r'\', r'\\')
        .replaceAll('%', r'\%')
        .replaceAll('_', r'\_');
    final res = await _db
        .from('libraries')
        .select('id')
        .ilike('stage_name', safe)
        .limit(1);
    return (res as List).isNotEmpty;
  }

  /// Saves the library. Throws a readable Exception if it fails.
  static Future<Map<String, dynamic>> create({
    required String uid,
    required String type, // 'artist' or 'label'
    required String stageName,
    required String legalName,
    required String fromLabel,
    required String country,
    String? region,
    required String mainGenre,
    String? bio,
    String? labelName,
    required String photoUrl,
  }) async {
    try {
      final row = await _db
          .from('libraries')
          .insert({
            'user_id': uid,
            'type': type,
            'stage_name': stageName.trim(),
            'legal_name': legalName.trim(),
            'from_label': fromLabel.trim(),
            'country': country,
            'region': (region == null || region.trim().isEmpty)
                ? null
                : region.trim(),
            'main_genre': mainGenre,
            'bio': (bio == null || bio.trim().isEmpty) ? null : bio.trim(),
            'label_name': (labelName == null || labelName.trim().isEmpty)
                ? null
                : labelName.trim(),
            'photo_url': photoUrl,
            'status': 'approved',
          })
          .select()
          .single();
      return row;
    } on PostgrestException catch (e) {
      if (e.code == '23505') {
        throw Exception(
            'That name is already taken, or you already have a library.');
      }
      throw Exception(e.message);
    }
  }
}