import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// ─────────────────────────────────────────────────────────────
// MUTE SERVICE — muted artists.
// Muting is softer than blocking:
//   • you keep following them and can still open their profile and play songs
//   • no notifications from them
//   • their songs are left out of the Home suggestion rows
// Blocking (BlockService) still hides everything.
// Run profiles_schedule.sql in Supabase first (table muted_artists).
// The ids are also kept on the phone, so push handling that runs in the
// background can check them without a network call.
// ─────────────────────────────────────────────────────────────
class MuteService {
  static SupabaseClient get _db => Supabase.instance.client;
  static String? get _uid => fb.FirebaseAuth.instance.currentUser?.uid;

  static const _prefsKey = 'wer_muted_artist_ids';
  static final Set<String> _muted = {};
  static Set<String> get mutedIds => _muted;

  /// Goes up whenever the muted list changes, so screens can refresh.
  static final ValueNotifier<int> changeTick = ValueNotifier<int>(0);

  static bool isMuted(String? artistId) =>
      artistId != null && _muted.contains(artistId);

  /// Used by the Home suggestion rows (not by search or profiles).
  static bool allows(Map<String, dynamic> song) =>
      !_muted.contains(song['user_id']);

  static Future<void> load() async {
    final uid = _uid;
    if (uid == null) {
      _muted.clear();
      return;
    }
    try {
      final res = await _db
          .from('muted_artists')
          .select('artist_id')
          .eq('user_id', uid);
      _muted
        ..clear()
        ..addAll((res as List).map((r) => r['artist_id'].toString()));
      await _saveLocal();
      changeTick.value++;
    } catch (e) {
      debugPrint('MuteService.load error: $e');
      await _loadLocal(); // offline: use what the phone remembers
    }
  }

  static Future<void> mute(String artistId) async {
    final uid = _uid;
    if (uid == null || artistId == uid) return;
    try {
      await _db
          .from('muted_artists')
          .upsert({'user_id': uid, 'artist_id': artistId});
      _muted.add(artistId);
      await _saveLocal();
      changeTick.value++;
    } on PostgrestException catch (e) {
      throw Exception(e.message);
    }
  }

  static Future<void> unmute(String artistId) async {
    final uid = _uid;
    if (uid == null) return;
    try {
      await _db
          .from('muted_artists')
          .delete()
          .eq('user_id', uid)
          .eq('artist_id', artistId);
      _muted.remove(artistId);
      await _saveLocal();
      changeTick.value++;
    } on PostgrestException catch (e) {
      throw Exception(e.message);
    }
  }

  /// For push handling when the app is in the background and the
  /// in-memory set may be empty.
  static Future<bool> isMutedOnPhone(String? artistId) async {
    if (artistId == null || artistId.isEmpty) return false;
    if (_muted.contains(artistId)) return true;
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_prefsKey) ?? const []).contains(artistId);
  }

  static Future<void> _saveLocal() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_prefsKey, _muted.toList());
  }

  static Future<void> _loadLocal() async {
    final prefs = await SharedPreferences.getInstance();
    _muted
      ..clear()
      ..addAll(prefs.getStringList(_prefsKey) ?? const []);
  }
}