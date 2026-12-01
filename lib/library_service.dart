import 'package:supabase_flutter/supabase_flutter.dart';

// ─────────────────────────────────────────────────────────────
// LIBRARY SERVICE — artist / label registration (libraries table)
// WER signs users in with Firebase, so user_id is the Firebase uid (text).
// Run library_phase1.sql in Supabase before using the new fields.
// Run the label_artists SQL (phase 2) before using the label methods.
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
    required String basedTown,
    String? basedDistrict,
    double? lat,
    double? lng,
    required String mainGenre,
    String? bio,
    String? labelName,
    required String photoUrl,
    String? coverUrl,
  }) async {
    try {
      final district = (basedDistrict == null || basedDistrict.trim().isEmpty)
          ? null
          : basedDistrict.trim();
      final row = await _db
          .from('libraries')
          .insert({
            'user_id': uid,
            'type': type,
            'stage_name': stageName.trim(),
            'legal_name': legalName.trim(),
            'from_label': fromLabel.trim(),
            'country': country,
            // old "region" column now holds the district
            'region': district,
            'based_town': basedTown.trim(),
            'based_district': district,
            'lat': lat,
            'lng': lng,
            'main_genre': mainGenre,
            'bio': (bio == null || bio.trim().isEmpty) ? null : bio.trim(),
            'label_name': (labelName == null || labelName.trim().isEmpty)
                ? null
                : labelName.trim(),
            'photo_url': photoUrl,
            'cover_url': coverUrl,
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

  /// Artists can change where they are based any time (e.g. after moving).
  /// "Where I am from" is NOT touched: it stays permanent.
  static Future<void> updateBasedLocation({
    required String uid,
    required String town,
    String? district,
    double? lat,
    double? lng,
  }) async {
    try {
      final d = (district == null || district.trim().isEmpty)
          ? null
          : district.trim();
      await _db.from('libraries').update({
        'based_town': town.trim(),
        'based_district': d,
        'region': d,
        'lat': lat,
        'lng': lng,
      }).eq('user_id', uid);
    } on PostgrestException catch (e) {
      throw Exception(e.message);
    }
  }

  /// Artists in the same town or district, for "Artists near you".
  /// Never returns coordinates to be shown: only use the town names.
  static Future<List<Map<String, dynamic>>> getNearby({
    required String town,
    String? district,
    String? excludeUid,
    int limit = 20,
  }) async {
    try {
      String clean(String s) => s.replaceAll(RegExp(r'[,()]'), ' ').trim();
      final filters = <String>['based_town.eq.${clean(town)}'];
      if (district != null && district.trim().isNotEmpty) {
        filters.add('based_district.eq.${clean(district)}');
      }
      var q = _db
          .from('libraries')
          .select()
          .eq('status', 'approved')
          .eq('type', 'artist')
          .or(filters.join(','));
      if (excludeUid != null) q = q.neq('user_id', excludeUid);
      final res = await q.limit(limit);
      return List<Map<String, dynamic>>.from(res as List);
    } catch (_) {
      return [];
    }
  }

  // ═══════════════════════════════════════════════════════════
  // PHASE 2 — LABEL SIDE
  // ═══════════════════════════════════════════════════════════

  /// LABEL: search registered artists by stage name so the label can add one.
  /// Skips artists this label already has a link with (pending or accepted).
  static Future<List<Map<String, dynamic>>> searchArtistsToAdd({
    required String labelLibraryId,
    required String query,
    int limit = 15,
  }) async {
    try {
      final q = query.trim();
      if (q.length < 2) return [];
      final safe = q
          .replaceAll(r'\', r'\\')
          .replaceAll('%', r'\%')
          .replaceAll('_', r'\_');
      final found = await _db
          .from('libraries')
          .select('id, stage_name, photo_url, based_town, main_genre')
          .eq('status', 'approved')
          .eq('type', 'artist')
          .ilike('stage_name', '%$safe%')
          .limit(limit);
      final artists = List<Map<String, dynamic>>.from(found as List);

      final links = await _db
          .from('label_artists')
          .select('artist_library_id, status')
          .eq('label_library_id', labelLibraryId);
      final blocked = <String>{};
      for (final l in (links as List)) {
        if (l['status'] != 'declined' && l['artist_library_id'] != null) {
          blocked.add(l['artist_library_id'].toString());
        }
      }
      return artists
          .where((a) => !blocked.contains(a['id'].toString()))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// LABEL: send a request to an artist who already has a WER library.
  /// The artist must accept before they count as part of the label.
  static Future<void> sendArtistRequest({
    required String labelLibraryId,
    required String artistLibraryId,
    required String stageName,
  }) async {
    try {
      // If this artist declined before, reuse that row and ask again.
      final old = await _db
          .from('label_artists')
          .select('id')
          .eq('label_library_id', labelLibraryId)
          .eq('artist_library_id', artistLibraryId)
          .maybeSingle();
      if (old != null) {
        await _db.from('label_artists').update({
          'status': 'pending',
          'responded_at': null,
        }).eq('id', old['id']);
        return;
      }
      await _db.from('label_artists').insert({
        'label_library_id': labelLibraryId,
        'artist_library_id': artistLibraryId,
        'stage_name': stageName.trim(),
        'status': 'pending',
      });
    } on PostgrestException catch (e) {
      throw Exception(e.message);
    }
  }

  /// LABEL: add an artist who is NOT on WER. The label manages them,
  /// so there is nothing to accept.
  static Future<void> addManagedArtist({
    required String labelLibraryId,
    required String stageName,
  }) async {
    try {
      final name = stageName.trim();
      if (name.isEmpty) throw Exception('Enter the artist name.');
      await _db.from('label_artists').insert({
        'label_library_id': labelLibraryId,
        'artist_library_id': null,
        'stage_name': name,
        'status': 'accepted',
        'responded_at': DateTime.now().toUtc().toIso8601String(),
      });
    } on PostgrestException catch (e) {
      throw Exception(e.message);
    }
  }

  /// LABEL: all artists linked to this label (pending, accepted, declined).
  /// Each row gets an 'artist' map with photo/town when the artist is on WER.
  static Future<List<Map<String, dynamic>>> getLabelArtists(
      String labelLibraryId) async {
    try {
      final res = await _db
          .from('label_artists')
          .select()
          .eq('label_library_id', labelLibraryId)
          .order('created_at', ascending: false);
      final rows = List<Map<String, dynamic>>.from(res as List);

      final ids = rows
          .map((r) => r['artist_library_id'])
          .where((id) => id != null)
          .map((id) => id.toString())
          .toSet()
          .toList();
      if (ids.isEmpty) return rows;

      final libs = await _db
          .from('libraries')
          .select('id, stage_name, photo_url, based_town')
          .or(ids.map((id) => 'id.eq.$id').join(','));
      final byId = <String, Map<String, dynamic>>{
        for (final l in (libs as List)) l['id'].toString(): Map<String, dynamic>.from(l),
      };
      for (final r in rows) {
        final id = r['artist_library_id']?.toString();
        if (id != null && byId.containsKey(id)) r['artist'] = byId[id];
      }
      return rows;
    } catch (_) {
      return [];
    }
  }

  /// LABEL: remove an artist from the label (or cancel a pending request).
  static Future<void> removeLabelArtist({
    required String linkId,
    required String labelLibraryId,
  }) async {
    try {
      await _db
          .from('label_artists')
          .delete()
          .eq('id', linkId)
          .eq('label_library_id', labelLibraryId);
    } on PostgrestException catch (e) {
      throw Exception(e.message);
    }
  }

  /// ARTIST: pending requests from labels. Each row gets a 'label' map
  /// (stage_name, photo_url) so the screen can show who is asking.
  static Future<List<Map<String, dynamic>>> getPendingRequests(
      String artistLibraryId) async {
    try {
      final res = await _db
          .from('label_artists')
          .select()
          .eq('artist_library_id', artistLibraryId)
          .eq('status', 'pending')
          .order('created_at', ascending: false);
      final rows = List<Map<String, dynamic>>.from(res as List);
      if (rows.isEmpty) return rows;

      final ids = rows
          .map((r) => r['label_library_id'].toString())
          .toSet()
          .toList();
      final libs = await _db
          .from('libraries')
          .select('id, stage_name, photo_url')
          .or(ids.map((id) => 'id.eq.$id').join(','));
      final byId = <String, Map<String, dynamic>>{
        for (final l in (libs as List)) l['id'].toString(): Map<String, dynamic>.from(l),
      };
      for (final r in rows) {
        r['label'] = byId[r['label_library_id'].toString()];
      }
      return rows;
    } catch (_) {
      return [];
    }
  }

  /// ARTIST: accept or decline a label's request.
  static Future<void> respondToRequest({
    required String linkId,
    required String artistLibraryId,
    required bool accept,
  }) async {
    try {
      await _db
          .from('label_artists')
          .update({
            'status': accept ? 'accepted' : 'declined',
            'responded_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', linkId)
          .eq('artist_library_id', artistLibraryId)
          .eq('status', 'pending');
    } on PostgrestException catch (e) {
      throw Exception(e.message);
    }
  }

  /// ARTIST: the label(s) that have accepted this artist (or null).
  static Future<Map<String, dynamic>?> getMyLabel(
      String artistLibraryId) async {
    try {
      final link = await _db
          .from('label_artists')
          .select('label_library_id')
          .eq('artist_library_id', artistLibraryId)
          .eq('status', 'accepted')
          .limit(1)
          .maybeSingle();
      if (link == null) return null;
      return await _db
          .from('libraries')
          .select('id, stage_name, photo_url')
          .eq('id', link['label_library_id'])
          .maybeSingle();
    } catch (_) {
      return null;
    }
  }
}