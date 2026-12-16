import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;
import 'theme.dart';
import 'supabase_service.dart';
import 'home_screen.dart' show werHeader, werBody;

const Color _sub = Color(0xFFA39E94);
const Color _errRed = Color(0xFFFF0000);

// ─────────────────────────────────────────────────────────────
// EDIT STUDIO PROFILE — opened by the pen icon on the Studio screen.
// Change the cover, the profile photo and the bio. The artist name
// is permanent: it can only be changed by request, and takes 30 days.
// A new picture shows in the preview at the top first, and is only
// uploaded when "Save changes" is tapped.
// ─────────────────────────────────────────────────────────────
class EditStudioScreen extends StatefulWidget {
  final Map<String, dynamic> library;
  final String? fallbackPhotoUrl;
  const EditStudioScreen(
      {super.key, required this.library, this.fallbackPhotoUrl});
  @override
  State<EditStudioScreen> createState() => _EditStudioScreenState();
}

class _EditStudioScreenState extends State<EditStudioScreen> {
  late final TextEditingController _bio;
  File? _newCover;
  File? _newPhoto;
  bool _saving = false;

  String get _name => (widget.library['stage_name'] ?? '').toString();
  String? get _coverUrl {
    final v = (widget.library['cover_url'] ?? '').toString();
    return v.isEmpty ? null : v;
  }

  String? get _photoUrl {
    final v = (widget.library['photo_url'] ?? '').toString();
    if (v.isNotEmpty) return v;
    final f = widget.fallbackPhotoUrl ?? '';
    return f.isEmpty ? null : f;
  }

  bool get _changed =>
      _newCover != null ||
      _newPhoto != null ||
      _bio.text.trim() != (widget.library['bio'] ?? '').toString().trim();

  @override
  void initState() {
    super.initState();
    _bio = TextEditingController(
        text: (widget.library['bio'] ?? '').toString());
  }

  @override
  void dispose() {
    _bio.dispose();
    super.dispose();
  }

  void _toast(String msg, {Color color = Colors.white}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content:
          Text(msg, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
      backgroundColor: WerColors.charcoalRaised,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ));
  }

  Future<File?> _pickAndCrop({required bool cover}) async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked == null) return null;
    final cropped = await ImageCropper().cropImage(
      sourcePath: picked.path,
      aspectRatio: cover
          ? const CropAspectRatio(ratioX: 16, ratioY: 10)
          : const CropAspectRatio(ratioX: 1, ratioY: 1),
      uiSettings: [
        AndroidUiSettings(
            toolbarTitle: cover ? 'Crop cover' : 'Crop photo',
            toolbarColor: Colors.black,
            toolbarWidgetColor: Colors.white,
            lockAspectRatio: true),
        IOSUiSettings(
            title: cover ? 'Crop cover' : 'Crop photo',
            aspectRatioLockEnabled: true,
            resetAspectRatioEnabled: false),
      ],
    );
    if (cropped == null) return null;
    return File(cropped.path);
  }

  Future<void> _changeCover() async {
    HapticFeedback.selectionClick();
    try {
      final f = await _pickAndCrop(cover: true);
      if (f != null && mounted) setState(() => _newCover = f);
    } catch (e) {
      if (mounted) _toast('Could not pick the picture: $e', color: _errRed);
    }
  }

  Future<void> _changePhoto() async {
    HapticFeedback.selectionClick();
    try {
      final f = await _pickAndCrop(cover: false);
      if (f != null && mounted) setState(() => _newPhoto = f);
    } catch (e) {
      if (mounted) _toast('Could not pick the picture: $e', color: _errRed);
    }
  }

  Future<void> _save() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    setState(() => _saving = true);
    try {
      final uid = user.uid;
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final libUpdate = <String, dynamic>{};

      if (_newCover != null) {
        final url = await R2Service.upload(
            file: _newCover!,
            folder: 'profiles',
            fileName: '${uid}_cover_$stamp.jpg',
            contentType: 'image/jpeg');
        if (url == null) throw Exception('Cover upload failed');
        await UserService.updateCoverUrl(uid, url);
        libUpdate['cover_url'] = url;
      }

      if (_newPhoto != null) {
        final url = await R2Service.upload(
            file: _newPhoto!,
            folder: 'profiles',
            fileName: '${uid}_profile_$stamp.jpg',
            contentType: 'image/jpeg');
        if (url == null) throw Exception('Photo upload failed');
        await user.updatePhotoURL(url);
        await UserService.updatePhotoUrl(uid, url);
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('wer_photo_$uid', url);
        libUpdate['photo_url'] = url;
      }

      final bio = _bio.text.trim();
      if (bio != (widget.library['bio'] ?? '').toString().trim()) {
        libUpdate['bio'] = bio.isEmpty ? null : bio;
      }

      if (libUpdate.isNotEmpty) {
        await Supabase.instance.client
            .from('libraries')
            .update(libUpdate)
            .eq('id', widget.library['id']);
      }

      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        _toast('Could not save: $e', color: _errRed);
      }
    }
  }

  // ── Live preview header: cover + photo + name ─────────────
  Widget _preview() {
    final topInset = MediaQuery.of(context).padding.top;
    Widget coverImage() {
      if (_newCover != null) {
        return Image.file(_newCover!, fit: BoxFit.cover);
      }
      if (_coverUrl != null) {
        return Image.network(_coverUrl!,
            fit: BoxFit.cover, errorBuilder: (_, __, ___) => _coverFallback());
      }
      return _coverFallback();
    }

    ImageProvider? photoProvider() {
      if (_newPhoto != null) return FileImage(_newPhoto!);
      if (_photoUrl != null) return NetworkImage(_photoUrl!);
      return null;
    }

    final photo = photoProvider();
    return SizedBox(
      height: 270 + topInset,
      child: Stack(children: [
        Positioned.fill(child: coverImage()),
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0.0, 0.55, 1.0],
                colors: [
                  Colors.black38,
                  WerColors.charcoal.withOpacity(0.55),
                  WerColors.charcoal,
                ],
              ),
            ),
          ),
        ),
        // change cover
        Positioned(
          right: 14,
          top: topInset + 56,
          child: GestureDetector(
            onTap: _saving ? null : _changeCover,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white24),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.edit_rounded,
                    size: 14, color: WerColors.warmWhite),
                const SizedBox(width: 6),
                Text('Cover',
                    style: werBody(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: WerColors.warmWhite)),
              ]),
            ),
          ),
        ),
        // photo
        Positioned(
          left: 0,
          right: 0,
          bottom: 12,
          child: Column(children: [
            GestureDetector(
              onTap: _saving ? null : _changePhoto,
              child: Stack(children: [
                Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: WerColors.charcoalCard,
                    border: Border.all(color: WerColors.charcoal, width: 3),
                    image: photo != null
                        ? DecorationImage(image: photo, fit: BoxFit.cover)
                        : null,
                  ),
                  child: photo == null
                      ? Center(
                          child: Text(
                              _name.isNotEmpty ? _name[0].toUpperCase() : 'W',
                              style: werBody(
                                  color: WerColors.warmWhite,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 34)))
                      : null,
                ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: WerColors.warmWhite,
                      shape: BoxShape.circle,
                      border: Border.all(color: WerColors.charcoal, width: 2),
                    ),
                    child: const Icon(Icons.edit_rounded,
                        size: 15, color: WerColors.charcoal),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 8),
            Text(_name,
                style: werHeader(fontSize: 20, color: WerColors.warmWhite)),
          ]),
        ),
      ]),
    );
  }

  Widget _coverFallback() => Container(
        decoration: const BoxDecoration(
            gradient: LinearGradient(
                colors: [WerColors.charcoalRaised, Color(0xFF3A2A2A)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight)),
      );

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.of(context).padding.top;
    return Scaffold(
      backgroundColor: WerColors.charcoal,
      body: Stack(children: [
        ListView(padding: const EdgeInsets.only(bottom: 120), children: [
          _preview(),
          const SizedBox(height: 8),
          if (_newCover != null || _newPhoto != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: Text(
                  'This is how your profile will look. Nothing is saved until you tap Save changes.',
                  textAlign: TextAlign.center,
                  style: werBody(fontSize: 12, color: _sub)),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            child: Text('ARTIST NAME',
                style: werBody(
                    fontSize: 11,
                    color: _sub,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.05),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(children: [
                Expanded(
                    child: Text(_name,
                        style: werBody(
                            fontSize: 15,
                            color: WerColors.warmWhite.withOpacity(0.7)))),
                const Icon(Icons.lock_outline_rounded,
                    size: 18, color: _sub),
              ]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 6, 22, 0),
            child: Text(
                'Your artist name is permanent. A name change can be requested and takes 30 days.',
                style: werBody(fontSize: 12, color: _sub)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
            child: Text('BIO',
                style: werBody(
                    fontSize: 11,
                    color: _sub,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: TextField(
              controller: _bio,
              maxLines: 4,
              maxLength: 300,
              onChanged: (_) => setState(() {}),
              style: werBody(color: WerColors.warmWhite),
              decoration: InputDecoration(
                hintText: 'Tell people about your music',
                hintStyle: werBody(color: Colors.white38),
                counterStyle: werBody(color: _sub, fontSize: 11),
                filled: true,
                fillColor: Colors.white.withOpacity(0.07),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none),
                focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide:
                        BorderSide(color: WerColors.gold.withOpacity(0.5))),
              ),
            ),
          ),
        ]),
        // back button
        Positioned(
          top: topInset + 6,
          left: 6,
          child: IconButton(
            onPressed: _saving ? null : () => Navigator.pop(context, false),
            icon: const Icon(Icons.arrow_back_rounded,
                color: WerColors.warmWhite),
          ),
        ),
        // save
        Positioned(
          left: 20,
          right: 20,
          bottom: 24 + MediaQuery.of(context).padding.bottom,
          child: GestureDetector(
            onTap: (!_changed || _saving) ? null : _save,
            child: Container(
              height: 52,
              decoration: BoxDecoration(
                color: _changed
                    ? WerColors.warmWhite
                    : WerColors.warmWhite.withOpacity(0.25),
                borderRadius: BorderRadius.circular(30),
              ),
              child: Center(
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            color: Colors.black, strokeWidth: 2))
                    : Text('Save changes',
                        style: werBody(
                            color: WerColors.charcoal,
                            fontWeight: FontWeight.w700,
                            fontSize: 15)),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}