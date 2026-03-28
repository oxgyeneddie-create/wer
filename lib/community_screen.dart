import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:io';
import 'dart:ui';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:path_provider/path_provider.dart';
import 'package:timeago/timeago.dart' as timeago;
import 'theme.dart';

// ─────────────────────────────────────────────────────────────
//  COMMUNITY SCREEN — Shell with tabs
// ─────────────────────────────────────────────────────────────
class CommunityScreen extends StatefulWidget {
  const CommunityScreen({super.key});
  @override
  State<CommunityScreen> createState() => _CommunityScreenState();
}

class _CommunityScreenState extends State<CommunityScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  bool _showSearch = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Column(
          children: [
            // ── Header ────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Community',
                      style: GoogleFonts.syne(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: WerColors.gold)),
                  Row(children: [
                    GestureDetector(
                      onTap: () {
                        HapticFeedback.lightImpact();
                        setState(() => _showSearch = !_showSearch);
                      },
                      child: _GlassIcon(
                          icon: _showSearch ? Icons.close : Icons.search,
                          isDark: isDark),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: () => _openPostComposer(context),
                      child: _GlassIcon(icon: Icons.add, isDark: isDark, gold: true),
                    ),
                  ]),
                ],
              ),
            ),

            // ── Search bar ────────────────────────────────────
            if (_showSearch)
              _SearchBar(isDark: isDark, onClose: () => setState(() => _showSearch = false)),

            // ── Stories row ───────────────────────────────────
            _StoriesRow(isDark: isDark),

            // ── Tab bar ───────────────────────────────────────
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(30),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 15, sigmaY: 15),
                  child: Container(
                    decoration: BoxDecoration(
                      color: isDark
                          ? Colors.white.withOpacity(0.06)
                          : Colors.white.withOpacity(0.6),
                      borderRadius: BorderRadius.circular(30),
                      border: Border.all(
                          color: Colors.white.withOpacity(isDark ? 0.1 : 0.5)),
                    ),
                    child: TabBar(
                      controller: _tabController,
                      indicator: BoxDecoration(
                        gradient: const LinearGradient(
                            colors: [WerColors.goldLight, WerColors.gold]),
                        borderRadius: BorderRadius.circular(30),
                        boxShadow: [
                          BoxShadow(color: WerColors.goldGlow, blurRadius: 12)
                        ],
                      ),
                      labelColor: Colors.black,
                      unselectedLabelColor:
                          isDark ? WerColors.darkTextSub : Colors.black54,
                      dividerColor: Colors.transparent,
                      labelStyle: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 13),
                      tabs: const [
                        Tab(text: '🔥 Feed'),
                        Tab(text: '🎤 Events'),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  _FeedTab(isDark: isDark),
                  _EventsTab(isDark: isDark),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openPostComposer(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _PostComposer(),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  GLASS ICON BUTTON
// ─────────────────────────────────────────────────────────────
class _GlassIcon extends StatelessWidget {
  final IconData icon;
  final bool isDark;
  final bool gold;
  const _GlassIcon({required this.icon, required this.isDark, this.gold = false});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: gold
                ? WerColors.gold.withOpacity(0.2)
                : (isDark
                    ? Colors.white.withOpacity(0.08)
                    : Colors.white.withOpacity(0.6)),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color: gold
                    ? WerColors.gold.withOpacity(0.5)
                    : Colors.white.withOpacity(0.2)),
          ),
          child: Icon(icon,
              color: gold ? WerColors.gold : (isDark ? Colors.white : Colors.black87),
              size: 20),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  SEARCH BAR
// ─────────────────────────────────────────────────────────────
class _SearchBar extends StatefulWidget {
  final bool isDark;
  final VoidCallback onClose;
  const _SearchBar({required this.isDark, required this.onClose});

  @override
  State<_SearchBar> createState() => _SearchBarState();
}

class _SearchBarState extends State<_SearchBar> {
  final _ctrl = TextEditingController();
  List<Map<String, dynamic>> _results = [];
  bool _loading = false;

  Future<void> _search(String query) async {
    if (query.trim().isEmpty) {
      setState(() => _results = []);
      return;
    }
    setState(() => _loading = true);
    final snap = await FirebaseFirestore.instance
        .collection('users')
        .where('displayName', isGreaterThanOrEqualTo: query)
        .where('displayName', isLessThanOrEqualTo: '$query\uf8ff')
        .limit(10)
        .get();
    setState(() {
      _results = snap.docs.map((d) => {'id': d.id, ...d.data()}).toList();
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
              child: Container(
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white.withOpacity(0.08)
                      : Colors.white.withOpacity(0.7),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                      color: Colors.white.withOpacity(isDark ? 0.12 : 0.5)),
                ),
                child: TextField(
                  controller: _ctrl,
                  autofocus: true,
                  onChanged: _search,
                  style: TextStyle(
                      color: isDark ? Colors.white : Colors.black87,
                      fontSize: 15),
                  decoration: InputDecoration(
                    hintText: 'Search users & artists...',
                    hintStyle: TextStyle(
                        color: isDark ? Colors.white38 : Colors.black38),
                    prefixIcon: Icon(Icons.search,
                        color: WerColors.gold, size: 20),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 14),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(8),
            child: CircularProgressIndicator(
                strokeWidth: 2, color: WerColors.gold),
          ),
        if (_results.isNotEmpty)
          Container(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            decoration: BoxDecoration(
              color: isDark
                  ? Color(0xFF1A0A2E).withOpacity(0.95)
                  : Colors.white.withOpacity(0.95),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                  color: Colors.white.withOpacity(isDark ? 0.1 : 0.4)),
            ),
            child: Column(
              children: _results.map((user) {
                return ListTile(
                  leading: CircleAvatar(
                    backgroundColor: WerColors.purple.withOpacity(0.3),
                    backgroundImage: user['photoUrl'] != null
                        ? CachedNetworkImageProvider(user['photoUrl'])
                        : null,
                    child: user['photoUrl'] == null
                        ? Text(
                            (user['displayName'] ?? 'U')[0].toUpperCase(),
                            style: const TextStyle(color: WerColors.gold),
                          )
                        : null,
                  ),
                  title: Text(user['displayName'] ?? 'Unknown',
                      style: TextStyle(
                          color: isDark ? Colors.white : Colors.black87,
                          fontWeight: FontWeight.w600)),
                  subtitle: Text(
                      user['isArtist'] == true ? '🎵 Artist' : '🎧 Listener',
                      style: TextStyle(
                          color: isDark
                              ? WerColors.darkTextSub
                              : Colors.black45,
                          fontSize: 12)),
                  onTap: () {
                    _ctrl.clear();
                    setState(() => _results = []);
                    widget.onClose();
                  },
                );
              }).toList(),
            ),
          ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  STORIES ROW
// ─────────────────────────────────────────────────────────────
class _StoriesRow extends StatelessWidget {
  final bool isDark;
  const _StoriesRow({required this.isDark});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    final cutoff = Timestamp.fromDate(
        DateTime.now().subtract(const Duration(hours: 24)));

    return SizedBox(
      height: 100,
      child: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection('stories')
            .where('timestamp', isGreaterThan: cutoff)
            .orderBy('timestamp', descending: true)
            .snapshots(),
        builder: (context, snap) {
          final stories = snap.data?.docs ?? [];

          return ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: stories.length + 1,
            itemBuilder: (context, i) {
              // ── Add Story button ──────────────────────────
              if (i == 0) {
                return GestureDetector(
                  onTap: () => _openStoryComposer(context),
                  child: Container(
                    width: 64,
                    margin: const EdgeInsets.only(right: 12),
                    child: Column(
                      children: [
                        Container(
                          width: 60,
                          height: 60,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: const LinearGradient(
                                colors: [WerColors.goldLight, WerColors.gold]),
                            boxShadow: [
                              BoxShadow(
                                  color: WerColors.goldGlow, blurRadius: 12)
                            ],
                          ),
                          child: const Icon(Icons.add,
                              color: Colors.black, size: 28),
                        ),
                        const SizedBox(height: 6),
                        Text('Your Story',
                            style: TextStyle(
                                fontSize: 10,
                                color: isDark
                                    ? WerColors.darkTextSub
                                    : Colors.black54),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                      ],
                    ),
                  ),
                );
              }

              // ── Story bubble ──────────────────────────────
              final story =
                  stories[i - 1].data() as Map<String, dynamic>;
              final isOwn = story['userId'] == user?.uid;

              return GestureDetector(
                onTap: () => _viewStory(context, story),
                child: Container(
                  width: 64,
                  margin: const EdgeInsets.only(right: 12),
                  child: Column(
                    children: [
                      Container(
                        width: 60,
                        height: 60,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: isOwn
                              ? const LinearGradient(colors: [
                                  Color(0xFF7B2FBE),
                                  Color(0xFF4B1D8E),
                                ])
                              : const LinearGradient(colors: [
                                  Color(0xFFFF6B6B),
                                  Color(0xFFFFE66D)
                                ]),
                          boxShadow: [
                            BoxShadow(
                                color: WerColors.gold.withOpacity(0.3),
                                blurRadius: 8)
                          ],
                        ),
                        padding: const EdgeInsets.all(2.5),
                        child: CircleAvatar(
                          backgroundColor: isDark
                              ? Color(0xFF1A0A2E)
                              : Colors.white,
                          backgroundImage: story['photoUrl'] != null
                              ? CachedNetworkImageProvider(
                                  story['imageUrl'] ?? story['photoUrl'])
                              : null,
                          child: story['imageUrl'] == null
                              ? Text(
                                  (story['displayName'] ?? 'U')[0]
                                      .toUpperCase(),
                                  style:
                                      const TextStyle(color: WerColors.gold),
                                )
                              : null,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        story['displayName'] ?? 'User',
                        style: TextStyle(
                            fontSize: 10,
                            color: isDark
                                ? WerColors.darkTextSub
                                : Colors.black54),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  void _openStoryComposer(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _StoryComposer(),
    );
  }

  void _viewStory(BuildContext context, Map<String, dynamic> story) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => _StoryViewScreen(story: story)),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  STORY COMPOSER
// ─────────────────────────────────────────────────────────────
class _StoryComposer extends StatefulWidget {
  const _StoryComposer();
  @override
  State<_StoryComposer> createState() => _StoryComposerState();
}

class _StoryComposerState extends State<_StoryComposer> {
  final _textCtrl = TextEditingController();
  File? _image;
  String? _songId;
  String? _songTitle;
  bool _uploading = false;
  final user = FirebaseAuth.instance.currentUser;

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery);
    if (picked == null) return;
    final compressed = await _compressImage(File(picked.path));
    setState(() => _image = compressed);
  }

  Future<File> _compressImage(File file) async {
    final dir = await getTemporaryDirectory();
    final outPath =
        '${dir.path}/story_${DateTime.now().millisecondsSinceEpoch}.jpg';
    final result = await FlutterImageCompress.compressAndGetFile(
      file.absolute.path,
      outPath,
      quality: 75,
      minWidth: 1080,
      minHeight: 1080,
    );
    return result != null ? File(result.path) : file;
  }

  Future<void> _post() async {
    if (_image == null && _textCtrl.text.trim().isEmpty) return;
    setState(() => _uploading = true);

    try {
      String? imageUrl;
      if (_image != null) {
        final ref = FirebaseStorage.instance
            .ref('stories/${user!.uid}/${DateTime.now().millisecondsSinceEpoch}.jpg');
        await ref.putFile(_image!,
            SettableMetadata(
                contentType: 'image/jpeg',
                cacheControl: 'public, max-age=86400'));
        imageUrl = await ref.getDownloadURL();
      }

      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user!.uid)
          .get();
      final userData = userDoc.data() ?? {};

      await FirebaseFirestore.instance.collection('stories').add({
        'userId': user!.uid,
        'displayName': userData['displayName'] ?? 'User',
        'photoUrl': userData['photoUrl'],
        'imageUrl': imageUrl,
        'text': _textCtrl.text.trim(),
        'songId': _songId,
        'songTitle': _songTitle,
        'timestamp': FieldValue.serverTimestamp(),
      });

      if (mounted) Navigator.pop(context);
    } catch (e) {
      setState(() => _uploading = false);
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed: $e'), backgroundColor: Colors.red));
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      height: MediaQuery.of(context).size.height * 0.85,
      decoration: BoxDecoration(
        color: isDark ? Color(0xFF1A0A2E) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        children: [
          // Handle
          Container(
            margin: const EdgeInsets.only(top: 12),
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.grey.withOpacity(0.3),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Add Story',
                    style: GoogleFonts.syne(
                        fontWeight: FontWeight.w700,
                        fontSize: 18,
                        color: WerColors.gold)),
                if (_uploading)
                  const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: WerColors.gold))
                else
                  GestureDetector(
                    onTap: _post,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 8),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                            colors: [WerColors.goldLight, WerColors.gold]),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Text('Post',
                          style: TextStyle(
                              color: Colors.black,
                              fontWeight: FontWeight.bold)),
                    ),
                  ),
              ],
            ),
          ),

          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                children: [
                  // Image picker
                  GestureDetector(
                    onTap: _pickImage,
                    child: Container(
                      height: 200,
                      decoration: BoxDecoration(
                        color: isDark
                            ? Colors.white.withOpacity(0.05)
                            : Colors.black.withOpacity(0.04),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: WerColors.gold.withOpacity(0.3),
                            style: BorderStyle.solid),
                        image: _image != null
                            ? DecorationImage(
                                image: FileImage(_image!),
                                fit: BoxFit.cover)
                            : null,
                      ),
                      child: _image == null
                          ? Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.add_photo_alternate_outlined,
                                    color: WerColors.gold, size: 40),
                                const SizedBox(height: 8),
                                Text('Tap to add photo',
                                    style: TextStyle(
                                        color: isDark
                                            ? WerColors.darkTextSub
                                            : Colors.black45)),
                              ],
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Text input
                  TextField(
                    controller: _textCtrl,
                    maxLines: 3,
                    style: TextStyle(
                        color: isDark ? Colors.white : Colors.black87),
                    decoration: InputDecoration(
                      hintText: 'Add a caption...',
                      hintStyle: TextStyle(
                          color: isDark ? Colors.white38 : Colors.black38),
                      filled: true,
                      fillColor: isDark
                          ? Colors.white.withOpacity(0.05)
                          : Colors.black.withOpacity(0.04),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Song tag (optional)
                  _SongTagPicker(
                    isDark: isDark,
                    onPicked: (id, title) =>
                        setState(() { _songId = id; _songTitle = title; }),
                    selectedTitle: _songTitle,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  STORY VIEW SCREEN
// ─────────────────────────────────────────────────────────────
class _StoryViewScreen extends StatelessWidget {
  final Map<String, dynamic> story;
  const _StoryViewScreen({required this.story});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onTap: () => Navigator.pop(context),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (story['imageUrl'] != null)
              CachedNetworkImage(
                imageUrl: story['imageUrl'],
                fit: BoxFit.contain,
              )
            else
              Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xFF0D0118), Color(0xFF1A0A2E)],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
              ),

            // Gradient overlay
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withOpacity(0.4),
                    Colors.transparent,
                    Colors.black.withOpacity(0.6),
                  ],
                ),
              ),
            ),

            // Top bar
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 18,
                      backgroundImage: story['photoUrl'] != null
                          ? CachedNetworkImageProvider(story['photoUrl'])
                          : null,
                      child: story['photoUrl'] == null
                          ? Text(
                              (story['displayName'] ?? 'U')[0].toUpperCase(),
                              style: const TextStyle(color: WerColors.gold))
                          : null,
                    ),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(story['displayName'] ?? 'User',
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold)),
                        if (story['timestamp'] != null)
                          Text(
                            timeago.format(
                                (story['timestamp'] as Timestamp).toDate()),
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 11),
                          ),
                      ],
                    ),
                    const Spacer(),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close, color: Colors.white),
                    ),
                  ],
                ),
              ),
            ),

            // Bottom content
            Positioned(
              bottom: 40,
              left: 20,
              right: 20,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (story['text'] != null && story['text'].isNotEmpty)
                    Text(story['text'],
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w500)),
                  if (story['songTitle'] != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.5),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: WerColors.gold.withOpacity(0.5)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.music_note,
                              color: WerColors.gold, size: 14),
                          const SizedBox(width: 6),
                          Text(story['songTitle'],
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 13)),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  SONG TAG PICKER
// ─────────────────────────────────────────────────────────────
class _SongTagPicker extends StatelessWidget {
  final bool isDark;
  final Function(String id, String title) onPicked;
  final String? selectedTitle;
  const _SongTagPicker(
      {required this.isDark,
      required this.onPicked,
      required this.selectedTitle});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => _showPicker(context),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isDark
              ? Colors.white.withOpacity(0.05)
              : Colors.black.withOpacity(0.04),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: selectedTitle != null
                  ? WerColors.gold.withOpacity(0.5)
                  : Colors.white.withOpacity(0.1)),
        ),
        child: Row(
          children: [
            const Icon(Icons.music_note, color: WerColors.gold, size: 20),
            const SizedBox(width: 10),
            Text(
              selectedTitle ?? 'Tag a song (optional)',
              style: TextStyle(
                  color: selectedTitle != null
                      ? WerColors.gold
                      : (isDark ? Colors.white38 : Colors.black38)),
            ),
          ],
        ),
      ),
    );
  }

  void _showPicker(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => _SongPickerSheet(isDark: isDark, onPicked: onPicked),
    );
  }
}

class _SongPickerSheet extends StatelessWidget {
  final bool isDark;
  final Function(String, String) onPicked;
  const _SongPickerSheet({required this.isDark, required this.onPicked});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 400,
      decoration: BoxDecoration(
        color: isDark ? Color(0xFF1A0A2E) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          Container(
            margin: const EdgeInsets.only(top: 12, bottom: 8),
            width: 40,
            height: 4,
            decoration: BoxDecoration(
                color: Colors.grey.withOpacity(0.3),
                borderRadius: BorderRadius.circular(2)),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text('Tag a Song',
                style: GoogleFonts.syne(
                    fontWeight: FontWeight.w700,
                    color: WerColors.gold,
                    fontSize: 16)),
          ),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('songs')
                  .limit(30)
                  .snapshots(),
              builder: (ctx, snap) {
                if (!snap.hasData) return const Center(
                    child: CircularProgressIndicator(color: WerColors.gold));
                return ListView(
                  children: snap.data!.docs.map((doc) {
                    final d = doc.data() as Map<String, dynamic>;
                    return ListTile(
                      leading: const Icon(Icons.music_note,
                          color: WerColors.gold),
                      title: Text(d['title'] ?? 'Unknown',
                          style: TextStyle(
                              color: isDark ? Colors.white : Colors.black87)),
                      subtitle: Text(d['artist'] ?? '',
                          style: TextStyle(
                              color: isDark
                                  ? WerColors.darkTextSub
                                  : Colors.black45)),
                      onTap: () {
                        onPicked(doc.id, d['title'] ?? 'Unknown');
                        Navigator.pop(ctx);
                      },
                    );
                  }).toList(),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  FEED TAB
// ─────────────────────────────────────────────────────────────
class _FeedTab extends StatelessWidget {
  final bool isDark;
  const _FeedTab({required this.isDark});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('posts')
          .orderBy('timestamp', descending: true)
          .limit(30)
          .snapshots(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(
              child: CircularProgressIndicator(color: WerColors.gold));
        }
        if (!snap.hasData || snap.data!.docs.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text('🎵', style: TextStyle(fontSize: 56)),
                const SizedBox(height: 12),
                Text('No posts yet',
                    style: TextStyle(
                        color: isDark ? Colors.white70 : Colors.black54,
                        fontSize: 16,
                        fontWeight: FontWeight.bold)),
                Text('Be the first to post!',
                    style: TextStyle(
                        color: isDark
                            ? WerColors.darkTextSub
                            : Colors.black38)),
              ],
            ),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 160),
          itemCount: snap.data!.docs.length,
          itemBuilder: (_, i) {
            final data =
                snap.data!.docs[i].data() as Map<String, dynamic>;
            final docId = snap.data!.docs[i].id;
            return _PostCard(
                data: data, docId: docId, isDark: isDark);
          },
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  POST CARD
// ─────────────────────────────────────────────────────────────
class _PostCard extends StatefulWidget {
  final Map<String, dynamic> data;
  final String docId;
  final bool isDark;
  const _PostCard(
      {required this.data, required this.docId, required this.isDark});

  @override
  State<_PostCard> createState() => _PostCardState();
}

class _PostCardState extends State<_PostCard> {
  bool _showComments = false;

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final isDark = widget.isDark;
    final user = FirebaseAuth.instance.currentUser;
    final likes = List<String>.from(d['likes'] ?? []);
    final isLiked = likes.contains(user?.uid);
    final timestamp = d['timestamp'] as Timestamp?;

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withOpacity(0.05)
            : Colors.white.withOpacity(0.85),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
            color: Colors.white.withOpacity(isDark ? 0.08 : 0.5)),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withOpacity(isDark ? 0.2 : 0.06),
              blurRadius: 12,
              offset: const Offset(0, 3)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Header ──────────────────────────────────
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: WerColors.purple.withOpacity(0.3),
                      backgroundImage: d['photoUrl'] != null
                          ? CachedNetworkImageProvider(d['photoUrl'])
                          : null,
                      child: d['photoUrl'] == null
                          ? Text(
                              (d['displayName'] ?? 'U')[0].toUpperCase(),
                              style:
                                  const TextStyle(color: WerColors.gold))
                          : null,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(d['displayName'] ?? 'User',
                              style: TextStyle(
                                  color: isDark
                                      ? Colors.white
                                      : Colors.black87,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14)),
                          if (timestamp != null)
                            Text(
                              timeago.format(timestamp.toDate()),
                              style: TextStyle(
                                  color: isDark
                                      ? WerColors.darkTextSub
                                      : Colors.black45,
                                  fontSize: 11),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // ── Text ────────────────────────────────────
              if (d['text'] != null && d['text'].toString().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                  child: Text(d['text'],
                      style: TextStyle(
                          color: isDark ? Colors.white : Colors.black87,
                          fontSize: 14)),
                ),

              // ── Image ────────────────────────────────────
              if (d['imageUrl'] != null)
                ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                      bottom: Radius.zero),
                  child: CachedNetworkImage(
                    imageUrl: d['imageUrl'],
                    width: double.infinity,
                    height: 220,
                    fit: BoxFit.cover,
                  ),
                ),

              // ── Song tag ─────────────────────────────────
              if (d['songTitle'] != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: WerColors.gold.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                          color: WerColors.gold.withOpacity(0.3)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.music_note,
                            color: WerColors.gold, size: 14),
                        const SizedBox(width: 6),
                        Text(d['songTitle'],
                            style: const TextStyle(
                                color: WerColors.gold, fontSize: 12)),
                      ],
                    ),
                  ),
                ),

              // ── Actions ──────────────────────────────────
              Padding(
                padding:
                    const EdgeInsets.fromLTRB(14, 10, 14, 12),
                child: Row(
                  children: [
                    // Like
                    GestureDetector(
                      onTap: () => _toggleLike(
                          widget.docId, likes, user?.uid ?? ''),
                      child: Row(children: [
                        Icon(
                            isLiked
                                ? Icons.favorite
                                : Icons.favorite_border,
                            color: isLiked
                                ? Colors.red
                                : (isDark
                                    ? Colors.white54
                                    : Colors.black45),
                            size: 20),
                        const SizedBox(width: 4),
                        Text('${likes.length}',
                            style: TextStyle(
                                color: isDark
                                    ? Colors.white54
                                    : Colors.black45,
                                fontSize: 13)),
                      ]),
                    ),
                    const SizedBox(width: 20),
                    // Comment
                    GestureDetector(
                      onTap: () => setState(
                          () => _showComments = !_showComments),
                      child: Row(children: [
                        Icon(Icons.chat_bubble_outline,
                            color: isDark
                                ? Colors.white54
                                : Colors.black45,
                            size: 20),
                        const SizedBox(width: 4),
                        StreamBuilder<QuerySnapshot>(
                          stream: FirebaseFirestore.instance
                              .collection('posts')
                              .doc(widget.docId)
                              .collection('comments')
                              .snapshots(),
                          builder: (_, s) => Text(
                              '${s.data?.docs.length ?? 0}',
                              style: TextStyle(
                                  color: isDark
                                      ? Colors.white54
                                      : Colors.black45,
                                  fontSize: 13)),
                        ),
                      ]),
                    ),
                    const SizedBox(width: 20),
                    // Share
                    GestureDetector(
                      onTap: () {},
                      child: Icon(Icons.share_outlined,
                          color:
                              isDark ? Colors.white54 : Colors.black45,
                          size: 20),
                    ),
                  ],
                ),
              ),

              // ── Comments section ─────────────────────────
              if (_showComments)
                _CommentsSection(
                    postId: widget.docId, isDark: isDark),
            ],
          ),
        ),
      ),
    );
  }

  void _toggleLike(String postId, List<String> likes, String uid) {
    if (uid.isEmpty) return;
    final ref =
        FirebaseFirestore.instance.collection('posts').doc(postId);
    if (likes.contains(uid)) {
      ref.update({'likes': FieldValue.arrayRemove([uid])});
    } else {
      ref.update({'likes': FieldValue.arrayUnion([uid])});
    }
  }
}

// ─────────────────────────────────────────────────────────────
//  COMMENTS SECTION (threaded)
// ─────────────────────────────────────────────────────────────
class _CommentsSection extends StatefulWidget {
  final String postId;
  final bool isDark;
  const _CommentsSection(
      {required this.postId, required this.isDark});

  @override
  State<_CommentsSection> createState() => _CommentsSectionState();
}

class _CommentsSectionState extends State<_CommentsSection> {
  final _ctrl = TextEditingController();
  String? _replyToId;
  String? _replyToName;
  final user = FirebaseAuth.instance.currentUser;

  Future<void> _postComment() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty || user == null) return;

    final userDoc = await FirebaseFirestore.instance
        .collection('users')
        .doc(user!.uid)
        .get();
    final userData = userDoc.data() ?? {};

    await FirebaseFirestore.instance
        .collection('posts')
        .doc(widget.postId)
        .collection('comments')
        .add({
      'userId': user!.uid,
      'displayName': userData['displayName'] ?? 'User',
      'photoUrl': userData['photoUrl'],
      'text': text,
      'replyToId': _replyToId,
      'replyToName': _replyToName,
      'likes': [],
      'timestamp': FieldValue.serverTimestamp(),
    });

    _ctrl.clear();
    setState(() {
      _replyToId = null;
      _replyToName = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    return Container(
      decoration: BoxDecoration(
        color: isDark
            ? Colors.black.withOpacity(0.2)
            : Colors.black.withOpacity(0.03),
        borderRadius: const BorderRadius.vertical(
            bottom: Radius.circular(20)),
      ),
      child: Column(
        children: [
          // Comment list
          StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance
                .collection('posts')
                .doc(widget.postId)
                .collection('comments')
                .orderBy('timestamp')
                .snapshots(),
            builder: (ctx, snap) {
              if (!snap.hasData || snap.data!.docs.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text('No comments yet. Be first! 👇',
                      style: TextStyle(
                          color: isDark
                              ? WerColors.darkTextSub
                              : Colors.black45,
                          fontSize: 13)),
                );
              }
              return Column(
                children: snap.data!.docs.map((doc) {
                  final c = doc.data() as Map<String, dynamic>;
                  final isReply = c['replyToId'] != null;
                  return _CommentTile(
                    comment: c,
                    commentId: doc.id,
                    postId: widget.postId,
                    isDark: isDark,
                    isReply: isReply,
                    onReply: (id, name) {
                      setState(() {
                        _replyToId = id;
                        _replyToName = name;
                      });
                    },
                  );
                }).toList(),
              );
            },
          ),

          // Reply indicator
          if (_replyToName != null)
            Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              child: Row(
                children: [
                  Text('Replying to $_replyToName',
                      style: const TextStyle(
                          color: WerColors.gold, fontSize: 12)),
                  const Spacer(),
                  GestureDetector(
                    onTap: () => setState(
                        () { _replyToId = null; _replyToName = null; }),
                    child: const Icon(Icons.close,
                        color: WerColors.gold, size: 16),
                  ),
                ],
              ),
            ),

          // Input bar
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _ctrl,
                    style: TextStyle(
                        color: isDark ? Colors.white : Colors.black87,
                        fontSize: 13),
                    decoration: InputDecoration(
                      hintText: _replyToName != null
                          ? 'Reply to $_replyToName...'
                          : 'Add a comment...',
                      hintStyle: TextStyle(
                          color: isDark
                              ? Colors.white38
                              : Colors.black38,
                          fontSize: 13),
                      filled: true,
                      fillColor: isDark
                          ? Colors.white.withOpacity(0.06)
                          : Colors.black.withOpacity(0.04),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(20),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: _postComment,
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                          colors: [WerColors.goldLight, WerColors.gold]),
                    ),
                    child: const Icon(Icons.send,
                        color: Colors.black, size: 16),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  COMMENT TILE (with reply support)
// ─────────────────────────────────────────────────────────────
class _CommentTile extends StatelessWidget {
  final Map<String, dynamic> comment;
  final String commentId;
  final String postId;
  final bool isDark;
  final bool isReply;
  final Function(String id, String name) onReply;

  const _CommentTile({
    required this.comment,
    required this.commentId,
    required this.postId,
    required this.isDark,
    required this.isReply,
    required this.onReply,
  });

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    final likes = List<String>.from(comment['likes'] ?? []);
    final isLiked = likes.contains(user?.uid);

    return Padding(
      padding: EdgeInsets.fromLTRB(isReply ? 48 : 14, 8, 14, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 14,
            backgroundColor: WerColors.purple.withOpacity(0.3),
            backgroundImage: comment['photoUrl'] != null
                ? CachedNetworkImageProvider(comment['photoUrl'])
                : null,
            child: comment['photoUrl'] == null
                ? Text(
                    (comment['displayName'] ?? 'U')[0].toUpperCase(),
                    style: const TextStyle(
                        color: WerColors.gold, fontSize: 10))
                : null,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Reply tag
                if (comment['replyToName'] != null)
                  Text('↩ ${comment['replyToName']}',
                      style: const TextStyle(
                          color: WerColors.gold,
                          fontSize: 11,
                          fontWeight: FontWeight.w600)),
                RichText(
                  text: TextSpan(
                    style: TextStyle(
                        color: isDark ? Colors.white : Colors.black87,
                        fontSize: 13),
                    children: [
                      TextSpan(
                        text: '${comment['displayName'] ?? 'User'}  ',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      TextSpan(text: comment['text'] ?? ''),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    if (comment['timestamp'] != null)
                      Text(
                        timeago.format(
                            (comment['timestamp'] as Timestamp).toDate()),
                        style: TextStyle(
                            color: isDark
                                ? WerColors.darkTextSub
                                : Colors.black38,
                            fontSize: 10),
                      ),
                    const SizedBox(width: 12),
                    GestureDetector(
                      onTap: () => onReply(
                          commentId, comment['displayName'] ?? 'User'),
                      child: Text('Reply',
                          style: TextStyle(
                              color: WerColors.gold.withOpacity(0.8),
                              fontSize: 11,
                              fontWeight: FontWeight.w600)),
                    ),
                    const SizedBox(width: 12),
                    GestureDetector(
                      onTap: () => _toggleLike(likes, user?.uid ?? ''),
                      child: Row(children: [
                        Icon(
                            isLiked
                                ? Icons.favorite
                                : Icons.favorite_border,
                            color: isLiked ? Colors.red : Colors.grey,
                            size: 13),
                        const SizedBox(width: 3),
                        Text('${likes.length}',
                            style: const TextStyle(
                                color: Colors.grey, fontSize: 11)),
                      ]),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _toggleLike(List<String> likes, String uid) {
    if (uid.isEmpty) return;
    final ref = FirebaseFirestore.instance
        .collection('posts')
        .doc(postId)
        .collection('comments')
        .doc(commentId);
    if (likes.contains(uid)) {
      ref.update({'likes': FieldValue.arrayRemove([uid])});
    } else {
      ref.update({'likes': FieldValue.arrayUnion([uid])});
    }
  }
}

// ─────────────────────────────────────────────────────────────
//  POST COMPOSER
// ─────────────────────────────────────────────────────────────
class _PostComposer extends StatefulWidget {
  const _PostComposer();
  @override
  State<_PostComposer> createState() => _PostComposerState();
}

class _PostComposerState extends State<_PostComposer> {
  final _textCtrl = TextEditingController();
  File? _image;
  String? _songId;
  String? _songTitle;
  bool _uploading = false;
  final user = FirebaseAuth.instance.currentUser;

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery);
    if (picked == null) return;
    final dir = await getTemporaryDirectory();
    final outPath =
        '${dir.path}/post_${DateTime.now().millisecondsSinceEpoch}.jpg';
    final result = await FlutterImageCompress.compressAndGetFile(
      picked.path, outPath, quality: 80, minWidth: 1200, minHeight: 1200,
    );
    if (result != null) setState(() => _image = File(result.path));
  }

  Future<void> _post() async {
    final text = _textCtrl.text.trim();
    if (text.isEmpty && _image == null) return;
    setState(() => _uploading = true);

    try {
      String? imageUrl;
      if (_image != null) {
        final ref = FirebaseStorage.instance.ref(
            'posts/${user!.uid}/${DateTime.now().millisecondsSinceEpoch}.jpg');
        await ref.putFile(_image!,
            SettableMetadata(
                contentType: 'image/jpeg',
                cacheControl: 'public, max-age=604800'));
        imageUrl = await ref.getDownloadURL();
      }

      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user!.uid)
          .get();
      final userData = userDoc.data() ?? {};

      await FirebaseFirestore.instance.collection('posts').add({
        'userId': user!.uid,
        'displayName': userData['displayName'] ?? 'User',
        'photoUrl': userData['photoUrl'],
        'text': text,
        'imageUrl': imageUrl,
        'songId': _songId,
        'songTitle': _songTitle,
        'likes': [],
        'timestamp': FieldValue.serverTimestamp(),
      });

      if (mounted) Navigator.pop(context);
    } catch (e) {
      setState(() => _uploading = false);
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed: $e'), backgroundColor: Colors.red));
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      height: MediaQuery.of(context).size.height * 0.9,
      decoration: BoxDecoration(
        color: isDark ? Color(0xFF1A0A2E) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        children: [
          Container(
            margin: const EdgeInsets.only(top: 12),
            width: 40,
            height: 4,
            decoration: BoxDecoration(
                color: Colors.grey.withOpacity(0.3),
                borderRadius: BorderRadius.circular(2)),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('New Post',
                    style: GoogleFonts.syne(
                        fontWeight: FontWeight.w700,
                        fontSize: 18,
                        color: WerColors.gold)),
                _uploading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: WerColors.gold))
                    : GestureDetector(
                        onTap: _post,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 8),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(colors: [
                              WerColors.goldLight,
                              WerColors.gold
                            ]),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: const Text('Post',
                              style: TextStyle(
                                  color: Colors.black,
                                  fontWeight: FontWeight.bold)),
                        ),
                      ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                children: [
                  TextField(
                    controller: _textCtrl,
                    maxLines: 4,
                    style: TextStyle(
                        color: isDark ? Colors.white : Colors.black87),
                    decoration: InputDecoration(
                      hintText: "What's on your mind?",
                      hintStyle: TextStyle(
                          color:
                              isDark ? Colors.white38 : Colors.black38),
                      filled: true,
                      fillColor: isDark
                          ? Colors.white.withOpacity(0.05)
                          : Colors.black.withOpacity(0.04),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Image picker
                  GestureDetector(
                    onTap: _pickImage,
                    child: Container(
                      height: _image != null ? 200 : 80,
                      decoration: BoxDecoration(
                        color: isDark
                            ? Colors.white.withOpacity(0.05)
                            : Colors.black.withOpacity(0.04),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                            color: WerColors.gold.withOpacity(0.3)),
                        image: _image != null
                            ? DecorationImage(
                                image: FileImage(_image!),
                                fit: BoxFit.cover)
                            : null,
                      ),
                      child: _image == null
                          ? Row(
                              mainAxisAlignment:
                                  MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.image_outlined,
                                    color: WerColors.gold),
                                const SizedBox(width: 8),
                                Text('Add Photo',
                                    style: TextStyle(
                                        color: isDark
                                            ? WerColors.darkTextSub
                                            : Colors.black45)),
                              ],
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(height: 16),

                  _SongTagPicker(
                    isDark: isDark,
                    onPicked: (id, title) => setState(
                        () { _songId = id; _songTitle = title; }),
                    selectedTitle: _songTitle,
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  EVENTS TAB
// ─────────────────────────────────────────────────────────────
class _EventsTab extends StatelessWidget {
  final bool isDark;
  const _EventsTab({required this.isDark});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('events')
          .orderBy('date')
          .snapshots(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(
              child: CircularProgressIndicator(color: WerColors.gold));
        }
        if (!snap.hasData || snap.data!.docs.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text('🎤', style: TextStyle(fontSize: 56)),
                const SizedBox(height: 12),
                Text('No events yet',
                    style: TextStyle(
                        color: isDark ? Colors.white70 : Colors.black54,
                        fontWeight: FontWeight.bold,
                        fontSize: 16)),
                Text('Check back soon!',
                    style: TextStyle(
                        color: isDark
                            ? WerColors.darkTextSub
                            : Colors.black38)),
              ],
            ),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 160),
          itemCount: snap.data!.docs.length,
          itemBuilder: (_, i) {
            final e = snap.data!.docs[i].data() as Map<String, dynamic>;
            final docId = snap.data!.docs[i].id;
            return _EventCard(event: e, docId: docId, isDark: isDark);
          },
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  EVENT CARD
// ─────────────────────────────────────────────────────────────
class _EventCard extends StatelessWidget {
  final Map<String, dynamic> event;
  final String docId;
  final bool isDark;
  const _EventCard(
      {required this.event, required this.docId, required this.isDark});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    final attendees = List<String>.from(event['attendees'] ?? []);
    final isGoing = attendees.contains(user?.uid);

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withOpacity(0.05)
            : Colors.white.withOpacity(0.85),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
            color: Colors.white.withOpacity(isDark ? 0.08 : 0.5)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: WerColors.gold.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: WerColors.gold.withOpacity(0.4)),
                      ),
                      child: const Text('🎤',
                          style: TextStyle(fontSize: 22)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(event['title'] ?? 'Event',
                              style: TextStyle(
                                  color: isDark
                                      ? Colors.white
                                      : Colors.black87,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15)),
                          Text(event['location'] ?? '',
                              style: TextStyle(
                                  color: isDark
                                      ? WerColors.darkTextSub
                                      : Colors.black54,
                                  fontSize: 12)),
                        ],
                      ),
                    ),
                    GestureDetector(
                      onTap: () => _toggleRSVP(docId, attendees, user?.uid ?? ''),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 7),
                        decoration: BoxDecoration(
                          gradient: isGoing
                              ? const LinearGradient(colors: [
                                  WerColors.goldLight,
                                  WerColors.gold
                                ])
                              : null,
                          color: isGoing
                              ? null
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                              color: WerColors.gold.withOpacity(0.5)),
                        ),
                        child: Text(
                          isGoing ? '✓ Going' : 'RSVP',
                          style: TextStyle(
                              color: isGoing
                                  ? Colors.black
                                  : WerColors.gold,
                              fontWeight: FontWeight.bold,
                              fontSize: 12),
                        ),
                      ),
                    ),
                  ],
                ),
                if (event['description'] != null) ...[
                  const SizedBox(height: 10),
                  Text(event['description'],
                      style: TextStyle(
                          color: isDark ? Colors.white70 : Colors.black54,
                          fontSize: 13),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Icon(Icons.people_outline,
                        size: 14,
                        color: isDark ? WerColors.darkTextSub : Colors.black45),
                    const SizedBox(width: 4),
                    Text('${attendees.length} going',
                        style: TextStyle(
                            color: isDark
                                ? WerColors.darkTextSub
                                : Colors.black45,
                            fontSize: 12)),
                    if (event['date'] != null) ...[
                      const SizedBox(width: 16),
                      Icon(Icons.calendar_today_outlined,
                          size: 13,
                          color: isDark
                              ? WerColors.darkTextSub
                              : Colors.black45),
                      const SizedBox(width: 4),
                      Text(
                        _formatDate(event['date']),
                        style: TextStyle(
                            color: isDark
                                ? WerColors.darkTextSub
                                : Colors.black45,
                            fontSize: 12),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _formatDate(dynamic date) {
    try {
      if (date is Timestamp) {
        final d = date.toDate();
        return '${d.day}/${d.month}/${d.year}';
      }
      return date.toString();
    } catch (_) {
      return '';
    }
  }

  void _toggleRSVP(String docId, List<String> attendees, String uid) {
    if (uid.isEmpty) return;
    final ref =
        FirebaseFirestore.instance.collection('events').doc(docId);
    if (attendees.contains(uid)) {
      ref.update({'attendees': FieldValue.arrayRemove([uid])});
    } else {
      ref.update({'attendees': FieldValue.arrayUnion([uid])});
    }
  }
}