import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'schedule_service.dart';
import 'mute_service.dart';

// ─────────────────────────────────────────────────────────────
// CONFIG
// ─────────────────────────────────────────────────────────────
class WerConfig {
  static const supabaseUrl      = 'https://bxxzswqerctyscwttipg.supabase.co';
  static const supabaseAnonKey  = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImJ4eHpzd3FlcmN0eXNjd3R0aXBnIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzM4ODUyNzUsImV4cCI6MjA4OTQ2MTI3NX0.p9VX42ARbw7UC6GkBW0clrGA2haEIa_usi7ofjB7wlY';
  static const workerUrl        = 'https://wer-upload.jostarsociety.workers.dev';
  static const r2PublicUrl      = 'https://pub-150d5a7a99c04e90ba976330c742e0ae.r2.dev';
}

// Worker auth: the app sends the signed-in user's Firebase ID token.
// The Worker verifies it, so no shared secret ships inside the app.
class WorkerAuth {
  static Future<Map<String, String>> headers([Map<String, String>? extra]) async {
    final token = await fb.FirebaseAuth.instance.currentUser?.getIdToken();
    return {
      if (token != null) 'Authorization': 'Bearer $token',
      ...?extra,
    };
  }
}

// ─────────────────────────────────────────────────────────────
// INIT
// ─────────────────────────────────────────────────────────────
Future<void> initSupabase() async {
  await Supabase.initialize(
    url: WerConfig.supabaseUrl,
    anonKey: WerConfig.supabaseAnonKey,
  );
}

// ─────────────────────────────────────────────────────────────
// CLIENT HELPERS
// ─────────────────────────────────────────────────────────────
SupabaseClient get _db => Supabase.instance.client;
String? get _uid => fb.FirebaseAuth.instance.currentUser?.uid;

// ─────────────────────────────────────────────────────────────
// R2 UPLOAD SERVICE
// ─────────────────────────────────────────────────────────────
class R2Service {
  static Future<String?> upload({
    required File file,
    required String folder,
    required String fileName,
    String contentType = 'application/octet-stream',
  }) async {
    try {
      final key      = '$folder/$fileName';
      final endpoint = Uri.parse('${WerConfig.workerUrl}/$key');
      final bytes    = await file.readAsBytes();

      final response = await http.put(
        endpoint,
        body: bytes,
        headers: await WorkerAuth.headers({'Content-Type': contentType}),
      );

      if (response.statusCode == 200) {
        try {
          final data        = jsonDecode(response.body) as Map<String, dynamic>;
          final returnedUrl = data['url'] as String?;
          if (returnedUrl != null && returnedUrl.isNotEmpty) {
            print('R2 upload success → $returnedUrl');
            return returnedUrl;
          }
        } catch (_) {}
        final fallback = '${WerConfig.r2PublicUrl}/$key';
        print('R2 upload success (fallback URL) → $fallback');
        return fallback;
      }

      print('R2 upload FAILED: ${response.statusCode} ${response.body}');
      return null;
    } catch (e) {
      print('R2 upload error: $e');
      return null;
    }
  }

  static Future<String?> uploadBytes({
    required Uint8List bytes,
    required String folder,
    required String fileName,
    String contentType = 'application/octet-stream',
  }) async {
    try {
      final key      = '$folder/$fileName';
      final endpoint = Uri.parse('${WerConfig.workerUrl}/$key');

      final response = await http.put(
        endpoint,
        body: bytes,
        headers: await WorkerAuth.headers({'Content-Type': contentType}),
      );

      if (response.statusCode == 200) {
        try {
          final data        = jsonDecode(response.body) as Map<String, dynamic>;
          final returnedUrl = data['url'] as String?;
          if (returnedUrl != null && returnedUrl.isNotEmpty) return returnedUrl;
        } catch (_) {}
        return '${WerConfig.r2PublicUrl}/$key';
      }
      return null;
    } catch (e) {
      print('R2 uploadBytes error: $e');
      return null;
    }
  }

  static Future<bool> delete(String key) async {
    try {
      final response = await http.delete(
        Uri.parse('${WerConfig.workerUrl}/$key'),
        headers: await WorkerAuth.headers(),
      );
      return response.statusCode == 200;
    } catch (e) {
      print('R2 delete error: $e');
      return false;
    }
  }
}

// ─────────────────────────────────────────────────────────────
// USER SERVICE
// ─────────────────────────────────────────────────────────────
class UserService {
  static Future<void> upsertUser({
    required String uid,
    required String email,
    required String displayName,
    String? photoUrl,
  }) async {
    try {
      final data = <String, dynamic>{
        'id':           uid,
        'email':        email,
        'display_name': displayName,
        'online':       true,
        'last_seen':    DateTime.now().toIso8601String(),
      };
      if (photoUrl != null && photoUrl.isNotEmpty) {
        data['photo_url'] = photoUrl;
      }
      await _db.from('users').upsert(data, onConflict: 'id');
      print('upsertUser OK for $uid');
    } catch (e) {
      print('upsertUser error: $e');
    }
  }

  static Future<Map<String, dynamic>?> getUser(String uid) async {
    try {
      final res = await _db.from('users').select().eq('id', uid).maybeSingle();
      return res;
    } catch (e) {
      print('getUser error: $e');
      return null;
    }
  }

  static Future<void> updateUser(Map<String, dynamic> data) async {
    if (_uid == null) return;
    try {
      await _db.from('users').update(data).eq('id', _uid!);
    } catch (e) {
      print('updateUser error: $e');
    }
  }

  static Future<bool> _workerUpdateProfile(Map<String, dynamic> fields) async {
    try {
      final response = await http.patch(
        Uri.parse('${WerConfig.workerUrl}/profile'),
        headers: await WorkerAuth.headers({'Content-Type': 'application/json'}),
        body: jsonEncode(fields),
      );
      if (response.statusCode == 200) {
        print('Profile update OK: ${response.body}');
        return true;
      }
      print('Profile update FAILED: ${response.statusCode} ${response.body}');
      return false;
    } catch (e) {
      print('_workerUpdateProfile error: $e');
      return false;
    }
  }

  static Future<void> updateProfile({
    required String uid,
    required String displayName,
    required String username,
    required String bio,
  }) async {
    await _workerUpdateProfile({
      'uid':          uid,
      'display_name': displayName,
      'username':     username,
      'bio':          bio,
    });
  }

  static Future<void> updatePhotoUrl(String uid, String photoUrl) async {
    final user = fb.FirebaseAuth.instance.currentUser;
    if (user != null) {
      await upsertUser(
        uid:         uid,
        email:       user.email ?? '',
        displayName: user.displayName ?? user.email?.split('@')[0] ?? 'User',
        photoUrl:    photoUrl,
      );
    }
    await _workerUpdateProfile({'uid': uid, 'photo_url': photoUrl});
  }

  static Future<void> updateCoverUrl(String uid, String coverUrl) async {
    final user = fb.FirebaseAuth.instance.currentUser;
    if (user != null) {
      await upsertUser(
        uid:         uid,
        email:       user.email ?? '',
        displayName: user.displayName ?? user.email?.split('@')[0] ?? 'User',
      );
    }
    await _workerUpdateProfile({'uid': uid, 'cover_url': coverUrl});
  }

  static Future<void> updateDisplayName(String uid, String name) async {
    try {
      await _db.from('users').update({'display_name': name}).eq('id', uid);
    } catch (e) {
      print('updateDisplayName error: $e');
    }
  }

  static Future<void> setOnline(bool online) async {
    if (_uid == null) return;
    try {
      await _db.from('users').update({
        'online':    online,
        'last_seen': DateTime.now().toIso8601String(),
      }).eq('id', _uid!);
    } catch (e) {
      print('setOnline error: $e');
    }
  }

  static Future<List<Map<String, dynamic>>> searchUsers(String query) async {
    try {
      final res = await _db
          .from('users')
          .select()
          .ilike('display_name', '%$query%')
          .limit(10);
      return List<Map<String, dynamic>>.from(res);
    } catch (e) {
      print('searchUsers error: $e');
      return [];
    }
  }

  static Future<List<Map<String, dynamic>>> getArtists() async {
    try {
      final res = await _db.from('users').select().eq('is_artist', true).limit(20);
      return List<Map<String, dynamic>>.from(res);
    } catch (e) {
      print('getArtists error: $e');
      return [];
    }
  }

  static Stream<List<Map<String, dynamic>>> streamArtists() {
    return _db
        .from('users')
        .stream(primaryKey: ['id'])
        .eq('is_artist', true)
        .limit(5);
  }

  static Future<void> setArtistMode(String uid, bool isArtist) async {
    try {
      await _db.from('users').update({'is_artist': isArtist}).eq('id', uid);
    } catch (e) {
      print('setArtistMode error: $e');
    }
  }
}

// ─────────────────────────────────────────────────────────────
// FOLLOWS
// ─────────────────────────────────────────────────────────────
class FollowService {
  static Future<void> follow(String artistId) async {
    if (_uid == null) return;
    await _db.from('follows').upsert({'follower_id': _uid, 'artist_id': artistId});
  }

  static Future<void> unfollow(String artistId) async {
    if (_uid == null) return;
    await _db
        .from('follows')
        .delete()
        .eq('follower_id', _uid!)
        .eq('artist_id', artistId);
  }

  static Future<bool> isFollowing(String artistId) async {
    if (_uid == null) return false;
    final res = await _db
        .from('follows')
        .select()
        .eq('follower_id', _uid!)
        .eq('artist_id', artistId)
        .maybeSingle();
    return res != null;
  }

  static Future<int> getFollowerCount(String artistId) async {
    final res = await _db.from('follows').select().eq('artist_id', artistId);
    return (res as List).length;
  }

  static Stream<List<Map<String, dynamic>>> streamFollowers(String artistId) {
    return _db
        .from('follows')
        .stream(primaryKey: ['id'])
        .eq('artist_id', artistId);
  }

  static Future<List<Map<String, dynamic>>> getFollowedArtists(String uid) async {
    try {
      final follows = await _db
          .from('follows')
          .select('artist_id')
          .eq('follower_id', uid);
      if ((follows as List).isEmpty) return [];
      final ids = follows.map((f) => f['artist_id'] as String).toList();
      final artists = await _db
          .from('users')
          .select()
          .inFilter('id', ids)
          .limit(20);
      return List<Map<String, dynamic>>.from(artists);
    } catch (e) {
      print('getFollowedArtists error: $e');
      return [];
    }
  }
}

// ─────────────────────────────────────────────────────────────
// BLOCKED ARTISTS
// ─────────────────────────────────────────────────────────────
class BlockService {
  static final Set<String> _blocked = {};
  static Set<String> get blockedIds => _blocked;

  /// Used to hide songs of blocked artists
  /// Also hides songs that are scheduled for later (the owner still sees them).
  static bool allows(Map<String, dynamic> song) =>
      !_blocked.contains(song['user_id']) &&
      (ScheduleService.isLive(song) || song['user_id'] == _uid);

  /// For Home suggestion rows: also leaves out muted artists.
  static bool feedAllows(Map<String, dynamic> song) =>
      allows(song) && MuteService.allows(song);

  static Future<void> load() async {
    if (_uid == null) {
      _blocked.clear();
      return;
    }
    try {
      final res = await _db
          .from('blocked_artists')
          .select('artist_id')
          .eq('user_id', _uid!);
      _blocked
        ..clear()
        ..addAll((res as List).map((r) => r['artist_id'] as String));
    } catch (e) {
      print('BlockService.load error: $e');
    }
  }

  static Future<void> block(String artistId) async {
    if (_uid == null || artistId == _uid) return;
    try {
      await _db
          .from('blocked_artists')
          .upsert({'user_id': _uid, 'artist_id': artistId});
      _blocked.add(artistId);
      try { await FollowService.unfollow(artistId); } catch (_) {}
    } catch (e) {
      print('BlockService.block error: $e');
    }
  }

  static Future<void> unblock(String artistId) async {
    if (_uid == null) return;
    try {
      await _db
          .from('blocked_artists')
          .delete()
          .eq('user_id', _uid!)
          .eq('artist_id', artistId);
      _blocked.remove(artistId);
    } catch (e) {
      print('BlockService.unblock error: $e');
    }
  }

  static Future<List<Map<String, dynamic>>> getBlockedArtists() async {
    await load();
    if (_blocked.isEmpty) return [];
    try {
      final res = await _db
          .from('users')
          .select()
          .inFilter('id', _blocked.toList());
      return List<Map<String, dynamic>>.from(res);
    } catch (e) {
      print('getBlockedArtists error: $e');
      return [];
    }
  }
}

// ─────────────────────────────────────────────────────────────
// SONGS
// ─────────────────────────────────────────────────────────────
class SongService {
    /// Goes up by one whenever a song is deleted, so Home can refresh itself.
  static final ValueNotifier<int> changeTick = ValueNotifier<int>(0);
    static Future<Map<String, dynamic>?> uploadSong({
    required File audioFile,
    File? coverImage,
    required String title,
    required String artist,
    required String contentType,
    required String genre,
    required String releaseType,
    required bool isFree,
    int price = 0,
    String? description,
    String? lyrics,
    String? collaborators,
    List<String> moods = const [],
    List<String> categories = const [],
    List<String> regions = const [],
    List<String> producers = const [],
    List<String> songWriters = const [],
    String? studioName,
    String? libraryId,
    String? labelLibraryId,
    int originalSizeKB = 0,
    int compressedSizeKB = 0,
    String? preUploadedAudioUrl,
    String? preUploadedCoverUrl,
    DateTime? releaseAt, // null = live now
    int? durationSeconds,
  }) async {
    if (_uid == null) return null;
    try {
      String? audioUrl = preUploadedAudioUrl;
      String? coverUrl = preUploadedCoverUrl;

      if (audioUrl == null || audioUrl.isEmpty) {
        final ts   = DateTime.now().millisecondsSinceEpoch;
        final ext  = audioFile.path.split('.').last.toLowerCase();
        final mime = switch (ext) {
          'mp3'  => 'audio/mpeg',
          'wav'  => 'audio/wav',
          'ogg'  => 'audio/ogg',
          'flac' => 'audio/flac',
          _      => 'audio/mp4',
        };
        audioUrl = await R2Service.upload(
          file:        audioFile,
          folder:      'songs',
          fileName:    '${_uid}_${ts}_audio.$ext',
          contentType: mime,
        );
      }

      if (audioUrl == null || audioUrl.isEmpty) {
        print('uploadSong: audioUrl is null — aborting Supabase insert');
        return null;
      }

      if (coverUrl == null && coverImage != null) {
        final ts = DateTime.now().millisecondsSinceEpoch;
        coverUrl = await R2Service.upload(
          file:        coverImage,
          folder:      'covers',
          fileName:    '${_uid}_${ts}_cover.jpg',
          contentType: 'image/jpeg',
        );
      }

      print('uploadSong → inserting row | audio: $audioUrl | cover: $coverUrl');

      final res = await _db.from('songs').insert({
        'user_id':            _uid,
        'library_id':         libraryId,
        'label_library_id':   labelLibraryId,
        'title':              title,
        'artist':             artist,
        'url':                audioUrl,
        'cover_url':          coverUrl,
        'content_type':       contentType,
        'genre':              genre,
        'release_type':       releaseType,
        'is_free':            isFree,
        'price':              price,
        'description':        description,
        'lyrics':             lyrics,
        'collaborators':      collaborators,
        'moods':              moods,
        'categories':         categories,
        'regions':            regions,
        'producers':          producers,
        'song_writers':       songWriters,
        'studio_name':        studioName,
        'original_size_kb':   originalSizeKB,
        'compressed_size_kb': compressedSizeKB,
        'compressed':         compressedSizeKB > 0,
        'plays':              0,
        'likes':              0,
        if (releaseAt != null)
          'release_at': releaseAt.toUtc().toIso8601String(),
        if (durationSeconds != null) 'duration_seconds': durationSeconds,
      }).select().single();

      print('uploadSong → insert OK, id: ${res['id']}');
      return res;
    } catch (e) {
      print('uploadSong error: $e');
      rethrow;
    }
  }
  static Stream<List<Map<String, dynamic>>> streamAllSongs() {
    return _db
        .from('songs')
        .stream(primaryKey: ['id'])
        .order('created_at', ascending: false)
        .map((rows) => rows
            .where((r) =>
                ScheduleService.isLive(r) || r['user_id'] == _uid)
            .toList());
  }

  static Stream<List<Map<String, dynamic>>> streamTrending({int limit = 10}) {
    return _db
        .from('songs')
        .stream(primaryKey: ['id'])
        .order('plays', ascending: false)
        .limit(limit)
        .map((rows) => rows.where(BlockService.feedAllows).toList());
  }

  static Future<List<Map<String, dynamic>>> getTrending({int limit = 10}) async {
    final res = await _db
        .from('songs')
        .select()
        .order('plays', ascending: false)
        .limit(limit);
    return List<Map<String, dynamic>>.from(res)
        .where(BlockService.feedAllows)
        .toList();
  }

  static Future<Map<String, dynamic>?> getTopSong() async {
    try {
      final res = await _db
          .from('songs')
          .select()
          .order('plays', ascending: false)
          .limit(15);
      for (final r in List<Map<String, dynamic>>.from(res as List)) {
        if (BlockService.feedAllows(r)) return r;
      }
      return null;
    } catch (e) {
      print('getTopSong error: $e');
      return null;
    }
  }

  /// All songs that belong to one Library (an Artist or a Label).
  /// This is the main way to show "more from this artist".
  static Future<List<Map<String, dynamic>>> getSongsByLibrary(
      String libraryId) async {
    final res = await _db
        .from('songs')
        .select()
        .eq('library_id', libraryId)
        .order('plays', ascending: false)
        .limit(50);
    return List<Map<String, dynamic>>.from(res)
        .where((r) =>
            r['url'] != null && r['url'] != '' && BlockService.allows(r))
        .toList();
  }

  /// Old way (by name text). Kept for songs uploaded before libraries existed.
  static Future<List<Map<String, dynamic>>> getSongsByArtist(String artist) async {
    final res = await _db
        .from('songs')
        .select()
        .eq('artist', artist)
        .order('plays', ascending: false)
        .limit(20);
    return List<Map<String, dynamic>>.from(res)
        .where(BlockService.allows)
        .toList();
  }

  static Future<Map<String, dynamic>?> getSongByUrl(String url) async {
    try {
      return await _db.from('songs').select().eq('url', url).maybeSingle();
    } catch (e) {
      return null;
    }
  }

  static Future<void> updateLyricsByUrl({
    required String url,
    required String lyrics,
  }) async {
    try {
      await _db.from('songs').update({'lyrics': lyrics}).eq('url', url);
    } catch (e) {
      print('updateLyrics error: $e');
    }
  }

  static Stream<List<Map<String, dynamic>>> streamMySongs() {
    return _db
        .from('songs')
        .stream(primaryKey: ['id'])
        .eq('user_id', _uid ?? '')
        .order('created_at', ascending: false);
  }

    static Future<void> deleteSong(
      int songId, String audioUrl, String? coverUrl) async {
    // 1. Remove the song itself
    await _db.from('songs').delete().eq('id', songId);

    // 2. Remove everything that points at the song (errors ignored)
    for (final table in ['song_likes', 'play_events', 'user_signals']) {
      try {
        await _db.from(table).delete().eq('song_id', songId);
      } catch (_) {}
    }

    // 3. Tell Home to refresh right away
    changeTick.value++;

    // 4. Remove the files from R2
    String keyOf(String url) {
      final path = Uri.tryParse(url)?.path ?? url;
      return path.startsWith('/') ? path.substring(1) : path;
    }

    if (audioUrl.isNotEmpty) await R2Service.delete(keyOf(audioUrl));
    if (coverUrl != null && coverUrl.isNotEmpty) {
      // Album songs share one cover, so only delete it when no song uses it
      try {
        final others = await _db
            .from('songs')
            .select('id')
            .eq('cover_url', coverUrl)
            .limit(1);
        if ((others as List).isEmpty) {
          await R2Service.delete(keyOf(coverUrl));
        }
      } catch (_) {}
    }
  }
  static Future<void> incrementPlays(int songId) async {
    await _db.rpc('increment_plays', params: {'song_id': songId});
  }

  static Future<List<Map<String, dynamic>>> searchSongs(String query) async {
    final res = await _db
        .from('songs')
        .select()
        .or('title.ilike.%$query%,artist.ilike.%$query%')
        .limit(20);
    return List<Map<String, dynamic>>.from(res)
        .where(BlockService.allows)
        .toList();
  }

  static Future<List<String>> getActiveGenres() async {
    try {
      final res = await _db
          .from('songs')
          .select('genre')
          .not('url', 'is', null)
          .neq('url', '');
      final genres = (res as List)
          .map((r) => r['genre'] as String?)
          .whereType<String>()
          .where((g) => g.trim().isNotEmpty)
          .toSet()
          .toList();
      genres.sort();
      return genres;
    } catch (e) {
      print('getActiveGenres error: $e');
      return [];
    }
  }

  static Future<Map<String, int>> getGenreSongCounts() async {
    try {
      final res = await _db
          .from('songs')
          .select('genre')
          .not('url', 'is', null)
          .neq('url', '');
      final counts = <String, int>{};
      for (final row in (res as List)) {
        final g = row['genre'] as String?;
        if (g != null && g.trim().isNotEmpty) {
          counts[g] = (counts[g] ?? 0) + 1;
        }
      }
      return counts;
    } catch (e) {
      print('getGenreSongCounts error: $e');
      return {};
    }
  }

  static Future<List<Map<String, dynamic>>> getArtistsByGenre({
    required String genre,
    int limit = 10,
  }) async {
    try {
      final res = await _db
          .from('songs')
          .select('user_id, artist')
          .eq('genre', genre)
          .not('url', 'is', null)
          .neq('url', '');
      final seen = <String>{};
      final artistIds = <String>[];
      for (final row in (res as List)) {
        final uid = row['user_id'] as String?;
        if (uid != null && seen.add(uid)) artistIds.add(uid);
        if (artistIds.length >= limit) break;
      }
      if (artistIds.isEmpty) return [];
      final users = await _db
          .from('users')
          .select()
          .inFilter('id', artistIds)
          .limit(limit);
      return List<Map<String, dynamic>>.from(users);
    } catch (e) {
      print('getArtistsByGenre error: $e');
      return [];
    }
  }

  static Stream<List<Map<String, dynamic>>> streamNewReleases({int limit = 10}) {
    return _db
        .from('songs')
        .stream(primaryKey: ['id'])
        .order('created_at', ascending: false)
        .limit(limit)
        .map((rows) {
          final list = rows
              .where((r) =>
                  r['url'] != null &&
                  r['url'] != '' &&
                  BlockService.feedAllows(r))
              .toList();
          // A scheduled song counts as new from the moment it goes live
          DateTime when(Map<String, dynamic> r) =>
              ScheduleService.releaseAt(r) ??
              DateTime.tryParse('${r['created_at']}')?.toLocal() ??
              DateTime(2000);
          list.sort((a, b) => when(b).compareTo(when(a)));
          return list;
        });
  }

  static Stream<List<Map<String, dynamic>>> streamByGenre({required String genre, int limit = 10}) {
    return _db
        .from('songs')
        .stream(primaryKey: ['id'])
        .eq('genre', genre)
        .order('plays', ascending: false)
        .limit(limit)
        .map((rows) => rows.where((r) => r['url'] != null && r['url'] != '' && BlockService.feedAllows(r)).toList());
  }

  static Stream<List<Map<String, dynamic>>> streamByRegion({
    String? region,
    int limit = 10,
  }) {
    if (region != null) {
      return _db
          .from('songs')
          .stream(primaryKey: ['id'])
          .eq('region', region)
          .order('plays', ascending: false)
          .limit(limit)
          .map((rows) => rows
              .where((r) => r['url'] != null && r['url'] != '' && BlockService.feedAllows(r))
              .toList());
    }
    return _db
        .from('songs')
        .stream(primaryKey: ['id'])
        .order('plays', ascending: false)
        .limit(limit)
        .map((rows) =>
            rows.where((r) => r['url'] != null && r['url'] != '' && BlockService.feedAllows(r)).toList());
  }
}

// ─────────────────────────────────────────────────────────────
// SONG LIKES
// ─────────────────────────────────────────────────────────────
class SongLikeService {
  static Future<void> like(int songId) async {
    if (_uid == null) return;
    await _db.from('song_likes').upsert({'song_id': songId, 'user_id': _uid});
  }

  static Future<void> unlike(int songId) async {
    if (_uid == null) return;
    await _db
        .from('song_likes')
        .delete()
        .eq('song_id', songId)
        .eq('user_id', _uid!);
  }

  static Future<bool> isLiked(int songId) async {
    if (_uid == null) return false;
    final res = await _db
        .from('song_likes')
        .select()
        .eq('song_id', songId)
        .eq('user_id', _uid!)
        .maybeSingle();
    return res != null;
  }

  static Stream<List<Map<String, dynamic>>> streamLikedSongs() {
    return _db
        .from('song_likes')
        .stream(primaryKey: ['id'])
        .eq('user_id', _uid ?? '');
  }
}

// ─────────────────────────────────────────────────────────────
// POSTS
// ─────────────────────────────────────────────────────────────
class PostService {
  static Future<void> createPost({
    required String text,
    File? image,
    int? songId,
    String? songTitle,
  }) async {
    if (_uid == null) return;
    String? imageUrl;
    if (image != null) {
      final ts = DateTime.now().millisecondsSinceEpoch;
      imageUrl = await R2Service.upload(
        file:        image,
        folder:      'posts',
        fileName:    '${_uid}_$ts.jpg',
        contentType: 'image/jpeg',
      );
    }
    await _db.from('posts').insert({
      'user_id':    _uid,
      'text':       text,
      'image_url':  imageUrl,
      'song_id':    songId,
      'song_title': songTitle,
    });
  }

  static Stream<List<Map<String, dynamic>>> streamPosts() {
    return _db
        .from('posts')
        .stream(primaryKey: ['id'])
        .order('created_at', ascending: false)
        .limit(30);
  }

  static Future<void> deletePost(int postId) async {
    await _db.from('posts').delete().eq('id', postId);
  }
}

// ─────────────────────────────────────────────────────────────
// POST LIKES
// ─────────────────────────────────────────────────────────────
class PostLikeService {
  static Future<void> like(int postId) async {
    if (_uid == null) return;
    await _db.from('post_likes').upsert({'post_id': postId, 'user_id': _uid});
  }

  static Future<void> unlike(int postId) async {
    if (_uid == null) return;
    await _db
        .from('post_likes')
        .delete()
        .eq('post_id', postId)
        .eq('user_id', _uid!);
  }

  static Future<bool> isLiked(int postId) async {
    if (_uid == null) return false;
    final res = await _db
        .from('post_likes')
        .select()
        .eq('post_id', postId)
        .eq('user_id', _uid!)
        .maybeSingle();
    return res != null;
  }

  static Stream<List<Map<String, dynamic>>> streamPostLikes(int postId) {
    return _db
        .from('post_likes')
        .stream(primaryKey: ['id'])
        .eq('post_id', postId);
  }
}

// ─────────────────────────────────────────────────────────────
// COMMENTS
// ─────────────────────────────────────────────────────────────
class CommentService {
  static Future<void> addComment({
    required int postId,
    required String text,
    int? replyToId,
  }) async {
    if (_uid == null) return;
    await _db.from('comments').insert({
      'post_id':     postId,
      'user_id':     _uid,
      'text':        text,
      'reply_to_id': replyToId,
    });
  }

  static Stream<List<Map<String, dynamic>>> streamComments(int postId) {
    return _db
        .from('comments')
        .stream(primaryKey: ['id'])
        .eq('post_id', postId)
        .order('created_at', ascending: true);
  }

  static Future<void> deleteComment(int commentId) async {
    await _db.from('comments').delete().eq('id', commentId);
  }
}

// ─────────────────────────────────────────────────────────────
// STORIES
// ─────────────────────────────────────────────────────────────
class StoryService {
  static Future<void> createStory({
    File? image,
    String? text,
    int? songId,
    String? songTitle,
  }) async {
    if (_uid == null) return;
    String? imageUrl;
    if (image != null) {
      final ts = DateTime.now().millisecondsSinceEpoch;
      imageUrl = await R2Service.upload(
        file:        image,
        folder:      'stories',
        fileName:    '${_uid}_$ts.jpg',
        contentType: 'image/jpeg',
      );
    }
    await _db.from('stories').insert({
      'user_id':    _uid,
      'image_url':  imageUrl,
      'text':       text,
      'song_id':    songId,
      'song_title': songTitle,
      'expires_at': DateTime.now()
          .add(const Duration(hours: 24))
          .toIso8601String(),
    });
  }

  static Stream<List<Map<String, dynamic>>> streamStories() {
    return _db
        .from('stories')
        .stream(primaryKey: ['id'])
        .order('created_at', ascending: false);
  }
}

// ─────────────────────────────────────────────────────────────
// EVENTS
// ─────────────────────────────────────────────────────────────
class EventService {
  static Stream<List<Map<String, dynamic>>> streamEvents() {
    return _db
        .from('events')
        .stream(primaryKey: ['id'])
        .order('date', ascending: true);
  }

  static Future<void> rsvp(int eventId) async {
    if (_uid == null) return;
    await _db
        .from('event_attendees')
        .upsert({'event_id': eventId, 'user_id': _uid});
  }

  static Future<void> cancelRsvp(int eventId) async {
    if (_uid == null) return;
    await _db
        .from('event_attendees')
        .delete()
        .eq('event_id', eventId)
        .eq('user_id', _uid!);
  }
}

// ─────────────────────────────────────────────────────────────
// WALLET
// ─────────────────────────────────────────────────────────────
class WalletService {
  static Future<void> initWallet() async {
    if (_uid == null) return;
    await _db.from('wallets').upsert({
      'user_id':      _uid,
      'balance':      0,
      'total_earned': 0,
      'total_spent':  0,
      'currency':     'ROOTS',
    });
  }

  static Stream<List<Map<String, dynamic>>> streamWallet() {
    return _db
        .from('wallets')
        .stream(primaryKey: ['id'])
        .eq('user_id', _uid ?? '');
  }

  static Stream<List<Map<String, dynamic>>> streamTransactions() {
    return _db
        .from('transactions')
        .stream(primaryKey: ['id'])
        .eq('user_id', _uid ?? '')
        .order('created_at', ascending: false)
        .limit(30);
  }

  static Future<void> requestTopUp({
    required int amount,
    required String phone,
    required String method,
  }) async {
    if (_uid == null) return;
    await _db.from('topup_requests').insert({
      'user_id':    _uid,
      'amount':     amount,
      'phone':      phone,
      'method':     method,
      'status':     'pending',
      'ugx_amount': amount * 100,
    });
  }

  static Future<void> requestWithdrawal({
    required int roots,
    required String phone,
    required String method,
  }) async {
    if (_uid == null) return;
    await _db.from('withdrawal_requests').insert({
      'user_id':    _uid,
      'roots':      roots,
      'ugx_amount': roots * 85,
      'phone':      phone,
      'method':     method,
      'status':     'pending',
    });
  }

  static Future<void> sendRoots({
    required String toUserId,
    required String toDisplayName,
    required int amount,
  }) async {
    if (_uid == null) return;
    await _db.rpc('send_roots', params: {
      'from_uid': _uid,
      'to_uid':   toUserId,
      'amount':   amount,
      'to_name':  toDisplayName,
    });
  }
}

// ─────────────────────────────────────────────────────────────
// NOTIFICATIONS
// ─────────────────────────────────────────────────────────────
class NotificationService {
  static Stream<List<Map<String, dynamic>>> streamNotifications() {
    return _db
        .from('notifications')
        .stream(primaryKey: ['id'])
        .eq('user_id', _uid ?? '')
        .order('created_at', ascending: false)
        .limit(50);
  }

  static Future<void> markAllRead() async {
    if (_uid == null) return;
    await _db
        .from('notifications')
        .update({'read': true})
        .eq('user_id', _uid!)
        .eq('read', false);
  }

  static Future<void> deleteAll() async {
    if (_uid == null) return;
    await _db.from('notifications').delete().eq('user_id', _uid!);
  }

  static Future<void> create({
    required String userId,
    required String type,
    String? fromName,
    String? subtitle,
    int? rootsAmount,
  }) async {
    await _db.from('notifications').insert({
      'user_id':      userId,
      'type':         type,
      'from_name':    fromName,
      'subtitle':     subtitle,
      'roots_amount': rootsAmount,
      'read':         false,
    });
  }
}

// ─────────────────────────────────────────────────────────────
// PLAY EVENTS
// ─────────────────────────────────────────────────────────────
class PlayEventService {
  static Future<void> recordPlay({
    required int songId,
    String? genre,
    String? mood,
  }) async {
    if (_uid == null) return;
    try {
      await _db.from('play_events').insert({
        'user_id': _uid,
        'song_id': songId,
        'genre':   genre,
        'mood':    mood,
      });
    } catch (e) {
      print('recordPlay error: $e');
    }
  }
}

// ─────────────────────────────────────────────────────────────
// DM MESSAGES
// ─────────────────────────────────────────────────────────────
class MessageService {
  static Future<int?> getOrCreateConversation(String otherUserId) async {
    if (_uid == null) return null;
    try {
      final existing = await _db
          .from('conversations')
          .select()
          .or('and(participant_1.eq.${_uid},participant_2.eq.$otherUserId),'
              'and(participant_1.eq.$otherUserId,participant_2.eq.${_uid})')
          .maybeSingle();
      if (existing != null) return existing['id'] as int;
      final res = await _db
          .from('conversations')
          .insert({'participant_1': _uid, 'participant_2': otherUserId})
          .select()
          .single();
      return res['id'] as int;
    } catch (e) {
      print('Conversation error: $e');
      return null;
    }
  }

  static Stream<List<Map<String, dynamic>>> streamConversations() {
    return _db
        .from('conversations')
        .stream(primaryKey: ['id'])
        .order('last_message_at', ascending: false);
  }

  static Stream<List<Map<String, dynamic>>> streamMessages(int conversationId) {
    return _db
        .from('messages')
        .stream(primaryKey: ['id'])
        .eq('conversation_id', conversationId)
        .order('created_at', ascending: true);
  }

  static Future<void> sendMessage({
    required int conversationId,
    required String text,
    int? songId,
    File? image,
  }) async {
    if (_uid == null) return;
    String? imageUrl;
    if (image != null) {
      final ts = DateTime.now().millisecondsSinceEpoch;
      imageUrl = await R2Service.upload(
        file:        image,
        folder:      'posts',
        fileName:    '${_uid}_${ts}_dm.jpg',
        contentType: 'image/jpeg',
      );
    }
    await _db.from('messages').insert({
      'conversation_id': conversationId,
      'sender_id':       _uid,
      'text':            text,
      'song_id':         songId,
      'image_url':       imageUrl,
      'read':            false,
    });
    await _db.from('conversations').update({
      'last_message':    text,
      'last_message_at': DateTime.now().toIso8601String(),
    }).eq('id', conversationId);
  }

  static Future<void> markRead(int conversationId) async {
    if (_uid == null) return;
    await _db
        .from('messages')
        .update({'read': true})
        .eq('conversation_id', conversationId)
        .neq('sender_id', _uid!);
  }
}

// ─────────────────────────────────────────────────────────────
// STORAGE USAGE
// ─────────────────────────────────────────────────────────────
class StorageUsageService {
  static Stream<List<Map<String, dynamic>>> streamUsage() {
    return _db
        .from('storage_usage')
        .stream(primaryKey: ['id'])
        .eq('user_id', _uid ?? '');
  }
}

// ─────────────────────────────────────────────────────────────
// RECOMMENDATION SERVICE
// ─────────────────────────────────────────────────────────────
class RecommendationService {
  static const int _weightPlay   =  1;
  static const int _weightReplay =  3;
  static const int _weightLike   =  2;
  static const int _weightShare  =  2;
  static const int _weightSkip   = -1;

  static Future<void> logSignal({
    required int songId,
    required String genre,
    required String signalType,
  }) async {
    if (_uid == null) return;
    try {
      final weight = switch (signalType) {
        'play'   => _weightPlay,
        'replay' => _weightReplay,
        'like'   => _weightLike,
        'share'  => _weightShare,
        'skip'   => _weightSkip,
        _        => _weightPlay,
      };
      await _db.rpc('log_signal', params: {
        'p_user_id':     _uid,
        'p_song_id':     songId,
        'p_genre':       genre,
        'p_signal_type': signalType,
        'p_weight':      weight,
      });
    } catch (e) {
      print('logSignal error: $e');
    }
  }

  static Future<Map<String, double>> getTasteProfile() async {
    if (_uid == null) return {};
    try {
      final res = await _db
          .from('user_taste_profile')
          .select('genre_weights, top_genres')
          .eq('user_id', _uid!)
          .maybeSingle();
      if (res == null) return {};
      final raw = res['genre_weights'] as Map<String, dynamic>? ?? {};
      return raw.map((k, v) => MapEntry(k, (v as num).toDouble()));
    } catch (e) {
      print('getTasteProfile error: $e');
      return {};
    }
  }

  static Stream<List<Map<String, dynamic>>> streamForYou({
    String? genreFilter,
    int limit = 20,
  }) {
    if (_uid == null) return const Stream.empty();
    return Stream.fromFuture(
      fetchForYou(genreFilter: genreFilter, limit: limit),
    );
  }

  static Future<List<Map<String, dynamic>>> fetchForYou({
    String? genreFilter,
    int limit = 20,
  }) async {
    if (_uid == null) return [];
    try {
      final res = await _db.rpc('get_for_you_songs', params: {
        'p_user_id': _uid,
        'p_genre':   genreFilter,
        'p_limit':   limit,
      });
      final rows = (res as List).cast<Map<String, dynamic>>();
      return rows.where((r) => r['url'] != null && r['url'] != '' && BlockService.feedAllows(r)).toList();
    } catch (e) {
      print('streamForYou error: $e');
      try {
        final fallback = await _db
            .from('songs')
            .select()
            .order('plays', ascending: false)
            .limit(limit);
        return List<Map<String, dynamic>>.from(fallback)
            .where((r) => r['url'] != null && r['url'] != '' && BlockService.allows(r))
            .toList();
      } catch (_) {
        return [];
      }
    }
  }

  static Future<List<String>> getTopGenres() async {
    if (_uid == null) return [];
    try {
      final res = await _db
          .from('user_taste_profile')
          .select('top_genres')
          .eq('user_id', _uid!)
          .maybeSingle();
      if (res == null) return [];
      return List<String>.from(res['top_genres'] as List? ?? []);
    } catch (e) {
      print('getTopGenres error: $e');
      return [];
    }
  }
}

// ─────────────────────────────────────────────────────────────
// ECHO SERVICE — Full implementation
// ─────────────────────────────────────────────────────────────
class EchoService {
  // ── Streams ──────────────────────────────────────────────

  /// Rooms the current user has joined
  static Stream<List<Map<String, dynamic>>> streamMyEchos() {
    if (_uid == null) return const Stream.empty();
    return _db
        .from('echo_members')
        .stream(primaryKey: ['id'])
        .eq('user_id', _uid!)
        .map((rows) => rows.cast<Map<String, dynamic>>());
  }

  /// Echos I own or joined, newest first. Throws on failure.
  static Future<List<Map<String, dynamic>>> fetchMyEchos() async {
    if (_uid == null) return [];
    final rows = await _db
        .from('echo_members')
        .select('echo_id')
        .eq('user_id', _uid!);
    final ids = [for (final r in rows) r['echo_id'] as int];
    final rooms = await _db
        .from('echo_rooms')
        .select()
        .or(ids.isEmpty
            ? 'owner_id.eq.$_uid'
            : 'owner_id.eq.$_uid,id.in.(${ids.join(',')})')
        .order('created_at', ascending: false);
    return List<Map<String, dynamic>>.from(rooms);
  }

  /// Public Echos, biggest first. Throws on failure.
  static Future<List<Map<String, dynamic>>> fetchPublicEchos() async {
    final rooms = await _db
        .from('echo_rooms')
        .select()
        .neq('is_public', false)
        .order('member_count', ascending: false)
        .limit(30);
    return List<Map<String, dynamic>>.from(rooms);
  }

  /// All public rooms ordered by member count (suggested)
  static Stream<List<Map<String, dynamic>>> streamSuggestedEchos() {
    return _db
        .from('echo_rooms')
        .stream(primaryKey: ['id'])
        .order('member_count', ascending: false)
        .map((rows) => rows
            .where((r) => r['is_public'] != false)
            .cast<Map<String, dynamic>>()
            .toList());
  }

  /// Posts inside a specific Echo room (pinned first handled in UI)
  static Stream<List<Map<String, dynamic>>> streamEchoPosts(int echoId) {
    return _db
        .from('echo_posts')
        .stream(primaryKey: ['id'])
        .eq('echo_id', echoId)
        .order('created_at', ascending: false)
        .map((rows) => rows.cast<Map<String, dynamic>>());
  }

  /// Members of a specific Echo room with user profile data
  static Stream<List<Map<String, dynamic>>> streamEchoMembers(int echoId) {
    return _db
        .from('echo_members')
        .stream(primaryKey: ['id'])
        .eq('echo_id', echoId)
        .order('joined_at', ascending: true)
        .map((rows) => rows.cast<Map<String, dynamic>>());
  }

  // ── Membership ───────────────────────────────────────────

  /// Check if current user is a member of an Echo
  static Future<bool> isMember(int echoId) async {
    if (_uid == null) return false;
    try {
      final res = await _db
          .from('echo_members')
          .select('id')
          .eq('echo_id', echoId)
          .eq('user_id', _uid!)
          .maybeSingle();
      return res != null;
    } catch (e) {
      print('EchoService.isMember error: $e');
      return false;
    }
  }

  /// Get current user's role in an Echo ('owner' | 'moderator' | 'member' | null)
  static Future<String?> getMyRole(int echoId) async {
    if (_uid == null) return null;
    try {
      final res = await _db
          .from('echo_members')
          .select('role')
          .eq('echo_id', echoId)
          .eq('user_id', _uid!)
          .maybeSingle();
      return res?['role'] as String?;
    } catch (e) {
      print('EchoService.getMyRole error: $e');
      return null;
    }
  }

  /// Join an Echo room as a regular member
  static Future<void> joinEcho(int echoId) async {
    if (_uid == null) return;
    try {
      await _db.from('echo_members').upsert({
        'echo_id':   echoId,
        'user_id':   _uid,
        'role':      'member',
        'is_muted':  false,
        'joined_at': DateTime.now().toIso8601String(),
      }, onConflict: 'echo_id,user_id');
      // Increment member count
      await _db.rpc('increment_echo_members', params: {'p_echo_id': echoId});
    } catch (e) {
      print('EchoService.joinEcho error: $e');
    }
  }

  /// Leave an Echo room
  static Future<void> leaveEcho(int echoId) async {
    if (_uid == null) return;
    try {
      await _db
          .from('echo_members')
          .delete()
          .eq('echo_id', echoId)
          .eq('user_id', _uid!);
      await _db.rpc('decrement_echo_members', params: {'p_echo_id': echoId});
    } catch (e) {
      print('EchoService.leaveEcho error: $e');
    }
  }

  // ── Room CRUD ─────────────────────────────────────────────

  /// Create a new Echo room. Creator is automatically set as owner.
  static Future<Map<String, dynamic>?> createEcho({
    required String name,
    List<String> tags = const [],
    bool membersCanInvite = false,
    bool showMembers = true,
    String? description,
    bool isPublic = true,
    File? coverImage,
  }) async {
    if (_uid == null) return null;
    try {
      String? coverUrl;
      if (coverImage != null) {
        final ts = DateTime.now().millisecondsSinceEpoch;
        coverUrl = await R2Service.upload(
          file:        coverImage,
          folder:      'echo_covers',
          fileName:    '${_uid}_${ts}_cover.jpg',
          contentType: 'image/jpeg',
        );
        if (coverUrl == null) {
          throw Exception('Cover upload to R2 failed. Try without a photo.');
        }
      }

      // Insert room
      final room = await _db.from('echo_rooms').insert({
        'name':         name,
        'genre':        tags.isNotEmpty ? tags.first : '',
        'tags':         tags,
        'members_can_invite': membersCanInvite,
        'show_members': showMembers,
        'description':  description,
        'is_public':    isPublic,
        'cover_url':    coverUrl,
        'owner_id':     _uid,
        'member_count': 1,
        'is_verified':  false,
        'created_at':   DateTime.now().toIso8601String(),
      }).select().single();

      final echoId = room['id'] as int;

      // Add creator as owner member
      await _db.from('echo_members').insert({
        'echo_id':   echoId,
        'user_id':   _uid,
        'role':      'owner',
        'is_muted':  false,
        'joined_at': DateTime.now().toIso8601String(),
      });

      print('EchoService.createEcho OK — id: $echoId');
      return room;
    } catch (e) {
      print('EchoService.createEcho error: $e');
      rethrow;
    }
  }

  /// Update room details (owner only)
  static Future<void> updateEcho({
    required int echoId,
    required String name,
    required List<String> tags,
    required bool membersCanInvite,
    required bool showMembers,
    String? description,
    bool isPublic = true,
    File? newCoverImage,
  }) async {
    if (_uid == null) return;
    try {
      String? coverUrl;
      if (newCoverImage != null) {
        final ts = DateTime.now().millisecondsSinceEpoch;
        coverUrl = await R2Service.upload(
          file:        newCoverImage,
          folder:      'echo_covers',
          fileName:    '${_uid}_${ts}_cover.jpg',
          contentType: 'image/jpeg',
        );
      }

      final data = <String, dynamic>{
        'name':        name,
        'genre':       tags.isNotEmpty ? tags.first : '',
        'tags':        tags,
        'members_can_invite': membersCanInvite,
        'show_members': showMembers,
        'description': description,
        'is_public':   isPublic,
        'updated_at':  DateTime.now().toIso8601String(),
      };
      if (coverUrl != null) data['cover_url'] = coverUrl;

      await _db.from('echo_rooms').update(data).eq('id', echoId);
      print('EchoService.updateEcho OK — id: $echoId');
    } catch (e) {
      print('EchoService.updateEcho error: $e');
      rethrow;
    }
  }

  /// Ids of everyone already in an Echo
  static Future<Set<String>> memberIds(int echoId) async {
    final rows = await _db
        .from('echo_members')
        .select('user_id')
        .eq('echo_id', echoId);
    return {for (final r in rows) r['user_id'] as String};
  }

  /// Add people to an Echo as regular members
  static Future<void> addMembers(int echoId, List<String> userIds) async {
    if (_uid == null || userIds.isEmpty) return;
    await _db.from('echo_members').upsert([
      for (final id in userIds)
        {
          'echo_id':   echoId,
          'user_id':   id,
          'role':      'member',
          'is_muted':  false,
          'joined_at': DateTime.now().toIso8601String(),
        }
    ], onConflict: 'echo_id,user_id', ignoreDuplicates: true);
    final all = await memberIds(echoId);
    await _db
        .from('echo_rooms')
        .update({'member_count': all.length}).eq('id', echoId);
  }

  /// Delete entire Echo room and all its posts (owner only)
  static Future<void> deleteEcho(int echoId) async {
    if (_uid == null) return;
    try {
      // Delete posts first
      await _db.from('echo_posts').delete().eq('echo_id', echoId);
      // Delete members
      await _db.from('echo_members').delete().eq('echo_id', echoId);
      // Delete room
      await _db.from('echo_rooms').delete().eq('id', echoId);
      print('EchoService.deleteEcho OK — id: $echoId');
    } catch (e) {
      print('EchoService.deleteEcho error: $e');
      rethrow;
    }
  }

  // ── Post actions ─────────────────────────────────────────

  /// Create a post inside an Echo room
  static Future<void> createEchoPost({
    required int echoId,
    String? text,
    File? image,
    String? voiceUrl,
    String? voiceDuration,
  }) async {
    if (_uid == null) return;
    try {
      String? imageUrl;
      if (image != null) {
        final ts = DateTime.now().millisecondsSinceEpoch;
        imageUrl = await R2Service.upload(
          file:        image,
          folder:      'echo_posts',
          fileName:    '${_uid}_${ts}.jpg',
          contentType: 'image/jpeg',
        );
      }
      if (image != null && imageUrl == null) {
        throw Exception('Photo upload to R2 failed');
      }
      await _db.from('echo_posts').insert({
        'echo_id':        echoId,
        'user_id':        _uid,
        'text':           text,
        'image_url':      imageUrl,
        'voice_url':      voiceUrl,
        'voice_duration': voiceDuration,
        'is_pinned':      false,
        'created_at':     DateTime.now().toIso8601String(),
      });
    } catch (e) {
      print('EchoService.createEchoPost error: $e');
      rethrow;
    }
  }

  /// Pin or unpin a post (admin only)
  static Future<void> setPinPost(int echoId, int postId, bool pinned) async {
    try {
      await _db
          .from('echo_posts')
          .update({'is_pinned': pinned})
          .eq('id', postId)
          .eq('echo_id', echoId);
    } catch (e) {
      print('EchoService.setPinPost error: $e');
    }
  }

  /// Delete a post from an Echo room (admin only)
  static Future<void> deleteEchoPost(int echoId, int postId) async {
    try {
      await _db
          .from('echo_posts')
          .delete()
          .eq('id', postId)
          .eq('echo_id', echoId);
    } catch (e) {
      print('EchoService.deleteEchoPost error: $e');
    }
  }

  // ── Member management ────────────────────────────────────

  /// Set a member's role ('owner' | 'moderator' | 'member')
  static Future<void> setMemberRole(
      int echoId, String userId, String role) async {
    try {
      await _db
          .from('echo_members')
          .update({'role': role})
          .eq('echo_id', echoId)
          .eq('user_id', userId);
    } catch (e) {
      print('EchoService.setMemberRole error: $e');
    }
  }

  /// Mute or unmute a member (admin only)
  static Future<void> setMuteMember(
      int echoId, String userId, bool muted) async {
    try {
      await _db
          .from('echo_members')
          .update({'is_muted': muted})
          .eq('echo_id', echoId)
          .eq('user_id', userId);
    } catch (e) {
      print('EchoService.setMuteMember error: $e');
    }
  }

  /// Remove a member from the Echo room (admin only)
  static Future<void> removeMember(int echoId, String userId) async {
    try {
      await _db
          .from('echo_members')
          .delete()
          .eq('echo_id', echoId)
          .eq('user_id', userId);
      await _db.rpc('decrement_echo_members', params: {'p_echo_id': echoId});
    } catch (e) {
      print('EchoService.removeMember error: $e');
    }
  }

  /// Transfer ownership to another member (owner only).
  /// Old owner becomes moderator.
  static Future<void> transferOwnership(
      int echoId, String newOwnerId) async {
    if (_uid == null) return;
    try {
      // Demote current owner to moderator
      await _db
          .from('echo_members')
          .update({'role': 'moderator'})
          .eq('echo_id', echoId)
          .eq('user_id', _uid!);
      // Promote new owner
      await _db
          .from('echo_members')
          .update({'role': 'owner'})
          .eq('echo_id', echoId)
          .eq('user_id', newOwnerId);
      // Update room owner_id
      await _db
          .from('echo_rooms')
          .update({'owner_id': newOwnerId})
          .eq('id', echoId);
    } catch (e) {
      print('EchoService.transferOwnership error: $e');
    }
  }
}

// ─────────────────────────────────────────────────────────────
// DM SERVICE
// ─────────────────────────────────────────────────────────────
class DmService {
  static final _supabase = Supabase.instance.client;

  static String get currentUserId =>
      FirebaseAuth.instance.currentUser!.uid;

  static Future<String?> getOrCreateConversation(String otherUserId) async {
    final me = currentUserId;
    try {
      final existing = await _supabase
          .from('dm_conversations')
          .select('id')
          .or('and(participant_1.eq.$me,participant_2.eq.$otherUserId),and(participant_1.eq.$otherUserId,participant_2.eq.$me)')
          .maybeSingle();

      if (existing != null) return existing['id'].toString();

      final created = await _supabase
          .from('dm_conversations')
          .insert({
            'participant_1': me,
            'participant_2': otherUserId,
            'created_at': DateTime.now().toIso8601String(),
            'updated_at': DateTime.now().toIso8601String(),
          })
          .select('id')
          .single();

      return created['id'].toString();
    } catch (e) {
      debugPrint('getOrCreateConversation error: $e');
      return null;
    }
  }

  static Stream<List<Map<String, dynamic>>> streamConversations() {
    final me = currentUserId;
    return _supabase
        .from('dm_conversations')
        .stream(primaryKey: ['id'])
        .order('updated_at', ascending: false)
        .map((rows) => rows
            .where((c) =>
                c['participant_1'] == me || c['participant_2'] == me)
            .toList());
  }

  static Stream<List<Map<String, dynamic>>> streamMessages(
      String conversationId) {
    return _supabase
        .from('dm_messages')
        .stream(primaryKey: ['id'])
        .eq('conversation_id', conversationId)
        .order('created_at', ascending: true);
  }

  static Future<void> sendTextMessage(
    String conversationId,
    String text, {
    String? replyToId,
  }) async {
    final me = currentUserId;
    String? replyText;

    if (replyToId != null) {
      try {
        final quoted = await _supabase
            .from('dm_messages')
            .select('text, type, song_title')
            .eq('id', replyToId)
            .maybeSingle();
        if (quoted != null) {
          final type = quoted['type'] as String? ?? 'text';
          replyText = type == 'voice'
              ? '🎤 Voice note'
              : type == 'song'
                  ? '🎵 ${quoted['song_title'] ?? 'Song'}'
                  : quoted['text'] as String?;
        }
      } catch (_) {}
    }

    await _supabase.from('dm_messages').insert({
      'conversation_id': conversationId,
      'sender_id':       me,
      'text':            text,
      'type':            'text',
      'read':            false,
      'reply_to_id':     replyToId,
      'reply_to_text':   replyText,
      'created_at':      DateTime.now().toIso8601String(),
    });

    await _updateConversation(conversationId, text, 'text');
  }

  static Future<void> sendVoiceMessage(
    String conversationId,
    File file,
    Duration duration,
  ) async {
    final me = currentUserId;
    final fileName = 'voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
    final durationStr =
        '${duration.inMinutes.remainder(60).toString().padLeft(2, '0')}:'
        '${duration.inSeconds.remainder(60).toString().padLeft(2, '0')}';

    final voiceUrl = await R2Service.upload(
      file:        file,
      folder:      'voices',
      fileName:    fileName,
      contentType: 'audio/mp4',
    );

    if (voiceUrl == null) {
      throw Exception('Voice upload failed');
    }

    await _supabase.from('dm_messages').insert({
      'conversation_id': conversationId,
      'sender_id':       me,
      'type':            'voice',
      'voice_url':       voiceUrl,
      'voice_duration':  durationStr,
      'read':            false,
      'created_at':      DateTime.now().toIso8601String(),
    });

    await _updateConversation(conversationId, '🎤 Voice note', 'voice');
  }

  static Future<void> sendSongMessage(
    String conversationId,
    Map<String, dynamic> song,
  ) async {
    final me = currentUserId;
    await _supabase.from('dm_messages').insert({
      'conversation_id': conversationId,
      'sender_id':       me,
      'type':            'song',
      'song_id':         song['id']?.toString(),
      'song_title':      song['title'],
      'song_artist':     song['artist'],
      'song_cover_url':  song['cover_url'],
      'read':            false,
      'created_at':      DateTime.now().toIso8601String(),
    });

    await _updateConversation(conversationId, '🎵 ${song['title']}', 'song');
  }

  static Future<void> sendImageMessage(
    String conversationId,
    File file,
  ) async {
    final me = currentUserId;
    final fileName = 'img_${DateTime.now().millisecondsSinceEpoch}.jpg';

    final imageUrl = await R2Service.upload(
      file:        file,
      folder:      'dm-images',
      fileName:    fileName,
      contentType: 'image/jpeg',
    );

    if (imageUrl == null) {
      throw Exception('Image upload failed');
    }

    await _supabase.from('dm_messages').insert({
      'conversation_id': conversationId,
      'sender_id':       me,
      'type':            'image',
      'image_url':       imageUrl,
      'read':            false,
      'created_at':      DateTime.now().toIso8601String(),
    });

    await _updateConversation(conversationId, '📷 Photo', 'image');
  }

  static Future<void> markRead(String conversationId) async {
    final me = currentUserId;
    await _supabase
        .from('dm_messages')
        .update({'read': true})
        .eq('conversation_id', conversationId)
        .neq('sender_id', me);
  }

  static Future<void> deleteMessage(String messageId) async {
    await _supabase
        .from('dm_messages')
        .delete()
        .eq('id', messageId);
  }

  static Future<void> reactToMessage(String messageId, String emoji) async {
    try {
      final row = await _supabase
          .from('dm_messages')
          .select('reactions')
          .eq('id', messageId)
          .maybeSingle();

      final current = List<String>.from(row?['reactions'] ?? []);
      current.add(emoji);

      await _supabase
          .from('dm_messages')
          .update({'reactions': current})
          .eq('id', messageId);
    } catch (e) {
      debugPrint('reactToMessage error: $e');
    }
  }

  static Future<void> _updateConversation(
    String conversationId,
    String lastMessage,
    String type,
  ) async {
    await _supabase.from('dm_conversations').update({
      'last_message':      lastMessage,
      'last_message_type': type,
      'updated_at':        DateTime.now().toIso8601String(),
    }).eq('id', conversationId);
  }
}