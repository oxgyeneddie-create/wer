import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'dart:typed_data';
import 'firebase_options.dart';
import 'home_screen.dart';
import 'login_screen.dart';
import 'audio_handler.dart';
import 'theme.dart';
import 'supabase_service.dart';

late MyAudioHandler audioHandler;
Map<String, Uint8List?> globalAlbumArts = {};

// ─────────────────────────────────────────────────────────────
// BACKGROUND MESSAGE HANDLER
// ─────────────────────────────────────────────────────────────
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Init Supabase
  await initSupabase();

  // Init Firebase (Auth + FCM only)
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

  audioHandler = await initAudioService() as MyAudioHandler;

  // Load saved theme before runApp
  final savedTheme = await loadTheme();
  themeNotifier.value = savedTheme;

  // Auth state listener
  FirebaseAuth.instance.authStateChanges().listen((user) async {
    if (user != null) {
      await _onUserLogin(user);
    } else {
      await _onUserLogout();
    }
  });

  runApp(const WerApp());
}

// ─────────────────────────────────────────────────────────────
// ON USER LOGIN
// ─────────────────────────────────────────────────────────────
Future<void> _onUserLogin(User user) async {
  try {
    // 1. Upsert user in Supabase
    await UserService.upsertUser(
      uid: user.uid,
      email: user.email ?? '',
      displayName: user.displayName ??
          user.email?.split('@')[0] ??
          'User',
      photoUrl: user.photoURL,
    );

    // 2. Init wallet in Supabase
    await WalletService.initWallet();

    // 3. Save FCM token
    await _saveFcmToken(user.uid);

    // 4. Listen for FCM token refresh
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
  } catch (e) {
    debugPrint('FCM token error: $e');
  }
}

// ─────────────────────────────────────────────────────────────
// APP
// ─────────────────────────────────────────────────────────────
class WerApp extends StatelessWidget {
  const WerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeNotifier,
      builder: (_, mode, __) {
        return MaterialApp(
          title: 'WER',
          debugShowCheckedModeBanner: false,
          theme: werLightTheme(),
          darkTheme: werDarkTheme(),
          themeMode: mode,
          // Always start on the main app shell; Profile will handle login gating.
          home: const HomeScreen(),
        );
      },
    );
  }
}