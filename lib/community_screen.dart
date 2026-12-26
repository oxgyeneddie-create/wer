import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:io';
import 'dart:ui';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:path_provider/path_provider.dart';
import 'package:timeago/timeago.dart' as timeago;
import 'theme.dart';
import 'supabase_service.dart';

// ─────────────────────────────────────────────────────────────
//  ECHO ROOM ROLES
// ─────────────────────────────────────────────────────────────
enum EchoRole { owner, moderator, member }

extension EchoRoleExt on EchoRole {
  String get label {
    switch (this) {
      case EchoRole.owner:
        return '👑 Owner';
      case EchoRole.moderator:
        return '🛡️ Mod';
      case EchoRole.member:
        return '🎧 Member';
    }
  }

  Color get color {
    switch (this) {
      case EchoRole.owner:
        return WerColors.gold;
      case EchoRole.moderator:
        return const Color(0xFF7B6FE8);
      case EchoRole.member:
        return Colors.white54;
    }
  }
}

EchoRole _parseRole(String? role) {
  switch (role) {
    case 'owner':
      return EchoRole.owner;
    case 'moderator':
      return EchoRole.moderator;
    default:
      return EchoRole.member;
  }
}

// ─────────────────────────────────────────────────────────────
//  BACKSTAGE SCREEN — Shell with Echo + Chat tabs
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
    _tabController = TabController(length: 3, vsync: this);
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
              padding: const EdgeInsets.fromLTRB(20, 36, 20, 18),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Backstage',
                    style: GoogleFonts.manrope(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      color: WerColors.gold,
                      letterSpacing: 0.5,
                    ),
                  ),
                  const Spacer(),
                  // Create an Echo
                  GestureDetector(
                    onTap: () {
                      HapticFeedback.lightImpact();
                      showModalBottomSheet(
                        context: context,
                        isScrollControlled: true,
                        backgroundColor: Colors.transparent,
                        builder: (_) => _CreateEchoSheet(isDark: isDark),
                      );
                    },
                    child: Container(
                      margin: const EdgeInsets.only(right: 10),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 10),
                      decoration: BoxDecoration(
                        color: WerColors.warmWhite,
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: const Text('+ Echo',
                          style: TextStyle(
                              color: Colors.black,
                              fontWeight: FontWeight.w700)),
                    ),
                  ),
                  GestureDetector(
                    onTap: () {
                      HapticFeedback.lightImpact();
                      setState(() => _showSearch = !_showSearch);
                    },
                    child: _GlassIcon(
                      icon: _showSearch ? Icons.close : Icons.search,
                      isDark: isDark,
                    ),
                  ),
                ],
              ),
            ),

            // ── Search bar ────────────────────────────────────
            if (_showSearch)
              _SearchBar(
                isDark: isDark,
                onClose: () => setState(() => _showSearch = false),
              ),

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
                        color: Colors.white.withOpacity(isDark ? 0.1 : 0.5),
                      ),
                    ),
                    child: TabBar(
                      controller: _tabController,
                      indicator: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [WerColors.goldLight, WerColors.gold],
                        ),
                        borderRadius: BorderRadius.circular(30),
                        boxShadow: [
                          BoxShadow(color: WerColors.goldGlow, blurRadius: 12),
                        ],
                      ),
                      labelColor: Colors.black,
                      unselectedLabelColor:
                          isDark ? WerColors.darkTextSub : Colors.black54,
                      dividerColor: Colors.transparent,
                      labelStyle: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                      tabs: const [
                        Tab(text: 'Echos'),
                        Tab(text: 'Events'),
                        Tab(text: 'Chat'),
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
                  _EchoTab(isDark: isDark),
                  ListView(
                    padding: const EdgeInsets.only(bottom: 160),
                    children: [_EventsSection(isDark: isDark)],
                  ),
                  _ChatTab(isDark: isDark),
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
//  GLASS ICON BUTTON
// ─────────────────────────────────────────────────────────────
class _GlassIcon extends StatelessWidget {
  final IconData icon;
  final bool isDark;
  final bool gold;
  const _GlassIcon({
    required this.icon,
    required this.isDark,
    this.gold = false,
  });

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
                  : Colors.white.withOpacity(0.2),
            ),
          ),
          child: Icon(
            icon,
            color: gold
                ? WerColors.gold
                : (isDark ? Colors.white : Colors.black87),
            size: 20,
          ),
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
    final results = await UserService.searchUsers(query.trim());
    setState(() {
      _results = results;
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
                    color: Colors.white.withOpacity(isDark ? 0.12 : 0.5),
                  ),
                ),
                child: TextField(
                  controller: _ctrl,
                  autofocus: true,
                  onChanged: _search,
                  style: TextStyle(
                    color: isDark ? Colors.white : Colors.black87,
                    fontSize: 15,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Search users & artists...',
                    hintStyle: TextStyle(
                      color: isDark ? Colors.white38 : Colors.black38,
                    ),
                    prefixIcon:
                        const Icon(Icons.search, color: WerColors.gold, size: 20),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(8),
            child:
                CircularProgressIndicator(strokeWidth: 2, color: WerColors.gold),
          ),
        if (_results.isNotEmpty)
          Container(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            decoration: BoxDecoration(
              color: isDark
                  ? const Color(0xFF1A0A2E).withOpacity(0.95)
                  : Colors.white.withOpacity(0.95),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: Colors.white.withOpacity(isDark ? 0.1 : 0.4),
              ),
            ),
            child: Column(
              children: _results.map((user) {
                final photoUrl = user['photo_url'] as String?;
                final displayName = user['display_name'] ?? 'Unknown';
                final isArtist = user['is_artist'] == true;
                return ListTile(
                  leading: CircleAvatar(
                    backgroundColor: WerColors.purple.withOpacity(0.3),
                    backgroundImage: photoUrl != null
                        ? CachedNetworkImageProvider(photoUrl)
                        : null,
                    child: photoUrl == null
                        ? Text(
                            displayName[0].toUpperCase(),
                            style: const TextStyle(color: WerColors.gold),
                          )
                        : null,
                  ),
                  title: Text(
                    displayName,
                    style: TextStyle(
                      color: isDark ? Colors.white : Colors.black87,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    isArtist ? '🎵 Artist' : '🎧 Listener',
                    style: TextStyle(
                      color: isDark ? WerColors.darkTextSub : Colors.black45,
                      fontSize: 12,
                    ),
                  ),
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
//  ECHO TAB
// ─────────────────────────────────────────────────────────────
class _EchoTab extends StatelessWidget {
  final bool isDark;
  const _EchoTab({required this.isDark});

  @override
  Widget build(BuildContext context) {
    final currentUser = FirebaseAuth.instance.currentUser;
    return FutureBuilder<Map<String, dynamic>?>(
      future: currentUser != null
          ? UserService.getUser(currentUser.uid)
          : Future.value(null),
      builder: (context, snap) {
        return ListView(
          padding: const EdgeInsets.only(bottom: 160),
          children: [
            _EchoSection(
              title: 'Your Echos',
              subtitle: 'Rooms you\'ve joined',
              isDark: isDark,
              isFollowing: true,
            ),
            _EchoSection(
              title: 'Suggested for You',
              subtitle: 'Discover new rooms',
              isDark: isDark,
              isFollowing: false,
            ),
          ],
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  START AN ECHO CARD (artist-only, below tab bar)
// ─────────────────────────────────────────────────────────────
class _StartEchoCard extends StatelessWidget {
  final bool isDark;
  const _StartEchoCard({required this.isDark});

  void _openCreateSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _CreateEchoSheet(isDark: isDark),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        _openCreateSheet(context);
      },
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 14, 16, 6),
        decoration: BoxDecoration(
          color: const Color(0xFF0D0118),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withOpacity(0.08)),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
              child: Row(
                children: [
                  // Icon
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.05),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                          color: WerColors.gold.withOpacity(0.3)),
                    ),
                    child: const Icon(
                      Icons.graphic_eq,
                      color: WerColors.gold,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 14),
                  // Text
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Start an Echo Room',
                          style: GoogleFonts.manrope(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                            letterSpacing: 0.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Build your community around your sound',
                          style: TextStyle(
                            fontSize: 11,
                            color: Colors.white.withOpacity(0.35),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Arrow
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: WerColors.gold.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                          color: WerColors.gold.withOpacity(0.25)),
                    ),
                    child: const Icon(
                      Icons.add,
                      color: WerColors.gold,
                      size: 16,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  CREATE ECHO BOTTOM SHEET — dark minimal
// ─────────────────────────────────────────────────────────────
class _CreateEchoSheet extends StatefulWidget {
  final bool isDark;
  const _CreateEchoSheet({required this.isDark});

  @override
  State<_CreateEchoSheet> createState() => _CreateEchoSheetState();
}

class _CreateEchoSheetState extends State<_CreateEchoSheet> {
  final _nameCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _tagCtrl  = TextEditingController();

  File? _coverImage;        // confirmed cover
  File? _pendingCover;      // picked but not yet confirmed
  List<String> _tags = [];
  bool _isPublic = true;
  bool _loading  = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _tagCtrl.dispose();
    super.dispose();
  }

  // ── Cover pick → preview ─────────────────────────────────
  Future<void> _pickCover() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
    );
    if (picked == null) return;
    final compressed = await FlutterImageCompress.compressAndGetFile(
      picked.path,
      '${(await getTemporaryDirectory()).path}/echo_cover_preview.jpg',
      quality: 80,
      minWidth: 800,
      minHeight: 800,
    );
    if (compressed != null && mounted) {
      setState(() => _pendingCover = File(compressed.path));
      _showCoverPreview();
    }
  }

  void _showCoverPreview() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _CoverPreviewSheet(
        image: _pendingCover!,
        onConfirm: () {
          setState(() {
            _coverImage  = _pendingCover;
            _pendingCover = null;
          });
          Navigator.pop(context);
        },
        onRetake: () {
          Navigator.pop(context);
          _pickCover();
        },
      ),
    );
  }

  // ── Tags ─────────────────────────────────────────────────
  void _addTag(String raw) {
    final tag = raw.trim().replaceAll('#', '').toLowerCase();
    if (tag.isEmpty || _tags.contains(tag) || _tags.length >= 6) return;
    setState(() => _tags.add(tag));
    _tagCtrl.clear();
  }

  void _removeTag(String tag) => setState(() => _tags.remove(tag));

  // ── Submit ───────────────────────────────────────────────
  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Give your Echo a name'),
          backgroundColor: Colors.black87,
        ),
      );
      return;
    }
    setState(() => _loading = true);
    try {
      await EchoService.createEcho(
        name:        name,
        description: _descCtrl.text.trim().isEmpty ? null : _descCtrl.text.trim(),
        genre:       _tags.isNotEmpty ? _tags.first : '',
        isPublic:    _isPublic,
        coverImage:  _coverImage,
      );
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('"$name" is live 🔊'),
            backgroundColor: const Color(0xFF1A0A2E),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12)),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: Colors.red.shade900,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.of(context).size.height * 0.85,
      decoration: const BoxDecoration(
        color: Color(0xFF0A0116),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          // Handle
          Container(
            margin: const EdgeInsets.only(top: 10),
            width: 36,
            height: 3,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.15),
              borderRadius: BorderRadius.circular(2),
            ),
          ),

          // Header row
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
            child: Row(
              children: [
                Text(
                  'New Echo',
                  style: GoogleFonts.manrope(
                    fontWeight: FontWeight.w700,
                    fontSize: 17,
                    color: Colors.white,
                    letterSpacing: 0.2,
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.06),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.close,
                        color: Colors.white54, size: 16),
                  ),
                ),
              ],
            ),
          ),

          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [

                  // ── Cover art ────────────────────────────
                  Center(
                    child: GestureDetector(
                      onTap: _pickCover,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        width: 110,
                        height: 110,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          color: Colors.white.withOpacity(0.04),
                          border: Border.all(
                            color: _coverImage != null
                                ? WerColors.gold.withOpacity(0.5)
                                : Colors.white.withOpacity(0.1),
                            width: 1,
                          ),
                          image: _coverImage != null
                              ? DecorationImage(
                                  image: FileImage(_coverImage!),
                                  fit: BoxFit.cover,
                                )
                              : null,
                        ),
                        child: _coverImage == null
                            ? Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.add_photo_alternate_outlined,
                                    color: Colors.white.withOpacity(0.3),
                                    size: 28,
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Cover Art',
                                    style: TextStyle(
                                      color: Colors.white.withOpacity(0.25),
                                      fontSize: 11,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                ],
                              )
                            : Align(
                                alignment: Alignment.bottomRight,
                                child: Container(
                                  margin: const EdgeInsets.all(6),
                                  padding: const EdgeInsets.all(5),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withOpacity(0.7),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Icon(Icons.edit,
                                      color: WerColors.gold, size: 12),
                                ),
                              ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 28),

                  // ── Room name ────────────────────────────
                  _MinimalLabel('Room Name'),
                  const SizedBox(height: 8),
                  _MinimalField(
                    controller: _nameCtrl,
                    hint: 'e.g. Kampala Sound System',
                  ),

                  const SizedBox(height: 20),

                  // ── Description ──────────────────────────
                  _MinimalLabel('Description'),
                  const SizedBox(height: 8),
                  _MinimalField(
                    controller: _descCtrl,
                    hint: 'What\'s this room about?',
                    maxLines: 3,
                  ),

                  const SizedBox(height: 20),

                  // ── Tags ─────────────────────────────────
                  _MinimalLabel('Tags  (max 6)'),
                  const SizedBox(height: 8),
                  _MinimalField(
                    controller: _tagCtrl,
                    hint: '#afrobeats  #kampala  #underground',
                    onSubmitted: _addTag,
                    prefixText: '#',
                  ),
                  if (_tags.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _tags.map((tag) => GestureDetector(
                        onTap: () => _removeTag(tag),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 5),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.05),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                                color: Colors.white.withOpacity(0.12)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '#$tag',
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Icon(Icons.close,
                                  size: 12,
                                  color: Colors.white.withOpacity(0.3)),
                            ],
                          ),
                        ),
                      )).toList(),
                    ),
                  ],

                  const SizedBox(height: 20),

                  // ── Public / Private ─────────────────────
                  GestureDetector(
                    onTap: () => setState(() => _isPublic = !_isPublic),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 14),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.04),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: Colors.white.withOpacity(0.07)),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _isPublic
                                ? Icons.public
                                : Icons.lock_outline,
                            color: Colors.white54,
                            size: 18,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _isPublic ? 'Public' : 'Private',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                                Text(
                                  _isPublic
                                      ? 'Anyone can find & join'
                                      : 'Invite only',
                                  style: TextStyle(
                                    color: Colors.white.withOpacity(0.35),
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Switch(
                            value: _isPublic,
                            onChanged: (v) =>
                                setState(() => _isPublic = v),
                            activeColor: WerColors.gold,
                            activeTrackColor:
                                WerColors.gold.withOpacity(0.25),
                            inactiveThumbColor: Colors.white24,
                            inactiveTrackColor:
                                Colors.white.withOpacity(0.08),
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 32),

                  // ── Launch button ────────────────────────
                  SizedBox(
                    width: double.infinity,
                    child: GestureDetector(
                      onTap: _loading ? null : _submit,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        padding:
                            const EdgeInsets.symmetric(vertical: 16),
                        decoration: BoxDecoration(
                          color: _loading
                              ? Colors.white.withOpacity(0.05)
                              : const Color(0xFF1A0A2E),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: _loading
                                ? Colors.white.withOpacity(0.08)
                                : WerColors.gold.withOpacity(0.4),
                          ),
                        ),
                        child: Center(
                          child: _loading
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 1.5,
                                    color: WerColors.gold,
                                  ),
                                )
                              : Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.graphic_eq,
                                        color: WerColors.gold, size: 18),
                                    const SizedBox(width: 10),
                                    Text(
                                      'Start Echo',
                                      style: GoogleFonts.manrope(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: WerColors.gold,
                                        letterSpacing: 0.5,
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                      ),
                    ),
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
//  COVER PREVIEW SHEET — confirm or retake
// ─────────────────────────────────────────────────────────────
class _CoverPreviewSheet extends StatelessWidget {
  final File image;
  final VoidCallback onConfirm;
  final VoidCallback onRetake;

  const _CoverPreviewSheet({
    required this.image,
    required this.onConfirm,
    required this.onRetake,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.of(context).size.height * 0.72,
      decoration: const BoxDecoration(
        color: Color(0xFF0A0116),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          // Handle
          Container(
            margin: const EdgeInsets.only(top: 10),
            width: 36,
            height: 3,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.15),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 20),

          // Label
          Text(
            'Cover Preview',
            style: GoogleFonts.manrope(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: Colors.white70,
            ),
          ),

          const SizedBox(height: 20),

          // Image preview
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Image.file(
                  image,
                  fit: BoxFit.cover,
                  width: double.infinity,
                ),
              ),
            ),
          ),

          const SizedBox(height: 24),

          // Action buttons
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
            child: Row(
              children: [
                // Retake
                Expanded(
                  child: GestureDetector(
                    onTap: onRetake,
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.04),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: Colors.white.withOpacity(0.1)),
                      ),
                      child: const Center(
                        child: Text(
                          'Retake',
                          style: TextStyle(
                            color: Colors.white54,
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                // Confirm
                Expanded(
                  flex: 2,
                  child: GestureDetector(
                    onTap: onConfirm,
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1A0A2E),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: WerColors.gold.withOpacity(0.4)),
                      ),
                      child: Center(
                        child: Text(
                          'Use this cover',
                          style: GoogleFonts.manrope(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: WerColors.gold,
                          ),
                        ),
                      ),
                    ),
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
//  MINIMAL FORM HELPERS (dark sheet)
// ─────────────────────────────────────────────────────────────
class _MinimalLabel extends StatelessWidget {
  final String text;
  const _MinimalLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      style: TextStyle(
        color: Colors.white.withOpacity(0.3),
        fontSize: 10,
        fontWeight: FontWeight.w600,
        letterSpacing: 1.2,
      ),
    );
  }
}

class _MinimalField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final int maxLines;
  final ValueChanged<String>? onSubmitted;
  final String? prefixText;

  const _MinimalField({
    required this.controller,
    required this.hint,
    this.maxLines = 1,
    this.onSubmitted,
    this.prefixText,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      maxLines: maxLines,
      textInputAction: onSubmitted != null
          ? TextInputAction.done
          : TextInputAction.next,
      onSubmitted: onSubmitted,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 14,
      ),
      decoration: InputDecoration(
        hintText: hint,
        prefixText: prefixText,
        prefixStyle: const TextStyle(color: WerColors.gold, fontSize: 14),
        hintStyle: TextStyle(
          color: Colors.white.withOpacity(0.2),
          fontSize: 14,
        ),
        filled: true,
        fillColor: Colors.white.withOpacity(0.04),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.white.withOpacity(0.07)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: WerColors.gold.withOpacity(0.35)),
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  ECHO SECTION (Your Echos / Suggested)
// ─────────────────────────────────────────────────────────────
class _EchoSection extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool isDark;
  final bool isFollowing;

  const _EchoSection({
    required this.title,
    required this.subtitle,
    required this.isDark,
    required this.isFollowing,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.manrope(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: isDark ? Colors.white : Colors.black87,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark ? WerColors.darkTextSub : Colors.black45,
                    ),
                  ),
                ],
              ),
              GestureDetector(
                onTap: () {},
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: WerColors.gold.withOpacity(0.5)),
                  ),
                  child: const Text(
                    'See More',
                    style: TextStyle(
                      color: WerColors.gold,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 185,
          child: StreamBuilder<List<Map<String, dynamic>>>(
            stream: isFollowing
                ? EchoService.streamMyEchos()
                : EchoService.streamSuggestedEchos(),
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const Center(
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: WerColors.gold),
                );
              }
              final echos = (snap.data ?? []).take(8).toList();
              if (echos.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Text(
                      isFollowing
                          ? 'You haven\'t joined any Echos yet'
                          : 'No suggestions right now',
                      style: TextStyle(
                        color: isDark ? WerColors.darkTextSub : Colors.black45,
                        fontSize: 13,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                );
              }
              return ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                itemCount: echos.length,
                itemBuilder: (_, i) => _EchoCard(
                  echo: echos[i],
                  isDark: isDark,
                  isFollowing: isFollowing,
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  ECHO CARD — Spotify-style square card
// ─────────────────────────────────────────────────────────────
class _EchoCard extends StatefulWidget {
  final Map<String, dynamic> echo;
  final bool isDark;
  final bool isFollowing;

  const _EchoCard({
    required this.echo,
    required this.isDark,
    required this.isFollowing,
  });

  @override
  State<_EchoCard> createState() => _EchoCardState();
}

class _EchoCardState extends State<_EchoCard> {
  bool _joined = false;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _joined = widget.isFollowing;
  }

  Future<void> _toggleJoin() async {
    if (_loading) return;
    setState(() => _loading = true);
    final echoId = widget.echo['id'] as int;
    if (_joined) {
      await EchoService.leaveEcho(echoId);
    } else {
      await EchoService.joinEcho(echoId);
    }
    setState(() {
      _joined = !_joined;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.echo;
    final isDark = widget.isDark;
    final coverUrl = e['cover_url'] as String?;
    final name = e['name'] as String? ?? 'Echo';
    final memberCount = e['member_count'] as int? ?? 0;
    final genre = e['genre'] as String? ?? '';
    final isVerified = e['is_verified'] == true;

    return GestureDetector(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => EchoDetailScreen(echo: e)),
        );
      },
      child: Container(
        width: 140,
        margin: const EdgeInsets.only(right: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 140,
              height: 140,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: _joined
                    ? Border.all(color: WerColors.gold, width: 2)
                    : null,
                color: isDark
                    ? Colors.white.withOpacity(0.08)
                    : Colors.black.withOpacity(0.06),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(_joined ? 10 : 12),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    coverUrl != null
                        ? CachedNetworkImage(
                            imageUrl: coverUrl,
                            fit: BoxFit.cover,
                            placeholder: (_, __) => Container(
                              color: WerColors.purple.withOpacity(0.3),
                              child: const Icon(Icons.graphic_eq,
                                  color: WerColors.gold, size: 36),
                            ),
                            errorWidget: (_, __, ___) => Container(
                              color: WerColors.purple.withOpacity(0.3),
                              child: const Icon(Icons.graphic_eq,
                                  color: WerColors.gold, size: 36),
                            ),
                          )
                        : Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  WerColors.purple.withOpacity(0.6),
                                  const Color(0xFF0D0118),
                                ],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                            ),
                            child: const Center(
                              child: Icon(Icons.graphic_eq,
                                  color: WerColors.gold, size: 40),
                            ),
                          ),
                    // gradient overlay
                    Positioned(
                      bottom: 0,
                      left: 0,
                      right: 0,
                      child: Container(
                        height: 50,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                            colors: [
                              Colors.black.withOpacity(0.7),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                    ),
                    // Join button
                    Positioned(
                      bottom: 6,
                      right: 6,
                      child: GestureDetector(
                        onTap: _toggleJoin,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: _joined
                                ? WerColors.gold
                                : Colors.black.withOpacity(0.6),
                            borderRadius: BorderRadius.circular(10),
                            border: _joined
                                ? null
                                : Border.all(
                                    color: WerColors.gold.withOpacity(0.7)),
                          ),
                          child: _loading
                              ? const SizedBox(
                                  width: 12,
                                  height: 12,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 1.5, color: Colors.black),
                                )
                              : Text(
                                  _joined ? '✓ In' : '+ Join',
                                  style: TextStyle(
                                    color: _joined ? Colors.black : WerColors.gold,
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                        ),
                      ),
                    ),
                    // Verified badge
                    if (isVerified)
                      Positioned(
                        top: 6,
                        left: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 3),
                          decoration: BoxDecoration(
                            color: WerColors.gold,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            '✓ Official',
                            style: TextStyle(
                              color: Colors.black,
                              fontSize: 8,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    if (_joined)
                      Positioned(
                        top: 6,
                        right: 6,
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            color: WerColors.gold,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              name,
              style: TextStyle(
                color: isDark ? Colors.white : Colors.black87,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              '${_formatCount(memberCount)} members${genre.isNotEmpty ? ' · $genre' : ''}',
              style: TextStyle(
                color: isDark ? WerColors.darkTextSub : Colors.black45,
                fontSize: 10,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  String _formatCount(int count) {
    if (count >= 1000) return '${(count / 1000).toStringAsFixed(1)}k';
    return '$count';
  }
}

// ─────────────────────────────────────────────────────────────
//  EVENTS SECTION
// ─────────────────────────────────────────────────────────────
class _EventsSection extends StatelessWidget {
  final bool isDark;
  const _EventsSection({required this.isDark});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Events',
                    style: GoogleFonts.manrope(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: isDark ? Colors.white : Colors.black87,
                    ),
                  ),
                  Text(
                    'Live shows & concerts',
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark ? WerColors.darkTextSub : Colors.black45,
                    ),
                  ),
                ],
              ),
              GestureDetector(
                onTap: () {},
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: WerColors.gold.withOpacity(0.5)),
                  ),
                  child: const Text(
                    'See More',
                    style: TextStyle(
                      color: WerColors.gold,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 140,
          child: StreamBuilder<List<Map<String, dynamic>>>(
            stream: EventService.streamEvents(),
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const Center(
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: WerColors.gold),
                );
              }
              final events = (snap.data ?? []).take(4).toList();
              if (events.isEmpty) {
                return Center(
                  child: Text(
                    'No events right now',
                    style: TextStyle(
                      color: isDark ? WerColors.darkTextSub : Colors.black45,
                      fontSize: 13,
                    ),
                  ),
                );
              }
              return ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                itemCount: events.length,
                itemBuilder: (_, i) => _EventHorizontalCard(
                  event: events[i],
                  isDark: isDark,
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  EVENT HORIZONTAL CARD
// ─────────────────────────────────────────────────────────────
class _EventHorizontalCard extends StatefulWidget {
  final Map<String, dynamic> event;
  final bool isDark;
  const _EventHorizontalCard({required this.event, required this.isDark});

  @override
  State<_EventHorizontalCard> createState() => _EventHorizontalCardState();
}

class _EventHorizontalCardState extends State<_EventHorizontalCard> {
  bool _isGoing = false;

  @override
  void initState() {
    super.initState();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final attendees = List<String>.from(widget.event['attendees'] ?? []);
    _isGoing = uid != null && attendees.contains(uid);
  }

  Future<void> _toggleRsvp() async {
    final eventId = widget.event['id'] as int;
    if (_isGoing) {
      await EventService.cancelRsvp(eventId);
    } else {
      await EventService.rsvp(eventId);
    }
    setState(() => _isGoing = !_isGoing);
  }

  String _formatDate(dynamic date) {
    try {
      if (date is String) {
        final d = DateTime.parse(date).toLocal();
        const months = [
          'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
          'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
        ];
        return '${d.day} ${months[d.month - 1]}';
      }
      return '';
    } catch (_) {
      return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.event;
    final isDark = widget.isDark;
    final posterUrl = e['poster_url'] as String?;

    return Container(
      width: 220,
      margin: const EdgeInsets.only(right: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: isDark
            ? Colors.white.withOpacity(0.06)
            : Colors.white.withOpacity(0.8),
        border:
            Border.all(color: Colors.white.withOpacity(isDark ? 0.08 : 0.5)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
          child: Row(
            children: [
              Container(
                width: 80,
                height: double.infinity,
                color: WerColors.purple.withOpacity(0.3),
                child: posterUrl != null
                    ? CachedNetworkImage(imageUrl: posterUrl, fit: BoxFit.cover)
                    : const Center(
                        child: Text('🎤', style: TextStyle(fontSize: 28))),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        e['title'] ?? 'Event',
                        style: TextStyle(
                          color: isDark ? Colors.white : Colors.black87,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      if (e['date'] != null)
                        Text(
                          _formatDate(e['date']),
                          style: const TextStyle(
                            color: WerColors.gold,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      if (e['location'] != null)
                        Text(
                          e['location'],
                          style: TextStyle(
                            color: isDark
                                ? WerColors.darkTextSub
                                : Colors.black45,
                            fontSize: 10,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      const SizedBox(height: 6),
                      GestureDetector(
                        onTap: _toggleRsvp,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            gradient: _isGoing
                                ? const LinearGradient(colors: [
                                    WerColors.goldLight,
                                    WerColors.gold,
                                  ])
                                : null,
                            borderRadius: BorderRadius.circular(10),
                            border: _isGoing
                                ? null
                                : Border.all(
                                    color: WerColors.gold.withOpacity(0.5)),
                          ),
                          child: Text(
                            _isGoing ? '✓ Going' : 'RSVP',
                            style: TextStyle(
                              color: _isGoing ? Colors.black : WerColors.gold,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  AVATAR WITH LAST SEEN STATUS DOT
// ─────────────────────────────────────────────────────────────
class _AvatarWithStatus extends StatelessWidget {
  final String? photoUrl;
  final String displayName;
  final String? lastSeen;
  final bool isOnline;
  final double radius;

  const _AvatarWithStatus({
    required this.photoUrl,
    required this.displayName,
    required this.lastSeen,
    required this.isOnline,
    this.radius = 26,
  });

  bool get _isRecentlyActive {
    if (lastSeen == null) return false;
    try {
      final last = DateTime.parse(lastSeen!).toLocal();
      return DateTime.now().difference(last).inMinutes < 5;
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final showGreen = isOnline || _isRecentlyActive;
    return Stack(
      children: [
        CircleAvatar(
          radius: radius,
          backgroundColor: WerColors.purple.withOpacity(0.3),
          backgroundImage:
              photoUrl != null ? CachedNetworkImageProvider(photoUrl!) : null,
          child: photoUrl == null
              ? Text(
                  displayName[0].toUpperCase(),
                  style: TextStyle(
                    color: WerColors.gold,
                    fontWeight: FontWeight.bold,
                    fontSize: radius * 0.7,
                  ),
                )
              : null,
        ),
        Positioned(
          bottom: 0,
          right: 0,
          child: Container(
            width: radius * 0.55,
            height: radius * 0.55,
            decoration: BoxDecoration(
              color: showGreen
                  ? const Color(0xFF4CAF50)
                  : Colors.grey.withOpacity(0.6),
              shape: BoxShape.circle,
              border: Border.all(
                color: const Color(0xFF0D0118),
                width: 1.5,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  CHAT TAB — search, compose button, last_seen status
// ─────────────────────────────────────────────────────────────
class _ChatTab extends StatefulWidget {
  final bool isDark;
  const _ChatTab({required this.isDark});

  @override
  State<_ChatTab> createState() => _ChatTabState();
}

class _ChatTabState extends State<_ChatTab> {
  final _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _searchResults = [];
  bool _searching = false;
  bool _searchLoading = false;

  Future<void> _searchUsers(String query) async {
    if (query.trim().isEmpty) {
      setState(() {
        _searchResults = [];
        _searching = false;
      });
      return;
    }
    setState(() {
      _searching = true;
      _searchLoading = true;
    });
    final results = await UserService.searchUsers(query.trim());
    setState(() {
      _searchResults = results;
      _searchLoading = false;
    });
  }

  void _startDm(BuildContext context, Map<String, dynamic> user) async {
    final conversationId =
        await DmService.getOrCreateConversation(user['id'] as String);
    if (!context.mounted || conversationId == null) return;
    _searchCtrl.clear();
    setState(() {
      _searchResults = [];
      _searching = false;
    });
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DmChatScreen(
          conversationId: conversationId,
          otherUser: user,
        ),
      ),
    );
  }

  void _openCompose(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _NewMessageSheet(
        isDark: widget.isDark,
        onUserSelected: (user) => _startDm(context, user),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;

    return Column(
      children: [
        // ── Search bar + Compose button ──────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(
            children: [
              Expanded(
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
                          color:
                              Colors.white.withOpacity(isDark ? 0.12 : 0.5),
                        ),
                      ),
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: _searchUsers,
                        style: TextStyle(
                          color: isDark ? Colors.white : Colors.black87,
                          fontSize: 14,
                        ),
                        decoration: InputDecoration(
                          hintText: 'Search people...',
                          hintStyle: TextStyle(
                            color: isDark ? Colors.white38 : Colors.black38,
                            fontSize: 14,
                          ),
                          prefixIcon: const Icon(Icons.search,
                              color: WerColors.gold, size: 20),
                          suffixIcon: _searching
                              ? GestureDetector(
                                  onTap: () {
                                    _searchCtrl.clear();
                                    setState(() {
                                      _searchResults = [];
                                      _searching = false;
                                    });
                                  },
                                  child: const Icon(Icons.close,
                                      color: WerColors.gold, size: 18),
                                )
                              : null,
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 12),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              GestureDetector(
                onTap: () => _openCompose(context),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [WerColors.goldLight, WerColors.gold],
                        ),
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: [
                          BoxShadow(color: WerColors.goldGlow, blurRadius: 8),
                        ],
                      ),
                      child: const Icon(Icons.edit_outlined,
                          color: Colors.black, size: 20),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),

        // ── Search results ───────────────────────────────────
        if (_searching) ...[
          if (_searchLoading)
            const Padding(
              padding: EdgeInsets.all(16),
              child: CircularProgressIndicator(
                  strokeWidth: 2, color: WerColors.gold),
            )
          else if (_searchResults.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'No users found',
                style: TextStyle(
                  color: isDark ? WerColors.darkTextSub : Colors.black45,
                  fontSize: 13,
                ),
              ),
            )
          else
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                itemCount: _searchResults.length,
                itemBuilder: (_, i) {
                  final user = _searchResults[i];
                  final photoUrl = user['photo_url'] as String?;
                  final displayName =
                      user['display_name'] as String? ?? 'User';
                  final isArtist = user['is_artist'] == true;
                  final lastSeen = user['last_seen'] as String?;
                  return GestureDetector(
                    onTap: () => _startDm(context, user),
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isDark
                            ? Colors.white.withOpacity(0.05)
                            : Colors.white.withOpacity(0.85),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color:
                              Colors.white.withOpacity(isDark ? 0.08 : 0.4),
                        ),
                      ),
                      child: Row(
                        children: [
                          _AvatarWithStatus(
                            photoUrl: photoUrl,
                            displayName: displayName,
                            lastSeen: lastSeen,
                            isOnline: user['online'] == true,
                            radius: 22,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  displayName,
                                  style: TextStyle(
                                    color: isDark
                                        ? Colors.white
                                        : Colors.black87,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 14,
                                  ),
                                ),
                                Text(
                                  isArtist ? '🎵 Artist' : '🎧 Listener',
                                  style: TextStyle(
                                    color: isDark
                                        ? WerColors.darkTextSub
                                        : Colors.black45,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                  color: WerColors.gold.withOpacity(0.5)),
                            ),
                            child: const Text(
                              'Message',
                              style: TextStyle(
                                color: WerColors.gold,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
        ] else ...[
          Expanded(
            child: StreamBuilder<List<Map<String, dynamic>>>(
              stream: DmService.streamConversations(),
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator(color: WerColors.gold),
                  );
                }
                final conversations = snap.data ?? [];
                if (conversations.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text('💬', style: TextStyle(fontSize: 56)),
                        const SizedBox(height: 12),
                        Text(
                          'No conversations yet',
                          style: TextStyle(
                            color: isDark ? Colors.white70 : Colors.black54,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          'Search above to start chatting',
                          style: TextStyle(
                            color: isDark
                                ? WerColors.darkTextSub
                                : Colors.black38,
                          ),
                        ),
                        const SizedBox(height: 20),
                        GestureDetector(
                          onTap: () => _openCompose(context),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 24, vertical: 12),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [WerColors.goldLight, WerColors.gold],
                              ),
                              borderRadius: BorderRadius.circular(20),
                              boxShadow: [
                                BoxShadow(
                                    color: WerColors.goldGlow, blurRadius: 12),
                              ],
                            ),
                            child: const Text(
                              '✏️  New Message',
                              style: TextStyle(
                                color: Colors.black,
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }
                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 160),
                  itemCount: conversations.length,
                  itemBuilder: (_, i) => _ConversationTile(
                    conversation: conversations[i],
                    isDark: isDark,
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  CONVERSATION TILE
// ─────────────────────────────────────────────────────────────
class _ConversationTile extends StatelessWidget {
  final Map<String, dynamic> conversation;
  final bool isDark;
  const _ConversationTile({
    required this.conversation,
    required this.isDark,
  });

  String _lastSeenLabel(String? lastSeen) {
    if (lastSeen == null) return '';
    try {
      final last = DateTime.parse(lastSeen).toLocal();
      final diff = DateTime.now().difference(last);
      if (diff.inMinutes < 1) return 'Just now';
      if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
      if (diff.inHours < 24) return '${diff.inHours}h ago';
      return '${diff.inDays}d ago';
    } catch (_) {
      return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = conversation;
    final otherUser = c['other_user'] as Map<String, dynamic>? ?? {};
    final displayName = otherUser['display_name'] as String? ?? 'User';
    final photoUrl = otherUser['photo_url'] as String?;
    final lastSeen = otherUser['last_seen'] as String?;
    final isOnline = otherUser['online'] == true;
    final lastMessage = c['last_message'] as String? ?? '';
    final lastMessageType = c['last_message_type'] as String? ?? 'text';
    final updatedAt = c['updated_at'] as String?;
    final unreadCount = c['unread_count'] as int? ?? 0;
    final isVoiceNote = lastMessageType == 'voice';

    return GestureDetector(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => DmChatScreen(
              conversationId: c['id'] as String,
              otherUser: otherUser,
            ),
          ),
        );
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isDark
              ? Colors.white.withOpacity(0.05)
              : Colors.white.withOpacity(0.85),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: Colors.white.withOpacity(isDark ? 0.08 : 0.4),
          ),
        ),
        child: Row(
          children: [
            _AvatarWithStatus(
              photoUrl: photoUrl,
              displayName: displayName,
              lastSeen: lastSeen,
              isOnline: isOnline,
              radius: 26,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          displayName,
                          style: TextStyle(
                            color: isDark ? Colors.white : Colors.black87,
                            fontWeight: unreadCount > 0
                                ? FontWeight.bold
                                : FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                      ),
                      if (updatedAt != null)
                        Text(
                          timeago.format(
                            DateTime.parse(updatedAt).toLocal(),
                            allowFromNow: true,
                          ),
                          style: TextStyle(
                            color: isDark
                                ? WerColors.darkTextSub
                                : Colors.black38,
                            fontSize: 10,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      if (isVoiceNote)
                        const Icon(Icons.mic, color: WerColors.gold, size: 13),
                      if (isVoiceNote) const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          isVoiceNote
                              ? 'Voice note · ${c['voice_duration'] ?? '0:00'}'
                              : lastMessage.isEmpty
                                  ? 'Say hello 👋'
                                  : lastMessage,
                          style: TextStyle(
                            color: isDark
                                ? WerColors.darkTextSub
                                : Colors.black45,
                            fontSize: 12,
                            fontWeight: unreadCount > 0
                                ? FontWeight.w500
                                : FontWeight.normal,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  if (lastSeen != null && _lastSeenLabel(lastSeen).isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        'Active ${_lastSeenLabel(lastSeen)}',
                        style: TextStyle(
                          color: isDark ? Colors.white24 : Colors.black26,
                          fontSize: 10,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (unreadCount > 0)
              Container(
                margin: const EdgeInsets.only(left: 8),
                width: 20,
                height: 20,
                decoration: const BoxDecoration(
                  color: WerColors.gold,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Text(
                    unreadCount > 9 ? '9+' : '$unreadCount',
                    style: const TextStyle(
                      color: Colors.black,
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  NEW MESSAGE SHEET
// ─────────────────────────────────────────────────────────────
class _NewMessageSheet extends StatefulWidget {
  final bool isDark;
  final Function(Map<String, dynamic> user) onUserSelected;
  const _NewMessageSheet({
    required this.isDark,
    required this.onUserSelected,
  });

  @override
  State<_NewMessageSheet> createState() => _NewMessageSheetState();
}

class _NewMessageSheetState extends State<_NewMessageSheet> {
  final _ctrl = TextEditingController();
  List<Map<String, dynamic>> _results = [];
  bool _loading = false;
  bool _searched = false;

  Future<void> _search(String query) async {
    if (query.trim().isEmpty) {
      setState(() {
        _results = [];
        _searched = false;
      });
      return;
    }
    setState(() => _loading = true);
    final res = await UserService.searchUsers(query.trim());
    setState(() {
      _results = res;
      _loading = false;
      _searched = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    return Container(
      height: MediaQuery.of(context).size.height * 0.75,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1A0A2E) : Colors.white,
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
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
            child: Row(
              children: [
                Text(
                  'New Message',
                  style: GoogleFonts.manrope(
                    fontWeight: FontWeight.w700,
                    fontSize: 18,
                    color: WerColors.gold,
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: const Icon(Icons.close, color: Colors.grey),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _ctrl,
              autofocus: true,
              onChanged: _search,
              style:
                  TextStyle(color: isDark ? Colors.white : Colors.black87),
              decoration: InputDecoration(
                hintText: 'Search by name...',
                hintStyle: TextStyle(
                    color: isDark ? Colors.white38 : Colors.black38),
                prefixIcon:
                    const Icon(Icons.search, color: WerColors.gold, size: 20),
                filled: true,
                fillColor: isDark
                    ? Colors.white.withOpacity(0.06)
                    : Colors.black.withOpacity(0.04),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: 12),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: _loading
                ? const Center(
                    child:
                        CircularProgressIndicator(color: WerColors.gold))
                : _results.isEmpty && _searched
                    ? Center(
                        child: Text(
                          'No users found',
                          style: TextStyle(
                            color: isDark
                                ? WerColors.darkTextSub
                                : Colors.black45,
                          ),
                        ),
                      )
                    : _results.isEmpty
                        ? Center(
                            child: Text(
                              'Type a name to search',
                              style: TextStyle(
                                color: isDark
                                    ? WerColors.darkTextSub
                                    : Colors.black45,
                              ),
                            ),
                          )
                        : ListView.builder(
                            padding:
                                const EdgeInsets.symmetric(horizontal: 16),
                            itemCount: _results.length,
                            itemBuilder: (_, i) {
                              final user = _results[i];
                              final photoUrl = user['photo_url'] as String?;
                              final displayName =
                                  user['display_name'] as String? ?? 'User';
                              final lastSeen = user['last_seen'] as String?;
                              final isArtist = user['is_artist'] == true;
                              return GestureDetector(
                                onTap: () {
                                  Navigator.pop(context);
                                  widget.onUserSelected(user);
                                },
                                child: Container(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? Colors.white.withOpacity(0.05)
                                        : Colors.black.withOpacity(0.03),
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Row(
                                    children: [
                                      _AvatarWithStatus(
                                        photoUrl: photoUrl,
                                        displayName: displayName,
                                        lastSeen: lastSeen,
                                        isOnline: user['online'] == true,
                                        radius: 22,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              displayName,
                                              style: TextStyle(
                                                color: isDark
                                                    ? Colors.white
                                                    : Colors.black87,
                                                fontWeight: FontWeight.w600,
                                                fontSize: 14,
                                              ),
                                            ),
                                            Text(
                                              isArtist
                                                  ? '🎵 Artist'
                                                  : '🎧 Listener',
                                              style: TextStyle(
                                                color: isDark
                                                    ? WerColors.darkTextSub
                                                    : Colors.black45,
                                                fontSize: 11,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const Icon(Icons.arrow_forward_ios,
                                          color: WerColors.gold, size: 14),
                                    ],
                                  ),
                                ),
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
//  ECHO DETAIL SCREEN — with admin controls
// ─────────────────────────────────────────────────────────────
class EchoDetailScreen extends StatefulWidget {
  final Map<String, dynamic> echo;
  const EchoDetailScreen({super.key, required this.echo});

  @override
  State<EchoDetailScreen> createState() => _EchoDetailScreenState();
}

class _EchoDetailScreenState extends State<EchoDetailScreen>
    with SingleTickerProviderStateMixin {
  bool _isMember = false;
  EchoRole _myRole = EchoRole.member;
  late TabController _tabCtrl;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
    _loadMyRole();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadMyRole() async {
    final echoId = widget.echo['id'] as int;
    final isMember = await EchoService.isMember(echoId);
    final role = await EchoService.getMyRole(echoId);
    if (mounted) {
      setState(() {
        _isMember = isMember;
        _myRole = _parseRole(role);
      });
    }
  }

  Future<void> _toggleMembership() async {
    final echoId = widget.echo['id'] as int;
    if (_isMember) {
      await EchoService.leaveEcho(echoId);
    } else {
      await EchoService.joinEcho(echoId);
    }
    setState(() => _isMember = !_isMember);
  }

  bool get _isAdmin =>
      _myRole == EchoRole.owner || _myRole == EchoRole.moderator;
  bool get _isOwner => _myRole == EchoRole.owner;

  void _showAdminMenu(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => _EchoAdminSheet(
        echo: widget.echo,
        isDark: isDark,
        isOwner: _isOwner,
        onDeleted: () => Navigator.pop(context),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final e = widget.echo;
    final coverUrl = e['cover_url'] as String?;
    final name = e['name'] as String? ?? 'Echo';
    final memberCount = e['member_count'] as int? ?? 0;
    final echoId = e['id'] as int;
    final isVerified = e['is_verified'] == true;

    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF0D0118) : const Color(0xFFF5F0FF),
      body: CustomScrollView(
        slivers: [
          // ── App Bar ───────────────────────────────────────
          SliverAppBar(
            expandedHeight: 240,
            pinned: true,
            backgroundColor:
                isDark ? const Color(0xFF0D0118) : const Color(0xFFF5F0FF),
            leading: GestureDetector(
              onTap: () => Navigator.pop(context),
              child: Container(
                margin: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.4),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.arrow_back, color: Colors.white),
              ),
            ),
            actions: [
              if (_isAdmin)
                GestureDetector(
                  onTap: () => _showAdminMenu(context),
                  child: Container(
                    margin: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: WerColors.gold.withOpacity(0.2),
                      shape: BoxShape.circle,
                      border: Border.all(color: WerColors.gold.withOpacity(0.5)),
                    ),
                    padding: const EdgeInsets.all(8),
                    child:
                        const Icon(Icons.admin_panel_settings, color: WerColors.gold, size: 20),
                  ),
                ),
            ],
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  coverUrl != null
                      ? CachedNetworkImage(imageUrl: coverUrl, fit: BoxFit.cover)
                      : Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [WerColors.purple, const Color(0xFF0D0118)],
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                            ),
                          ),
                          child: const Center(
                            child: Icon(Icons.graphic_eq,
                                color: WerColors.gold, size: 64),
                          ),
                        ),
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.black.withOpacity(0.85),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 16,
                    left: 20,
                    right: 20,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Role badge
                        if (_isMember)
                          Container(
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 3),
                            decoration: BoxDecoration(
                              color: _myRole.color.withOpacity(0.2),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                  color: _myRole.color.withOpacity(0.5)),
                            ),
                            child: Text(
                              _myRole.label,
                              style: TextStyle(
                                color: _myRole.color,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        name,
                                        style: GoogleFonts.manrope(
                                          fontSize: 22,
                                          fontWeight: FontWeight.w800,
                                          color: Colors.white,
                                        ),
                                      ),
                                      if (isVerified) ...[
                                        const SizedBox(width: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: WerColors.gold,
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: const Text(
                                            '✓',
                                            style: TextStyle(
                                              color: Colors.black,
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  Text(
                                    '${_formatCount(memberCount)} members',
                                    style: const TextStyle(
                                        color: Colors.white70, fontSize: 13),
                                  ),
                                ],
                              ),
                            ),
                            GestureDetector(
                              onTap: _toggleMembership,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 20, vertical: 10),
                                decoration: BoxDecoration(
                                  gradient: _isMember
                                      ? null
                                      : const LinearGradient(colors: [
                                          WerColors.goldLight,
                                          WerColors.gold,
                                        ]),
                                  color: _isMember
                                      ? Colors.white.withOpacity(0.15)
                                      : null,
                                  borderRadius: BorderRadius.circular(20),
                                  border: _isMember
                                      ? Border.all(
                                          color: Colors.white.withOpacity(0.4))
                                      : null,
                                ),
                                child: Text(
                                  _isMember ? '✓ Joined' : 'Join Echo',
                                  style: TextStyle(
                                    color: _isMember
                                        ? Colors.white
                                        : Colors.black,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          // ── Tabs (Posts / Members) ────────────────────────
          SliverPersistentHeader(
            pinned: true,
            delegate: _StickyTabBarDelegate(
              TabBar(
                controller: _tabCtrl,
                tabs: const [
                  Tab(text: '📢 Posts'),
                  Tab(text: '👥 Members'),
                ],
                labelColor: WerColors.gold,
                unselectedLabelColor: Colors.white38,
                indicatorColor: WerColors.gold,
                indicatorSize: TabBarIndicatorSize.label,
                dividerColor: Colors.transparent,
              ),
              isDark: isDark,
            ),
          ),

          SliverFillRemaining(
            child: TabBarView(
              controller: _tabCtrl,
              children: [
                // Posts tab
                _EchoPostsTab(
                  echoId: echoId,
                  isDark: isDark,
                  isAdmin: _isAdmin,
                ),
                // Members tab
                _EchoMembersTab(
                  echoId: echoId,
                  isDark: isDark,
                  isAdmin: _isAdmin,
                  isOwner: _isOwner,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _formatCount(int count) {
    if (count >= 1000) return '${(count / 1000).toStringAsFixed(1)}k';
    return '$count';
  }
}

// ─────────────────────────────────────────────────────────────
//  STICKY TAB BAR DELEGATE
// ─────────────────────────────────────────────────────────────
class _StickyTabBarDelegate extends SliverPersistentHeaderDelegate {
  final TabBar tabBar;
  final bool isDark;
  const _StickyTabBarDelegate(this.tabBar, {required this.isDark});

  @override
  double get minExtent => tabBar.preferredSize.height + 1;
  @override
  double get maxExtent => tabBar.preferredSize.height + 1;

  @override
  Widget build(
      BuildContext context, double shrinkOffset, bool overlapsContent) {
    return Container(
      color: isDark ? const Color(0xFF0D0118) : const Color(0xFFF5F0FF),
      child: tabBar,
    );
  }

  @override
  bool shouldRebuild(_StickyTabBarDelegate oldDelegate) => false;
}

// ─────────────────────────────────────────────────────────────
//  ECHO POSTS TAB
// ─────────────────────────────────────────────────────────────
class _EchoPostsTab extends StatelessWidget {
  final int echoId;
  final bool isDark;
  final bool isAdmin;
  const _EchoPostsTab({
    required this.echoId,
    required this.isDark,
    required this.isAdmin,
  });

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: EchoService.streamEchoPosts(echoId),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(color: WerColors.gold),
          );
        }
        final posts = snap.data ?? [];
        if (posts.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text('🎵', style: TextStyle(fontSize: 48)),
                const SizedBox(height: 12),
                Text(
                  'No posts yet',
                  style: TextStyle(
                    color: isDark ? Colors.white70 : Colors.black54,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  'Artist updates will appear here',
                  style: TextStyle(
                    color: isDark ? WerColors.darkTextSub : Colors.black38,
                  ),
                ),
              ],
            ),
          );
        }
        // Pinned posts first
        final pinned = posts.where((p) => p['is_pinned'] == true).toList();
        final rest = posts.where((p) => p['is_pinned'] != true).toList();
        final sorted = [...pinned, ...rest];

        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 160),
          itemCount: sorted.length,
          itemBuilder: (_, i) => _EchoPostCard(
            post: sorted[i],
            isDark: isDark,
            isAdmin: isAdmin,
            echoId: echoId,
          ),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  ECHO MEMBERS TAB
// ─────────────────────────────────────────────────────────────
class _EchoMembersTab extends StatelessWidget {
  final int echoId;
  final bool isDark;
  final bool isAdmin;
  final bool isOwner;
  const _EchoMembersTab({
    required this.echoId,
    required this.isDark,
    required this.isAdmin,
    required this.isOwner,
  });

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: EchoService.streamEchoMembers(echoId),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(color: WerColors.gold),
          );
        }
        final members = snap.data ?? [];
        if (members.isEmpty) {
          return Center(
            child: Text(
              'No members yet',
              style: TextStyle(
                color: isDark ? WerColors.darkTextSub : Colors.black45,
              ),
            ),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 160),
          itemCount: members.length,
          itemBuilder: (_, i) => _EchoMemberTile(
            member: members[i],
            isDark: isDark,
            isAdmin: isAdmin,
            isOwner: isOwner,
            echoId: echoId,
          ),
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  ECHO MEMBER TILE — with admin actions
// ─────────────────────────────────────────────────────────────
class _EchoMemberTile extends StatelessWidget {
  final Map<String, dynamic> member;
  final bool isDark;
  final bool isAdmin;
  final bool isOwner;
  final int echoId;

  const _EchoMemberTile({
    required this.member,
    required this.isDark,
    required this.isAdmin,
    required this.isOwner,
    required this.echoId,
  });

  void _showMemberActions(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final memberId = member['user_id'] as String?;
    final memberRole = _parseRole(member['role'] as String?);
    // Don't show actions on yourself or on owners (if you're only a mod)
    if (memberId == uid) return;
    if (memberRole == EchoRole.owner && !isOwner) return;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => _MemberActionsSheet(
        member: member,
        isDark: isDark,
        isOwner: isOwner,
        echoId: echoId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = member['users'] as Map<String, dynamic>? ?? {};
    final displayName = user['display_name'] as String? ?? 'User';
    final photoUrl = user['photo_url'] as String?;
    final role = _parseRole(member['role'] as String?);
    final isMuted = member['is_muted'] == true;
    final joinedAt = member['joined_at'] as String?;

    return GestureDetector(
      onLongPress: isAdmin ? () => _showMemberActions(context) : null,
      onTap: isAdmin ? () => _showMemberActions(context) : null,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isDark
              ? Colors.white.withOpacity(0.05)
              : Colors.white.withOpacity(0.85),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: role == EchoRole.owner
                ? WerColors.gold.withOpacity(0.3)
                : Colors.white.withOpacity(isDark ? 0.08 : 0.4),
          ),
        ),
        child: Row(
          children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: WerColors.purple.withOpacity(0.3),
              backgroundImage: photoUrl != null
                  ? CachedNetworkImageProvider(photoUrl)
                  : null,
              child: photoUrl == null
                  ? Text(
                      displayName[0].toUpperCase(),
                      style: const TextStyle(color: WerColors.gold),
                    )
                  : null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    displayName,
                    style: TextStyle(
                      color: isDark ? Colors.white : Colors.black87,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                  if (joinedAt != null)
                    Text(
                      'Joined ${timeago.format(DateTime.parse(joinedAt).toLocal())}',
                      style: TextStyle(
                        color: isDark ? WerColors.darkTextSub : Colors.black45,
                        fontSize: 10,
                      ),
                    ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: role.color.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: role.color.withOpacity(0.3)),
                  ),
                  child: Text(
                    role.label,
                    style: TextStyle(
                      color: role.color,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (isMuted)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '🔇 Muted',
                      style: TextStyle(
                        color: isDark ? Colors.white38 : Colors.black38,
                        fontSize: 10,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  MEMBER ACTIONS SHEET
// ─────────────────────────────────────────────────────────────
class _MemberActionsSheet extends StatelessWidget {
  final Map<String, dynamic> member;
  final bool isDark;
  final bool isOwner;
  final int echoId;

  const _MemberActionsSheet({
    required this.member,
    required this.isDark,
    required this.isOwner,
    required this.echoId,
  });

  @override
  Widget build(BuildContext context) {
    final user = member['users'] as Map<String, dynamic>? ?? {};
    final displayName = user['display_name'] as String? ?? 'User';
    final memberId = member['user_id'] as String? ?? '';
    final isMuted = member['is_muted'] == true;
    final role = _parseRole(member['role'] as String?);

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1A0A2E) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            displayName,
            style: GoogleFonts.manrope(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: WerColors.gold,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            role.label,
            style: TextStyle(
              color: isDark ? WerColors.darkTextSub : Colors.black45,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 20),

          // Mute / Unmute
          _AdminActionTile(
            icon: isMuted ? Icons.volume_up : Icons.volume_off,
            label: isMuted ? 'Unmute Member' : 'Mute Member',
            color: const Color(0xFF7B6FE8),
            isDark: isDark,
            onTap: () async {
              Navigator.pop(context);
              await EchoService.setMuteMember(echoId, memberId, !isMuted);
            },
          ),

          // Promote to Moderator (owner only, if current member)
          if (isOwner && role == EchoRole.member)
            _AdminActionTile(
              icon: Icons.shield_outlined,
              label: 'Make Moderator',
              color: const Color(0xFF7B6FE8),
              isDark: isDark,
              onTap: () async {
                Navigator.pop(context);
                await EchoService.setMemberRole(echoId, memberId, 'moderator');
              },
            ),

          // Demote moderator (owner only)
          if (isOwner && role == EchoRole.moderator)
            _AdminActionTile(
              icon: Icons.shield,
              label: 'Remove Moderator',
              color: Colors.orange,
              isDark: isDark,
              onTap: () async {
                Navigator.pop(context);
                await EchoService.setMemberRole(echoId, memberId, 'member');
              },
            ),

          // Transfer ownership (owner only)
          if (isOwner)
            _AdminActionTile(
              icon: Icons.swap_horiz,
              label: 'Transfer Ownership',
              color: WerColors.gold,
              isDark: isDark,
              onTap: () async {
                Navigator.pop(context);
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (_) => _ConfirmDialog(
                    title: 'Transfer Ownership',
                    message:
                        'Make $displayName the new owner? You\'ll become a moderator.',
                    confirmLabel: 'Transfer',
                    isDark: isDark,
                  ),
                );
                if (confirm == true) {
                  await EchoService.transferOwnership(echoId, memberId);
                }
              },
            ),

          // Remove from room
          _AdminActionTile(
            icon: Icons.person_remove_outlined,
            label: 'Remove from Room',
            color: Colors.redAccent,
            isDark: isDark,
            onTap: () async {
              Navigator.pop(context);
              final confirm = await showDialog<bool>(
                context: context,
                builder: (_) => _ConfirmDialog(
                  title: 'Remove Member',
                  message: 'Remove $displayName from this Echo room?',
                  confirmLabel: 'Remove',
                  isDark: isDark,
                ),
              );
              if (confirm == true) {
                await EchoService.removeMember(echoId, memberId);
              }
            },
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  ECHO ADMIN SHEET (room-level controls)
// ─────────────────────────────────────────────────────────────
class _EchoAdminSheet extends StatelessWidget {
  final Map<String, dynamic> echo;
  final bool isDark;
  final bool isOwner;
  final VoidCallback onDeleted;

  const _EchoAdminSheet({
    required this.echo,
    required this.isDark,
    required this.isOwner,
    required this.onDeleted,
  });

  @override
  Widget build(BuildContext context) {
    final echoId = echo['id'] as int;
    final name = echo['name'] as String? ?? 'Echo';

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1A0A2E) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Admin Controls',
            style: GoogleFonts.manrope(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: WerColors.gold,
            ),
          ),
          Text(
            name,
            style: TextStyle(
              color: isDark ? WerColors.darkTextSub : Colors.black45,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 20),

          // Edit room
          _AdminActionTile(
            icon: Icons.edit_outlined,
            label: 'Edit Room Details',
            color: WerColors.gold,
            isDark: isDark,
            onTap: () {
              Navigator.pop(context);
              showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                backgroundColor: Colors.transparent,
                builder: (_) =>
                    _EditEchoSheet(echo: echo, isDark: isDark),
              );
            },
          ),

          // Pin a post (nav to posts)
          _AdminActionTile(
            icon: Icons.push_pin_outlined,
            label: 'Manage Pinned Posts',
            color: const Color(0xFF7B6FE8),
            isDark: isDark,
            onTap: () {
              Navigator.pop(context);
              // Pin management happens inline via post long-press
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                      'Long-press any post in the Posts tab to pin/unpin it'),
                  backgroundColor: WerColors.gold,
                ),
              );
            },
          ),

          // Verify room (owner only — would need platform admin approval in production)
          if (isOwner)
            _AdminActionTile(
              icon: Icons.verified_outlined,
              label: 'Request Verified Badge',
              color: WerColors.gold,
              isDark: isDark,
              onTap: () {
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Verification request sent to WER team'),
                    backgroundColor: WerColors.gold,
                  ),
                );
              },
            ),

          // Delete room (owner only)
          if (isOwner)
            _AdminActionTile(
              icon: Icons.delete_outline,
              label: 'Delete Echo Room',
              color: Colors.redAccent,
              isDark: isDark,
              onTap: () async {
                Navigator.pop(context);
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (_) => _ConfirmDialog(
                    title: 'Delete Echo Room',
                    message:
                        'This will permanently delete "$name" and all its posts. This cannot be undone.',
                    confirmLabel: 'Delete',
                    isDark: isDark,
                    destructive: true,
                  ),
                );
                if (confirm == true) {
                  await EchoService.deleteEcho(echoId);
                  onDeleted();
                }
              },
            ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  EDIT ECHO SHEET
// ─────────────────────────────────────────────────────────────
class _EditEchoSheet extends StatefulWidget {
  final Map<String, dynamic> echo;
  final bool isDark;
  const _EditEchoSheet({required this.echo, required this.isDark});

  @override
  State<_EditEchoSheet> createState() => _EditEchoSheetState();
}

class _EditEchoSheetState extends State<_EditEchoSheet> {
  late TextEditingController _nameCtrl;
  late TextEditingController _descCtrl;
  final _tagCtrl = TextEditingController();
  late bool _isPublic;
  List<String> _tags = [];
  File? _pendingCover;
  File? _newCover;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.echo['name'] as String? ?? '');
    _descCtrl = TextEditingController(text: widget.echo['description'] as String? ?? '');
    _isPublic = widget.echo['is_public'] != false;
    // Pre-fill tags from existing genre string if any
    final existingGenre = widget.echo['genre'] as String? ?? '';
    if (existingGenre.isNotEmpty) _tags = [existingGenre];
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _tagCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickCover() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery, imageQuality: 85);
    if (picked == null) return;
    final compressed = await FlutterImageCompress.compressAndGetFile(
      picked.path,
      '${(await getTemporaryDirectory()).path}/echo_cover_edit_preview.jpg',
      quality: 80,
      minWidth: 800,
      minHeight: 800,
    );
    if (compressed != null && mounted) {
      setState(() => _pendingCover = File(compressed.path));
      _showCoverPreview();
    }
  }

  void _showCoverPreview() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _CoverPreviewSheet(
        image: _pendingCover!,
        onConfirm: () {
          setState(() {
            _newCover = _pendingCover;
            _pendingCover = null;
          });
          Navigator.pop(context);
        },
        onRetake: () {
          Navigator.pop(context);
          _pickCover();
        },
      ),
    );
  }

  void _addTag(String raw) {
    final tag = raw.trim().replaceAll('#', '').toLowerCase();
    if (tag.isEmpty || _tags.contains(tag) || _tags.length >= 6) return;
    setState(() => _tags.add(tag));
    _tagCtrl.clear();
  }

  void _removeTag(String tag) => setState(() => _tags.remove(tag));

  Future<void> _save() async {
    setState(() => _loading = true);
    try {
      await EchoService.updateEcho(
        echoId:       widget.echo['id'] as int,
        name:         _nameCtrl.text.trim(),
        description:  _descCtrl.text.trim().isEmpty ? null : _descCtrl.text.trim(),
        genre:        _tags.isNotEmpty ? _tags.first : '',
        isPublic:     _isPublic,
        newCoverImage: _newCover,
      );
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Room updated'),
            backgroundColor: const Color(0xFF1A0A2E),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final existingCover = widget.echo['cover_url'] as String?;

    return Container(
      height: MediaQuery.of(context).size.height * 0.85,
      decoration: const BoxDecoration(
        color: Color(0xFF0A0116),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          // Handle
          Container(
            margin: const EdgeInsets.only(top: 10),
            width: 36,
            height: 3,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.15),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
            child: Row(
              children: [
                Text(
                  'Edit Room',
                  style: GoogleFonts.manrope(
                    fontWeight: FontWeight.w700,
                    fontSize: 17,
                    color: Colors.white,
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.06),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.close, color: Colors.white54, size: 16),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Cover picker with preview
                  Center(
                    child: GestureDetector(
                      onTap: _pickCover,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        width: 110,
                        height: 110,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          color: Colors.white.withOpacity(0.04),
                          border: Border.all(
                            color: (_newCover != null || existingCover != null)
                                ? WerColors.gold.withOpacity(0.4)
                                : Colors.white.withOpacity(0.1),
                          ),
                          image: _newCover != null
                              ? DecorationImage(
                                  image: FileImage(_newCover!), fit: BoxFit.cover)
                              : existingCover != null
                                  ? DecorationImage(
                                      image: CachedNetworkImageProvider(existingCover),
                                      fit: BoxFit.cover)
                                  : null,
                        ),
                        child: (_newCover == null && existingCover == null)
                            ? Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.add_photo_alternate_outlined,
                                      color: Colors.white.withOpacity(0.3), size: 28),
                                  const SizedBox(height: 6),
                                  Text('Cover Art',
                                      style: TextStyle(
                                          color: Colors.white.withOpacity(0.25),
                                          fontSize: 11)),
                                ],
                              )
                            : Align(
                                alignment: Alignment.bottomRight,
                                child: Container(
                                  margin: const EdgeInsets.all(6),
                                  padding: const EdgeInsets.all(5),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withOpacity(0.7),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Icon(Icons.edit,
                                      color: WerColors.gold, size: 12),
                                ),
                              ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 28),

                  _MinimalLabel('Room Name'),
                  const SizedBox(height: 8),
                  _MinimalField(controller: _nameCtrl, hint: 'Room name'),

                  const SizedBox(height: 20),

                  _MinimalLabel('Description'),
                  const SizedBox(height: 8),
                  _MinimalField(
                      controller: _descCtrl,
                      hint: 'What\'s this room about?',
                      maxLines: 3),

                  const SizedBox(height: 20),

                  _MinimalLabel('Tags  (max 6)'),
                  const SizedBox(height: 8),
                  _MinimalField(
                    controller: _tagCtrl,
                    hint: '#afrobeats  #kampala',
                    onSubmitted: _addTag,
                    prefixText: '#',
                  ),
                  if (_tags.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _tags.map((tag) => GestureDetector(
                        onTap: () => _removeTag(tag),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 5),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.05),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                                color: Colors.white.withOpacity(0.12)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('#$tag',
                                  style: const TextStyle(
                                      color: Colors.white70, fontSize: 12)),
                              const SizedBox(width: 6),
                              Icon(Icons.close,
                                  size: 12,
                                  color: Colors.white.withOpacity(0.3)),
                            ],
                          ),
                        ),
                      )).toList(),
                    ),
                  ],

                  const SizedBox(height: 20),

                  // Public / Private
                  GestureDetector(
                    onTap: () => setState(() => _isPublic = !_isPublic),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 14),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.04),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.white.withOpacity(0.07)),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _isPublic ? Icons.public : Icons.lock_outline,
                            color: Colors.white54,
                            size: 18,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _isPublic ? 'Public' : 'Private',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                                Text(
                                  _isPublic ? 'Anyone can find & join' : 'Invite only',
                                  style: TextStyle(
                                    color: Colors.white.withOpacity(0.35),
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Switch(
                            value: _isPublic,
                            onChanged: (v) => setState(() => _isPublic = v),
                            activeColor: WerColors.gold,
                            activeTrackColor: WerColors.gold.withOpacity(0.25),
                            inactiveThumbColor: Colors.white24,
                            inactiveTrackColor: Colors.white.withOpacity(0.08),
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 32),

                  // Save button
                  SizedBox(
                    width: double.infinity,
                    child: GestureDetector(
                      onTap: _loading ? null : _save,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        decoration: BoxDecoration(
                          color: _loading
                              ? Colors.white.withOpacity(0.05)
                              : const Color(0xFF1A0A2E),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: _loading
                                ? Colors.white.withOpacity(0.08)
                                : WerColors.gold.withOpacity(0.4),
                          ),
                        ),
                        child: Center(
                          child: _loading
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 1.5, color: WerColors.gold),
                                )
                              : Text(
                                  'Save Changes',
                                  style: GoogleFonts.manrope(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: WerColors.gold,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                        ),
                      ),
                    ),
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
//  ECHO POST CARD — with admin actions (pin, delete)
// ─────────────────────────────────────────────────────────────
class _EchoPostCard extends StatelessWidget {
  final Map<String, dynamic> post;
  final bool isDark;
  final bool isAdmin;
  final int echoId;

  const _EchoPostCard({
    required this.post,
    required this.isDark,
    required this.isAdmin,
    required this.echoId,
  });

  void _showPostActions(BuildContext context) {
    final isPinned = post['is_pinned'] == true;
    final postId = post['id'] as int;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1A0A2E) : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _AdminActionTile(
              icon: isPinned ? Icons.push_pin : Icons.push_pin_outlined,
              label: isPinned ? 'Unpin Post' : 'Pin Post',
              color: WerColors.gold,
              isDark: isDark,
              onTap: () async {
                Navigator.pop(context);
                await EchoService.setPinPost(echoId, postId, !isPinned);
              },
            ),
            _AdminActionTile(
              icon: Icons.delete_outline,
              label: 'Delete Post',
              color: Colors.redAccent,
              isDark: isDark,
              onTap: () async {
                Navigator.pop(context);
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (_) => _ConfirmDialog(
                    title: 'Delete Post',
                    message: 'Remove this post from the Echo room?',
                    confirmLabel: 'Delete',
                    isDark: isDark,
                    destructive: true,
                  ),
                );
                if (confirm == true) {
                  await EchoService.deleteEchoPost(echoId, postId);
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = post;
    final displayName = p['users']?['display_name'] as String? ??
        p['display_name'] as String? ??
        'Artist';
    final photoUrl =
        p['users']?['photo_url'] as String? ?? p['photo_url'] as String?;
    final createdAt = p['created_at'] as String?;
    final imageUrl = p['image_url'] as String?;
    final text = p['text'] as String?;
    final isVoicePost = p['voice_url'] != null;
    final isPinned = p['is_pinned'] == true;

    return GestureDetector(
      onLongPress: isAdmin ? () => _showPostActions(context) : null,
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(
          color: isDark
              ? Colors.white.withOpacity(0.05)
              : Colors.white.withOpacity(0.85),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isPinned
                ? WerColors.gold.withOpacity(0.4)
                : Colors.white.withOpacity(isDark ? 0.08 : 0.5),
            width: isPinned ? 1.5 : 1,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Pinned indicator
                if (isPinned)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: WerColors.gold.withOpacity(0.1),
                      border: Border(
                        bottom: BorderSide(
                            color: WerColors.gold.withOpacity(0.2)),
                      ),
                    ),
                    child: Row(
                      children: const [
                        Icon(Icons.push_pin, color: WerColors.gold, size: 12),
                        SizedBox(width: 6),
                        Text(
                          'Pinned Post',
                          style: TextStyle(
                            color: WerColors.gold,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),

                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 20,
                        backgroundColor: WerColors.purple.withOpacity(0.3),
                        backgroundImage: photoUrl != null
                            ? CachedNetworkImageProvider(photoUrl)
                            : null,
                        child: photoUrl == null
                            ? Text(displayName[0].toUpperCase(),
                                style:
                                    const TextStyle(color: WerColors.gold))
                            : null,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  displayName,
                                  style: TextStyle(
                                    color: isDark
                                        ? Colors.white
                                        : Colors.black87,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: WerColors.gold.withOpacity(0.15),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                        color: WerColors.gold.withOpacity(0.3)),
                                  ),
                                  child: const Text(
                                    '🎵 Artist',
                                    style: TextStyle(
                                      color: WerColors.gold,
                                      fontSize: 9,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (createdAt != null)
                              Text(
                                timeago.format(
                                    DateTime.parse(createdAt).toLocal()),
                                style: TextStyle(
                                  color: isDark
                                      ? WerColors.darkTextSub
                                      : Colors.black45,
                                  fontSize: 11,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (isAdmin)
                        GestureDetector(
                          onTap: () => _showPostActions(context),
                          child: const Icon(Icons.more_vert,
                              color: Colors.white38, size: 18),
                        ),
                    ],
                  ),
                ),
                if (text != null && text.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                    child: Text(
                      text,
                      style: TextStyle(
                        color: isDark ? Colors.white : Colors.black87,
                        fontSize: 14,
                      ),
                    ),
                  ),
                if (imageUrl != null)
                  CachedNetworkImage(
                    imageUrl: imageUrl,
                    width: double.infinity,
                    height: 220,
                    fit: BoxFit.cover,
                  ),
                if (isVoicePost)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: WerColors.gold.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                            color: WerColors.gold.withOpacity(0.3)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.play_circle_fill,
                              color: WerColors.gold, size: 28),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Voice Note',
                                  style: TextStyle(
                                    color: WerColors.gold,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                  ),
                                ),
                                Text(
                                  p['voice_duration'] ?? '0:00',
                                  style: TextStyle(
                                    color: isDark
                                        ? WerColors.darkTextSub
                                        : Colors.black45,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(Icons.mic, color: WerColors.gold, size: 16),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  ADMIN ACTION TILE
// ─────────────────────────────────────────────────────────────
class _AdminActionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final bool isDark;
  final VoidCallback onTap;

  const _AdminActionTile({
    required this.icon,
    required this.label,
    required this.color,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: color.withOpacity(0.08),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withOpacity(0.2)),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(width: 14),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
            ),
            const Spacer(),
            Icon(Icons.arrow_forward_ios, color: color.withOpacity(0.5), size: 14),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  CONFIRM DIALOG
// ─────────────────────────────────────────────────────────────
class _ConfirmDialog extends StatelessWidget {
  final String title;
  final String message;
  final String confirmLabel;
  final bool isDark;
  final bool destructive;

  const _ConfirmDialog({
    required this.title,
    required this.message,
    required this.confirmLabel,
    required this.isDark,
    this.destructive = false,
  });

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: isDark ? const Color(0xFF1A0A2E) : Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        title,
        style: GoogleFonts.manrope(
          color: destructive ? Colors.redAccent : WerColors.gold,
          fontWeight: FontWeight.w700,
        ),
      ),
      content: Text(
        message,
        style: TextStyle(
          color: isDark ? Colors.white70 : Colors.black54,
          fontSize: 14,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(
            'Cancel',
            style: TextStyle(
              color: isDark ? Colors.white38 : Colors.black38,
            ),
          ),
        ),
        GestureDetector(
          onTap: () => Navigator.pop(context, true),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: destructive ? Colors.redAccent : WerColors.gold,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              confirmLabel,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  DM CHAT SCREEN — placeholder
// ─────────────────────────────────────────────────────────────
class DmChatScreen extends StatelessWidget {
  final String conversationId;
  final Map<String, dynamic> otherUser;
  const DmChatScreen({
    super.key,
    required this.conversationId,
    required this.otherUser,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final displayName = otherUser['display_name'] as String? ?? 'User';
    final photoUrl = otherUser['photo_url'] as String?;

    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF0D0118) : const Color(0xFFF5F0FF),
      appBar: AppBar(
        backgroundColor:
            isDark ? const Color(0xFF0D0118) : const Color(0xFFF5F0FF),
        elevation: 0,
        leading: GestureDetector(
          onTap: () => Navigator.pop(context),
          child: const Icon(Icons.arrow_back, color: WerColors.gold),
        ),
        title: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: WerColors.purple.withOpacity(0.3),
              backgroundImage: photoUrl != null
                  ? CachedNetworkImageProvider(photoUrl)
                  : null,
              child: photoUrl == null
                  ? Text(displayName[0].toUpperCase(),
                      style: const TextStyle(color: WerColors.gold))
                  : null,
            ),
            const SizedBox(width: 10),
            Text(
              displayName,
              style: GoogleFonts.manrope(
                color: isDark ? Colors.white : Colors.black87,
                fontWeight: FontWeight.w700,
                fontSize: 16,
              ),
            ),
          ],
        ),
      ),
      body: Center(
        child: Text(
          '💬 Chat UI — coming soon',
          style: TextStyle(
            color: isDark ? WerColors.darkTextSub : Colors.black45,
          ),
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
  const _SongTagPicker({
    required this.isDark,
    required this.onPicked,
    required this.selectedTitle,
  });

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
                : Colors.white.withOpacity(0.1),
          ),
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
                    : (isDark ? Colors.white38 : Colors.black38),
              ),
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

// ─────────────────────────────────────────────────────────────
//  SONG PICKER SHEET
// ─────────────────────────────────────────────────────────────
class _SongPickerSheet extends StatelessWidget {
  final bool isDark;
  final Function(String, String) onPicked;
  const _SongPickerSheet({required this.isDark, required this.onPicked});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 400,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1A0A2E) : Colors.white,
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
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'Tag a Song',
              style: GoogleFonts.manrope(
                fontWeight: FontWeight.w700,
                color: WerColors.gold,
                fontSize: 16,
              ),
            ),
          ),
          Expanded(
            child: StreamBuilder<List<Map<String, dynamic>>>(
              stream: SongService.streamAllSongs(),
              builder: (ctx, snap) {
                if (!snap.hasData) {
                  return const Center(
                    child: CircularProgressIndicator(color: WerColors.gold),
                  );
                }
                final songs = snap.data!.take(30).toList();
                return ListView(
                  children: songs.map((song) {
                    return ListTile(
                      leading:
                          const Icon(Icons.music_note, color: WerColors.gold),
                      title: Text(
                        song['title'] ?? 'Unknown',
                        style: TextStyle(
                          color: isDark ? Colors.white : Colors.black87,
                        ),
                      ),
                      subtitle: Text(
                        song['artist'] ?? '',
                        style: TextStyle(
                          color: isDark ? WerColors.darkTextSub : Colors.black45,
                        ),
                      ),
                      onTap: () {
                        onPicked(
                          song['id'].toString(),
                          song['title'] ?? 'Unknown',
                        );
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