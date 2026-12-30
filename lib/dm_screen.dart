// dm_chat_screen.dart
// Drop into lib/ — replaces the placeholder DmChatScreen in community_screen.dart.
// Remove the placeholder class from community_screen.dart and add:
//   import 'dm_chat_screen.dart';
//
// Packages used (all already in pubspec.yaml):
//   just_audio, record, google_fonts, cached_network_image,
//   flutter_animate, path_provider, image_picker, dart:ui (built-in)
//
// Services used from supabase_service.dart:
//   DmService.currentUserId         — static String getter for Firebase UID
//   DmService.streamMessages(id)    — Stream<List<Map>>
//   DmService.sendTextMessage(id, text, {replyToId})
//   DmService.sendVoiceMessage(id, file, duration)
//   DmService.sendSongMessage(id, song)
//   DmService.sendImageMessage(id, file)
//   DmService.markRead(id)
//   DmService.deleteMessage(msgId)
//   DmService.reactToMessage(msgId, emoji)
//   SongService.streamAllSongs()    — Stream<List<Map>>

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import 'supabase_service.dart';
import 'theme.dart';

// ─────────────────────────────────────────────────────────────────────────────
// DmChatScreen
// ─────────────────────────────────────────────────────────────────────────────

class DmChatScreen extends StatefulWidget {
  final String conversationId;
  final Map<String, dynamic> otherUser;

  const DmChatScreen({
    super.key,
    required this.conversationId,
    required this.otherUser,
  });

  @override
  State<DmChatScreen> createState() => _DmChatScreenState();
}

class _DmChatScreenState extends State<DmChatScreen>
    with TickerProviderStateMixin {
  // ── input ─────────────────────────────────────────────────────────────────
  final _textCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  final _focusNode = FocusNode();
  bool _hasText = false;

  // ── reply ─────────────────────────────────────────────────────────────────
  Map<String, dynamic>? _replyingTo;

  // ── recording ─────────────────────────────────────────────────────────────
  final _recorder = AudioRecorder();
  bool _isRecording = false;
  Duration _recDuration = Duration.zero;
  Timer? _recTimer;
  late final AnimationController _micPulse;

  // ── song picker ───────────────────────────────────────────────────────────
  bool _showSongPicker = false;

  String get _me => DmService.currentUserId;

  Future<void> _try(Future<void> Function() send) async {
    try {
      await send();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Not sent: $e')));
    }
  }

  // ──────────────────────────────────────────────────────────────────────────
  @override
  void initState() {
    super.initState();
    _textCtrl.addListener(() {
      final has = _textCtrl.text.trim().isNotEmpty;
      if (has != _hasText) setState(() => _hasText = has);
    });
    _micPulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    )..repeat(reverse: true);
    DmService.markRead(widget.conversationId);
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    _scrollCtrl.dispose();
    _focusNode.dispose();
    _recorder.dispose();
    _micPulse.dispose();
    _recTimer?.cancel();
    super.dispose();
  }

  // ── helpers ───────────────────────────────────────────────────────────────

  String _formatLastSeen(String? ls) {
    if (ls == null) return '';
    try {
      final diff = DateTime.now().difference(DateTime.parse(ls).toLocal());
      if (diff.inMinutes < 2) return 'Active now';
      if (diff.inMinutes < 60) return 'Active ${diff.inMinutes}m ago';
      if (diff.inHours < 24) return 'Active ${diff.inHours}h ago';
      if (diff.inDays == 1) return 'Active yesterday';
      return 'Active ${diff.inDays}d ago';
    } catch (_) {
      return '';
    }
  }

  String _dateLabel(DateTime dt) {
    final now = DateTime.now();
    final diff =
        DateTime(now.year, now.month, now.day)
            .difference(DateTime(dt.year, dt.month, dt.day))
            .inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    const m = ['Jan','Feb','Mar','Apr','May','Jun',
                'Jul','Aug','Sep','Oct','Nov','Dec'];
    return '${dt.day} ${m[dt.month - 1]}';
  }

  String _timeLabel(DateTime dt) =>
      '${dt.hour.toString().padLeft(2,'0')}:${dt.minute.toString().padLeft(2,'0')}';

  String _fmtDur(Duration d) {
    final mm = d.inMinutes.remainder(60).toString().padLeft(2,'0');
    final ss = d.inSeconds.remainder(60).toString().padLeft(2,'0');
    return '$mm:$ss';
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOut,
        );
      }
    });
  }

  // ── send actions ──────────────────────────────────────────────────────────

  Future<void> _sendText() async {
    final text = _textCtrl.text.trim();
    if (text.isEmpty) return;
    _textCtrl.clear();
    final rid = _replyingTo?['id']?.toString();
    setState(() => _replyingTo = null);
    await _try(() => DmService.sendTextMessage(
        widget.conversationId, text, replyToId: rid));
    _scrollToBottom();
  }

  Future<void> _startRecording() async {
    if (!await _recorder.hasPermission()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Microphone permission required'),
          backgroundColor: Colors.red,
        ));
      }
      return;
    }
    final dir = await getTemporaryDirectory();
    final path =
        '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
    await _recorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000),
        path: path);
    _recDuration = Duration.zero;
    _recTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _recDuration += const Duration(seconds: 1));
    });
    setState(() => _isRecording = true);
    HapticFeedback.heavyImpact();
  }

  Future<void> _stopAndSendVoice() async {
    _recTimer?.cancel();
    final path = await _recorder.stop();
    setState(() => _isRecording = false);
    HapticFeedback.mediumImpact();
    if (path == null) return;
    final file = File(path);
    if (!await file.exists()) return;
    await _try(() => DmService.sendVoiceMessage(
        widget.conversationId, file, _recDuration));
    _scrollToBottom();
  }

  Future<void> _cancelRecording() async {
    _recTimer?.cancel();
    await _recorder.cancel();
    setState(() => _isRecording = false);
    HapticFeedback.lightImpact();
  }

  Future<void> _sendSong(Map<String, dynamic> song) async {
    setState(() => _showSongPicker = false);
    await _try(() => DmService.sendSongMessage(widget.conversationId, song));
    _scrollToBottom();
  }

  Future<void> _pickAndSendImage() async {
    final picked = await ImagePicker()
        .pickImage(source: ImageSource.gallery, imageQuality: 80);
    if (picked == null) return;
    await _try(() => DmService.sendImageMessage(
        widget.conversationId, File(picked.path)));
    _scrollToBottom();
  }

  // ── long-press menu ───────────────────────────────────────────────────────

  void _showMenu(
      BuildContext ctx, Map<String, dynamic> msg, Offset pos) {
    HapticFeedback.mediumImpact();
    final isMe = msg['sender_id'] == _me;
    showMenu<String>(
      context: ctx,
      position:
          RelativeRect.fromLTRB(pos.dx, pos.dy, pos.dx + 1, pos.dy + 1),
      color: const Color(0xFF1A0A2E),
      elevation: 8,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      items: [
        _pop('reply', Icons.reply_rounded, 'Reply'),
        _pop('react', Icons.emoji_emotions_outlined, 'React'),
        if (isMe) _pop('delete', Icons.delete_outline_rounded, 'Delete',
            red: true),
      ],
    ).then((v) {
      if (v == 'reply') {
        setState(() => _replyingTo = msg);
        _focusNode.requestFocus();
      } else if (v == 'react') {
        _showReactions(ctx, msg);
      } else if (v == 'delete') {
        DmService.deleteMessage(msg['id'].toString());
      }
    });
  }

  PopupMenuItem<String> _pop(String val, IconData icon, String label,
      {bool red = false}) {
    return PopupMenuItem(
      value: val,
      child: Row(children: [
        Icon(icon, size: 18, color: red ? Colors.redAccent : WerColors.gold),
        const SizedBox(width: 10),
        Text(label,
            style: GoogleFonts.inter(
                color: red ? Colors.redAccent : Colors.white,
                fontSize: 14)),
      ]),
    );
  }

  void _showReactions(BuildContext ctx, Map<String, dynamic> msg) {
    const emojis = ['❤️','🔥','🎵','😂','👑','🙏','😮','💯'];
    showModalBottomSheet(
      context: ctx,
      backgroundColor: Colors.transparent,
      builder: (_) => Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        decoration: BoxDecoration(
          color: const Color(0xFF1A0A2E),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Colors.white.withOpacity(0.1)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: List.generate(emojis.length, (i) {
            return GestureDetector(
              onTap: () {
                Navigator.pop(context);
                DmService.reactToMessage(msg['id'].toString(), emojis[i]);
              },
              child: Text(emojis[i], style: const TextStyle(fontSize: 28))
                  .animate()
                  .scale(
                      delay: Duration(milliseconds: i * 35),
                      duration: 200.ms,
                      curve: Curves.elasticOut),
            );
          }),
        ),
      ),
    );
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Build
  // ──────────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1C1C1E),
      appBar: _buildAppBar(),
      body: Column(children: [
        Expanded(child: _buildList()),
        if (_replyingTo != null) _buildReplyBar(),
        if (_showSongPicker) _buildSongPicker(),
        _buildInputBar(),
      ]),
    );
  }

  // ── AppBar ────────────────────────────────────────────────────────────────

  PreferredSizeWidget _buildAppBar() {
    final name =
        widget.otherUser['display_name'] as String? ?? 'User';
    final photoUrl = widget.otherUser['photo_url'] as String?;
    final active = _formatLastSeen(
        widget.otherUser['last_seen'] as String?);

    return AppBar(
      backgroundColor: const Color(0xFF1C1C1E),
      elevation: 0,
      leadingWidth: 40,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_ios_new_rounded,
            color: Colors.white, size: 20),
        onPressed: () => Navigator.pop(context),
      ),
      titleSpacing: 0,
      title: Row(children: [
        _Avatar(photoUrl: photoUrl, name: name, radius: 19),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name,
                  style: GoogleFonts.manrope(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 15)),
              if (active.isNotEmpty)
                Text(active,
                    style: GoogleFonts.inter(
                        color: active == 'Active now'
                            ? const Color(0xFF4CAF50)
                            : Colors.white38,
                        fontSize: 11)),
            ],
          ),
        ),
      ]),
      actions: [
        IconButton(
          icon: const Icon(Icons.more_vert_rounded,
              color: Colors.white38),
          onPressed: () {},
        )
      ],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Container(
            height: 1, color: Colors.white.withOpacity(0.07)),
      ),
    );
  }

  // ── Message list ──────────────────────────────────────────────────────────

  Widget _buildList() {
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: DmService.streamMessages(widget.conversationId),
      builder: (ctx, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(
              child: CircularProgressIndicator(color: WerColors.gold));
        }
        final msgs = snap.data ?? [];
        if (msgs.isEmpty) return _emptyState();

        _scrollToBottom();

        // group by date
        final grouped = <dynamic>[];
        String? lastLabel;
        for (final m in msgs) {
          final raw = m['created_at'] as String?;
          final dt =
              raw != null ? DateTime.tryParse(raw)?.toLocal() : null;
          if (dt != null) {
            final lbl = _dateLabel(dt);
            if (lbl != lastLabel) {
              grouped.add(lbl);
              lastLabel = lbl;
            }
          }
          grouped.add(m);
        }

        return GestureDetector(
          onTap: () => FocusScope.of(context).unfocus(),
          child: ListView.builder(
            controller: _scrollCtrl,
            padding:
                const EdgeInsets.fromLTRB(12, 12, 12, 8),
            itemCount: grouped.length,
            itemBuilder: (_, i) {
              final item = grouped[i];
              if (item is String) return _DateSep(label: item);
              final msg = item as Map<String, dynamic>;
              return _buildBubble(ctx, msg, msg['sender_id'] == _me);
            },
          ),
        );
      },
    );
  }

  Widget _emptyState() {
    final name =
        widget.otherUser['display_name'] as String? ?? 'them';
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('🎵', style: TextStyle(fontSize: 48)),
        const SizedBox(height: 12),
        Text('Say hey to $name!',
            style: GoogleFonts.manrope(
                color: Colors.white54, fontSize: 16)),
        const SizedBox(height: 6),
        Text('Share music, drop a voice note 🎤',
            style: GoogleFonts.inter(
                color: Colors.white24, fontSize: 12)),
      ]),
    );
  }

  // ── Single bubble (swipe + long-press) ───────────────────────────────────

  Widget _buildBubble(
      BuildContext ctx, Map<String, dynamic> msg, bool isMe) {
    final raw = msg['created_at'] as String?;
    final dt =
        raw != null ? DateTime.tryParse(raw)?.toLocal() : null;
    final timeStr = dt != null ? _timeLabel(dt) : '';
    final reactions =
        (msg['reactions'] as List?)?.cast<String>() ?? [];

    return Dismissible(
      key: ValueKey('${msg['id']}_dismiss'),
      direction: DismissDirection.startToEnd,
      confirmDismiss: (_) async {
        setState(() => _replyingTo = msg);
        _focusNode.requestFocus();
        HapticFeedback.lightImpact();
        return false;
      },
      background: Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.only(left: 8),
          child: Icon(Icons.reply_rounded,
              color: WerColors.gold.withOpacity(0.7), size: 22),
        ),
      ),
      child: GestureDetector(
        onLongPressStart: (d) =>
            _showMenu(ctx, msg, d.globalPosition),
        child: Align(
          alignment:
              isMe ? Alignment.centerRight : Alignment.centerLeft,
          child: Column(
            crossAxisAlignment: isMe
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              // reply quote
              if (msg['reply_to_text'] != null)
                _ReplyQuote(
                    text: msg['reply_to_text'] as String,
                    isMe: isMe),
              // bubble
              ConstrainedBox(
                constraints: BoxConstraints(
                    maxWidth:
                        MediaQuery.of(ctx).size.width * 0.72),
                child: _Bubble(
                    msg: msg,
                    isMe: isMe,
                    timeStr: timeStr,
                    read: msg['read'] == true),
              ),
              // reactions
              if (reactions.isNotEmpty)
                _ReactionsRow(reactions: reactions),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  // ── Reply preview bar ─────────────────────────────────────────────────────

  Widget _buildReplyBar() {
    final msg = _replyingTo!;
    final type = msg['type'] as String? ?? 'text';
    final preview = type == 'voice'
        ? '🎤 Voice note'
        : type == 'song'
            ? '🎵 ${msg['song_title'] ?? 'Song'}'
            : msg['text'] as String? ?? '';
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.04),
        border: Border(
          top: BorderSide(color: WerColors.gold.withOpacity(0.25)),
          left: BorderSide(color: WerColors.gold, width: 3),
        ),
      ),
      child: Row(children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Replying to',
                  style: GoogleFonts.inter(
                      color: WerColors.gold,
                      fontSize: 11,
                      fontWeight: FontWeight.w600)),
              Text(preview,
                  style: GoogleFonts.inter(
                      color: Colors.white54, fontSize: 12),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
        GestureDetector(
          onTap: () => setState(() => _replyingTo = null),
          child: const Icon(Icons.close,
              color: Colors.white38, size: 20),
        ),
      ]),
    );
  }

  // ── Song picker panel ─────────────────────────────────────────────────────

  Widget _buildSongPicker() {
    return Container(
      height: 220,
      decoration: BoxDecoration(
        color: const Color(0xFF130222),
        border: Border(
            top: BorderSide(
                color: WerColors.gold.withOpacity(0.2))),
      ),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
          child: Row(children: [
            const Icon(Icons.music_note_rounded,
                color: WerColors.gold, size: 18),
            const SizedBox(width: 8),
            Text('Share a Song',
                style: GoogleFonts.manrope(
                    color: WerColors.gold,
                    fontWeight: FontWeight.w700,
                    fontSize: 14)),
            const Spacer(),
            GestureDetector(
              onTap: () =>
                  setState(() => _showSongPicker = false),
              child: const Icon(Icons.close,
                  color: Colors.white38, size: 20),
            ),
          ]),
        ),
        Expanded(
          child: StreamBuilder<List<Map<String, dynamic>>>(
            stream: SongService.streamAllSongs(),
            builder: (_, snap) {
              if (!snap.hasData) {
                return const Center(
                    child: CircularProgressIndicator(
                        color: WerColors.gold, strokeWidth: 2));
              }
              return ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                itemCount:
                    math.min(snap.data!.length, 50),
                itemBuilder: (_, i) => _SongCard(
                  song: snap.data![i],
                  onTap: () => _sendSong(snap.data![i]),
                ),
              );
            },
          ),
        ),
      ]),
    ).animate().slideY(
        begin: 1, end: 0, duration: 240.ms, curve: Curves.easeOut);
  }

  // ── Input bar ─────────────────────────────────────────────────────────────

  Widget _buildInputBar() {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: BoxDecoration(
          color: const Color(0xFF1C1C1E),
          border: Border(
              top: BorderSide(
                  color: Colors.white.withOpacity(0.07))),
        ),
        child:
            _isRecording ? _recordingBar() : _normalBar(),
      ),
    );
  }

  Widget _normalBar() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        // Attachment
        _BarBtn(
            icon: Icons.attach_file_rounded,
            onTap: _attachSheet),
        // Song
        _BarBtn(
            icon: Icons.music_note_rounded,
            gold: true,
            onTap: () => setState(
                () => _showSongPicker = !_showSongPicker)),
        const SizedBox(width: 6),
        // Text field
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: BackdropFilter(
              filter:
                  ImageFilter.blur(sigmaX: 8, sigmaY: 8),
              child: Container(
                constraints:
                    const BoxConstraints(maxHeight: 120),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.07),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                      color: Colors.white.withOpacity(0.1)),
                ),
                child: TextField(
                  controller: _textCtrl,
                  focusNode: _focusNode,
                  maxLines: null,
                  textCapitalization:
                      TextCapitalization.sentences,
                  style: GoogleFonts.inter(
                      color: Colors.white, fontSize: 15),
                  decoration: InputDecoration(
                    hintText: 'Message...',
                    hintStyle: GoogleFonts.inter(
                        color: Colors.white30, fontSize: 15),
                    contentPadding:
                        const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 10),
                    border: InputBorder.none,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        // Send / mic toggle
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          transitionBuilder: (child, anim) =>
              ScaleTransition(scale: anim, child: child),
          child: _hasText
              ? GestureDetector(
                  key: const ValueKey('send'),
                  onTap: _sendText,
                  child: _goldCircle(
                      Icons.send_rounded, 44),
                )
              : GestureDetector(
                  key: const ValueKey('mic'),
                  onLongPressStart: (_) => _startRecording(),
                  onLongPressEnd: (_) => _stopAndSendVoice(),
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.07),
                      shape: BoxShape.circle,
                      border: Border.all(
                          color:
                              Colors.white.withOpacity(0.12)),
                    ),
                    child: const Icon(Icons.mic_rounded,
                        color: Colors.white60, size: 22),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _recordingBar() {
    return Row(children: [
      // Cancel
      GestureDetector(
        onTap: _cancelRecording,
        child: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: Colors.red.withOpacity(0.12),
            shape: BoxShape.circle,
            border: Border.all(
                color: Colors.red.withOpacity(0.4)),
          ),
          child: const Icon(Icons.delete_outline_rounded,
              color: Colors.redAccent, size: 20),
        ),
      ),
      const SizedBox(width: 10),
      // Live waveform + timer
      Expanded(
        child: Container(
          height: 44,
          decoration: BoxDecoration(
            color: WerColors.gold.withOpacity(0.08),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
                color: WerColors.gold.withOpacity(0.25)),
          ),
          child: Row(children: [
            const SizedBox(width: 12),
            // red blink dot
            AnimatedBuilder(
              animation: _micPulse,
              builder: (_, __) => Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: Colors.red,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.red
                          .withOpacity(0.5 * _micPulse.value),
                      blurRadius: 6,
                    )
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: _LiveWaveform()),
            const SizedBox(width: 8),
            Text(_fmtDur(_recDuration),
                style: GoogleFonts.inter(
                    color: WerColors.gold,
                    fontWeight: FontWeight.w600,
                    fontSize: 13)),
            const SizedBox(width: 12),
          ]),
        ),
      ),
      const SizedBox(width: 10),
      // Send
      GestureDetector(
        onTap: _stopAndSendVoice,
        child: _goldCircle(Icons.send_rounded, 44),
      ),
    ]);
  }

  Widget _goldCircle(IconData icon, double size) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
            colors: [WerColors.goldLight, WerColors.gold]),
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(color: WerColors.goldGlow, blurRadius: 8)
        ],
      ),
      child:
          Icon(icon, color: Colors.black, size: size * 0.45),
    );
  }

  void _attachSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: const Color(0xFF1A0A2E),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
              color: Colors.white.withOpacity(0.1)),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 36,
            height: 4,
            margin: const EdgeInsets.only(bottom: 20),
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _AttachOpt(
                emoji: '🖼️',
                label: 'Image',
                onTap: () {
                  Navigator.pop(context);
                  _pickAndSendImage();
                },
              ),
              _AttachOpt(
                emoji: '🎵',
                label: 'Song',
                onTap: () {
                  Navigator.pop(context);
                  setState(() => _showSongPicker = true);
                },
              ),
              _AttachOpt(
                emoji: '📁',
                label: 'File',
                onTap: () => Navigator.pop(context),
              ),
            ],
          ),
        ]),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// Bubble shell
// ═════════════════════════════════════════════════════════════════════════════

class _Bubble extends StatelessWidget {
  final Map<String, dynamic> msg;
  final bool isMe;
  final String timeStr;
  final bool read;

  const _Bubble({
    required this.msg,
    required this.isMe,
    required this.timeStr,
    required this.read,
  });

  @override
  Widget build(BuildContext context) {
    final type = msg['type'] as String? ?? 'text';
    final isImage = type == 'image';

    return Container(
      decoration: BoxDecoration(
        gradient: isMe
            ? const LinearGradient(
                colors: [Color(0xFFF5C842), WerColors.gold],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              )
            : null,
        color: isMe ? null : Colors.white.withOpacity(0.07),
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(18),
          topRight: const Radius.circular(18),
          bottomLeft: Radius.circular(isMe ? 18 : 4),
          bottomRight: Radius.circular(isMe ? 4 : 18),
        ),
        border: isMe
            ? null
            : Border.all(color: Colors.white.withOpacity(0.09)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(18),
          topRight: const Radius.circular(18),
          bottomLeft: Radius.circular(isMe ? 18 : 4),
          bottomRight: Radius.circular(isMe ? 4 : 18),
        ),
        child: BackdropFilter(
          filter: isMe
              ? ImageFilter.blur(sigmaX: 0, sigmaY: 0)
              : ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: Padding(
            padding: isImage
                ? EdgeInsets.zero
                : const EdgeInsets.fromLTRB(14, 10, 14, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _content(context, type),
                if (!isImage) ...[
                  const SizedBox(height: 4),
                  _Footer(
                      timeStr: timeStr, isMe: isMe, read: read),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, String type) {
    switch (type) {
      case 'voice':
        return _VoiceBubble(
          url: msg['voice_url'] as String? ?? '',
          duration: msg['voice_duration'] as String? ?? '0:00',
          isMe: isMe,
        );
      case 'song':
        return _SongBubble(
          title: msg['song_title'] as String? ?? 'Unknown',
          artist: msg['song_artist'] as String? ?? '',
          coverUrl: msg['song_cover_url'] as String?,
          isMe: isMe,
        );
      case 'image':
        return _ImgBubble(
            url: msg['image_url'] as String? ?? '');
      default:
        return Text(
          msg['text'] as String? ?? '',
          style: GoogleFonts.inter(
            color: isMe ? Colors.black : Colors.white,
            fontSize: 15,
            height: 1.4,
          ),
        );
    }
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Voice note bubble
// ─────────────────────────────────────────────────────────────────────────────

class _VoiceBubble extends StatefulWidget {
  final String url;
  final String duration;
  final bool isMe;
  const _VoiceBubble(
      {required this.url,
      required this.duration,
      required this.isMe});

  @override
  State<_VoiceBubble> createState() => _VoiceBubbleState();
}

class _VoiceBubbleState extends State<_VoiceBubble> {
  final _player = AudioPlayer();
  bool _playing = false;
  double _progress = 0;
  Duration _total = Duration.zero;
  StreamSubscription? _posSub;
  StreamSubscription? _durSub;

  @override
  void initState() {
    super.initState();
    _durSub = _player.durationStream.listen((d) {
      if (d != null && mounted) setState(() => _total = d);
    });
    _posSub = _player.positionStream.listen((p) {
      if (_total.inMilliseconds > 0 && mounted) {
        final prog =
            p.inMilliseconds / _total.inMilliseconds;
        setState(() => _progress = prog.clamp(0.0, 1.0));
        if (prog >= 1.0) {
          setState(() {
            _playing = false;
            _progress = 0;
          });
        }
      }
    });
  }

  @override
  void dispose() {
    _posSub?.cancel();
    _durSub?.cancel();
    _player.dispose();
    super.dispose();
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2,'0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2,'0');
    return '$m:$s';
  }

  Future<void> _toggle() async {
    if (_playing) {
      await _player.pause();
      setState(() => _playing = false);
    } else {
      if (_player.processingState == ProcessingState.idle) {
        await _player.setUrl(widget.url);
      }
      await _player.play();
      setState(() => _playing = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fg = widget.isMe ? Colors.black : Colors.white;
    final accent = widget.isMe ? Colors.black87 : WerColors.gold;
    final bar =
        widget.isMe ? Colors.black26 : WerColors.gold.withOpacity(0.3);

    return SizedBox(
      width: 210,
      child: Row(children: [
        GestureDetector(
          onTap: _toggle,
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: widget.isMe
                  ? Colors.black.withOpacity(0.15)
                  : WerColors.gold.withOpacity(0.15),
              shape: BoxShape.circle,
            ),
            child: Icon(
              _playing
                  ? Icons.pause_rounded
                  : Icons.play_arrow_rounded,
              color: accent,
              size: 22,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: _progress,
                  backgroundColor: bar,
                  valueColor:
                      AlwaysStoppedAnimation(accent),
                  minHeight: 3,
                ),
              ),
              const SizedBox(height: 5),
              Row(children: [
                _StaticWave(
                    light: fg.withOpacity(0.4),
                    gold: accent,
                    progress: _progress),
                const Spacer(),
                Text(
                  _playing && _total > Duration.zero
                      ? _fmt(_total * _progress)
                      : widget.duration,
                  style: GoogleFonts.inter(
                      color: fg.withOpacity(0.5),
                      fontSize: 10),
                ),
              ]),
            ],
          ),
        ),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Song share bubble
// ─────────────────────────────────────────────────────────────────────────────

class _SongBubble extends StatelessWidget {
  final String title;
  final String artist;
  final String? coverUrl;
  final bool isMe;
  const _SongBubble(
      {required this.title,
      required this.artist,
      required this.coverUrl,
      required this.isMe});

  @override
  Widget build(BuildContext context) {
    final fg = isMe ? Colors.black : Colors.white;
    final sub = isMe ? Colors.black54 : Colors.white54;
    return SizedBox(
      width: 230,
      child: Row(children: [
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            color: WerColors.purple.withOpacity(0.35),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: coverUrl != null
                ? CachedNetworkImage(
                    imageUrl: coverUrl!, fit: BoxFit.cover)
                : const Icon(Icons.music_note_rounded,
                    color: WerColors.gold, size: 22),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: GoogleFonts.inter(
                      color: fg,
                      fontWeight: FontWeight.w700,
                      fontSize: 13),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
              Text(artist,
                  style: GoogleFonts.inter(
                      color: sub, fontSize: 11),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
              Text('🎵 WER',
                  style: GoogleFonts.inter(
                      color: isMe
                          ? Colors.black38
                          : WerColors.gold.withOpacity(0.7),
                      fontSize: 10)),
            ],
          ),
        ),
        Icon(Icons.play_circle_fill_rounded,
            color: isMe ? Colors.black54 : WerColors.gold,
            size: 28),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Image bubble
// ─────────────────────────────────────────────────────────────────────────────

class _ImgBubble extends StatelessWidget {
  final String url;
  const _ImgBubble({required this.url});

  @override
  Widget build(BuildContext context) {
    return CachedNetworkImage(
      imageUrl: url,
      width: 220,
      height: 160,
      fit: BoxFit.cover,
      placeholder: (_, __) => Container(
        width: 220,
        height: 160,
        color: Colors.white.withOpacity(0.05),
        child: const Center(
            child: CircularProgressIndicator(
                strokeWidth: 2, color: WerColors.gold)),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Bubble footer (time + read ticks)
// ─────────────────────────────────────────────────────────────────────────────

class _Footer extends StatelessWidget {
  final String timeStr;
  final bool isMe;
  final bool read;
  const _Footer(
      {required this.timeStr,
      required this.isMe,
      required this.read});

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text(timeStr,
          style: GoogleFonts.inter(
              color: isMe ? Colors.black38 : Colors.white30,
              fontSize: 10)),
      if (isMe) ...[
        const SizedBox(width: 4),
        // double tick: gold = read, grey = sent
        Stack(
          children: [
            Icon(Icons.done_rounded,
                size: 13,
                color: read ? WerColors.gold : Colors.black38),
            Transform.translate(
              offset: const Offset(5, 0),
              child: Icon(Icons.done_rounded,
                  size: 13,
                  color: read ? WerColors.gold : Colors.black38),
            ),
          ],
        ),
      ],
    ]);
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// Date separator
// ═════════════════════════════════════════════════════════════════════════════

class _DateSep extends StatelessWidget {
  final String label;
  const _DateSep({required this.label});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(children: [
        Expanded(
            child: Divider(
                color: Colors.white.withOpacity(0.07),
                thickness: 0.5)),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 10),
          padding: const EdgeInsets.symmetric(
              horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.05),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
                color: Colors.white.withOpacity(0.08)),
          ),
          child: Text(label,
              style: GoogleFonts.inter(
                  color: Colors.white38,
                  fontSize: 11,
                  letterSpacing: 0.4)),
        ),
        Expanded(
            child: Divider(
                color: Colors.white.withOpacity(0.07),
                thickness: 0.5)),
      ]),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// Reply quote chip
// ═════════════════════════════════════════════════════════════════════════════

class _ReplyQuote extends StatelessWidget {
  final String text;
  final bool isMe;
  const _ReplyQuote({required this.text, required this.isMe});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 2),
      padding: const EdgeInsets.fromLTRB(10, 5, 10, 5),
      constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.65),
      decoration: BoxDecoration(
        color: isMe
            ? Colors.black.withOpacity(0.12)
            : WerColors.gold.withOpacity(0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border(
          left: BorderSide(
              color: isMe ? Colors.black38 : WerColors.gold,
              width: 3),
        ),
      ),
      child: Text(text,
          style: GoogleFonts.inter(
              color: isMe ? Colors.black54 : Colors.white38,
              fontSize: 12),
          maxLines: 2,
          overflow: TextOverflow.ellipsis),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// Reactions row
// ═════════════════════════════════════════════════════════════════════════════

class _ReactionsRow extends StatelessWidget {
  final List<String> reactions;
  const _ReactionsRow({required this.reactions});

  @override
  Widget build(BuildContext context) {
    final counts = <String, int>{};
    for (final r in reactions) counts[r] = (counts[r] ?? 0) + 1;
    return Wrap(
      spacing: 4,
      children: counts.entries.map((e) {
        return Container(
          padding: const EdgeInsets.symmetric(
              horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.07),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color: Colors.white.withOpacity(0.12)),
          ),
          child: Text(
            e.value > 1 ? '${e.key} ${e.value}' : e.key,
            style: const TextStyle(fontSize: 12),
          ),
        );
      }).toList(),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// Song card (horizontal picker)
// ═════════════════════════════════════════════════════════════════════════════

class _SongCard extends StatelessWidget {
  final Map<String, dynamic> song;
  final VoidCallback onTap;
  const _SongCard({required this.song, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cover = song['cover_url'] as String?;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 96,
        margin: const EdgeInsets.only(right: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: WerColors.purple.withOpacity(0.3),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: cover != null
                    ? CachedNetworkImage(
                        imageUrl: cover, fit: BoxFit.cover)
                    : const Icon(Icons.music_note_rounded,
                        color: WerColors.gold, size: 30),
              ),
            ),
            const SizedBox(height: 5),
            Text(song['title'] as String? ?? 'Unknown',
                style: GoogleFonts.inter(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w600),
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
            Text(song['artist'] as String? ?? '',
                style: GoogleFonts.inter(
                    color: Colors.white38, fontSize: 10),
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// Avatar
// ═════════════════════════════════════════════════════════════════════════════

class _Avatar extends StatelessWidget {
  final String? photoUrl;
  final String name;
  final double radius;
  const _Avatar(
      {required this.photoUrl,
      required this.name,
      required this.radius});

  @override
  Widget build(BuildContext context) {
    if (photoUrl != null && photoUrl!.isNotEmpty) {
      return CircleAvatar(
          radius: radius,
          backgroundImage:
              CachedNetworkImageProvider(photoUrl!));
    }
    return CircleAvatar(
      radius: radius,
      backgroundColor: WerColors.purple.withOpacity(0.4),
      child: Text(
        name.isNotEmpty ? name[0].toUpperCase() : '?',
        style: GoogleFonts.manrope(
            color: WerColors.gold,
            fontWeight: FontWeight.bold,
            fontSize: radius * 0.75),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// Bar icon button
// ═════════════════════════════════════════════════════════════════════════════

class _BarBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final bool gold;
  const _BarBtn(
      {required this.icon,
      required this.onTap,
      this.gold = false});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 38,
        height: 38,
        margin: const EdgeInsets.only(right: 2),
        decoration: BoxDecoration(
          color: gold
              ? WerColors.gold.withOpacity(0.1)
              : Colors.white.withOpacity(0.06),
          shape: BoxShape.circle,
          border: Border.all(
            color: gold
                ? WerColors.gold.withOpacity(0.3)
                : Colors.white.withOpacity(0.1),
          ),
        ),
        child: Icon(icon,
            size: 19,
            color: gold ? WerColors.gold : Colors.white54),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// Attachment option button
// ═════════════════════════════════════════════════════════════════════════════

class _AttachOpt extends StatelessWidget {
  final String emoji;
  final String label;
  final VoidCallback onTap;
  const _AttachOpt(
      {required this.emoji,
      required this.label,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(children: [
        Container(
          width: 58,
          height: 58,
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.06),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
                color: Colors.white.withOpacity(0.1)),
          ),
          child: Center(
              child: Text(emoji,
                  style: const TextStyle(fontSize: 25))),
        ),
        const SizedBox(height: 6),
        Text(label,
            style: GoogleFonts.inter(
                color: Colors.white54, fontSize: 12)),
      ]),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// Static waveform (for playback indicator)
// ═════════════════════════════════════════════════════════════════════════════

class _StaticWave extends StatelessWidget {
  final Color light;
  final Color gold;
  final double progress;
  const _StaticWave(
      {required this.light,
      required this.gold,
      required this.progress});

  @override
  Widget build(BuildContext context) {
    const bars = 18;
    const h = [3.0,6.0,9.0,5.0,11.0,7.0,4.0,10.0,6.0,
                8.0,3.0,9.0,7.0,5.0,11.0,6.0,4.0,8.0];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: List.generate(bars, (i) {
        final active = i / bars < progress;
        return Container(
          width: 2,
          height: h[i],
          margin: const EdgeInsets.symmetric(horizontal: 0.8),
          decoration: BoxDecoration(
            color: active ? gold : light,
            borderRadius: BorderRadius.circular(1),
          ),
        );
      }),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// Live waveform (animated bars during recording)
// ═════════════════════════════════════════════════════════════════════════════

class _LiveWaveform extends StatefulWidget {
  const _LiveWaveform();

  @override
  State<_LiveWaveform> createState() => _LiveWaveformState();
}

class _LiveWaveformState extends State<_LiveWaveform>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  final _rng = math.Random();
  final _bars = List.generate(22, (_) => 4.0 + math.Random().nextDouble() * 12);

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 180))
      ..addListener(() {
        if (mounted) {
          setState(() {
            for (int i = 0; i < _bars.length; i++) {
              _bars[i] = 3.0 + _rng.nextDouble() * 14;
            }
          });
        }
      })
      ..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 24,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: _bars.map((h) {
          return AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: 2.5,
            height: h,
            margin: const EdgeInsets.symmetric(horizontal: 0.7),
            decoration: BoxDecoration(
              color: WerColors.gold,
              borderRadius: BorderRadius.circular(1.5),
            ),
          );
        }).toList(),
      ),
    );
  }
}