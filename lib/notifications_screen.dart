import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'notification_prefs.dart';
import 'theme.dart';
import 'home_screen.dart' show werHeader, werBody;

// ─────────────────────────────────────────────────────────────
// NOTIFICATIONS SETTINGS
// One master switch plus one switch per type. The phone's own
// permission is checked and can be opened from here.
// ─────────────────────────────────────────────────────────────
const Color _sub = Color(0xFFA39E94);

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});
  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen>
    with WidgetsBindingObserver {
  bool _ready = false;
  bool _osAllowed = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Coming back from the phone's settings: check again.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkOs();
  }

  Future<void> _init() async {
    await NotificationPrefs.load();
    await _checkOs();
    if (mounted) setState(() => _ready = true);
  }

  Future<void> _checkOs() async {
    try {
      final s = await Permission.notification.status;
      if (mounted) setState(() => _osAllowed = s.isGranted);
    } catch (_) {}
  }

  Future<void> _fixOs() async {
    final r = await Permission.notification.request();
    if (!r.isGranted) await openAppSettings();
    await _checkOs();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: WerColors.charcoal,
      appBar: AppBar(
        backgroundColor: WerColors.charcoal,
        elevation: 0,
        iconTheme: const IconThemeData(color: WerColors.warmWhite),
        title: Text('Notifications',
            style: werHeader(fontSize: 18, color: WerColors.warmWhite)),
      ),
      body: !_ready
          ? const Center(
              child: CircularProgressIndicator(
                  color: WerColors.gold, strokeWidth: 2))
          : ValueListenableBuilder<Map<String, bool>>(
              valueListenable: NotificationPrefs.values,
              builder: (context, v, _) {
                final all = v['all'] ?? true;
                return ListView(
                  padding: const EdgeInsets.only(bottom: 80),
                  children: [
                    if (!_osAllowed)
                      InkWell(
                        onTap: _fixOs,
                        child: Container(
                          margin: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.06),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                                color: const Color(0xFFFF0000)
                                    .withOpacity(0.6)),
                          ),
                          child: Row(children: [
                            const Icon(Icons.notifications_off_outlined,
                                color: Color(0xFFFF0000)),
                            const SizedBox(width: 12),
                            Expanded(
                                child: Text(
                                    'Notifications are blocked for WER on this phone. Tap to turn them on.',
                                    style: werBody(
                                        fontSize: 13,
                                        color: WerColors.warmWhite))),
                          ]),
                        ),
                      ),
                    _switch('Allow notifications', null, all, 'all',
                        icon: Icons.notifications_active_outlined),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 6),
                      child: Text('WHAT TO NOTIFY ME ABOUT',
                          style: werBody(
                              fontSize: 11,
                              color: _sub,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.2)),
                    ),
                    _switch('New releases', 'Songs and albums from artists you follow',
                        v['release'] ?? true, 'release',
                        icon: Icons.new_releases_outlined, enabled: all),
                    _switch('Messages', 'Direct messages and Echo Room replies',
                        v['message'] ?? true, 'message',
                        icon: Icons.chat_bubble_outline_rounded, enabled: all),
                    _switch('Roots and gifts', 'Gifts you receive and wallet activity',
                        v['roots'] ?? true, 'roots',
                        icon: Icons.card_giftcard_rounded, enabled: all),
                    _switch('Events', 'Events and live sessions from artists you follow',
                        v['event'] ?? true, 'event',
                        icon: Icons.event_outlined, enabled: all),
                  ],
                );
              },
            ),
    );
  }

  Widget _switch(String title, String? subtitle, bool value, String key,
      {required IconData icon, bool enabled = true}) {
    return Opacity(
      opacity: enabled ? 1 : 0.4,
      child: InkWell(
        onTap: enabled
            ? () {
                HapticFeedback.selectionClick();
                NotificationPrefs.set(key, !value);
              }
            : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          child: Row(children: [
            Icon(icon, color: _sub, size: 22),
            const SizedBox(width: 14),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
              Text(title,
                  style: werBody(
                      fontSize: 15,
                      color: WerColors.warmWhite,
                      fontWeight: FontWeight.w500)),
              if (subtitle != null)
                Text(subtitle, style: werBody(fontSize: 12, color: _sub)),
            ])),
            Switch(
              value: value,
              onChanged: enabled
                  ? (b) => NotificationPrefs.set(key, b)
                  : null,
              activeColor: WerColors.warmWhite,
              activeTrackColor: WerColors.gold,
            ),
          ]),
        ),
      ),
    );
  }
}