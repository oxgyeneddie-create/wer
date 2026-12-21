import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;
import 'theme.dart';
import 'supabase_service.dart';
import 'mute_service.dart';
import 'artist_profile_screen.dart';
import 'song_actions.dart';
import 'home_screen.dart' show werBody, werHeader;

// ─────────────────────────────────────────────────────────────
// FOLLOWED ARTISTS
// The "users" table only knows the name someone signed up with
// (e.g. Eddie). An artist's real name is the stage name in their
// Library. This loads the people you follow and swaps in the
// stage name and Library photo, so "Rapper 1" shows as Rapper 1.
//
// Every row keeps its old keys (id, display_name, photo_url), so
// the screens that already use them keep working. Extra keys:
//   library_id, is_library, lib_type, based_town, main_genre, bio
// ─────────────────────────────────────────────────────────────
class FollowedArtists {
  static Future<List<Map<String, dynamic>>> load(String uid) async {
    final base = await FollowService.getFollowedArtists(uid);
    if (base.isEmpty) return base;
    final ids = base.map((u) => u['id'].toString()).toList();

    final libByUser = <String, Map<String, dynamic>>{};
    try {
      final libs = await Supabase.instance.client
          .from('libraries')
          .select()
          .inFilter('user_id', ids);
      for (final l in List<Map<String, dynamic>>.from(libs)) {
        libByUser[l['user_id'].toString()] = l;
      }
    } catch (e) {
      debugPrint('FollowedArtists libraries error: $e');
    }

    return base.map((u) {
      final row = Map<String, dynamic>.from(u);
      final lib = libByUser[u['id'].toString()];
      if (lib != null) {
        final stage = (lib['stage_name'] ?? '').toString().trim();
        final photo = (lib['photo_url'] ?? '').toString().trim();
        if (stage.isNotEmpty) row['display_name'] = stage;
        if (photo.isNotEmpty) row['photo_url'] = photo;
        row['library_id'] = lib['id'].toString();
        row['is_library'] = true;
        row['lib_type'] = (lib['type'] ?? 'artist').toString();
        row['based_town'] = lib['based_town'];
        row['main_genre'] = lib['main_genre'];
        row['bio'] = lib['bio'];
      } else {
        row['is_library'] = false;
      }
      return row;
    }).toList();
  }

  /// "Artist" or "Label"
  static String kind(Map<String, dynamic> a) =>
      (a['lib_type'] ?? 'artist').toString() == 'label' ? 'Label' : 'Artist';
}

// Open the artist's full profile (songs, albums, about, mute, block)
Future<void> openFollowedProfile(BuildContext context, Map<String, dynamic> a) {
  return openArtistProfile(context,
      libraryId: a['library_id']?.toString(), userId: a['id']?.toString());
}

// Play every song of one followed artist
Future<void> playFollowedArtist(
    BuildContext context, Map<String, dynamic> a) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    List<Map<String, dynamic>> songs = [];
    final libId = a['library_id']?.toString();
    if (libId != null && libId.isNotEmpty) {
      songs = await SongService.getSongsByLibrary(libId);
    } else {
      songs = await SongService.getSongsByArtist(
          (a['display_name'] ?? '').toString());
    }
    songs = songs.where((s) => ((s['url'] ?? '') as Object).toString().isNotEmpty).toList();
    if (songs.isEmpty) {
      messenger.showSnackBar(SnackBar(
          content: Text('No songs from this artist yet',
              style: werBody(color: WerColors.warmWhite)),
          backgroundColor: WerColors.charcoalRaised,
          behavior: SnackBarBehavior.floating));
      return;
    }
    playSongRows(songs, 0);
  } catch (e) {
    messenger.showSnackBar(SnackBar(
        content: Text('Could not play: $e',
            style: const TextStyle(
                color: Color(0xFFFF0000), fontWeight: FontWeight.w600)),
        backgroundColor: WerColors.charcoalRaised,
        behavior: SnackBarBehavior.floating));
  }
}

void _showArtistInfo(BuildContext context, Map<String, dynamic> a) {
  final rows = <MapEntry<String, String>>[
    MapEntry('Type', FollowedArtists.kind(a)),
    MapEntry('Based in', (a['based_town'] ?? '').toString()),
    MapEntry('Main genre', (a['main_genre'] ?? '').toString()),
    MapEntry('About', (a['bio'] ?? '').toString()),
  ].where((e) => e.value.trim().isNotEmpty).toList();
  showModalBottomSheet(
    context: context,
    backgroundColor: WerColors.charcoalRaised,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 24),
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text((a['display_name'] ?? 'Artist').toString(),
                  style: werHeader(fontSize: 20, color: WerColors.warmWhite)),
              const SizedBox(height: 12),
              if (rows.isEmpty)
                Text('No more details yet.',
                    style: werBody(color: const Color(0xFFA39E94))),
              for (final r in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                            width: 90,
                            child: Text(r.key,
                                style: werBody(
                                    fontSize: 13,
                                    color: const Color(0xFFA39E94)))),
                        Expanded(
                            child: Text(r.value,
                                style: werBody(
                                    fontSize: 14,
                                    color: WerColors.warmWhite))),
                      ]),
                ),
            ]),
      ),
    ),
  );
}

/// The menu for one followed artist: Play, Open profile, Info, Mute, Unfollow.
/// Returns true when the list changed (unfollowed), so the caller can reload.
Future<bool> showFollowedArtistMenu(
    BuildContext context, Map<String, dynamic> a) async {
  final id = a['id'].toString();
  final name = (a['display_name'] ?? 'Artist').toString();
  final muted = MuteService.isMuted(id);

  Widget item(IconData icon, String label, String value, {Color? color}) =>
      ListTile(
        leading: Icon(icon, color: color ?? WerColors.warmWhite, size: 22),
        title: Text(label,
            style: werBody(
                color: color ?? WerColors.warmWhite,
                fontWeight: FontWeight.w500)),
        onTap: () => Navigator.pop(context, value),
      );

  final choice = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: WerColors.charcoalRaised,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const SizedBox(height: 14),
        Text(name, style: werHeader(fontSize: 17, color: WerColors.warmWhite)),
        const SizedBox(height: 6),
        item(Icons.play_arrow_rounded, 'Play', 'play'),
        item(Icons.person_outline_rounded, 'Open profile', 'open'),
        item(Icons.info_outline_rounded, 'Info', 'info'),
        item(
            muted
                ? Icons.notifications_active_outlined
                : Icons.notifications_off_outlined,
            muted ? 'Unmute' : 'Mute',
            'mute'),
        item(Icons.person_remove_outlined, 'Unfollow', 'unfollow',
            color: const Color(0xFFFF0000)),
        const SizedBox(height: 10),
      ]),
    ),
  );

  if (choice == null || !context.mounted) return false;
  switch (choice) {
    case 'play':
      await playFollowedArtist(context, a);
      return false;
    case 'open':
      openFollowedProfile(context, a);
      return false;
    case 'info':
      _showArtistInfo(context, a);
      return false;
    case 'mute':
      if (muted) {
        await MuteService.unmute(id);
      } else {
        await MuteService.mute(id);
      }
      return false;
    case 'unfollow':
      await FollowService.unfollow(id);
      return true;
  }
  return false;
}