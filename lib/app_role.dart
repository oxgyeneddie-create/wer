import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'library_service.dart';

// ─────────────────────────────────────────────────────────────
// APP ROLE — is the signed-in user an artist (has a Library)?
// The bottom bar listens to this: artists get a Studio tab,
// listeners get a Profile tab.
// ─────────────────────────────────────────────────────────────
final ValueNotifier<bool> isArtistNotifier = ValueNotifier<bool>(false);

Future<void> refreshArtistRole() async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) {
    isArtistNotifier.value = false;
    return;
  }
  try {
    final lib = await LibraryService.getMyLibrary(user.uid);
    isArtistNotifier.value = lib != null;
  } catch (_) {
    // keep the last known value if the network fails
  }
}