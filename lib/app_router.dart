import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'home_screen.dart';
import 'login_screen.dart';

// ─────────────────────────────────────────────────────────────
// APP ROUTER
// Used as MaterialApp home. Watches Firebase auth state and
// routes to HomeScreen or LoginScreen. Keeps main.dart from
// directly importing home_screen.dart, which breaks the
// circular import chain with audio_handler.dart.
// ─────────────────────────────────────────────────────────────
class AppRouter extends StatelessWidget {
  const AppRouter({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            backgroundColor: Colors.black,
            body: Center(
              child: CircularProgressIndicator(color: Color(0xFFD4A017)),
            ),
          );
        }
        if (snapshot.hasData && snapshot.data != null) {
          return const HomeScreen();
        }
        return LoginScreen();
      },
    );
  }
}