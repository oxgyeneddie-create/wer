import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'globals.dart';
import 'supabase_service.dart';

class DMScreen extends StatefulWidget {
  const DMScreen({super.key});

  @override
  State<DMScreen> createState() => _DMScreenState();
}

class _DMScreenState extends State<DMScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  List<Map<String, dynamic>> _searchResults = [];
  bool _isSearching = false;

  Future<void> _searchUsers(String query) async {
    if (query.trim().isEmpty) {
      setState(() => _searchResults = []);
      return;
    }
    final currentUser = FirebaseAuth.instance.currentUser;
    final result = await UserService.searchUsers(query.trim());

    setState(() {
      _searchResults = result
          .where((u) => u['id'] != currentUser?.uid)
          .map((u) => {'uid': u['id'], ...u})
          .toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    final currentUser = FirebaseAuth.instance.currentUser;

    return Scaffold(
      backgroundColor: const Color(0xFF0D0500),
      body: SafeArea(
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back_ios,
                        color: Color(0xFFD4A017)),
                    onPressed: () => Navigator.pop(context),
                  ),
                  const Text('Messages',
                      style: TextStyle(
                          color: Color(0xFFD4A017),
                          fontSize: 22,
                          fontWeight: FontWeight.bold)),
                  const Spacer(),
                  IconButton(
                    icon: Icon(
                      _isSearching ? Icons.close : Icons.search,
                      color: const Color(0xFFD4A017),
                    ),
                    onPressed: () {
                      setState(() {
                        _isSearching = !_isSearching;
                        if (!_isSearching) {
                          _searchController.clear();
                          _searchQuery = '';
                          _searchResults = [];
                        }
                      });
                    },
                  ),
                ],
              ),
            ),

            // Search bar
            if (_isSearching)
              Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: 8),
                child: TextField(
                  controller: _searchController,
                  autofocus: true,
                  onChanged: (val) {
                    setState(() => _searchQuery = val);
                    _searchUsers(val);
                  },
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    hintText: 'Search users...',
                    hintStyle: const TextStyle(color: Colors.brown),
                    prefixIcon: const Icon(Icons.search,
                        color: Color(0xFFD4A017)),
                    filled: true,
                    fillColor: const Color(0xFF2D1500),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(30),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),

            // Search results
            if (_isSearching && _searchResults.isNotEmpty)
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: _searchResults.length,
                  itemBuilder: (context, index) {
                    final user = _searchResults[index];
                    final isOnline = user['online'] ?? false;
                    return _UserTile(
                      name: user['display_name'] ?? user['name'] ?? 'Unknown',
                      isOnline: isOnline,
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => ChatScreen(
                              otherUserId: user['uid'],
                              otherUserName: user['display_name'] ?? user['name'] ?? 'Unknown',
                              isOnline: isOnline,
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              )

            // Recent conversations
            else if (!_isSearching)
              Expanded(
                child: StreamBuilder<List<Map<String, dynamic>>>(
                  stream: MessageService.streamConversations(),
                  builder: (context, snapshot) {
                    if (snapshot.connectionState ==
                        ConnectionState.waiting) {
                      return const Center(
                          child: CircularProgressIndicator(
                              color: Color(0xFFD4A017)));
                    }

                    final allConversations = snapshot.data ?? [];
                    final conversations = allConversations.where((c) {
                      final p1 = c['participant_1']?.toString();
                      final p2 = c['participant_2']?.toString();
                      return p1 == currentUser?.uid || p2 == currentUser?.uid;
                    }).toList();

                    if (conversations.isEmpty) {
                      return Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: const [
                            Icon(Icons.message_outlined,
                                color: Color(0xFFD4A017), size: 70),
                            SizedBox(height: 16),
                            Text('No messages yet',
                                style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold)),
                            SizedBox(height: 8),
                            Text('Search for users to start chatting!',
                                style:
                                    TextStyle(color: Colors.brown)),
                          ],
                        ),
                      );
                    }

                    return ListView.builder(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      itemCount: conversations.length,
                      itemBuilder: (context, index) {
                        final chat = conversations[index];
                        final p1 = chat['participant_1']?.toString() ?? '';
                        final p2 = chat['participant_2']?.toString() ?? '';
                        final otherUserId = p1 == currentUser?.uid ? p2 : p1;
                        final otherUserName = (p1 == currentUser?.uid
                                ? chat['participant_2_name']
                                : chat['participant_1_name'])
                            ?.toString() ??
                            'Unknown';
                        final lastMessage = chat['last_message']?.toString() ?? '';

                        return FutureBuilder<Map<String, dynamic>?>(
                          future: UserService.getUser(otherUserId),
                          builder: (context, userSnapshot) {
                            final isOnline =
                                userSnapshot.data?['online'] == true;

                            return _ConversationTile(
                              name: otherUserName,
                              lastMessage: lastMessage,
                              isOnline: isOnline,
                              unreadCount: 0,
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) => ChatScreen(
                                      otherUserId: otherUserId,
                                      otherUserName: otherUserName,
                                      isOnline: isOnline,
                                    ),
                                  ),
                                );
                              },
                            );
                          },
                        );
                      },
                    );
                  },
                ),
              ),

            // Empty search state
            if (_isSearching && _searchResults.isEmpty &&
                _searchQuery.isNotEmpty)
              const Expanded(
                child: Center(
                  child: Text('No users found',
                      style: TextStyle(color: Colors.brown)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ─── USER TILE ───────────────────────────────────────────────
class _UserTile extends StatelessWidget {
  final String name;
  final bool isOnline;
  final VoidCallback onTap;

  const _UserTile({
    required this.name,
    required this.isOnline,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFF1A0A00),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: const Color(0xFFD4A017).withOpacity(0.15)),
        ),
        child: Row(
          children: [
            Stack(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: [Color(0xFFD4A017), Color(0xFF8B4513)],
                    ),
                  ),
                  child: Center(
                    child: Text(
                      name[0].toUpperCase(),
                      style: const TextStyle(
                          color: Colors.black,
                          fontWeight: FontWeight.bold,
                          fontSize: 18),
                    ),
                  ),
                ),
                if (isOnline)
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: Colors.green,
                        shape: BoxShape.circle,
                        border: Border.all(
                            color: const Color(0xFF0D0500), width: 2),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name,
                      style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 15)),
                  Text(
                    isOnline ? 'Online' : 'Offline',
                    style: TextStyle(
                        color: isOnline ? Colors.green : Colors.brown,
                        fontSize: 12),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: Colors.brown),
          ],
        ),
      ),
    );
  }
}

// ─── CONVERSATION TILE ───────────────────────────────────────
class _ConversationTile extends StatelessWidget {
  final String name;
  final String lastMessage;
  final bool isOnline;
  final int unreadCount;
  final VoidCallback onTap;

  const _ConversationTile({
    required this.name,
    required this.lastMessage,
    required this.isOnline,
    required this.unreadCount,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFF1A0A00),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: unreadCount > 0
                ? const Color(0xFFD4A017).withOpacity(0.4)
                : const Color(0xFFD4A017).withOpacity(0.15),
          ),
        ),
        child: Row(
          children: [
            Stack(
              children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: [Color(0xFFD4A017), Color(0xFF8B4513)],
                    ),
                  ),
                  child: Center(
                    child: Text(
                      name[0].toUpperCase(),
                      style: const TextStyle(
                          color: Colors.black,
                          fontWeight: FontWeight.bold,
                          fontSize: 20),
                    ),
                  ),
                ),
                if (isOnline)
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: Container(
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                        color: Colors.green,
                        shape: BoxShape.circle,
                        border: Border.all(
                            color: const Color(0xFF0D0500), width: 2),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name,
                      style: TextStyle(
                          color: unreadCount > 0
                              ? Colors.white
                              : Colors.white70,
                          fontWeight: unreadCount > 0
                              ? FontWeight.bold
                              : FontWeight.normal,
                          fontSize: 15)),
                  const SizedBox(height: 4),
                  Text(
                    lastMessage.isEmpty ? 'Say hello! 👋' : lastMessage,
                    style: TextStyle(
                        color: unreadCount > 0
                            ? const Color(0xFFD4A017)
                            : Colors.brown,
                        fontSize: 13,
                        fontWeight: unreadCount > 0
                            ? FontWeight.w500
                            : FontWeight.normal),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (unreadCount > 0)
              Container(
                padding: const EdgeInsets.all(6),
                decoration: const BoxDecoration(
                  color: Color(0xFFD4A017),
                  shape: BoxShape.circle,
                ),
                child: Text(
                  '$unreadCount',
                  style: const TextStyle(
                      color: Colors.black,
                      fontSize: 11,
                      fontWeight: FontWeight.bold),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ─── CHAT SCREEN ─────────────────────────────────────────────
class ChatScreen extends StatefulWidget {
  final String otherUserId;
  final String otherUserName;
  final bool isOnline;

  const ChatScreen({
    super.key,
    required this.otherUserId,
    required this.otherUserName,
    required this.isOnline,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  int? _conversationId;
  bool _isConversationLoading = true;
  late String _currentUserId;

  @override
  void initState() {
    super.initState();
    final user = FirebaseAuth.instance.currentUser!;
    _currentUserId = user.uid;
    _initConversation();
  }

  Future<void> _initConversation() async {
    final id = await MessageService.getOrCreateConversation(widget.otherUserId);
    if (!mounted) return;
    setState(() {
      _conversationId = id;
      _isConversationLoading = false;
    });
    if (id != null) {
      _markAsRead();
    }
  }

  Future<void> _markAsRead() async {
    if (_conversationId == null) return;
    await MessageService.markRead(_conversationId!);
  }

  Future<void> _sendMessage(String text, {bool isSong = false}) async {
    if (text.trim().isEmpty) return;

    if (_conversationId == null) return;
    await MessageService.sendMessage(
      conversationId: _conversationId!,
      text: isSong ? '🎵 ${text.trim()}' : text.trim(),
    );

    _messageController.clear();
    _scrollToBottom();
  }

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 300), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _shareSong() {
    final current = audioHandler.mediaItem.value;
    if (current != null) {
      _sendMessage('🎵 ${current.title}', isSong: true);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Play a song first to share it!'),
          backgroundColor: Color(0xFF2D1500),
        ),
      );
    }
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0D0500),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1A0A00),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios,
              color: Color(0xFFD4A017)),
          onPressed: () => Navigator.pop(context),
        ),
        title: Row(
          children: [
            Stack(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: [Color(0xFFD4A017), Color(0xFF8B4513)],
                    ),
                  ),
                  child: Center(
                    child: Text(
                      widget.otherUserName[0].toUpperCase(),
                      style: const TextStyle(
                          color: Colors.black,
                          fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
                if (widget.isOnline)
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: Colors.green,
                        shape: BoxShape.circle,
                        border: Border.all(
                            color: const Color(0xFF1A0A00), width: 2),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.otherUserName,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.bold)),
                Text(
                  widget.isOnline ? 'Online' : 'Offline',
                  style: TextStyle(
                      color: widget.isOnline
                          ? Colors.green
                          : Colors.brown,
                      fontSize: 11),
                ),
              ],
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          // Messages
          Expanded(
            child: _isConversationLoading
                ? const Center(
                    child: CircularProgressIndicator(color: Color(0xFFD4A017)),
                  )
                : _conversationId == null
                    ? const Center(
                        child: Text('Could not load conversation',
                            style: TextStyle(color: Colors.brown)),
                      )
                    : StreamBuilder<List<Map<String, dynamic>>>(
              stream: MessageService.streamMessages(_conversationId!),
              builder: (context, snapshot) {
                if (snapshot.connectionState ==
                    ConnectionState.waiting) {
                  return const Center(
                      child: CircularProgressIndicator(
                          color: Color(0xFFD4A017)));
                }

                final messages = snapshot.data ?? [];
                if (messages.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'Say hi to ${widget.otherUserName}! 👋',
                          style: const TextStyle(
                              color: Colors.brown, fontSize: 16),
                        ),
                      ],
                    ),
                  );
                }

                WidgetsBinding.instance.addPostFrameCallback((_) {
                  _scrollToBottom();
                });

                return ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 12),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final msg = messages[index];
                    final isMe =
                        msg['sender_id'] == _currentUserId;
                    final isSong = (msg['text']?.toString().startsWith('🎵 ') ?? false);

                    return _MessageBubble(
                      text: msg['text'] ?? '',
                      isMe: isMe,
                      isSong: isSong,
                      timestamp: msg['created_at']?.toString(),
                    );
                  },
                );
              },
            ),
          ),

          // Input bar
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
            decoration: const BoxDecoration(
              color: Color(0xFF1A0A00),
              border: Border(
                  top: BorderSide(color: Color(0xFF2D1500))),
            ),
            child: Row(
              children: [
                // Share song button
                GestureDetector(
                  onTap: _shareSong,
                  child: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: const Color(0xFF2D1500),
                      shape: BoxShape.circle,
                      border: Border.all(
                          color: const Color(0xFFD4A017)
                              .withOpacity(0.3)),
                    ),
                    child: const Icon(Icons.music_note,
                        color: Color(0xFFD4A017), size: 20),
                  ),
                ),
                const SizedBox(width: 10),
                // Text input
                Expanded(
                  child: TextField(
                    controller: _messageController,
                    style: const TextStyle(color: Colors.white),
                    maxLines: null,
                    decoration: InputDecoration(
                      hintText: 'Message...',
                      hintStyle:
                          const TextStyle(color: Colors.brown),
                      filled: true,
                      fillColor: const Color(0xFF2D1500),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(30),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 10),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                // Send button
                GestureDetector(
                  onTap: () => _sendMessage(_messageController.text),
                  child: Container(
                    width: 46,
                    height: 46,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [Color(0xFFD4A017), Color(0xFF8B4513)],
                      ),
                    ),
                    child: const Icon(Icons.send,
                        color: Colors.black, size: 20),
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

// ─── MESSAGE BUBBLE ──────────────────────────────────────────
class _MessageBubble extends StatelessWidget {
  final String text;
  final bool isMe;
  final bool isSong;
  final String? timestamp;

  const _MessageBubble({
    required this.text,
    required this.isMe,
    required this.isSong,
    required this.timestamp,
  });

  String _formatTime(String? ts) {
    if (ts == null) return '';
    final date = DateTime.tryParse(ts);
    if (date == null) return '';
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.72,
        ),
        child: Column(
          crossAxisAlignment: isMe
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            Container(
              padding: isSong
                  ? const EdgeInsets.all(12)
                  : const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                gradient: isMe
                    ? const LinearGradient(
                        colors: [
                          Color(0xFFD4A017),
                          Color(0xFF8B4513)
                        ],
                      )
                    : null,
                color: isMe ? null : const Color(0xFF2D1500),
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(20),
                  topRight: const Radius.circular(20),
                  bottomLeft: Radius.circular(isMe ? 20 : 4),
                  bottomRight: Radius.circular(isMe ? 4 : 20),
                ),
              ),
              child: isSong
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: isMe
                                ? Colors.black.withOpacity(0.2)
                                : const Color(0xFFD4A017)
                                    .withOpacity(0.2),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(Icons.music_note,
                              color: isMe
                                  ? Colors.black
                                  : const Color(0xFFD4A017),
                              size: 20),
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Column(
                            crossAxisAlignment:
                                CrossAxisAlignment.start,
                            children: [
                              Text(
                                text.replaceFirst('🎵 ', ''),
                                style: TextStyle(
                                    color: isMe
                                        ? Colors.black
                                        : Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text('Shared a song 🎵',
                                  style: TextStyle(
                                      color: isMe
                                          ? Colors.black54
                                          : Colors.brown,
                                      fontSize: 11)),
                            ],
                          ),
                        ),
                      ],
                    )
                  : Text(
                      text,
                      style: TextStyle(
                          color: isMe ? Colors.black : Colors.white,
                          fontSize: 15,
                          height: 1.4),
                    ),
            ),
            const SizedBox(height: 4),
            Text(
              _formatTime(timestamp),
              style: const TextStyle(
                  color: Colors.brown, fontSize: 10),
            ),
          ],
        ),
      ),
    );
  }
}