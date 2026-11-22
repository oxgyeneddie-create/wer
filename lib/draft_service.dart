import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ─────────────────────────────────────────────────────────────
// DRAFT SERVICE — unfinished uploads saved on the phone only.
// Text details go in SharedPreferences (as JSON).
// The audio and cover files are copied into the app's own folder,
// because the picker's temporary copies can be cleared by Android.
// Drafts are lost if the user clears app data or changes phone.
// ─────────────────────────────────────────────────────────────
class DraftService {
  static String _key(String uid) => 'wer_upload_drafts_$uid';

  static Future<Directory> _dir(String uid, String draftId) async {
    final base = await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/drafts/$uid/$draftId');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  /// Copies a picked file into the draft's own folder and returns the new path.
  static Future<String> copyFile(
      String uid, String draftId, File src, String name) async {
    final d = await _dir(uid, draftId);
    final ext = src.path.contains('.') ? src.path.split('.').last : 'bin';
    final dest = File('${d.path}/$name.$ext');
    if (src.path != dest.path) await src.copy(dest.path);
    return dest.path;
  }

  /// All drafts, newest first.
  static Future<List<Map<String, dynamic>>> load(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(uid));
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = (jsonDecode(raw) as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      list.sort((a, b) =>
          (b['saved_at'] as int? ?? 0).compareTo(a['saved_at'] as int? ?? 0));
      return list;
    } catch (_) {
      return [];
    }
  }

  /// Adds a new draft, or replaces the one with the same 'id'.
  static Future<void> save(String uid, Map<String, dynamic> draft) async {
    final list = await load(uid);
    draft['saved_at'] = DateTime.now().millisecondsSinceEpoch;
    final i = list.indexWhere((d) => d['id'] == draft['id']);
    if (i >= 0) {
      list[i] = draft;
    } else {
      list.add(draft);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key(uid), jsonEncode(list));
  }

  /// Removes the draft and its copied files.
  static Future<void> delete(String uid, String draftId) async {
    final list = await load(uid);
    list.removeWhere((d) => d['id'] == draftId);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key(uid), jsonEncode(list));
    try {
      final base = await getApplicationDocumentsDirectory();
      final d = Directory('${base.path}/drafts/$uid/$draftId');
      if (await d.exists()) await d.delete(recursive: true);
    } catch (_) {}
  }
}