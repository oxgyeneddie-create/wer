import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:ui';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:audio_service/audio_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'theme.dart';
import 'main.dart' show audioHandler, globalAlbumArts;
import 'globals.dart';

// ─────────────────────────────────────────────────────────────
//  CLIENT
// ─────────────────────────────────────────────────────────────
SupabaseClient get _db => Supabase.instance.client;

// ─────────────────────────────────────────────────────────────
//  MODELS
// ─────────────────────────────────────────────────────────────
class DiscoverPlaylist {
  final List<DiscoverSong> songs;
  final DateTime? generatedAt;
  final String? reason;

  DiscoverPlaylist({
    required this.songs,
    this.generatedAt,
    this.reason,
  });

  factory DiscoverPlaylist.fromMap(Map<String, dynamic> map) {
    final raw = map['songs'];
    final rawSongs = raw == null ? <Map<String, dynamic>>[] :
        List<Map<String, dynamic>>.from(raw as List);
    return DiscoverPlaylist(
      songs: rawSongs.map((s) => DiscoverSong.fromMap(s)).toList(),
      generatedAt: map['generated_at'] != null
          ? DateTime.tryParse(map['generated_at'])
          : null,
      reason: map['reason'],
    );
  }
}

class DiscoverSong {
  final String id;
  final String title;
  final String artist;
  final String? coverUrl;
  final String? url;
  final String? genre;
  final String? mood;
  final String reason;
  final int plays;
  final bool isFree;

  DiscoverSong({
    required this.id,
    required this.title,
    required this.artist,
    this.coverUrl,
    this.url,
    this.genre,
    this.mood,
    required this.reason,
    this.plays = 0,
    this.isFree = true,
  });

  factory DiscoverSong.fromMap(Map<String, dynamic> map) {
    return DiscoverSong(
      id: map['id']?.toString() ?? '',
      title: map['title'] ?? 'Unknown',
      artist: map['artist'] ?? 'Unknown Artist',
      coverUrl: map['cover_url'] ?? map['coverUrl'],
      url: map['url'],
      genre: map['genre'],
      mood: map['mood'],
      reason: map['reason'] ?? 'Recommended for you',
      plays: map['plays'] ?? 0,
      isFree: map['is_free'] ?? map['isFree'] ?? true,
    );
  }

  MediaItem toMediaItem() {
    return MediaItem(
      id: url ?? id,
      title: title,
      artist: artist,
      artUri: coverUrl != null ? Uri.parse(coverUrl!) : null,
      extras: {'songDocId': id, 'isFree': isFree},
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  DISCOVER SERVICE — Supabase only
// ─────────────────────────────────────────────────────────────
class DiscoverService {
  // One-shot fetch
  static Future<DiscoverPlaylist?> getPlaylist(String userId) async {
    try {
      final data = await _db
          .from('discover')
          .select()
          .eq('user_id', userId)
          .maybeSingle();
      if (data == null) return null;
      return DiscoverPlaylist.fromMap(data);
    } catch (_) {
      return null;
    }
  }

  // Stream (one-shot wrapped in Stream — swap to .stream() for live)
  static Stream<Map<String, dynamic>?> streamPlaylist(String userId) {
    return Stream.fromFuture(
      _db
          .from('discover')
          .select()
          .eq('user_id', userId)
          .maybeSingle(),
    );
  }

  // Request refresh
  static Future<void> requestRefresh(String userId) async {
    await _db.from('discover').upsert({
      'user_id': userId,
      'refresh_requested': true,
      'refresh_requested_at': DateTime.now().toIso8601String(),
    });
  }
}

// ─────────────────────────────────────────────────────────────
//  DISCOVER WEEKLY SCREEN
// ─────────────────────────────────────────────────────────────
class DiscoverWeeklyScreen extends StatefulWidget {
  const DiscoverWeeklyScreen({super.key});

  @override
  State<DiscoverWeeklyScreen> createState() => _DiscoverWeeklyScreenState();
}

class _DiscoverWeeklyScreenState extends State<DiscoverWeeklyScreen>
    with SingleTickerProviderStateMixin {
  final user = FirebaseAuth.instance.currentUser;
  bool _refreshing = false;
  late AnimationController _pulseCtrl;
  late Animation<double> _pulseAnim;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);
    _pulseAnim = Tween<double>(begin: 0.95, end: 1.05).animate(
      CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (user == null || _refreshing) return;
    HapticFeedback.mediumImpact();
    setState(() => _refreshing = true);
    await DiscoverService.requestRefresh(user!.uid);
    await Future.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _refreshing = false);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('🎵 Your playlist is being refreshed!'),
          backgroundColor: WerColors.purple,
          behavior: SnackBarBehavior.floating,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
    }
  }

  void _playAll(List<DiscoverSong> songs) async {
    if (songs.isEmpty) return;
    HapticFeedback.mediumImpact();
    final queue = songs.map((s) => s.toMediaItem()).toList();
    await audioHandler.updateQueue(queue);
    await audioHandler.skipToQueueItem(0);
    await audioHandler.play();
  }

  void _playSong(DiscoverSong song, List<DiscoverSong> allSongs) async {
    HapticFeedback.lightImpact();
    final queue = allSongs.map((s) => s.toMediaItem()).toList();
    final index = allSongs.indexWhere((s) => s.id == song.id);
    await audioHandler.updateQueue(queue);
    await audioHandler.skipToQueueItem(index < 0 ? 0 : index);
    await audioHandler.play();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: user == null
          ? const Center(child: Text('Please log in'))
          : StreamBuilder<Map<String, dynamic>?>(
              stream: DiscoverService.streamPlaylist(user!.uid),
              builder: (context, snap) {
                final data = snap.data;
                final hasData = data != null;
                DiscoverPlaylist? playlist;
                if (hasData) {
                  try {
                    playlist = DiscoverPlaylist.fromMap(data);
                  } catch (_) {}
                }

                return CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: _DiscoverHeader(
                        isDark: isDark,
                        playlist: playlist,
                        refreshing: _refreshing,
                        onRefresh: _refresh,
                        onPlayAll:
                            playlist != null && playlist.songs.isNotEmpty
                                ? () => _playAll(playlist!.songs)
                                : null,
                        pulseAnim: _pulseAnim,
                      ),
                    ),
                    if (snap.connectionState == ConnectionState.waiting)
                      SliverToBoxAdapter(child: _loadingState(isDark)),
                    if (!hasData &&
                        snap.connectionState != ConnectionState.waiting)
                      SliverToBoxAdapter(
                          child: _EmptyState(
                              isDark: isDark, onRefresh: _refresh)),
                    if (playlist != null && playlist.songs.isNotEmpty) ...[
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                  '${playlist.songs.length} songs picked for you',
                                  style: TextStyle(
                                      color: isDark
                                          ? Colors.white54
                                          : Colors.black45,
                                      fontSize: 13)),
                              if (playlist.generatedAt != null)
                                Text(
                                  _formatDate(playlist.generatedAt!),
                                  style: TextStyle(
                                      color: isDark
                                          ? Colors.white38
                                          : Colors.black38,
                                      fontSize: 12),
                                ),
                            ],
                          ),
                        ),
                      ),
                      SliverList(
                        delegate: SliverChildBuilderDelegate(
                          (ctx, i) {
                            if (i >= playlist!.songs.length) return null;
                            return Padding(
                              padding:
                                  const EdgeInsets.fromLTRB(16, 0, 16, 8),
                              child: _SongCard(
                                song: playlist.songs[i],
                                index: i,
                                isDark: isDark,
                                onTap: () => _playSong(
                                    playlist!.songs[i], playlist.songs),
                              ),
                            );
                          },
                          childCount: playlist.songs.length,
                        ),
                      ),
                      const SliverToBoxAdapter(
                          child: SizedBox(height: 160)),
                    ],
                  ],
                );
              },
            ),
    );
  }

  String _formatDate(DateTime date) {
    final now = DateTime.now();
    final diff = now.difference(date);
    if (diff.inHours < 1) return 'Just now';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  Widget _loadingState(bool isDark) {
    return Column(
      children: List.generate(
        6,
        (i) => Container(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          height: 72,
          decoration: BoxDecoration(
            color: isDark
                ? Colors.white.withOpacity(0.05)
                : Colors.black.withOpacity(0.04),
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  DISCOVER HEADER
// ─────────────────────────────────────────────────────────────
class _DiscoverHeader extends StatelessWidget {
  final bool isDark;
  final DiscoverPlaylist? playlist;
  final bool refreshing;
  final VoidCallback onRefresh;
  final VoidCallback? onPlayAll;
  final Animation<double> pulseAnim;

  const _DiscoverHeader({
    required this.isDark,
    required this.playlist,
    required this.refreshing,
    required this.onRefresh,
    required this.onPlayAll,
    required this.pulseAnim,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: isDark
                    ? [
                        WerColors.purple.withOpacity(0.4),
                        WerColors.gold.withOpacity(0.15),
                      ]
                    : [
                        WerColors.purple.withOpacity(0.15),
                        WerColors.gold.withOpacity(0.08),
                      ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                  color: WerColors.gold.withOpacity(isDark ? 0.3 : 0.2)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Discover Weekly',
                            style: GoogleFonts.manrope(
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                color: WerColors.gold)),
                        Text('Made just for you 🎵',
                            style: TextStyle(
                                color: isDark
                                    ? Colors.white60
                                    : Colors.black54,
                                fontSize: 13)),
                      ],
                    ),
                    GestureDetector(
                      onTap: onRefresh,
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: WerColors.gold.withOpacity(0.15),
                          border: Border.all(
                              color: WerColors.gold.withOpacity(0.4)),
                        ),
                        child: refreshing
                            ? const Padding(
                                padding: EdgeInsets.all(10),
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: WerColors.gold),
                              )
                            : const Icon(Icons.refresh_rounded,
                                color: WerColors.gold, size: 22),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: const [
                    _ReasonTag(icon: '🎵', label: 'Your genres'),
                    _ReasonTag(icon: '👤', label: 'Artists you follow'),
                    _ReasonTag(icon: '😌', label: 'Your moods'),
                    _ReasonTag(icon: '🔥', label: 'Trending Uganda'),
                  ],
                ),
                const SizedBox(height: 20),
                if (onPlayAll != null)
                  GestureDetector(
                    onTap: onPlayAll,
                    child: AnimatedBuilder(
                      animation: pulseAnim,
                      builder: (_, child) =>
                          Transform.scale(scale: pulseAnim.value, child: child),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                              colors: [WerColors.goldLight, WerColors.gold]),
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [
                            BoxShadow(
                                color: WerColors.goldGlow,
                                blurRadius: 20,
                                spreadRadius: 2),
                          ],
                        ),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.play_arrow_rounded,
                                color: Colors.black, size: 24),
                            SizedBox(width: 8),
                            Text('Play All',
                                style: TextStyle(
                                    color: Colors.black,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16)),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  REASON TAG
// ─────────────────────────────────────────────────────────────
class _ReasonTag extends StatelessWidget {
  final String icon;
  final String label;
  const _ReasonTag({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: WerColors.gold.withOpacity(0.1),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: WerColors.gold.withOpacity(0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(icon, style: const TextStyle(fontSize: 12)),
          const SizedBox(width: 4),
          Text(label,
              style: TextStyle(
                  color: isDark ? Colors.white70 : Colors.black54,
                  fontSize: 11,
                  fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  SONG CARD
// ─────────────────────────────────────────────────────────────
class _SongCard extends StatelessWidget {
  final DiscoverSong song;
  final int index;
  final bool isDark;
  final VoidCallback onTap;

  const _SongCard({
    required this.song,
    required this.index,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: isDark
              ? Colors.white.withOpacity(0.05)
              : Colors.white.withOpacity(0.85),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: Colors.white.withOpacity(isDark ? 0.08 : 0.5)),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withOpacity(isDark ? 0.15 : 0.05),
                blurRadius: 8,
                offset: const Offset(0, 2)),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  SizedBox(
                    width: 28,
                    child: Text(
                      '${index + 1}',
                      style: TextStyle(
                          color:
                              isDark ? Colors.white38 : Colors.black38,
                          fontSize: 13,
                          fontWeight: FontWeight.w600),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: song.coverUrl != null
                        ? CachedNetworkImage(
                            imageUrl: song.coverUrl!,
                            width: 52,
                            height: 52,
                            fit: BoxFit.cover,
                            errorWidget: (_, __, ___) => _artPlaceholder(),
                          )
                        : _artPlaceholder(),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(song.title,
                            style: TextStyle(
                                color: isDark
                                    ? Colors.white
                                    : Colors.black87,
                                fontWeight: FontWeight.w600,
                                fontSize: 14),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 2),
                        Text(song.artist,
                            style: TextStyle(
                                color: isDark
                                    ? Colors.white54
                                    : Colors.black54,
                                fontSize: 12),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 4),
                        Row(children: [
                          const Icon(Icons.auto_awesome,
                              color: WerColors.gold, size: 11),
                          const SizedBox(width: 3),
                          Expanded(
                            child: Text(song.reason,
                                style: const TextStyle(
                                    color: WerColors.gold,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w500),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis),
                          ),
                        ]),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: song.isFree
                              ? WerColors.green.withOpacity(0.15)
                              : WerColors.gold.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                              color: song.isFree
                                  ? WerColors.green.withOpacity(0.4)
                                  : WerColors.gold.withOpacity(0.4)),
                        ),
                        child: Text(
                          song.isFree ? 'Free' : '🪙',
                          style: TextStyle(
                              color: song.isFree
                                  ? WerColors.green
                                  : WerColors.gold,
                              fontSize: 10,
                              fontWeight: FontWeight.bold),
                        ),
                      ),
                      const SizedBox(height: 6),
                      if (song.genre != null)
                        Text(song.genre!,
                            style: TextStyle(
                                color: isDark
                                    ? Colors.white38
                                    : Colors.black38,
                                fontSize: 10)),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _artPlaceholder() {
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        color: WerColors.purple.withOpacity(0.3),
        borderRadius: BorderRadius.circular(10),
      ),
      child: const Icon(Icons.music_note, color: WerColors.gold, size: 24),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  EMPTY STATE
// ─────────────────────────────────────────────────────────────
class _EmptyState extends StatelessWidget {
  final bool isDark;
  final VoidCallback onRefresh;
  const _EmptyState({required this.isDark, required this.onRefresh});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(40),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Text('🎵', style: TextStyle(fontSize: 72)),
          const SizedBox(height: 20),
          Text('Your playlist is being prepared',
              style: GoogleFonts.manrope(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: isDark ? Colors.white : Colors.black87),
              textAlign: TextAlign.center),
          const SizedBox(height: 10),
          Text(
            'Listen to more songs, follow artists, and pick moods — the more you use WER the better your playlist gets!',
            style: TextStyle(
                color: isDark ? Colors.white54 : Colors.black45,
                fontSize: 13,
                height: 1.5),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 28),
          GestureDetector(
            onTap: onRefresh,
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                    colors: [WerColors.goldLight, WerColors.gold]),
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(color: WerColors.goldGlow, blurRadius: 16)
                ],
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.refresh_rounded, color: Colors.black, size: 20),
                  SizedBox(width: 8),
                  Text('Generate My Playlist',
                      style: TextStyle(
                          color: Colors.black,
                          fontWeight: FontWeight.bold,
                          fontSize: 14)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}