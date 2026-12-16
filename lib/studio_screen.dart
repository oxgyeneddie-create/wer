import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'theme.dart';
import 'supabase_service.dart';
import 'library_service.dart';
import 'library_register_screen.dart';
import 'draft_service.dart';
import 'upload_wizard_screen.dart';
import 'upload_manager.dart';
import 'song_cleanup.dart';
import 'schedule_service.dart';
import 'package:audio_service/audio_service.dart' show MediaItem;
import 'globals.dart' show audioHandler;

String _ago(int ms) {
  final diff = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
  if (diff.inMinutes < 1) return 'just now';
  if (diff.inHours < 1) return '${diff.inMinutes} min ago';
  if (diff.inDays < 1) return '${diff.inHours} h ago';
  return '${diff.inDays} d ago';
}

// ─────────────────────────────────────────────────────────────
// STUDIO SCREEN — Open a Library (first time), then My Catalog,
// Drafts and the floating "+" to upload
// ─────────────────────────────────────────────────────────────
class StudioScreen extends StatefulWidget {
  // Shown at the top of the scrolling page (artist profile: cover, photo,
  // stats, Roots wallet, Following, Analytics button)
  final Widget? header;
  const StudioScreen({super.key, this.header});
  @override
  State<StudioScreen> createState() => _StudioScreenState();
}

class _StudioScreenState extends State<StudioScreen> {
  Map<String, dynamic>? _library;
  List<Map<String, dynamic>> _drafts = [];
  bool _loading = true;

  // Remember the last upload state, so Drafts only reload when it changes
  bool _lastBusy = UploadManager.instance.busy;
  int _lastDone = UploadManager.instance.completedCount;

  @override
  void initState() {
    super.initState();
    UploadManager.instance.addListener(_onUpload);
    _load();
  }

  @override
  void dispose() {
    UploadManager.instance.removeListener(_onUpload);
    super.dispose();
  }

  void _onUpload() {
    final m = UploadManager.instance;
    if (m.busy != _lastBusy || m.completedCount != _lastDone) {
      _lastBusy = m.busy;
      _lastDone = m.completedCount;
      _loadDrafts();
    }
  }

  // Hide the draft that is uploading right now
  List<Map<String, dynamic>> _visible(List<Map<String, dynamic>> drafts) {
    final active = UploadManager.instance.activeDraftId;
    if (active == null) return drafts;
    return drafts.where((d) => d['id'] != active).toList();
  }

  Future<void> _load() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final lib = await LibraryService.getMyLibrary(user.uid);
    final drafts = await DraftService.load(user.uid);
    if (!mounted) return;
    setState(() {
      _library = lib;
      _drafts = _visible(drafts);
      _loading = false;
    });
  }

  Future<void> _loadDrafts() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final drafts = await DraftService.load(user.uid);
    if (mounted) setState(() => _drafts = _visible(drafts));
  }

  Future<void> _openRegister() async {
    HapticFeedback.mediumImpact();
    final created = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
            builder: (_) => const LibraryRegisterScreen()));
    if (created == true) {
      setState(() => _loading = true);
      await _load();
    }
  }

  Future<void> _openUpload({Map<String, dynamic>? draft}) async {
    final lib = _library;
    if (lib == null) return;
    HapticFeedback.mediumImpact();
    await Navigator.push(
        context,
        PageRouteBuilder(
          pageBuilder: (_, a, __) =>
              UploadWizardScreen(library: lib, draft: draft),
          transitionsBuilder: (_, anim, __, child) => SlideTransition(
            position: Tween<Offset>(
                    begin: const Offset(0, 1), end: Offset.zero)
                .animate(CurvedAnimation(
                    parent: anim, curve: Curves.easeOutCubic)),
            child: child,
          ),
        ));
    await _loadDrafts();
  }

  Future<void> _deleteDraft(Map<String, dynamic> d) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
              backgroundColor: WerColors.darkBg2,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20)),
              title: const Text('Delete draft',
                  style: TextStyle(color: WerColors.gold)),
              content: const Text('This draft will be removed from your phone.',
                  style: TextStyle(color: Colors.white70)),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Cancel',
                        style: TextStyle(color: WerColors.darkTextSub))),
                ElevatedButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.red,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20))),
                    child: const Text('Delete',
                        style: TextStyle(color: Colors.white))),
              ],
            ));
    if (confirm == true) {
      await DraftService.delete(user.uid, d['id'] as String);
      await _loadDrafts();
    }
  }

  Widget _noLibrary(bool isDark) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 90,
            height: 90,
            decoration: goldButtonDecoration(radius: 45),
            child: const Icon(Icons.library_music_rounded,
                color: Colors.black, size: 44),
          ),
          const SizedBox(height: 20),
          Text('Open your Library',
              style: GoogleFonts.manrope(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: WerColors.gold)),
          const SizedBox(height: 8),
          Text(
              'Register once as an Artist or a Label. After that you can upload songs in a few taps.',
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: isDark ? WerColors.darkTextSub : Colors.black54,
                  height: 1.5)),
          const SizedBox(height: 24),
          GestureDetector(
            onTap: _openRegister,
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 32, vertical: 14),
              decoration: goldButtonDecoration(radius: 30),
              child: const Text('Open a Library',
                  style: TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.bold,
                      fontSize: 15)),
            ),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final lib = _library;

    Widget body;
    if (_loading) {
      body = const Center(
          child: CircularProgressIndicator(color: WerColors.gold));
    } else if (FirebaseAuth.instance.currentUser == null) {
      body = Center(
          child: Text('Please login to use the Studio.',
              style: TextStyle(
                  color: isDark ? WerColors.darkTextSub : Colors.black54)));
    } else if (lib == null) {
      body = _noLibrary(isDark);
    } else {
      body = Stack(children: [
        ListView(
          padding: const EdgeInsets.only(bottom: 200),
          children: [
            if (widget.header != null) widget.header!,
            // ── My Catalog title ─────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
              child: Text('My Catalog',
                  style: GoogleFonts.manrope(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: WerColors.warmWhite)),
            ),
            if (_drafts.isNotEmpty)
              _DraftsSection(
                  drafts: _drafts,
                  isDark: isDark,
                  onOpen: (d) => _openUpload(draft: d),
                  onDelete: _deleteDraft),
            _MyCatalogList(isDark: isDark, shrink: true),
          ],
        ),

        // ── Floating plus button (above mini player + nav bar) ──
        Positioned(
          right: 20,
          bottom: 160,
          child: GestureDetector(
            onTap: () => _openUpload(),
            child: Container(
              width: 58,
              height: 58,
              decoration: goldButtonDecoration(radius: 29),
              child: const Icon(Icons.add_rounded,
                  color: Colors.black, size: 32),
            ),
          ),
        ),
      ]);
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: widget.header != null && lib != null
          ? body
          : SafeArea(bottom: false, child: body),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// DRAFTS SECTION — unfinished uploads saved on this phone
// ─────────────────────────────────────────────────────────────
// "Album · 8 songs · " (empty when the draft has no files yet)
String _draftKind(Map<String, dynamic> d) {
  final type = ((d['type'] as String?) ?? '').trim();
  final n = ((d['tracks'] as List?) ?? const []).length;
  final parts = <String>[
    if (type.isNotEmpty) type,
    if (n > 0) '$n ${n == 1 ? 'song' : 'songs'}',
  ];
  return parts.isEmpty ? '' : '${parts.join(' · ')} · ';
}

class _DraftsSection extends StatelessWidget {
  final List<Map<String, dynamic>> drafts;
  final bool isDark;
  final void Function(Map<String, dynamic>) onOpen;
  final void Function(Map<String, dynamic>) onDelete;
  const _DraftsSection(
      {required this.drafts,
      required this.isDark,
      required this.onOpen,
      required this.onDelete});

  @override
  Widget build(BuildContext context) {
    final titleColor = isDark ? WerColors.darkText : Colors.black87;
    final subColor = isDark ? WerColors.darkTextSub : Colors.black54;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      decoration: BoxDecoration(
        color: WerColors.gold.withOpacity(0.07),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: WerColors.gold.withOpacity(0.25)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 2),
          child: Text('📝 Drafts (${drafts.length})',
              style: TextStyle(
                  color: WerColors.gold,
                  fontWeight: FontWeight.bold,
                  fontSize: 13)),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 170),
          child: ListView.builder(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: 6),
            itemCount: drafts.length,
            itemBuilder: (_, i) {
              final d = drafts[i];
              final title = ((d['title'] as String?) ?? '').trim();
              return ListTile(
                dense: true,
                onTap: () => onOpen(d),
                leading: const Icon(Icons.edit_note_rounded,
                    color: WerColors.gold),
                title: Text(title.isEmpty ? 'Untitled draft' : title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: titleColor, fontWeight: FontWeight.w600)),
                subtitle: Text(
                    '${_draftKind(d)}Saved ${_ago((d['saved_at'] as int?) ?? 0)} · tap to continue',
                    style: TextStyle(color: subColor, fontSize: 11)),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline,
                      color: Colors.redAccent, size: 20),
                  onPressed: () => onDelete(d),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// MY CATALOG — modern list (cover, title, artist, stats, menu)
// ─────────────────────────────────────────────────────────────
class _MyCatalogList extends StatelessWidget {
  final bool isDark;
  // true = sits inside another scrolling page (does not scroll on its own)
  final bool shrink;
  const _MyCatalogList({required this.isDark, this.shrink = false});

  @override
  Widget build(BuildContext context) {
    final titleColor = isDark ? WerColors.darkText : WerColors.lightText;
    final subColor = isDark ? WerColors.darkTextSub : Colors.black54;

    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: SongService.streamMySongs(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(
                  child: CircularProgressIndicator(color: WerColors.gold)));
        }
        final songs = snapshot.data ?? [];
        if (songs.isEmpty) {
          return Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Center(
              child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                Icon(Icons.music_off,
                    color: WerColors.gold.withOpacity(0.5), size: 70),
                const SizedBox(height: 16),
                Text('No songs uploaded yet',
                    style: TextStyle(
                        color: isDark ? Colors.white70 : Colors.black87,
                        fontSize: 18,
                        fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Text('Tap + to share your music! 🎵',
                    style: TextStyle(color: subColor)),
              ])));
        }
        return ListView.builder(
          shrinkWrap: shrink,
          physics: shrink ? const NeverScrollableScrollPhysics() : null,
          padding: EdgeInsets.only(bottom: shrink ? 0 : 200),
          itemCount: songs.length + 1,
          itemBuilder: (context, index) {
            // First row: song count
            if (index == 0) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                    '${songs.length} ${songs.length == 1 ? 'song' : 'songs'}',
                    style: TextStyle(
                        color: subColor,
                        fontSize: 13,
                        fontWeight: FontWeight.w600)),
              );
            }
            final song = songs[index - 1];
            final plays = song['plays'] ?? 0;
            final artist = (song['artist'] ?? '') as String;
            final genre = (song['genre'] ?? '') as String;
            final scheduledAt = ScheduleService.isScheduled(song)
                ? ScheduleService.releaseAt(song)
                : null;
            final subtitle = scheduledAt != null
                ? 'Scheduled · ${ScheduleService.label(scheduledAt)} (${ScheduleService.countdown(scheduledAt)})'
                : (genre.isEmpty ? artist : '$artist · $genre');

            return Column(mainAxisSize: MainAxisSize.min, children: [
              InkWell(
              onTap: () => _play(songs, index - 1),
              child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(children: [
                // Cover
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: song['cover_url'] != null
                      ? CachedNetworkImage(
                          imageUrl: song['cover_url'],
                          width: 56,
                          height: 56,
                          fit: BoxFit.cover,
                          errorWidget: (_, __, ___) => _defaultCover())
                      : _defaultCover(),
                ),
                const SizedBox(width: 12),

                // Title + artist · genre + plays
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                  Text(song['title'] ?? 'Unknown',
                      style: TextStyle(
                          color: titleColor,
                          fontWeight: FontWeight.w700,
                          fontSize: 15),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text(subtitle,
                      style: TextStyle(
                          color:
                              scheduledAt != null ? WerColors.gold : subColor,
                          fontSize: 12),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Row(children: [
                    Icon(Icons.play_arrow_rounded, color: subColor, size: 14),
                    const SizedBox(width: 2),
                    Text('$plays',
                        style: TextStyle(color: subColor, fontSize: 11)),
                  ]),
                ])),

                // 3-dot menu
                PopupMenuButton<String>(
                  icon: Icon(Icons.more_vert, color: subColor),
                  color: WerColors.darkBg2,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                  onSelected: (value) async {
                    if (value == 'reschedule') {
                      final messenger = ScaffoldMessenger.of(context);
                      final picked = await ScheduleService.pickReleaseTime(
                          context,
                          initial: scheduledAt);
                      if (picked != null) {
                        try {
                          await ScheduleService.setReleaseAt(
                              songIds: [song['id']], when: picked);
                          messenger.showSnackBar(SnackBar(
                              content: Text(
                                  'Now goes live ${ScheduleService.label(picked)}')));
                        } catch (e) {
                          messenger.showSnackBar(SnackBar(
                              content: Text('Could not change the time: $e',
                                  style: const TextStyle(
                                      color: Color(0xFFFF0000),
                                      fontWeight: FontWeight.w600))));
                        }
                      }
                    } else if (value == 'now') {
                      final messenger = ScaffoldMessenger.of(context);
                      try {
                        await ScheduleService.setReleaseAt(
                            songIds: [song['id']], when: null);
                        songsChanged.value++;
                        messenger.showSnackBar(
                            const SnackBar(content: Text('Song is live now')));
                      } catch (e) {
                        messenger.showSnackBar(SnackBar(
                            content: Text('Could not release: $e',
                                style: const TextStyle(
                                    color: Color(0xFFFF0000),
                                    fontWeight: FontWeight.w600))));
                      }
                    } else if (value == 'delete') {
                      final confirm = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                                backgroundColor: WerColors.darkBg2,
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(20)),
                                title: const Text('Delete Song',
                                    style: TextStyle(color: WerColors.gold)),
                                content: const Text(
                                    'Are you sure? This cannot be undone.',
                                    style: TextStyle(color: Colors.white70)),
                                actions: [
                                  TextButton(
                                      onPressed: () =>
                                          Navigator.pop(ctx, false),
                                      child: const Text('Cancel',
                                          style: TextStyle(
                                              color: WerColors.darkTextSub))),
                                  ElevatedButton(
                                      onPressed: () =>
                                          Navigator.pop(ctx, true),
                                      style: ElevatedButton.styleFrom(
                                          backgroundColor: Colors.red,
                                          shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(20))),
                                      child: const Text('Delete',
                                          style: TextStyle(
                                              color: Colors.white))),
                                ],
                              ));
                      if (confirm == true) {
                        final messenger = ScaffoldMessenger.of(context);
                        try {
                          await deleteSongEverywhere(song['id'],
                              (song['url'] ?? '').toString(), song['cover_url']);
                        } catch (e) {
                          messenger.showSnackBar(SnackBar(
                            content: Text('Could not delete: $e',
                                style: const TextStyle(
                                    color: Color(0xFFFF0000),
                                    fontWeight: FontWeight.w600)),
                            backgroundColor: WerColors.darkBg2,
                            behavior: SnackBarBehavior.floating,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                          ));
                        }
                      }
                    }
                  },
                  itemBuilder: (_) => [
                    if (scheduledAt != null) ...[
                      const PopupMenuItem(
                          value: 'reschedule',
                          child: Row(children: [
                            Icon(Icons.schedule_rounded,
                                color: WerColors.gold, size: 20),
                            SizedBox(width: 10),
                            Text('Change release time',
                                style: TextStyle(color: Colors.white)),
                          ])),
                      const PopupMenuItem(
                          value: 'now',
                          child: Row(children: [
                            Icon(Icons.rocket_launch_outlined,
                                color: WerColors.gold, size: 20),
                            SizedBox(width: 10),
                            Text('Release now',
                                style: TextStyle(color: Colors.white)),
                          ])),
                    ],
                    const PopupMenuItem(
                        value: 'delete',
                        child: Row(children: [
                          Icon(Icons.delete_outline,
                              color: Colors.red, size: 20),
                          SizedBox(width: 10),
                          Text('Delete', style: TextStyle(color: Colors.red)),
                        ]))
                  ],
                ),
              ]),
            )),
              // Thin line under each song (not cards)
              Divider(
                  height: 1,
                  thickness: 0.6,
                  indent: 84,
                  endIndent: 16,
                  color: isDark ? Colors.white12 : Colors.black12),
            ]);
          },
        );
      },
    );
  }

  // Play the whole catalog, starting from the song that was tapped
  void _play(List<Map<String, dynamic>> songs, int tappedIndex) {
    final items = <MediaItem>[];
    var start = 0;
    for (var i = 0; i < songs.length; i++) {
      final s = songs[i];
      final url = (s['url'] ?? '').toString();
      if (url.isEmpty) continue;
      if (i == tappedIndex) start = items.length;
      final cover = (s['cover_url'] ?? '').toString();
      items.add(MediaItem(
        id: url,
        title: (s['title'] ?? 'Unknown').toString(),
        artist: (s['artist'] ?? '').toString(),
        artUri: cover.isEmpty ? null : Uri.tryParse(cover),
        extras: {'songId': s['id'], 'genre': s['genre']},
      ));
    }
    if (items.isEmpty) return;
    audioHandler.playFromList(items, start);
  }

  Widget _defaultCover() => Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
          gradient: const LinearGradient(
              colors: [WerColors.goldLight, WerColors.purple]),
          borderRadius: BorderRadius.circular(10)),
      child: const Icon(Icons.music_note, color: Colors.black, size: 28));
}