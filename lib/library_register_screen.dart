import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'theme.dart';
import 'supabase_service.dart';
import 'library_service.dart';
import 'east_africa_places.dart';

enum _NameStatus { idle, checking, free, taken }

enum _Step { type, photos, names, from, town, genre, bio }

// ─────────────────────────────────────────────────────────────
// LIBRARY REGISTRATION — done once. Opens the Studio afterwards.
// One question group per screen, with Back / Next at the bottom.
// Artist and Label have their own flows.
// Pops with `true` when the library was created.
// ─────────────────────────────────────────────────────────────
class LibraryRegisterScreen extends StatefulWidget {
  const LibraryRegisterScreen({super.key});
  @override
  State<LibraryRegisterScreen> createState() => _LibraryRegisterScreenState();
}

class _LibraryRegisterScreenState extends State<LibraryRegisterScreen> {
  int _stepIdx = 0;
  String _type = 'artist'; // 'artist' or 'label'

  File? _photo;
  File? _cover;

  final _nameCtrl = TextEditingController();
  final _legalCtrl = TextEditingController();
  final _fromCtrl = TextEditingController();
  final _bioCtrl = TextEditingController();
  final _townSearchCtrl = TextEditingController();
  final _customTownCtrl = TextEditingController();

  String _country = 'Uganda'; // artist: where they are from
  String _customCountry = 'Uganda';
  WerPlace? _place;
  bool _customTown = false;
  String? _genre;

  bool _accepted = false;
  bool _saving = false;
  bool _locating = false;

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

  List<_Step> get _steps => _isArtist
      ? const [
          _Step.type,
          _Step.photos,
          _Step.names,
          _Step.from,
          _Step.town,
          _Step.genre,
          _Step.bio
        ]
      : const [
          _Step.type,
          _Step.photos,
          _Step.names,
          _Step.town,
          _Step.genre,
          _Step.bio
        ];

  _Step get _step => _steps[_stepIdx.clamp(0, _steps.length - 1)];
  bool get _isLast => _stepIdx >= _steps.length - 1;

  @override
  void initState() {
    super.initState();
    _loadDraft();
  }

  @override
  void dispose() {
    _nameTimer?.cancel();
    _nameCtrl.dispose();
    _legalCtrl.dispose();
    _fromCtrl.dispose();
    _bioCtrl.dispose();
    _townSearchCtrl.dispose();
    _customTownCtrl.dispose();
    super.dispose();
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: WerColors.darkBg2,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ));
  }

  // ───────────────────────────────────────────────────────────
  // DRAFT — answers are kept if the person closes the app
  // (photos are not kept; they are asked for again)
  // ───────────────────────────────────────────────────────────
  String? get _draftKey {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    return uid == null ? null : 'wer_library_draft_$uid';
  }

  Future<void> _saveDraft() async {
    final key = _draftKey;
    if (key == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          key,
          jsonEncode({
            'type': _type,
            'step': _stepIdx,
            'stage': _nameCtrl.text,
            'legal': _legalCtrl.text,
            'from': _fromCtrl.text,
            'country': _country,
            'genre': _genre,
            'bio': _bioCtrl.text,
            'custom': _customTown,
            'customTown': _customTownCtrl.text,
            'customCountry': _customCountry,
            'place': _place?.key,
          }));
    } catch (_) {}
  }

  Future<void> _clearDraft() async {
    final key = _draftKey;
    if (key == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(key);
    } catch (_) {}
  }

  Future<void> _loadDraft() async {
    final key = _draftKey;
    if (key == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(key);
      if (raw == null) return;
      final m = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      if (!mounted) return;
      setState(() {
        _type = (m['type'] as String?) == 'label' ? 'label' : 'artist';
        _nameCtrl.text = (m['stage'] as String?) ?? '';
        _legalCtrl.text = (m['legal'] as String?) ?? '';
        _fromCtrl.text = (m['from'] as String?) ?? '';
        _country = (m['country'] as String?) ?? 'Uganda';
        _genre = m['genre'] as String?;
        _bioCtrl.text = (m['bio'] as String?) ?? '';
        _customTown = m['custom'] == true;
        _customTownCtrl.text = (m['customTown'] as String?) ?? '';
        _customCountry = (m['customCountry'] as String?) ?? 'Uganda';
        final pk = m['place'] as String?;
        if (pk != null) {
          for (final p in kWerPlaces) {
            if (p.key == pk) _place = p;
          }
        }
        final saved = (m['step'] as int?) ?? 0;
        _stepIdx = saved.clamp(0, _steps.length - 1);
      });
      if (_nameCtrl.text.trim().length >= 2) _onNameChanged(_nameCtrl.text);
    } catch (_) {}
  }

  bool get _hasProgress =>
      _stepIdx > 0 ||
      _photo != null ||
      _nameCtrl.text.trim().isNotEmpty ||
      _legalCtrl.text.trim().isNotEmpty;

  // ───────────────────────────────────────────────────────────
  // PHOTOS (profile = square, cover = wide)
  // ───────────────────────────────────────────────────────────
  Future<void> _pickImage({required bool cover}) async {
    try {
      final picked =
          await ImagePicker().pickImage(source: ImageSource.gallery);
      if (picked == null || !mounted) return;
      final cropped = await ImageCropper().cropImage(
        sourcePath: picked.path,
        aspectRatio: cover
            ? const CropAspectRatio(ratioX: 16, ratioY: 9)
            : const CropAspectRatio(ratioX: 1, ratioY: 1),
        uiSettings: [
          AndroidUiSettings(
            toolbarTitle: cover ? 'Crop Cover Photo' : 'Crop Photo',
            toolbarColor: WerColors.darkBg2,
            toolbarWidgetColor: WerColors.gold,
            activeControlsWidgetColor: WerColors.gold,
            backgroundColor: WerColors.darkBg1,
            lockAspectRatio: true,
          ),
          IOSUiSettings(
              title: cover ? 'Crop Cover Photo' : 'Crop Photo',
              aspectRatioLockEnabled: true,
              resetAspectRatioEnabled: false),
        ],
      );
      if (cropped != null && mounted) {
        setState(() {
          if (cover) {
            _cover = File(cropped.path);
          } else {
            _photo = File(cropped.path);
          }
        });
      }
    } catch (e) {
      _snack('Could not pick photo: $e');
    }
  }

  // ───────────────────────────────────────────────────────────
  // LIVE NAME CHECK
  // ───────────────────────────────────────────────────────────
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

  // ───────────────────────────────────────────────────────────
  // LOCATION
  // ───────────────────────────────────────────────────────────
  WerPlace? get _chosenPlace {
    if (_customTown) {
      final t = _customTownCtrl.text.trim();
      if (t.length < 2) return null;
      return WerPlace(t, '', _customCountry);
    }
    return _place;
  }

  Future<void> _useMyLocation() async {
    if (_locating) return;
    setState(() => _locating = true);
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        _snack('Location permission is off. Choose your town from the list.');
        return;
      }
      if (!await Geolocator.isLocationServiceEnabled()) {
        _snack('Turn on your phone location, or choose from the list.');
        return;
      }
      final pos =
          await Geolocator.getCurrentPosition().timeout(const Duration(seconds: 15));
      final near = nearestPlace(pos.latitude, pos.longitude);
      if (near == null) {
        _snack("We couldn't match your area. Choose your town from the list.");
      } else if (mounted) {
        setState(() {
          _place = near;
          _customTown = false;
        });
        _snack('Your area: ${near.label}');
      }
    } catch (_) {
      _snack('Could not get your location. Choose your town from the list.');
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  // ───────────────────────────────────────────────────────────
  // STEP RULES
  // ───────────────────────────────────────────────────────────
  bool _stepValid(_Step s) {
    switch (s) {
      case _Step.type:
        return true;
      case _Step.photos:
        return _photo != null;
      case _Step.names:
        return _nameCtrl.text.trim().length >= 2 &&
            _nameStatus != _NameStatus.taken &&
            _legalCtrl.text.trim().isNotEmpty;
      case _Step.from:
        return _fromCtrl.text.trim().isNotEmpty;
      case _Step.town:
        return _chosenPlace != null;
      case _Step.genre:
        return _genre != null;
      case _Step.bio:
        return _accepted;
    }
  }

  String _stepHint(_Step s) {
    switch (s) {
      case _Step.type:
        return '';
      case _Step.photos:
        return _isArtist
            ? 'A profile photo is required.'
            : 'A logo is required.';
      case _Step.names:
        if (_nameCtrl.text.trim().length < 2) {
          return _isArtist ? 'Enter your stage name.' : 'Enter your label name.';
        }
        if (_nameStatus == _NameStatus.taken) {
          return 'That name is already taken. Choose another.';
        }
        return _isArtist
            ? 'Enter your full legal name.'
            : "Enter the contact person's name.";
      case _Step.from:
        return 'Enter where you are from.';
      case _Step.town:
        return 'Choose your town.';
      case _Step.genre:
        return 'Choose your main genre.';
      case _Step.bio:
        return 'Please accept the terms to continue.';
    }
  }

  void _goTo(_Step s) {
    final i = _steps.indexOf(s);
    if (i >= 0) setState(() => _stepIdx = i);
  }

  void _next() {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    if (!_stepValid(_step)) {
      _snack(_stepHint(_step));
      return;
    }
    if (_isLast) {
      _submit();
      return;
    }
    HapticFeedback.selectionClick();
    setState(() => _stepIdx++);
    _saveDraft();
  }

  void _back() {
    if (_saving || _stepIdx == 0) return;
    FocusScope.of(context).unfocus();
    setState(() => _stepIdx--);
  }

  Future<bool> _confirmExit() async {
    if (!_hasProgress) return true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: WerColors.darkBg2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Leave registration?',
            style: GoogleFonts.manrope(
                color: WerColors.gold, fontWeight: FontWeight.w800)),
        content: const Text(
          'Your answers are saved. You can continue later. '
          'Photos will need to be added again.',
          style: TextStyle(color: Colors.white70, height: 1.5),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Stay',
                  style: TextStyle(color: WerColors.darkTextSub))),
          GestureDetector(
            onTap: () => Navigator.pop(ctx, true),
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              decoration: goldButtonDecoration(radius: 20),
              child: const Text('Leave',
                  style: TextStyle(
                      color: Colors.black, fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
    );
    if (leave == true) await _saveDraft();
    return leave == true;
  }

  // ───────────────────────────────────────────────────────────
  // SUBMIT
  // ───────────────────────────────────────────────────────────
  Future<void> _submit() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _snack('Please login first.');
      return;
    }
    final name = _nameCtrl.text.trim();
    final place = _chosenPlace;

    // Drafts can skip steps, so check everything again
    if (_photo == null) {
      _goTo(_Step.photos);
      _snack(_stepHint(_Step.photos));
      return;
    }
    if (name.length < 2 ||
        _nameStatus == _NameStatus.taken ||
        _legalCtrl.text.trim().isEmpty) {
      _goTo(_Step.names);
      _snack(_stepHint(_Step.names));
      return;
    }
    if (_isArtist && _fromCtrl.text.trim().isEmpty) {
      _goTo(_Step.from);
      _snack(_stepHint(_Step.from));
      return;
    }
    if (place == null) {
      _goTo(_Step.town);
      _snack(_stepHint(_Step.town));
      return;
    }
    if (_genre == null) {
      _goTo(_Step.genre);
      _snack(_stepHint(_Step.genre));
      return;
    }
    if (!_accepted) {
      _snack(_stepHint(_Step.bio));
      return;
    }

    final fromLabel =
        _isArtist ? _fromCtrl.text.trim() : '${place.name}, ${place.country}';
    final country = _isArtist ? _country : place.country;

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
          _isArtist
              ? 'Your stage name "$name" and your "from" place "$fromLabel" '
                  'are permanent. You will not be able to change them yourself later.'
              : 'Your label name "$name" is permanent. '
                  'You will not be able to change it yourself later.',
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
          _goTo(_Step.names);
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

      String? coverUrl;
      if (_cover != null) {
        coverUrl = await R2Service.upload(
          file: _cover!,
          folder: 'profiles',
          fileName: '${user.uid}_cover_$ts.jpg',
          contentType: 'image/jpeg',
        );
        // A failed cover upload should not stop registration
      }

      await LibraryService.create(
        uid: user.uid,
        type: _type,
        stageName: name,
        legalName: _legalCtrl.text,
        fromLabel: fromLabel,
        country: country,
        basedTown: place.name,
        basedDistrict: place.district,
        lat: place.lat,
        lng: place.lng,
        mainGenre: _genre!,
        bio: _bioCtrl.text,
        photoUrl: photoUrl,
        coverUrl: coverUrl,
      );

      await _clearDraft();
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _saving = false);
      _snack('$e'.replaceFirst('Exception: ', ''));
    }
  }

  // ───────────────────────────────────────────────────────────
  // UI
  // ───────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final total = _steps.length;
    final valid = _stepValid(_step);
    return WillPopScope(
      onWillPop: () async {
        if (_saving) return false;
        if (_stepIdx > 0) {
          _back();
          return false;
        }
        return _confirmExit();
      },
      child: Scaffold(
        backgroundColor: WerColors.darkBg1,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.close_rounded, color: WerColors.gold),
            onPressed: _saving
                ? null
                : () async {
                    if (await _confirmExit() && mounted) {
                      Navigator.pop(context, false);
                    }
                  },
          ),
          title: Text('Open a Library',
              style: GoogleFonts.manrope(
                  color: WerColors.gold,
                  fontWeight: FontWeight.w700,
                  fontSize: 18)),
          centerTitle: true,
          actions: [
            Center(
              child: Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Text('${_stepIdx + 1} of $total',
                    style: const TextStyle(
                        color: WerColors.darkTextSub, fontSize: 12)),
              ),
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(3),
            child: LinearProgressIndicator(
              value: (_stepIdx + 1) / total,
              minHeight: 3,
              backgroundColor: Colors.white12,
              valueColor: const AlwaysStoppedAnimation(WerColors.gold),
            ),
          ),
        ),
        body: SafeArea(
          child: Column(children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: KeyedSubtree(
                    key: ValueKey('${_type}_${_step.name}'),
                    child: _stepBody(_step),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Row(children: [
                if (_stepIdx > 0) ...[
                  Expanded(
                    child: GestureDetector(
                      onTap: _saving ? null : _back,
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(30),
                          border: Border.all(color: Colors.white24),
                        ),
                        child: const Center(
                          child: Text('Back',
                              style: TextStyle(
                                  color: WerColors.darkText,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 15)),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  flex: 2,
                  child: GestureDetector(
                    onTap: _saving ? null : _next,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      decoration: valid
                          ? goldButtonDecoration(radius: 30)
                          : BoxDecoration(
                              borderRadius: BorderRadius.circular(30),
                              color: Colors.white.withOpacity(0.08),
                            ),
                      child: Center(
                        child: _saving
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                    color: Colors.black, strokeWidth: 2))
                            : Text(_isLast ? 'Open my library' : 'Next',
                                style: TextStyle(
                                    color: valid
                                        ? Colors.black
                                        : Colors.white38,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15)),
                      ),
                    ),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _stepBody(_Step s) {
    switch (s) {
      case _Step.type:
        return _stepType();
      case _Step.photos:
        return _stepPhotos();
      case _Step.names:
        return _stepNames();
      case _Step.from:
        return _stepFrom();
      case _Step.town:
        return _stepTown();
      case _Step.genre:
        return _stepGenre();
      case _Step.bio:
        return _stepBio();
    }
  }

  // ── Step 1: type (plain list, no cards) ───────────────────
  Widget _stepType() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _title('Choose your library type', false,
          sub: 'Pick how you will use WER.'),
      const SizedBox(height: 8),
      Container(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Colors.white12)),
        ),
        child: Column(children: [
          _listRow('Artist', 'One person', _type == 'artist', () {
            HapticFeedback.selectionClick();
            setState(() => _type = 'artist');
          }),
          _listRow('Label', 'Manages artists', _type == 'label', () {
            HapticFeedback.selectionClick();
            setState(() => _type = 'label');
          }),
        ]),
      ),
    ]);
  }

  // ── Step 2: photos ────────────────────────────────────────
  Widget _stepPhotos() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _title(_isArtist ? 'Add your photos' : 'Add your logo and cover', true,
          sub: _isArtist
              ? 'Your profile photo is required. A cover photo is optional.'
              : 'Your logo is required. A cover photo is optional.'),
      const SizedBox(height: 20),
      Center(
        child: GestureDetector(
          onTap: _saving ? null : () => _pickImage(cover: false),
          child: Stack(children: [
            Container(
              width: 120,
              height: 120,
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
                      color: WerColors.gold, size: 36)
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
        child: Text(_isArtist ? 'Profile photo (required)' : 'Logo (required)',
            style: const TextStyle(color: WerColors.darkTextSub, fontSize: 12)),
      ),
      const SizedBox(height: 28),
      const Text('Cover photo (optional)',
          style: TextStyle(
              color: WerColors.darkText,
              fontWeight: FontWeight.bold,
              fontSize: 14)),
      const SizedBox(height: 4),
      const Text('Shown at the top of your profile.',
          style: TextStyle(color: WerColors.darkTextSub, fontSize: 11)),
      const SizedBox(height: 10),
      GestureDetector(
        onTap: _saving ? null : () => _pickImage(cover: true),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              color: Colors.white.withOpacity(0.06),
              border: Border.all(
                  color: _cover != null
                      ? WerColors.gold
                      : WerColors.gold.withOpacity(0.3)),
              image: _cover != null
                  ? DecorationImage(
                      image: FileImage(_cover!), fit: BoxFit.cover)
                  : null,
            ),
            child: _cover == null
                ? const Center(
                    child: Icon(Icons.add_photo_alternate_outlined,
                        color: WerColors.gold, size: 34))
                : Align(
                    alignment: Alignment.topRight,
                    child: GestureDetector(
                      onTap: () => setState(() => _cover = null),
                      child: Container(
                        margin: const EdgeInsets.all(8),
                        padding: const EdgeInsets.all(6),
                        decoration: const BoxDecoration(
                            shape: BoxShape.circle, color: Colors.black54),
                        child: const Icon(Icons.close,
                            color: Colors.white, size: 16),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    ]);
  }

  // ── Step 3: names ─────────────────────────────────────────
  Widget _stepNames() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _title(_isArtist ? 'What is your name' : 'Label details', true),
      const SizedBox(height: 20),
      _label(_isArtist ? 'Stage name' : 'Label name', true),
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
      const Text('Permanent. You cannot change it yourself later.',
          style: TextStyle(color: WerColors.darkTextSub, fontSize: 11)),
      const SizedBox(height: 20),
      _label(_isArtist ? 'Full legal name' : "Contact person's name", true),
      const Text('Private. Never shown to other users.',
          style: TextStyle(color: WerColors.darkTextSub, fontSize: 11)),
      const SizedBox(height: 8),
      _field(
          controller: _legalCtrl,
          hint: _isArtist ? 'Your real name' : 'Who we contact',
          icon: Icons.person_outline,
          maxLength: 60),
    ]);
  }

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

  // ── Step 4 (artist only): where I am from ─────────────────
  Widget _stepFrom() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _title('Where are you from', true,
          sub: 'Permanent. Shown on your profile.'),
      const SizedBox(height: 20),
      _label('Where I am from', true),
      const SizedBox(height: 8),
      _field(
          controller: _fromCtrl,
          hint: 'e.g. Masaka, Uganda',
          icon: Icons.place_outlined,
          maxLength: 40),
      const SizedBox(height: 8),
      _label('Country', true),
      const SizedBox(height: 8),
      _countryDropdown(_country, (v) => setState(() => _country = v)),
    ]);
  }

  Widget _countryDropdown(String value, void Function(String) onChanged) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.06),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white12),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          isExpanded: true,
          dropdownColor: WerColors.darkBg2,
          iconEnabledColor: WerColors.gold,
          style: const TextStyle(color: WerColors.darkText, fontSize: 15),
          items: _countries
              .map((c) => DropdownMenuItem(value: c, child: Text(c)))
              .toList(),
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ),
    );
  }

  // ── Step: town (where based now) ──────────────────────────
  Widget _stepTown() {
    final results = searchPlaces(_townSearchCtrl.text);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _title(
          _isArtist ? 'Where are you based now' : 'Where is your label based',
          true,
          sub: _isArtist
              ? 'People near you will find you. You can change this later.'
              : 'People near you will find your label.'),
      const SizedBox(height: 16),
      if (!_customTown) ...[
        _field(
          controller: _townSearchCtrl,
          hint: 'Search your town',
          icon: Icons.search_rounded,
        ),
        const SizedBox(height: 6),
        GestureDetector(
          onTap: _locating ? null : _useMyLocation,
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(children: [
              _locating
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          color: WerColors.gold, strokeWidth: 2))
                  : const Icon(Icons.my_location_rounded,
                      color: WerColors.gold, size: 18),
              const SizedBox(width: 10),
              const Text('Use my location',
                  style: TextStyle(
                      color: WerColors.gold,
                      fontWeight: FontWeight.w600,
                      fontSize: 14)),
            ]),
          ),
        ),
        Container(
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: Colors.white12)),
          ),
          child: Column(
            children: results
                .map((p) => _listRow(
                      p.name,
                      p.district.isEmpty || p.district == p.name
                          ? p.country
                          : '${p.district}, ${p.country}',
                      _place?.key == p.key,
                      () {
                        HapticFeedback.selectionClick();
                        FocusScope.of(context).unfocus();
                        setState(() => _place = p);
                      },
                    ))
                .toList(),
          ),
        ),
        if (results.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text('No town found.',
                style: TextStyle(color: WerColors.darkTextSub)),
          ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: () => setState(() {
            _customTown = true;
            _place = null;
          }),
          child: const Text('My town is not listed',
              style: TextStyle(color: WerColors.gold)),
        ),
      ] else ...[
        _label('Town or area', true),
        const SizedBox(height: 8),
        _field(
            controller: _customTownCtrl,
            hint: 'Type your town',
            icon: Icons.place_outlined,
            maxLength: 40),
        const SizedBox(height: 8),
        _label('Country', true),
        const SizedBox(height: 8),
        _countryDropdown(_customCountry, (v) => setState(() => _customCountry = v)),
        const SizedBox(height: 8),
        TextButton(
          onPressed: () => setState(() => _customTown = false),
          child: const Text('Back to the town list',
              style: TextStyle(color: WerColors.gold)),
        ),
      ],
    ]);
  }

  // ── Step: genre ───────────────────────────────────────────
  Widget _stepGenre() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _title(_isArtist ? 'Main genre' : 'Main genre of your label', true,
          sub: 'Pick the one that fits best.'),
      const SizedBox(height: 18),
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
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: sel
                  ? goldButtonDecoration(radius: 20)
                  : BoxDecoration(
                      color: Colors.white.withOpacity(0.06),
                      borderRadius: BorderRadius.circular(20),
                      border:
                          Border.all(color: WerColors.gold.withOpacity(0.3)),
                    ),
              child: Text(g,
                  style: TextStyle(
                      color: sel ? Colors.black : WerColors.darkText,
                      fontWeight: sel ? FontWeight.bold : FontWeight.normal,
                      fontSize: 13)),
            ),
          );
        }).toList(),
      ),
    ]);
  }

  // ── Step: bio + terms ─────────────────────────────────────
  Widget _stepBio() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _title(_isArtist ? 'Tell fans about yourself' : 'Tell fans about your label',
          false,
          sub: 'Optional. You can add this later.'),
      const SizedBox(height: 18),
      TextField(
        controller: _bioCtrl,
        maxLines: 5,
        maxLength: 200,
        style: const TextStyle(color: WerColors.darkText),
        decoration: _decoration(
            hint: _isArtist
                ? 'Tell fans about yourself...'
                : 'Tell fans about your label...'),
      ),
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
                  color: WerColors.darkText,
                  fontSize: 13,
                  fontWeight: FontWeight.w500),
            ),
          ),
        ]),
      ),
    ]);
  }

  // ───────────────────────────────────────────────────────────
  // HELPERS
  // ───────────────────────────────────────────────────────────
  Widget _title(String text, bool required, {String? sub}) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Flexible(
          child: Text(text,
              style: GoogleFonts.manrope(
                  color: WerColors.darkText,
                  fontSize: 22,
                  fontWeight: FontWeight.w800)),
        ),
        if (required) ...[
          const SizedBox(width: 4),
          const Text('*',
              style: TextStyle(color: Colors.redAccent, fontSize: 20)),
        ],
      ]),
      if (sub != null) ...[
        const SizedBox(height: 6),
        Text(sub,
            style: const TextStyle(
                color: WerColors.darkTextSub, fontSize: 13, height: 1.4)),
      ],
    ]);
  }

  // Plain list row: title, small text, radio dot. No card, no icon.
  Widget _listRow(String title, String sub, bool selected, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 2),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: Colors.white12)),
        ),
        child: Row(children: [
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: TextStyle(
                          color: selected
                              ? WerColors.gold
                              : WerColors.darkText,
                          fontSize: 17,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(sub,
                      style: const TextStyle(
                          color: WerColors.darkTextSub, fontSize: 12)),
                ]),
          ),
          Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                  color: selected ? WerColors.gold : Colors.white38,
                  width: 1.5),
            ),
            child: selected
                ? Center(
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: const BoxDecoration(
                          shape: BoxShape.circle, color: WerColors.gold),
                    ),
                  )
                : null,
          ),
        ]),
      ),
    );
  }

  Widget _label(String text, bool required) {
    return Row(children: [
      Text(text,
          style: const TextStyle(
              color: WerColors.darkText,
              fontWeight: FontWeight.bold,
              fontSize: 14)),
      if (required) ...[
        const SizedBox(width: 4),
        const Text('*', style: TextStyle(color: Colors.redAccent, fontSize: 16)),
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
      onChanged: (v) {
        onChanged?.call(v);
        setState(() {});
      },
      style: const TextStyle(color: WerColors.darkText),
      decoration: _decoration(hint: hint, icon: icon, suffix: suffix),
    );
  }
}