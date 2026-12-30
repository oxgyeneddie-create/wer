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
import 'echo_form.dart';
import 'echo_composer.dart';
import 'news_events.dart';
import 'dm_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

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

class _CommunityScreenState extends State<CommunityScreen> {
  List<Map<String, dynamic>> _mine = [];
  List<Map<String, dynamic>> _suggested = [];
  bool _loading = true;
  String? _error;
  int _reload = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  // Plain fetch (no realtime), so a failure is shown instead of an empty screen
  Future<void> _load() async {
    if (mounted) setState(() => _reload++);
    try {
      final mine = await EchoService.fetchMyEchos();
      final all = await EchoService.fetchPublicEchos();
      final joined = {for (final e in mine) e['id']};
      if (!mounted) return;
      setState(() {
        _mine = mine;
        _suggested = all.where((e) => !joined.contains(e['id'])).toList();
        _loading = false;
        _error = null;
      });
    } catch (e) {
      print('Backstage load error: $e');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<void> _openEcho(Map<String, dynamic> echo) async {
    await Navigator.push(context,
        MaterialPageRoute(builder: (_) => EchoDetailScreen(echo: echo)));
    if (mounted) _load();
  }

  void _openChat() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    HapticFeedback.lightImpact();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: WerColors.charcoal,
          appBar: AppBar(
            backgroundColor: WerColors.charcoal,
            iconTheme: const IconThemeData(color: WerColors.warmWhite),
            title: const Text('Chat',
                style: TextStyle(color: WerColors.warmWhite)),
          ),
          body: _ChatTab(isDark: isDark),
        ),
      ),
    );
  }

  void _startEcho() {
    HapticFeedback.lightImpact();
    final nav = Navigator.of(context);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => EchoFormSheet(
        onCreated: (echo) async {
          _load(); // show it on Backstage straight away
          final opened = nav.push(MaterialPageRoute(
              builder: (_) => EchoDetailScreen(echo: echo)));
          nav.push(MaterialPageRoute(
              builder: (_) => AddEchoMembersScreen(
                  echoId: echo['id'] as int,
                  echoName: echo['name'] as String? ?? 'Echo')));
          await opened;
          if (mounted) _load();
        },
      ),
    );
  }

  Widget _heading(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
        child: Text(text,
            style: GoogleFonts.manrope(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: WerColors.warmWhite)),
      );

  Widget _note(String text, {Color color = WerColors.darkTextSub}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        child: Text(text, style: TextStyle(fontSize: 13, color: color)),
      );

  Widget _cover(Map<String, dynamic> e) {
    final url = e['cover_url'] as String?;
    const icon = ColoredBox(
        color: WerColors.charcoalCard,
        child: Icon(Icons.graphic_eq_rounded, color: WerColors.beige));
    if (url == null || url.isEmpty) return icon;
    return CachedNetworkImage(
        imageUrl: url, fit: BoxFit.cover, errorWidget: (_, __, ___) => icon);
  }

  Widget _myCard(Map<String, dynamic> e) => GestureDetector(
        onTap: () => _openEcho(e),
        child: Container(
          width: 130,
          margin: const EdgeInsets.only(right: 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(width: 130, height: 110, child: _cover(e)),
            ),
            const SizedBox(height: 6),
            Text(e['name'] as String? ?? 'Echo',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: WerColors.warmWhite,
                    fontSize: 13,
                    fontWeight: FontWeight.w600)),
          ]),
        ),
      );

  Widget _startCard() => GestureDetector(
        onTap: _startEcho,
        child: Align(
          alignment: Alignment.topCenter,
          child: Container(
            width: 130,
            height: 110,
            margin: const EdgeInsets.only(right: 10),
            decoration: BoxDecoration(
              color: Colors.black,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: WerColors.beige, width: 1.5),
            ),
            child: const Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.add_circle_rounded,
                    color: WerColors.beige, size: 32),
                SizedBox(height: 6),
                Text('Start your Echo',
                    style:
                        TextStyle(color: WerColors.warmWhite, fontSize: 12)),
              ],
            ),
          ),
        ),
      );

  // Telegram-style row
  Widget _row(Map<String, dynamic> e) {
    final desc = e['description'] as String? ?? '';
    final count = e['member_count'] as int? ?? 0;
    return ListTile(
      onTap: () => _openEcho(e),
      leading: ClipOval(child: SizedBox(width: 50, height: 50, child: _cover(e))),
      title: Text(e['name'] as String? ?? 'Echo',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
              color: WerColors.warmWhite,
              fontSize: 15,
              fontWeight: FontWeight.w700)),
      subtitle: Text(desc.isEmpty ? 'Echo' : desc,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: WerColors.darkTextSub, fontSize: 13)),
      trailing: Text('$count ${count == 1 ? 'member' : 'members'}',
          style: const TextStyle(color: WerColors.darkTextSub, fontSize: 11)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 160),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 36, 20, 18),
                child: Text(
                  'Backstage',
                  style: GoogleFonts.manrope(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: WerColors.gold,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              _SearchBar(isDark: isDark, onClose: () {}),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ActionChip(
                    avatar: const Icon(Icons.chat_bubble_rounded,
                        size: 16, color: WerColors.beige),
                    label: const Text('Chat',
                        style: TextStyle(color: WerColors.beige)),
                    backgroundColor: WerColors.charcoalCard,
                    side: const BorderSide(color: WerColors.beige),
                    shape: const StadiumBorder(),
                    onPressed: _openChat,
                  ),
                ),
              ),
              NewsEventsSection(key: ValueKey(_reload)),
              _heading('Your Echos'),
              SizedBox(
                height: 136,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  children: [_startCard(), ..._mine.map(_myCard)],
                ),
              ),
              if (_error != null)
                _note('Could not load Echos: $_error\nPull down to retry.',
                    color: const Color(0xFFFF0000)),
              _heading('Suggested Echos'),
              if (_loading)
                _note('Loading…')
              else if (_suggested.isEmpty && _error == null)
                _note('No suggestions right now'),
              ..._suggested.map(_row),
            ],
          ),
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
        ListTile(
          leading: const Icon(Icons.add_circle, color: WerColors.beige),
          title: const Text('Start a chat',
              style: TextStyle(color: WerColors.warmWhite)),
          onTap: () => _openCompose(context),
        ),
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
                  canPost: _isMember || _isAdmin,
                  echoId: echoId,
                  isDark: isDark,
                  isAdmin: _isAdmin,
                ),
                // Members tab
                _EchoMembersTab(
                  echoId: echoId,
                  canAdd: _isAdmin ||
                      (_isMember && e['members_can_invite'] == true),
                  canSee: _isAdmin || e['show_members'] != false,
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
  final bool canPost;
  const _EchoPostsTab({
    required this.echoId,
    required this.isDark,
    required this.isAdmin,
    required this.canPost,
  });

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Expanded(child: _posts()),
      if (canPost) EchoComposer(echoId: echoId),
    ]);
  }

  Widget _posts() {
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: EchoService.streamEchoPosts(echoId),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(color: WerColors.gold),
          );
        }
        if (snap.hasError) {
          return Center(
              child: Text('Could not load posts: ${snap.error}',
                  style: const TextStyle(color: Color(0xFFFF0000))));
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
                  'Posts will appear here',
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
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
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
  final bool canAdd;
  final bool canSee;
  const _EchoMembersTab({
    required this.echoId,
    required this.isDark,
    required this.isAdmin,
    required this.isOwner,
    required this.canAdd,
    required this.canSee,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        if (canAdd)
          ListTile(
            leading: const Icon(Icons.person_add_alt, color: WerColors.beige),
            title: const Text('Add members',
                style: TextStyle(color: WerColors.warmWhite)),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => AddEchoMembersScreen(
                    echoId: echoId, echoName: 'this Echo'),
              ),
            ),
          ),
        Expanded(
          child: canSee
              ? _list()
              : const Center(
                  child: Text('The member list is hidden',
                      style: TextStyle(color: WerColors.darkTextSub))),
        ),
      ],
    );
  }

  Widget _list() {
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
            label: 'Remove from Echo',
            color: Colors.redAccent,
            isDark: isDark,
            onTap: () async {
              Navigator.pop(context);
              final confirm = await showDialog<bool>(
                context: context,
                builder: (_) => _ConfirmDialog(
                  title: 'Remove Member',
                  message: 'Remove $displayName from this Echo?',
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
            label: 'Edit Echo details',
            color: WerColors.gold,
            isDark: isDark,
            onTap: () {
              Navigator.pop(context);
              showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                backgroundColor: Colors.transparent,
                builder: (_) => EchoFormSheet(echo: echo),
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
              label: 'Delete Echo',
              color: Colors.redAccent,
              isDark: isDark,
              onTap: () async {
                Navigator.pop(context);
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (_) => _ConfirmDialog(
                    title: 'Delete Echo',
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
                    message: 'Remove this post from the Echo?',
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