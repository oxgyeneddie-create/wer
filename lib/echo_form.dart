import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import 'theme.dart';
import 'supabase_service.dart';
import 'neon_button.dart';
import 'home_screen.dart' show werBody, werHeader;

void _say(BuildContext context, String text, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(text,
        style: werBody(
            color: error ? const Color(0xFFFF0000) : WerColors.warmWhite)),
    backgroundColor: WerColors.charcoalCard,
    behavior: SnackBarBehavior.floating,
  ));
}

BoxDecoration _box({Color? border}) => BoxDecoration(
      color: WerColors.charcoalCard,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: border ?? WerColors.beige.withOpacity(0.14)),
    );

// ─────────────────────────────────────────────────────────────
// ECHO FORM — used for both "New Echo" and "Edit Echo"
// ─────────────────────────────────────────────────────────────
class EchoFormSheet extends StatefulWidget {
  /// null = create a new Echo
  final Map<String, dynamic>? echo;

  /// Called with the new Echo after it is created
  final ValueChanged<Map<String, dynamic>>? onCreated;

  const EchoFormSheet({super.key, this.echo, this.onCreated});

  @override
  State<EchoFormSheet> createState() => _EchoFormSheetState();
}

class _EchoFormSheetState extends State<EchoFormSheet> {
  final _name = TextEditingController();
  final _desc = TextEditingController();
  final _tag = TextEditingController();
  final _tagFocus = FocusNode();

  File? _cover;
  final List<String> _tags = [];
  bool _public = true;
  bool _invite = false;
  bool _showMembers = true;
  bool _saving = false;

  bool get _editing => widget.echo != null;

  @override
  void initState() {
    super.initState();
    final e = widget.echo;
    if (e == null) return;
    _name.text = e['name'] as String? ?? '';
    _desc.text = e['description'] as String? ?? '';
    _public = e['is_public'] != false;
    _invite = e['members_can_invite'] == true;
    _showMembers = e['show_members'] != false;
    final saved = List<String>.from(e['tags'] as List? ?? const []);
    final genre = e['genre'] as String? ?? '';
    _tags.addAll(saved.isNotEmpty ? saved : [if (genre.isNotEmpty) genre]);
  }

  @override
  void dispose() {
    _name.dispose();
    _desc.dispose();
    _tag.dispose();
    _tagFocus.dispose();
    super.dispose();
  }

  Future<void> _pickCover() async {
    final picked =
        await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked == null) return;
    final dir = await getTemporaryDirectory();
    // New file name every time, so an old picture is never shown from cache
    final out = await FlutterImageCompress.compressAndGetFile(
      picked.path,
      '${dir.path}/echo_cover_${DateTime.now().millisecondsSinceEpoch}.jpg',
      quality: 80,
      minWidth: 800,
      minHeight: 800,
    );
    if (out != null && mounted) setState(() => _cover = File(out.path));
  }

  void _addTags(String raw) {
    setState(() {
      for (final part in raw.split(RegExp(r'[\s,#]+'))) {
        final t = part.toLowerCase();
        if (t.isNotEmpty && !_tags.contains(t) && _tags.length < 6) {
          _tags.add(t);
        }
      }
    });
    _tag.clear();
  }

  Future<void> _submit() async {
    if (_saving) return;
    final name = _name.text.trim();
    if (name.isEmpty) {
      _say(context, 'Give your Echo a name', error: true);
      return;
    }
    if (_tag.text.trim().isNotEmpty) _addTags(_tag.text);
    final desc = _desc.text.trim();
    setState(() => _saving = true);
    try {
      if (_editing) {
        await EchoService.updateEcho(
          echoId: widget.echo!['id'] as int,
          name: name,
          description: desc.isEmpty ? null : desc,
          tags: _tags,
          isPublic: _public,
          membersCanInvite: _invite,
          showMembers: _showMembers,
          newCoverImage: _cover,
        );
        if (!mounted) return;
        _say(context, 'Echo updated');
        Navigator.pop(context);
      } else {
        final echo = await EchoService.createEcho(
          name: name,
          description: desc.isEmpty ? null : desc,
          tags: _tags,
          isPublic: _public,
          membersCanInvite: _invite,
          showMembers: _showMembers,
          coverImage: _cover,
        );
        if (!mounted) return;
        if (echo == null) {
          _say(context, 'Please sign in first', error: true);
          return;
        }
        Navigator.pop(context);
        widget.onCreated?.call(echo);
      }
    } catch (e) {
      if (mounted) _say(context, 'Could not save: $e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return Container(
      height: media.size.height * 0.9,
      decoration: const BoxDecoration(
        color: WerColors.charcoalRaised,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: Column(children: [
        Container(
          margin: const EdgeInsets.only(top: 10),
          width: 36,
          height: 3,
          color: WerColors.beige.withOpacity(0.35),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
          child: Row(children: [
            Text(_editing ? 'Edit Echo' : 'New Echo',
                style: werHeader(fontSize: 20, color: WerColors.warmWhite)),
            const Spacer(),
            IconButton(
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close, color: WerColors.beige, size: 20),
            ),
          ]),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              _coverRow(),
              const SizedBox(height: 22),
              _label(Icons.graphic_eq, 'Echo name'),
              _field(_name, 'e.g. Kampala Sound System', max: 40),
              const SizedBox(height: 18),
              _label(Icons.notes, 'Echo description'),
              _field(_desc, "What's this Echo about? Topics, speakers…",
                  lines: 4, max: 300),
              const SizedBox(height: 18),
              _label(Icons.sell_outlined, 'Echo tags (max 6)'),
              _field(_tag, 'Type a tag, then press done',
                  focus: _tagFocus, onDone: _addTags),
              const SizedBox(height: 10),
              _tagChips(),
              const SizedBox(height: 18),
              _label(Icons.tune, 'Echo settings'),
              Container(
                decoration: _box(),
                child: Column(children: [
                  _setting(
                    _public ? Icons.public : Icons.lock_outline,
                    _public ? 'Public Echo' : 'Private Echo',
                    _public
                        ? 'Anyone on Backstage can find and join'
                        : 'Hidden. Only people you add are in it',
                    _public,
                    (v) => setState(() => _public = v),
                  ),
                  _setting(
                    Icons.person_add_alt,
                    'Members can add people',
                    'Off: only you and moderators',
                    _invite,
                    (v) => setState(() => _invite = v),
                  ),
                  _setting(
                    Icons.group_outlined,
                    'Show member list',
                    'Off: only you and moderators see it',
                    _showMembers,
                    (v) => setState(() => _showMembers = v),
                  ),
                ]),
              ),
              const SizedBox(height: 24),
              NeonButton(
                label: _saving
                    ? (_editing ? 'Saving…' : 'Starting…')
                    : (_editing ? 'Save changes' : 'Start Echo'),
                icon: Icons.graphic_eq,
                onTap: _submit,
              ),
            ],
          ),
        ),
      ]),
    );
  }

  Widget _coverRow() {
    final url = widget.echo?['cover_url'] as String?;
    final ImageProvider? image = _cover != null
        ? FileImage(_cover!)
        : (url != null && url.isNotEmpty
            ? CachedNetworkImageProvider(url) as ImageProvider
            : null);
    return Row(children: [
      GestureDetector(
        onTap: _pickCover,
        child: Container(
          width: 104,
          height: 104,
          decoration: _box(border: WerColors.beige.withOpacity(0.45)).copyWith(
            image: image == null
                ? null
                : DecorationImage(image: image, fit: BoxFit.cover),
          ),
          child: image == null
              ? const Icon(Icons.add_photo_alternate_outlined,
                  color: WerColors.beige, size: 34)
              : null,
        ),
      ),
      const SizedBox(width: 16),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Echo cover art',
              style: werBody(
                  color: WerColors.warmWhite,
                  fontWeight: FontWeight.w700,
                  fontSize: 14)),
          const SizedBox(height: 4),
          Text('A square photo works best',
              style: werBody(color: WerColors.darkTextSub, fontSize: 12)),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _pickCover,
            icon: const Icon(Icons.photo_camera_outlined, size: 16),
            label: Text(image == null ? 'Choose photo' : 'Change photo'),
            style: OutlinedButton.styleFrom(
              foregroundColor: WerColors.beigeLight,
              side: BorderSide(color: WerColors.beige.withOpacity(0.35)),
            ),
          ),
        ]),
      ),
    ]);
  }

  Widget _label(IconData icon, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          Icon(icon, size: 14, color: WerColors.beige),
          const SizedBox(width: 6),
          Text(text.toUpperCase(),
              style: werBody(
                  color: WerColors.beigeLight,
                  fontSize: 11,
                  fontWeight: FontWeight.w700)),
        ]),
      );

  Widget _field(TextEditingController c, String hint,
      {int lines = 1,
      int? max,
      FocusNode? focus,
      ValueChanged<String>? onDone}) {
    OutlineInputBorder line(Color color) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: color),
        );
    return TextField(
      controller: c,
      focusNode: focus,
      maxLines: lines,
      maxLength: max,
      textInputAction:
          onDone != null ? TextInputAction.done : TextInputAction.next,
      onSubmitted: onDone,
      cursorColor: WerColors.beige,
      style: werBody(color: WerColors.warmWhite, fontSize: 14),
      decoration: InputDecoration(
        hintText: hint,
        counterText: '',
        hintStyle: werBody(color: WerColors.darkTextSub, fontSize: 14),
        filled: true,
        fillColor: WerColors.charcoalCard,
        enabledBorder: line(WerColors.beige.withOpacity(0.14)),
        focusedBorder: line(WerColors.beige.withOpacity(0.6)),
      ),
    );
  }

  Widget _tagChips() => Wrap(spacing: 8, runSpacing: 4, children: [
        for (final t in _tags)
          InputChip(
            label: Text('#$t',
                style: werBody(color: WerColors.beigeLight, fontSize: 12)),
            backgroundColor: WerColors.charcoalCard,
            side: BorderSide(color: WerColors.beige.withOpacity(0.35)),
            deleteIconColor: WerColors.beigeDim,
            onDeleted: () => setState(() => _tags.remove(t)),
          ),
        if (_tags.length < 6)
          ActionChip(
            avatar: const Icon(Icons.add, size: 16, color: WerColors.beige),
            label: Text('Add tag',
                style: werBody(color: WerColors.beigeLight, fontSize: 12)),
            backgroundColor: WerColors.charcoalCard,
            side: BorderSide(color: WerColors.beige.withOpacity(0.2)),
            onPressed: () => _tag.text.trim().isEmpty
                ? _tagFocus.requestFocus()
                : _addTags(_tag.text),
          ),
      ]);

  Widget _setting(IconData icon, String title, String sub, bool value,
          ValueChanged<bool> onChanged) =>
      SwitchListTile(
        value: value,
        onChanged: onChanged,
        secondary: Icon(icon, color: WerColors.beige, size: 20),
        title: Text(title,
            style: werBody(
                color: WerColors.warmWhite,
                fontWeight: FontWeight.w700,
                fontSize: 13)),
        subtitle: Text(sub,
            style: werBody(color: WerColors.darkTextSub, fontSize: 11)),
        activeColor: WerColors.warmWhite,
        activeTrackColor: WerColors.red,
      );
}

// ─────────────────────────────────────────────────────────────
// ADD MEMBERS — the step after creating an Echo (can be skipped)
// ─────────────────────────────────────────────────────────────
class AddEchoMembersScreen extends StatefulWidget {
  final int echoId;
  final String echoName;
  const AddEchoMembersScreen(
      {super.key, required this.echoId, required this.echoName});

  @override
  State<AddEchoMembersScreen> createState() => _AddEchoMembersScreenState();
}

class _AddEchoMembersScreenState extends State<AddEchoMembersScreen> {
  final Map<String, String> _picked = {}; // user id -> name
  List<Map<String, dynamic>> _results = [];
  Set<String> _already = {};
  String _query = '';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    EchoService.memberIds(widget.echoId).then((ids) {
      if (mounted) setState(() => _already = ids);
    }).catchError((_) {});
  }

  Future<void> _search(String text) async {
    _query = text.trim();
    if (_query.isEmpty) {
      setState(() => _results = []);
      return;
    }
    final asked = _query;
    final found = await UserService.searchUsers(asked);
    // Ignore answers to older typing
    if (mounted && asked == _query) setState(() => _results = found);
  }

  Future<void> _add() async {
    setState(() => _saving = true);
    try {
      await EchoService.addMembers(widget.echoId, _picked.keys.toList());
      if (!mounted) return;
      _say(context, 'Added ${_picked.length} to ${widget.echoName}');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        _say(context, 'Could not add: $e', error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = FirebaseAuth.instance.currentUser?.uid;
    final people = _results.where((u) => u['id'] != me).toList();
    return Scaffold(
      backgroundColor: WerColors.charcoal,
      appBar: AppBar(
        backgroundColor: WerColors.charcoal,
        foregroundColor: WerColors.warmWhite,
        title: Text('Add members', style: werHeader(fontSize: 18)),
      ),
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              onChanged: _search,
              style: werBody(color: WerColors.warmWhite),
              decoration: InputDecoration(
                hintText: 'Search people by name',
                hintStyle: werBody(color: WerColors.darkTextSub),
                prefixIcon: const Icon(Icons.search, color: WerColors.beige),
                filled: true,
                fillColor: WerColors.charcoalCard,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none),
              ),
            ),
          ),
          if (_picked.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(spacing: 8, children: [
                for (final p in _picked.entries)
                  InputChip(
                    label: Text(p.value),
                    onDeleted: () => setState(() => _picked.remove(p.key)),
                  ),
              ]),
            ),
          Expanded(
            child: people.isEmpty
                ? Center(
                    child: Text(
                        _query.isEmpty
                            ? 'Search for people to add, or skip for now'
                            : 'No one found',
                        style: werBody(color: WerColors.darkTextSub)))
                : ListView.builder(
                    itemCount: people.length,
                    itemBuilder: (_, i) {
                      final u = people[i];
                      final id = u['id'] as String;
                      final name = u['display_name'] as String? ?? 'Unknown';
                      final photo = u['photo_url'] as String?;
                      final inside = _already.contains(id);
                      final on = inside || _picked.containsKey(id);
                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: WerColors.charcoalCard,
                          backgroundImage: photo != null && photo.isNotEmpty
                              ? CachedNetworkImageProvider(photo)
                              : null,
                          child: photo == null || photo.isEmpty
                              ? const Icon(Icons.person,
                                  color: WerColors.beige)
                              : null,
                        ),
                        title: Text(name,
                            style: werBody(color: WerColors.warmWhite)),
                        subtitle: inside
                            ? Text('Already a member',
                                style: werBody(
                                    color: WerColors.darkTextSub,
                                    fontSize: 11))
                            : null,
                        trailing: Icon(
                            on ? Icons.check_circle : Icons.add_circle_outline,
                            color: inside ? WerColors.beigeDim : WerColors.beige),
                        onTap: inside
                            ? null
                            : () => setState(() => on
                                ? _picked.remove(id)
                                : _picked[id] = name),
                      );
                    },
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(children: [
              TextButton(
                onPressed: _saving ? null : () => Navigator.pop(context),
                child: Text('Not now',
                    style: werBody(color: WerColors.beigeLight)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  onPressed: _picked.isEmpty || _saving ? null : _add,
                  style: FilledButton.styleFrom(
                    backgroundColor: WerColors.warmWhite,
                    foregroundColor: WerColors.charcoal,
                    disabledBackgroundColor: WerColors.charcoalCard,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: Text(_saving
                      ? 'Adding…'
                      : _picked.isEmpty
                          ? 'Add members'
                          : 'Add ${_picked.length}'),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}