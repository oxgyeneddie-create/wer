import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:provider/provider.dart';
import 'firebase_options.dart';
import 'app_router.dart';
import 'globals.dart';
import 'theme.dart';
import 'supabase_service.dart';
import 'wer_providers.dart';
import 'notification_prefs.dart';
import 'mute_service.dart';

// ─────────────────────────────────────────────────────────────
// LOCAL NOTIFICATIONS SETUP
// ─────────────────────────────────────────────────────────────
final FlutterLocalNotificationsPlugin localNotifications =
    FlutterLocalNotificationsPlugin();

const AndroidNotificationChannel werChannel = AndroidNotificationChannel(
  'wer_high_importance',
  'WER Notifications',
  description: 'WER music platform notifications',
  importance: Importance.high,
);

Future<void> _initLocalNotifications() async {
  const androidSettings =
      AndroidInitializationSettings('@mipmap/ic_launcher');
  const iosSettings = DarwinInitializationSettings(
    requestAlertPermission: false,
    requestBadgePermission: false,
    requestSoundPermission: false,
  );
  const settings =
      InitializationSettings(android: androidSettings, iOS: iosSettings);

  await localNotifications.initialize(settings,
      onDidReceiveNotificationResponse: (details) {
    // TODO: navigate based on details.payload
  });

  await localNotifications
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(werChannel);
}

Future<void> _showLocalNotification(RemoteMessage message) async {
  final notification = message.notification;
  if (notification == null) return;
  // Respect the user's Notifications settings (type comes from data.type)
  if (!await NotificationPrefs.allows(message.data['type']?.toString())) return;
  // Muted artist: no alert (the sender includes data.artist_id)
  if (await MuteService.isMutedOnPhone(message.data['artist_id']?.toString())) return;

  const androidDetails = AndroidNotificationDetails(
    'wer_high_importance',
    'WER Notifications',
    channelDescription: 'WER music platform notifications',
    importance: Importance.high,
    priority: Priority.high,
    icon: '@mipmap/ic_launcher',
  );
  const iosDetails = DarwinNotificationDetails();
  const details =
      NotificationDetails(android: androidDetails, iOS: iosDetails);

  await localNotifications.show(
    notification.hashCode,
    notification.title,
    notification.body,
    details,
    payload: message.data['route'],
  );
}

// ─────────────────────────────────────────────────────────────
// BACKGROUND MESSAGE HANDLER (must be top-level)
// ─────────────────────────────────────────────────────────────
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
}

// ─────────────────────────────────────────────────────────────
// MAIN
// ─────────────────────────────────────────────────────────────
void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await initSupabase();

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

  await _initLocalNotifications();

  // audioHandler lives in globals.dart — assign here
  audioHandler = await initAudioService();

  // WER has a single theme now (charcoal), always dark
  final savedTheme = await loadTheme();
  themeNotifier.value = savedTheme;

  FirebaseAuth.instance.authStateChanges().listen((user) async {
    if (user != null) {
      await _onUserLogin(user);
    } else {
      await _onUserLogout();
    }
  });

  FirebaseMessaging.onMessage.listen((message) {
    _showLocalNotification(message);
  });

  runApp(const WerAppRoot());
}

// ─────────────────────────────────────────────────────────────
// ON USER LOGIN
// ─────────────────────────────────────────────────────────────
Future<void> _onUserLogin(User user) async {
  try {
    await UserService.upsertUser(
      uid: user.uid,
      email: user.email ?? '',
      displayName:
          user.displayName ?? user.email?.split('@')[0] ?? 'User',
      photoUrl: user.photoURL,
    );
    await WalletService.initWallet();
    await _saveFcmToken(user.uid);
    FirebaseMessaging.instance.onTokenRefresh.listen((newToken) {
      UserService.updateUser({'fcm_token': newToken});
    });
  } catch (e) {
    debugPrint('Login setup error: $e');
  }
}

// ─────────────────────────────────────────────────────────────
// ON USER LOGOUT
// ─────────────────────────────────────────────────────────────
Future<void> _onUserLogout() async {
  try {
    await UserService.setOnline(false);
  } catch (e) {
    debugPrint('Logout error: $e');
  }
}

// ─────────────────────────────────────────────────────────────
// SAVE FCM TOKEN
// ─────────────────────────────────────────────────────────────
Future<void> _saveFcmToken(String userId) async {
  try {
    final messaging = FirebaseMessaging.instance;
    await messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    final token = await messaging.getToken();
    if (token == null) return;
    await UserService.updateUser({'fcm_token': token});
    debugPrint('FCM token saved for $userId');
  } catch (e) {
    debugPrint('FCM token error: $e');
  }
}

// ─────────────────────────────────────────────────────────────
// APP ROOT — wraps with providers
// ─────────────────────────────────────────────────────────────
class WerAppRoot extends StatelessWidget {
  const WerAppRoot({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => WerFontProvider()),
        ChangeNotifierProvider(create: (_) => WerAccentProvider()),
        ChangeNotifierProvider(create: (_) => WerPlayerStyleProvider()),
      ],
      child: const WerApp(),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// APP — one theme only: charcoal / vintage beige / muted red,
// warm-white buttons. Rebuilds on font/accent change.
// ─────────────────────────────────────────────────────────────
class WerApp extends StatelessWidget {
  const WerApp({super.key});

  @override
  Widget build(BuildContext context) {
    final fontProvider = context.watch<WerFontProvider>();
    final accentProvider = context.watch<WerAccentProvider>();

    final werTheme = accentProvider
        .buildTheme(
          mode: ThemeMode.dark,
          textTheme: fontProvider.textTheme.apply(
              bodyColor: WerColors.darkText, displayColor: WerColors.darkText),
        )
        .copyWith(
          scaffoldBackgroundColor: WerColors.charcoal,
          appBarTheme: const AppBarTheme(
            backgroundColor: WerColors.charcoal,
            foregroundColor: WerColors.darkText,
            elevation: 0,
          ),
          elevatedButtonTheme: ElevatedButtonThemeData(
            style: ElevatedButton.styleFrom(
              backgroundColor: WerColors.warmWhite,
              foregroundColor: WerColors.charcoal,
            ),
          ),
          filledButtonTheme: FilledButtonThemeData(
            style: FilledButton.styleFrom(
              backgroundColor: WerColors.warmWhite,
              foregroundColor: WerColors.charcoal,
            ),
          ),
        );

    return MaterialApp(
      title: 'WER',
      debugShowCheckedModeBanner: false,
      theme: werTheme,
      darkTheme: werTheme,
      themeMode: ThemeMode.dark,
      home: const AppRouter(),
    );
  }
}