import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_cropper/image_cropper.dart';
import 'theme.dart';
import 'supabase_service.dart';
import 'library_service.dart';

enum _NameStatus { idle, checking, free, taken }

// ─────────────────────────────────────────────────────────────
// LIBRARY REGISTRATION — done once. Opens the Studio afterwards.
// Pops with `true` when the library was created.
// ─────────────────────────────────────────────────────────────
class LibraryRegisterScreen extends StatefulWidget {
  const LibraryRegisterScreen({super.key});
  @override
  State<LibraryRegisterScreen> createState() => _LibraryRegisterScreenState();
}

class _LibraryRegisterScreenState extends State<LibraryRegisterScreen> {
  String _type = 'artist'; // 'artist' or 'label'
  File? _photo;

  final _nameCtrl = TextEditingController();
  final _legalCtrl = TextEditingController();
  final _fromCtrl = TextEditingController();
  final _regionCtrl = TextEditingController();
  final _bioCtrl = TextEditingController();
  final _labelTagCtrl = TextEditingController();

  String _country = 'Uganda';
  String? _genre;
  bool _accepted = false;
  bool _saving = false;

  Timer? _nameTimer;
  _NameStatus _nameStatus = _NameStatus.idle;

  static const _countries = [
    'Uganda', 'Kenya', 'Tanzania', 'Rwanda', 'Burundi', 'South Sudan',
    'Ethiopia', 'Somalia', 'DR Congo', 'Other',
  ];

  static const _genres = [
    'Afrobeats', 'Dancehall', 'Gospel', 'Hip Hop', 'R&B', 'Reggae',
    'Afropop', 'Amapiano', 'Kadongo Kamu', 'Band Music', 'Acapella',
    'Cover Songs', 'Podcast',
  ];

  bool get _isArtist => _type == 'artist';

  @override
  void dispose() {
    _nameTimer?.cancel();
    _nameCtrl.dispose();
    _legalCtrl.dispose();
    _fromCtrl.dispose();
    _regionCtrl.dispose();
    _bioCtrl.dispose();
    _labelTagCtrl.dispose();
    super.dispose();
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: WerColors.darkBg2,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ));
  }

  // ── Photo (square crop, compulsory) ───────────────────────
  Future<void> _pickPhoto() async {
    try {
      final picked =
          await ImagePicker().pickImage(source: ImageSource.gallery);
      if (picked == null || !mounted) return;
      final cropped = await ImageCropper().cropImage(
        sourcePath: picked.path,
        aspectRatio: const CropAspectRatio(ratioX: 1, ratioY: 1),
        uiSettings: [
          AndroidUiSettings(
            toolbarTitle: 'Crop Photo',
            toolbarColor: WerColors.darkBg2,
            toolbarWidgetColor: WerColors.gold,
            activeControlsWidgetColor: WerColors.gold,
            backgroundColor: WerColors.darkBg1,
            lockAspectRatio: true,
          ),
          IOSUiSettings(
              title: 'Crop Photo',
              aspectRatioLockEnabled: true,
              resetAspectRatioEnabled: false),
        ],
      );
      if (cropped != null && mounted) {
        setState(() => _photo = File(cropped.path));
      }
    } catch (e) {
      _snack('Could not pick photo: $e');
    }
  }

  // ── Live name check ───────────────────────────────────────
  void _onNameChanged(String v) {
    _nameTimer?.cancel();
    final name = v.trim();
    if (name.length < 2) {
      setState(() => _nameStatus = _NameStatus.idle);
      return;
    }
    setState(() => _nameStatus = _NameStatus.checking);
    _nameTimer = Timer(const Duration(milliseconds: 500), () async {
      try {
        final taken = await LibraryService.isNameTaken(name);
        if (!mounted || _nameCtrl.text.trim() != name) return;
        setState(() =>
            _nameStatus = taken ? _NameStatus.taken : _NameStatus.free);
      } catch (_) {
        if (mounted) setState(() => _nameStatus = _NameStatus.idle);
      }
    });
  }

  // ── Submit ────────────────────────────────────────────────
  Future<void> _submit() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _snack('Please login first.');
      return;
    }
    final name = _nameCtrl.text.trim();
    if (_photo == null) {
      _snack('A profile photo is required.');
      return;
    }
    if (name.length < 2) {
      _snack(_isArtist ? 'Enter your stage name.' : 'Enter your label name.');
      return;
    }
    if (_nameStatus == _NameStatus.taken) {
      _snack('That name is already taken. Choose another.');
      return;
    }
    if (_legalCtrl.text.trim().isEmpty) {
      _snack(_isArtist
          ? 'Enter your full legal name.'
          : "Enter the contact person's name.");
      return;
    }
    if (_fromCtrl.text.trim().isEmpty) {
      _snack('Enter where you are from.');
      return;
    }
    if (_genre == null) {
      _snack('Choose your main genre.');
      return;
    }
    if (!_accepted) {
      _snack('Please accept the terms to continue.');
      return;
    }

    // Confirmation: name + "from" label can't be changed later
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: WerColors.darkBg2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Confirm your details',
            style: GoogleFonts.manrope(
                color: WerColors.gold, fontWeight: FontWeight.w800)),
        content: Text(
          'Your ${_isArtist ? 'stage name' : 'label name'} "$name" and your '
          '"from" label "${_fromCtrl.text.trim()}" are permanent. '
          'You will not be able to change them yourself later.',
          style: const TextStyle(color: Colors.white70, height: 1.5),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Go back',
                  style: TextStyle(color: WerColors.darkTextSub))),
          GestureDetector(
            onTap: () => Navigator.pop(ctx, true),
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              decoration: goldButtonDecoration(radius: 20),
              child: const Text('Confirm',
                  style: TextStyle(
                      color: Colors.black, fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _saving = true);
    try {
      // Check again right before saving (someone may have just taken it)
      if (await LibraryService.isNameTaken(name)) {
        if (mounted) {
          setState(() {
            _saving = false;
            _nameStatus = _NameStatus.taken;
          });
        }
        _snack('That name was just taken. Choose another.');
        return;
      }

      final ts = DateTime.now().millisecondsSinceEpoch;
      final photoUrl = await R2Service.upload(
        file: _photo!,
        folder: 'profiles',
        fileName: '${user.uid}_library_$ts.jpg',
        contentType: 'image/jpeg',
      );
      if (photoUrl == null) throw Exception('Photo upload failed.');

      await LibraryService.create(
        uid: user.uid,
        type: _type,
        stageName: name,
        legalName: _legalCtrl.text,
        fromLabel: _fromCtrl.text,
        country: _country,
        region: _regionCtrl.text,
        mainGenre: _genre!,
        bio: _bioCtrl.text,
        labelName: _isArtist ? _labelTagCtrl.text : null,
        photoUrl: photoUrl,
      );

      if (!mounted) return;
      HapticFeedback.mediumImpact();
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _saving = false);
      _snack('$e'.replaceFirst('Exception: ', ''));
    }
  }

  // ── UI ────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    const textColor = WerColors.darkText;
    const subColor = WerColors.darkTextSub;
    return Scaffold(
      backgroundColor: WerColors.darkBg1,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close_rounded, color: WerColors.gold),
          onPressed: _saving ? null : () => Navigator.pop(context, false),
        ),
        title: Text('Open a Library',
            style: GoogleFonts.manrope(
                color: WerColors.gold,
                fontWeight: FontWeight.w700,
                fontSize: 18)),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // Type
          Row(children: [
            Expanded(child: _typeCard('artist', '🎤', 'Artist', 'One person')),
            const SizedBox(width: 12),
            Expanded(
                child: _typeCard('label', '🏷️', 'Label', 'Manages artists')),
          ]),
          const SizedBox(height: 24),

          // Photo
          Center(
            child: GestureDetector(
              onTap: _saving ? null : _pickPhoto,
              child: Stack(children: [
                Container(
                  width: 110,
                  height: 110,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withOpacity(0.06),
                    border: Border.all(
                        color: _photo != null
                            ? WerColors.gold
                            : WerColors.gold.withOpacity(0.4),
                        width: 2),
                    image: _photo != null
                        ? DecorationImage(
                            image: FileImage(_photo!), fit: BoxFit.cover)
                        : null,
                  ),
                  child: _photo == null
                      ? const Icon(Icons.add_a_photo_outlined,
                          color: WerColors.gold, size: 34)
                      : null,
                ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: goldButtonDecoration(radius: 16),
                    child: const Icon(Icons.edit, color: Colors.black, size: 14),
                  ),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: Text('Profile photo (required)',
                style: TextStyle(color: subColor, fontSize: 12)),
          ),
          const SizedBox(height: 24),

          // Name
          _label(_isArtist ? 'Stage name' : 'Label name', true, textColor),
          const SizedBox(height: 8),
          _field(
            controller: _nameCtrl,
            hint: _isArtist ? 'e.g. Kyuma' : 'e.g. Kampala Sound Records',
            icon: Icons.badge_outlined,
            maxLength: 40,
            onChanged: _onNameChanged,
            suffix: _nameSuffix(),
          ),
          if (_nameStatus == _NameStatus.taken)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('This name is already taken.',
                  style: TextStyle(color: Colors.redAccent, fontSize: 12)),
            ),
          if (_nameStatus == _NameStatus.free)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('This name is available.',
                  style: TextStyle(color: WerColors.green, fontSize: 12)),
            ),
          Text('Permanent. You cannot change it yourself later.',
              style: TextStyle(color: subColor, fontSize: 11)),
          const SizedBox(height: 16),

          _label(
              _isArtist ? 'Full legal name' : "Contact person's name",
              true,
              textColor),
          Text('Private. Never shown to other users.',
              style: TextStyle(color: subColor, fontSize: 11)),
          const SizedBox(height: 8),
          _field(
              controller: _legalCtrl,
              hint: _isArtist ? 'Your real name' : 'Who we contact',
              icon: Icons.person_outline,
              maxLength: 60),
          const SizedBox(height: 8),

          _label(_isArtist ? 'Where I am from' : 'Where we are based', true,
              textColor),
          Text('Permanent. Shown on your profile, e.g. Kampala, Uganda.',
              style: TextStyle(color: subColor, fontSize: 11)),
          const SizedBox(height: 8),
          _field(
              controller: _fromCtrl,
              hint: 'e.g. Kampala, Uganda',
              icon: Icons.place_outlined,
              maxLength: 40),
          const SizedBox(height: 8),

          _label('Country', true, textColor),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.06),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white12),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: _country,
                isExpanded: true,
                dropdownColor: WerColors.darkBg2,
                iconEnabledColor: WerColors.gold,
                style: const TextStyle(color: textColor, fontSize: 15),
                items: _countries
                    .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _country = v);
                },
              ),
            ),
          ),
          const SizedBox(height: 16),

          _label('Region (optional)', false, textColor),
          const SizedBox(height: 8),
          _field(
              controller: _regionCtrl,
              hint: 'e.g. Central Region',
              icon: Icons.map_outlined,
              maxLength: 30),
          const SizedBox(height: 8),

          _label('Main genre', true, textColor),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _genres.map((g) {
              final sel = _genre == g;
              return GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _genre = g);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: sel
                      ? goldButtonDecoration(radius: 20)
                      : BoxDecoration(
                          color: Colors.white.withOpacity(0.06),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                              color: WerColors.gold.withOpacity(0.3)),
                        ),
                  child: Text(g,
                      style: TextStyle(
                          color: sel ? Colors.black : textColor,
                          fontWeight:
                              sel ? FontWeight.bold : FontWeight.normal,
                          fontSize: 13)),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 20),

          _label('Bio (optional)', false, textColor),
          const SizedBox(height: 8),
          TextField(
            controller: _bioCtrl,
            maxLines: 3,
            maxLength: 200,
            style: const TextStyle(color: textColor),
            decoration: _decoration(
                hint: _isArtist
                    ? 'Tell fans about yourself...'
                    : 'Tell fans about your label...'),
          ),

          if (_isArtist) ...[
            const SizedBox(height: 8),
            _label('Signed to a label? (optional)', false, textColor),
            const SizedBox(height: 8),
            _field(
                controller: _labelTagCtrl,
                hint: 'Label name',
                icon: Icons.label_outline,
                maxLength: 40),
          ],

          const SizedBox(height: 16),
          GestureDetector(
            onTap: () {
              HapticFeedback.lightImpact();
              setState(() => _accepted = !_accepted);
            },
            child: Row(children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  gradient: _accepted
                      ? const LinearGradient(
                          colors: [WerColors.goldLight, WerColors.gold])
                      : null,
                  border: Border.all(
                      color: _accepted ? WerColors.gold : Colors.white30,
                      width: 2),
                ),
                child: _accepted
                    ? const Icon(Icons.check, color: Colors.black, size: 16)
                    : null,
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'I confirm these details are true and I accept the WER '
                  'Upload Terms (shown before every upload).',
                  style: TextStyle(
                      color: textColor,
                      fontSize: 13,
                      fontWeight: FontWeight.w500),
                ),
              ),
            ]),
          ),

          const SizedBox(height: 28),
          GestureDetector(
            onTap: _saving ? null : _submit,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 16),
              decoration: goldButtonDecoration(radius: 30),
              child: Center(
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            color: Colors.black, strokeWidth: 2))
                    : const Text('Open my Library',
                        style: TextStyle(
                            color: Colors.black,
                            fontWeight: FontWeight.bold,
                            fontSize: 16)),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  // ── Helpers ───────────────────────────────────────────────
  Widget? _nameSuffix() {
    switch (_nameStatus) {
      case _NameStatus.checking:
        return const Padding(
          padding: EdgeInsets.all(14),
          child: SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                  color: WerColors.gold, strokeWidth: 2)),
        );
      case _NameStatus.free:
        return const Icon(Icons.check_circle, color: WerColors.green);
      case _NameStatus.taken:
        return const Icon(Icons.cancel, color: Colors.redAccent);
      case _NameStatus.idle:
        return null;
    }
  }

  Widget _typeCard(String value, String emoji, String title, String sub) {
    final sel = _type == value;
    return GestureDetector(
      onTap: _saving
          ? null
          : () {
              HapticFeedback.selectionClick();
              setState(() => _type = value);
            },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: sel
            ? goldButtonDecoration(radius: 18)
            : BoxDecoration(
                color: Colors.white.withOpacity(0.05),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: WerColors.gold.withOpacity(0.3)),
              ),
        child: Column(children: [
          Text(emoji, style: const TextStyle(fontSize: 26)),
          const SizedBox(height: 4),
          Text(title,
              style: TextStyle(
                  color: sel ? Colors.black : WerColors.darkText,
                  fontWeight: FontWeight.bold,
                  fontSize: 15)),
          Text(sub,
              style: TextStyle(
                  color: sel ? Colors.black54 : WerColors.darkTextSub,
                  fontSize: 11)),
        ]),
      ),
    );
  }

  Widget _label(String text, bool required, Color color) {
    return Row(children: [
      Text(text,
          style: TextStyle(
              color: color, fontWeight: FontWeight.bold, fontSize: 14)),
      if (required) ...[
        const SizedBox(width: 4),
        const Text('*', style: TextStyle(color: WerColors.gold, fontSize: 16)),
      ],
    ]);
  }

  InputDecoration _decoration(
      {required String hint, IconData? icon, Widget? suffix}) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: WerColors.darkTextSub),
      prefixIcon: icon == null ? null : Icon(icon, color: WerColors.gold),
      suffixIcon: suffix,
      filled: true,
      fillColor: Colors.white.withOpacity(0.06),
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Colors.white12)),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: WerColors.gold, width: 2)),
      counterStyle: const TextStyle(color: WerColors.darkTextSub),
      contentPadding: const EdgeInsets.all(16),
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    int? maxLength,
    void Function(String)? onChanged,
    Widget? suffix,
  }) {
    return TextField(
      controller: controller,
      maxLength: maxLength,
      onChanged: onChanged,
      style: const TextStyle(color: WerColors.darkText),
      decoration: _decoration(hint: hint, icon: icon, suffix: suffix),
    );
  }
}