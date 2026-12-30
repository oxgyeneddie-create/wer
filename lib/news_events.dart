import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase_service.dart';
import 'theme.dart';
import 'neon_button.dart';

SupabaseClient get _db => Supabase.instance.client;

void _fail(BuildContext context, Object e) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('$e', style: const TextStyle(color: Color(0xFFFF0000))),
        backgroundColor: WerColors.charcoalCard));

String _when(Map<String, dynamic> p) {
  final d = DateTime.tryParse('${p['date']}')?.toLocal();
  return d == null ? '' : '${d.day}/${d.month}/${d.year}';
}

/// News and events are one list: the same card, form and page
class NewsEventsSection extends StatefulWidget {
  const NewsEventsSection({super.key});
  @override
  State<NewsEventsSection> createState() => _NewsEventsSectionState();
}

class _NewsEventsSectionState extends State<NewsEventsSection> {
  List<Map<String, dynamic>> _posts = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await _db
          .from('events')
          .select()
          .order('created_at', ascending: false)
          .limit(20);
      if (mounted) {
        setState(() {
          _posts = List<Map<String, dynamic>>.from(rows);
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _start() async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: WerColors.charcoalRaised,
      builder: (_) => const _PostForm(),
    );
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, 12),
        child: Text('News & Events',
            style: TextStyle(
                color: WerColors.warmWhite,
                fontSize: 16,
                fontWeight: FontWeight.w700)),
      ),
      SizedBox(
        height: 150,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          children: [
            _card(null, 'Start news or event', _start),
            for (final p in _posts)
              _card(
                  p,
                  p['title'] as String? ?? '',
                  () async {
                    await Navigator.push(context,
                        MaterialPageRoute(builder: (_) => _PostPage(post: p)));
                    if (mounted) _load();
                  }),
          ],
        ),
      ),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text('Could not load: $_error',
              style: const TextStyle(color: Color(0xFFFF0000), fontSize: 12)),
        ),
    ]);
  }

  Widget _card(Map<String, dynamic>? p, String title, VoidCallback onTap) {
    final url = p?['poster_url'] as String?;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 150,
        margin: const EdgeInsets.only(right: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            height: 104,
            width: 150,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: WerColors.charcoalCard,
              borderRadius: BorderRadius.circular(14),
              border: p == null ? Border.all(color: WerColors.beige) : null,
            ),
            child: url != null && url.isNotEmpty
                ? CachedNetworkImage(imageUrl: url, fit: BoxFit.cover)
                : Icon(p == null ? Icons.add_circle : Icons.campaign_outlined,
                    color: WerColors.beige, size: 32),
          ),
          const SizedBox(height: 6),
          Text(title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(color: WerColors.warmWhite, fontSize: 12)),
        ]),
      ),
    );
  }
}

class _PostForm extends StatefulWidget {
  const _PostForm();
  @override
  State<_PostForm> createState() => _PostFormState();
}

class _PostFormState extends State<_PostForm> {
  final _title = TextEditingController();
  final _details = TextEditingController();
  final _place = TextEditingController();
  bool _isEvent = false;
  bool _saving = false;
  DateTime _date = DateTime.now();
  File? _photo;

  @override
  void dispose() {
    _title.dispose();
    _details.dispose();
    _place.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final x = await ImagePicker().pickImage(
        source: ImageSource.gallery, imageQuality: 80, maxWidth: 1600);
    if (x != null && mounted) setState(() => _photo = File(x.path));
  }

  Future<void> _save() async {
    if (_saving) return;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return _fail(context, 'Please sign in first');
    if (_title.text.trim().isEmpty) return _fail(context, 'Add a title');
    setState(() => _saving = true);
    try {
      String? url;
      if (_photo != null) {
        url = await R2Service.upload(
          file: _photo!,
          folder: 'events',
          fileName: '${uid}_${DateTime.now().millisecondsSinceEpoch}.jpg',
          contentType: 'image/jpeg',
        );
        if (url == null) throw Exception('Photo upload to R2 failed');
      }
      await _db.from('events').insert({
        'kind': _isEvent ? 'event' : 'news',
        'title': _title.text.trim(),
        'description': _details.text.trim(),
        'location': _isEvent ? _place.text.trim() : null,
        'date': (_isEvent ? _date : DateTime.now()).toIso8601String(),
        'poster_url': url,
        'user_id': uid,
      });
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        _fail(context, e);
      }
    }
  }

  Widget _field(TextEditingController c, String hint, [int lines = 1]) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: c,
          maxLines: lines,
          style: const TextStyle(color: WerColors.warmWhite),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(color: WerColors.darkTextSub),
            filled: true,
            fillColor: WerColors.charcoalCard,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Wrap(spacing: 10, children: [
            for (final event in [false, true])
              ChoiceChip(
                label: Text(event ? 'Event' : 'News'),
                selected: _isEvent == event,
                onSelected: (_) => setState(() => _isEvent = event),
              ),
          ]),
          const SizedBox(height: 12),
          _field(_title, 'Title'),
          _field(_details, 'Details', 4),
          if (_isEvent) ...[
            _field(_place, 'Place'),
            TextButton.icon(
              icon: const Icon(Icons.event, color: WerColors.beige),
              label: Text('${_date.day}/${_date.month}/${_date.year}',
                  style: const TextStyle(color: WerColors.beige)),
              onPressed: () async {
                final d = await showDatePicker(
                    context: context,
                    initialDate: _date,
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 730)));
                if (d != null && mounted) setState(() => _date = d);
              },
            ),
          ],
          if (_photo != null) Image.file(_photo!, height: 140),
          TextButton.icon(
            onPressed: _pick,
            icon: const Icon(Icons.add_photo_alternate_outlined,
                color: WerColors.beige),
            label: Text(_photo == null ? 'Add photo' : 'Change photo',
                style: const TextStyle(color: WerColors.beige)),
          ),
          const SizedBox(height: 12),
          NeonButton(
            label: _saving
                ? 'Posting…'
                : (_isEvent ? 'Start event' : 'Start news'),
            icon: Icons.campaign_outlined,
            onTap: _save,
          ),
        ]),
      ),
    );
  }
}

class _PostPage extends StatefulWidget {
  final Map<String, dynamic> post;
  const _PostPage({required this.post});
  @override
  State<_PostPage> createState() => _PostPageState();
}

class _PostPageState extends State<_PostPage> {
  bool _going = false;
  final _uid = FirebaseAuth.instance.currentUser?.uid;

  bool get _isEvent => widget.post['kind'] != 'news';

  @override
  void initState() {
    super.initState();
    if (_isEvent && _uid != null) _check();
  }

  Future<void> _check() async {
    try {
      final rows = await _db
          .from('event_attendees')
          .select('user_id')
          .eq('event_id', widget.post['id'])
          .eq('user_id', _uid!);
      if (mounted) setState(() => _going = rows.isNotEmpty);
    } catch (e) {
      if (mounted) _fail(context, e);
    }
  }

  Future<void> _delete() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Delete this post?'),
        content: const Text('This cannot be undone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Delete',
                  style: TextStyle(color: Color(0xFFFF0000)))),
        ],
      ),
    );
    if (yes != true) return;
    try {
      final id = widget.post['id'];
      await _db.from('event_attendees').delete().eq('event_id', id);
      await _db.from('events').delete().eq('id', id);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) _fail(context, e);
    }
  }

  Future<void> _toggle() async {
    try {
      final id = widget.post['id'] as int;
      _going
          ? await EventService.cancelRsvp(id)
          : await EventService.rsvp(id);
      if (mounted) setState(() => _going = !_going);
    } catch (e) {
      if (mounted) _fail(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.post;
    final url = p['poster_url'] as String?;
    final place = p['location'] as String? ?? '';
    return Scaffold(
      backgroundColor: WerColors.charcoal,
      appBar: AppBar(
          backgroundColor: WerColors.charcoal,
          foregroundColor: WerColors.warmWhite,
          title: Text(_isEvent ? 'Event' : 'News'),
          actions: [
            // only the person who posted it
            if (_uid != null && p['user_id'] == _uid)
              IconButton(
                  onPressed: _delete,
                  icon: const Icon(Icons.delete_outline)),
          ]),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        if (url != null && url.isNotEmpty) CachedNetworkImage(imageUrl: url),
        const SizedBox(height: 16),
        Text(p['title'] as String? ?? '',
            style: const TextStyle(
                color: WerColors.warmWhite,
                fontSize: 20,
                fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Text([_when(p), place].where((s) => s.isNotEmpty).join(' · '),
            style: const TextStyle(color: WerColors.beige)),
        const SizedBox(height: 12),
        Text(p['description'] as String? ?? '',
            style: const TextStyle(color: WerColors.warmWhite)),
        if (_isEvent && _uid != null) ...[
          const SizedBox(height: 20),
          OutlinedButton(
              onPressed: _toggle,
              child: Text(_going ? '✓ Going' : "I'm going",
                  style: const TextStyle(color: WerColors.beige))),
        ],
      ]),
    );
  }
}