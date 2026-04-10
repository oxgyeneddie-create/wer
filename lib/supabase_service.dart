import 'package:flutter/material.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:firebase_auth/firebase_auth.dart' as fb;

// ─────────────────────────────────────────────────────────────
// CONFIG
// ─────────────────────────────────────────────────────────────
class WerConfig {
  static const supabaseUrl = 'https://bxxzswqerctyscwttipg.supabase.co';
  static const supabaseAnonKey =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImJ4eHpzd3FlcmN0eXNjd3R0aXBnIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzM4ODUyNzUsImV4cCI6MjA4OTQ2MTI3NX0.p9VX42ARbw7UC6GkBW0clrGA2haEIa_usi7ofjB7wlY';
  static const workerUrl = 'https://wer-upload.jostarsociety.workers.dev';
  static const workerAuthSecret = 'WER@2026#Uganda';

  // ✅ KEEP this as fallback only — primary URL now comes from Worker response
  static const r2PublicUrl =
      'https://pub-9beb8c3514ec384a59593e5db0def18d.r2.dev';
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
// CLIENT
// ─────────────────────────────────────────────────────────────
SupabaseClient get _db => Supabase.instance.client;
String? get _uid => fb.FirebaseAuth.instance.currentUser?.uid;

// ─────────────────────────────────────────────────────────────
// R2 UPLOAD
// ─────────────────────────────────────────────────────────────
class R2Service {
  /// Upload a file to R2 via the Cloudflare Worker.
  ///
  /// ✅ FIX: We now READ the URL from the Worker's JSON response body
  /// (`{"url": "https://...", "key": "..."}`) instead of constructing
  /// our own URL from WerConfig.r2PublicUrl.
  ///
  /// Why this matters: the Worker builds the URL as
  ///   `https://pub-${env.ACCOUNT_ID}.r2.dev/${key}`
  /// If env.ACCOUNT_ID doesn't exactly match the hardcoded value in Flutter,
  /// the URL saved to Supabase is wrong and images never load.
  /// Using the Worker's returned URL eliminates that mismatch completely.
  static Future<String?> upload({
    required File file,
    required String folder,
    required String fileName,
    String contentType = 'application/octet-stream',
  }) async {
    try {
      final key = '$folder/$fileName';
      final workerUrl = Uri.parse('${WerConfig.workerUrl}/$key');
      final bytes = await file.readAsBytes();

      final response = await http.put(
        workerUrl,
        body: bytes,
        headers: {
          'Content-Type': contentType,
          'X-WER-Auth': WerConfig.workerAuthSecret,
        },
      );

      if (response.statusCode == 200) {
        // ✅ Read the URL the Worker actually returns
        try {
          final data = jsonDecode(response.body) as Map<String, dynamic>;
          final returnedUrl = data['url'] as String?;
          if (returnedUrl != null && returnedUrl.isNotEmpty) {
            return returnedUrl;
          }
        } catch (_) {
          // Worker response wasn't JSON — fall back to constructing URL
        }
        // Fallback: construct URL ourselves (works if ACCOUNT_ID is correct)
        return '${WerConfig.r2PublicUrl}/$key';
      }

      print('R2 upload failed: ${response.statusCode} ${response.body}');
      return null;
    } catch (e) {
      print('R2 upload error: $e');
      return null;
    }
  }

  /// Upload raw bytes to R2 via the Cloudflare Worker.
  /// Same fix — reads URL from Worker response.
  static Future<String?> uploadBytes({
    required Uint8List bytes,
    required String folder,
    required String fileName,
    String contentType = 'application/octet-stream',
  }) async {
    try {
      final key = '$folder/$fileName';
      final workerUrl = Uri.parse('${WerConfig.workerUrl}/$key');

      final response = await http.put(
        workerUrl,
        body: bytes,
        headers: {
          'Content-Type': contentType,
          'X-WER-Auth': WerConfig.workerAuthSecret,
        },
      );

      if (response.statusCode == 200) {
        // ✅ Read the URL the Worker actually returns
        try {
          final data = jsonDecode(response.body) as Map<String, dynamic>;
          final returnedUrl = data['url'] as String?;
          if (returnedUrl != null && returnedUrl.isNotEmpty) {
            return returnedUrl;
          }
        } catch (_) {
          // Fall back to constructing URL
        }
        return '${WerConfig.r2PublicUrl}/$key';
      }

      return null;
    } catch (e) {
      print('R2 upload bytes error: $e');
      return null;
    }
  }

  static Future<bool> delete(String key) async {
    try {
      final url = Uri.parse('${WerConfig.workerUrl}/$key');
      final response = await http.delete(
        url,
        headers: {'X-WER-Auth': WerConfig.workerAuthSecret},
      );
      return response.statusCode == 200;
    } catch (e) {
      print('R2 delete error: $e');
      return false;
    }
  }
}

// ─────────────────────────────────────────────────────────────
// USERS
// ─────────────────────────────────────────────────────────────
class UserService {
  static Future<void> upsertUser({
    required String uid,
    required String email,
    required String displayName,
    String? photoUrl,
  }) async {
    try {
      await _db.from('users').upsert({
        'id': uid,
        'email': email,
        'display_name': displayName,
        'photo_url': photoUrl,
        'online': true,
        'last_seen': DateTime.now().toIso8601String(),
      });
    } catch (e) {
      print('upsertUser error: $e');
    }
  }

  static Future<Map<String, dynamic>?> getUser(String uid) async {
    try {
      final res =
          await _db.from('users').select().eq('id', uid).maybeSingle();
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

  // ── All profile writes go through the Worker (service role) ──

  static Future<void> _workerUpdateProfile(Map<String, dynamic> fields) async {
    final response = await http.patch(
      Uri.parse('${WerConfig.workerUrl}/profile'),
      headers: {
        'Content-Type': 'application/json',
        'X-WER-Auth': WerConfig.workerAuthSecret,
      },
      body: jsonEncode(fields),
    );
    if (response.statusCode != 200) {
      throw Exception('Profile update failed: ${response.body}');
    }
  }

  static Future<void> updateProfile({
    required String uid,
    required String displayName,
    required String username,
    required String bio,
  }) async {
    await _workerUpdateProfile({
      'uid': uid,
      'display_name': displayName,
      'username': username,
      'bio': bio,
    });
  }

  static Future<void> updatePhotoUrl(String uid, String photoUrl) async {
    await _workerUpdateProfile({
      'uid': uid,
      'photo_url': photoUrl,
    });
  }

  static Future<void> updateCoverUrl(String uid, String coverUrl) async {
    await _workerUpdateProfile({
      'uid': uid,
      'cover_url': coverUrl,
    });
  }

  static Future<void> updateDisplayName(String uid, String name) async {
    try {
      await _db
          .from('users')
          .update({'display_name': name}).eq('id', uid);
    } catch (e) {
      print('updateDisplayName error: $e');
    }
  }

  static Future<void> setOnline(bool online) async {
    if (_uid == null) return;
    try {
      await _db.from('users').update({
        'online': online,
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
      final res = await _db
          .from('users')
          .select()
          .eq('is_artist', true)
          .limit(20);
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
      await _db
          .from('users')
          .update({'is_artist': isArtist}).eq('id', uid);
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
    await _db.from('follows').upsert({
      'follower_id': _uid,
      'artist_id': artistId,
    });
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
    final res =
        await _db.from('follows').select().eq('artist_id', artistId);
    return (res as List).length;
  }

  static Stream<List<Map<String, dynamic>>> streamFollowers(String artistId) {
    return _db
        .from('follows')
        .stream(primaryKey: ['id'])
        .eq('artist_id', artistId);
  }
}

// ─────────────────────────────────────────────────────────────
// SONGS
// ─────────────────────────────────────────────────────────────
class SongService {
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
    int originalSizeKB = 0,
    int compressedSizeKB = 0,
  }) async {
    if (_uid == null) return null;
    try {
      final ts = DateTime.now().millisecondsSinceEpoch;
      String? coverUrl;
      if (coverImage != null) {
        coverUrl = await R2Service.upload(
          file: coverImage,
          folder: 'covers',
          fileName: '${_uid}_${ts}_cover.jpg',
          contentType: 'image/jpeg',
        );
      }
      final audioUrl = await R2Service.upload(
        file: audioFile,
        folder: 'songs',
        fileName: '${_uid}_${ts}_audio.m4a',
        contentType: 'audio/mp4',
      );
      if (audioUrl == null) return null;
      final res = await _db.from('songs').insert({
        'user_id': _uid,
        'title': title,
        'artist': artist,
        'url': audioUrl,
        'cover_url': coverUrl,
        'content_type': contentType,
        'genre': genre,
        'release_type': releaseType,
        'is_free': isFree,
        'price': price,
        'description': description,
        'lyrics': lyrics,
        'collaborators': collaborators,
        'moods': moods,
        'categories': categories,
        'original_size_kb': originalSizeKB,
        'compressed_size_kb': compressedSizeKB,
        'compressed': compressedSizeKB > 0,
        'plays': 0,
        'likes': 0,
      }).select().single();
      return res;
    } catch (e) {
      print('Upload song error: $e');
      return null;
    }
  }

  static Stream<List<Map<String, dynamic>>> streamAllSongs() {
    return _db
        .from('songs')
        .stream(primaryKey: ['id'])
        .order('created_at', ascending: false);
  }

  static Stream<List<Map<String, dynamic>>> streamTrending({int limit = 10}) {
    return _db
        .from('songs')
        .stream(primaryKey: ['id'])
        .order('plays', ascending: false)
        .limit(limit);
  }

  static Future<List<Map<String, dynamic>>> getTrending({int limit = 10}) async {
    final res = await _db
        .from('songs')
        .select()
        .order('plays', ascending: false)
        .limit(limit);
    return List<Map<String, dynamic>>.from(res);
  }

  static Future<Map<String, dynamic>?> getTopSong() async {
    try {
      final res = await _db
          .from('songs')
          .select()
          .order('plays', ascending: false)
          .limit(1)
          .maybeSingle();
      return res;
    } catch (e) {
      print('getTopSong error: $e');
      return null;
    }
  }

  static Future<List<Map<String, dynamic>>> getSongsByArtist(String artist) async {
    final res = await _db
        .from('songs')
        .select()
        .eq('artist', artist)
        .order('plays', ascending: false)
        .limit(20);
    return List<Map<String, dynamic>>.from(res);
  }

  static Future<Map<String, dynamic>?> getSongByUrl(String url) async {
    try {
      final res =
          await _db.from('songs').select().eq('url', url).maybeSingle();
      return res;
    } catch (e) {
      print('getSongByUrl error: $e');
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
      print('updateLyricsByUrl error: $e');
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
    await _db.from('songs').delete().eq('id', songId);
    final audioKey =
        audioUrl.replaceFirst('${WerConfig.r2PublicUrl}/', '');
    await R2Service.delete(audioKey);
    if (coverUrl != null) {
      final coverKey =
          coverUrl.replaceFirst('${WerConfig.r2PublicUrl}/', '');
      await R2Service.delete(coverKey);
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
    return List<Map<String, dynamic>>.from(res);
  }
}

// ─────────────────────────────────────────────────────────────
// SONG LIKES
// ─────────────────────────────────────────────────────────────
class SongLikeService {
  static Future<void> like(int songId) async {
    if (_uid == null) return;
    await _db
        .from('song_likes')
        .upsert({'song_id': songId, 'user_id': _uid});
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
        file: image,
        folder: 'posts',
        fileName: '${_uid}_${ts}.jpg',
        contentType: 'image/jpeg',
      );
    }
    await _db.from('posts').insert({
      'user_id': _uid,
      'text': text,
      'image_url': imageUrl,
      'song_id': songId,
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
    await _db
        .from('post_likes')
        .upsert({'post_id': postId, 'user_id': _uid});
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
      'post_id': postId,
      'user_id': _uid,
      'text': text,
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
        file: image,
        folder: 'stories',
        fileName: '${_uid}_${ts}.jpg',
        contentType: 'image/jpeg',
      );
    }
    await _db.from('stories').insert({
      'user_id': _uid,
      'image_url': imageUrl,
      'text': text,
      'song_id': songId,
      'song_title': songTitle,
      'expires_at':
          DateTime.now().add(const Duration(hours: 24)).toIso8601String(),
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
      'user_id': _uid,
      'balance': 0,
      'total_earned': 0,
      'total_spent': 0,
      'currency': 'ROOTS',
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
      'user_id': _uid,
      'amount': amount,
      'phone': phone,
      'method': method,
      'status': 'pending',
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
      'user_id': _uid,
      'roots': roots,
      'ugx_amount': roots * 85,
      'phone': phone,
      'method': method,
      'status': 'pending',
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
      'to_uid': toUserId,
      'amount': amount,
      'to_name': toDisplayName,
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
      'user_id': userId,
      'type': type,
      'from_name': fromName,
      'subtitle': subtitle,
      'roots_amount': rootsAmount,
      'read': false,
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
        'genre': genre,
        'mood': mood,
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
          .or(
              'and(participant_1.eq.${_uid},participant_2.eq.$otherUserId),and(participant_1.eq.$otherUserId,participant_2.eq.${_uid})')
          .maybeSingle();
      if (existing != null) return existing['id'] as int;
      final res = await _db.from('conversations').insert({
        'participant_1': _uid,
        'participant_2': otherUserId,
      }).select().single();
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

  static Stream<List<Map<String, dynamic>>> streamMessages(
      int conversationId) {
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
        file: image,
        folder: 'posts',
        fileName: '${_uid}_${ts}_dm.jpg',
        contentType: 'image/jpeg',
      );
    }
    await _db.from('messages').insert({
      'conversation_id': conversationId,
      'sender_id': _uid,
      'text': text,
      'song_id': songId,
      'image_url': imageUrl,
      'read': false,
    });
    await _db.from('conversations').update({
      'last_message': text,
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