import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'supabase_service.dart';

// ─────────────────────────────────────────────────────────────
// NOTIFICATION PREFERENCES
// Saved on the phone. Also copied to the user's row in Supabase
// (`users.notif_prefs`) so the server can skip sending a type the
// user switched off. If that column does not exist yet, the copy is
// quietly skipped and the phone still obeys the choices.
//
// A push should carry `data: { "type": "release" | "message" |
// "roots" | "event" }` so the app knows which switch applies.
// ─────────────────────────────────────────────────────────────
class NotificationPrefs {
  static const types = <String, String>{
    'release': 'New releases',
    'message': 'Messages',
    'roots': 'Roots and gifts',
    'event': 'Events',
  };

  static const _prefix = 'wer_notif_';
  static bool _loaded = false;
  static final ValueNotifier<Map<String, bool>> values =
      ValueNotifier<Map<String, bool>>({
    'all': true,
    for (final k in types.keys) k: true,
  });

  static Future<void> load() async {
    if (_loaded) return;
    try {
      final p = await SharedPreferences.getInstance();
      final m = <String, bool>{};
      for (final k in ['all', ...types.keys]) {
        m[k] = p.getBool('$_prefix$k') ?? true;
      }
      values.value = m;
      _loaded = true;
    } catch (_) {}
  }

  static Future<void> set(String key, bool on) async {
    final m = Map<String, bool>.from(values.value)..[key] = on;
    values.value = m;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool('$_prefix$key', on);
    } catch (_) {}
    try {
      await UserService.updateUser({'notif_prefs': m});
    } catch (_) {}
  }

  /// True when a push of this type may be shown. Unknown types are allowed
  /// unless everything is switched off.
  static Future<bool> allows(String? type) async {
    await load();
    final m = values.value;
    if (m['all'] == false) return false;
    if (type == null) return true;
    return m[type] ?? true;
  }
}