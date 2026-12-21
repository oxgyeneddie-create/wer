import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:just_audio/just_audio.dart' show AudioPlayer, ProcessingState;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:url_launcher/url_launcher.dart';
import 'theme.dart';
import 'globals.dart' show audioHandler;
import 'library_service.dart';
import 'release_service.dart';
import 'draft_service.dart';
import 'schedule_service.dart';
import 'upload_manager.dart';
import 'profile_screen.dart' show kPrivacyPolicyUrl;

// One song inside an upload (a single has one, an album/EP has many)
class _Track {
  File audio;
  String fileName;
  File? image; // optional own image, otherwise the release cover is used
  final TextEditingController title;
  _Track({required this.audio, required this.fileName, String? initialTitle})
      : title = TextEditingController(text: initialTitle ?? '');
  void dispose() => title.dispose();
}

// "02 Alina Buti (Beat).mp3" -> "Alina Buti (Beat)"
String _cleanTitle(String fileName) {
  var n = fileName.replaceAll(
      RegExp(r'\.(mp3|m4a|wav|flac|ogg|aac)$', caseSensitive: false), '');
  final stripped =
      n.replaceFirst(RegExp(r'^\s*\d{1,3}(\s*[-_.)\]]+\s*|\s+)'), '');
  if (stripped.trim().isNotEmpty) n = stripped;
  return n.replaceAll('_', ' ').trim();
}

// "02 Alina Buti.mp3" -> 2 (null when the file name has no number first)
int? _leadingNumber(String fileName) {
  final m = RegExp(r'^\s*(\d{1,3})(?=\s|[-_.)\]])').firstMatch(fileName);
  return m == null ? null : int.tryParse(m.group(1)!);
}

// ─────────────────────────────────────────────────────────────
// UPLOAD WIZARD
// 1 Type · 2 Files · 3 Tags · 4 Details · 5 Review & publish
// The upload itself runs in UploadManager, so this screen closes
// right away and you land back in My Catalog.
// ─────────────────────────────────────────────────────────────
class UploadWizardScreen extends StatefulWidget {
  final Map<String, dynamic> library; // the user's registered library
  final Map<String, dynamic>? draft; // a saved draft to continue (or null)
  const UploadWizardScreen({super.key, required this.library, this.draft});
  @override
  State<UploadWizardScreen> createState() => _UploadWizardScreenState();
}

class _UploadWizardScreenState extends State<UploadWizardScreen> {
  static const _stepNames = ['Type', 'Files', 'Tags', 'Details', 'Review'];
  static const _types = [
    {
      'name': 'Single',
      'icon': Icons.music_note_rounded,
      'sub': 'One song with its own cover'
    },
    {
      'name': 'Album',
      'icon': Icons.album_rounded,
      'sub': 'A full body of work, many songs, one cover'
    },
    {
      'name': 'EP',
      'icon': Icons.queue_music_rounded,
      'sub': 'A short project with several songs'
    },
    {
      'name': 'Collabo',
      'icon': Icons.people_alt_rounded,
      'sub': 'One song with other WER artists'
    },
  ];

  int _step = 0;
  late final PageController _page;
  late final String _draftId;

  // ── Step 1: type ─────────────────────────────────────────
  String _type = 'Single';
  bool get _isRelease => _type == 'Album' || _type == 'EP';
  bool get _isCollab => _type == 'Collabo';
  bool get _isLabel => widget.library['type'] == 'label';
  String get _libId => widget.library['id'].toString();
  String get _libName => (widget.library['stage_name'] ?? '') as String;

  List<Map<String, dynamic>> _roster = []; // label: accepted artists
  Map<String, dynamic>? _forArtist; // label: who the upload is for
  String? _pendingForArtistId; // from a draft, matched once the roster loads
  String? _myLabelId; // artist: the label that signed them

  // ── Step 2: files ────────────────────────────────────────
  final List<_Track> _tracks = [];
  File? _cover; // single cover, or album/EP cover
  final _releaseTitle = TextEditingController();
  final List<Map<String, dynamic>> _featured = [];
  final _featSearch = TextEditingController();
  List<Map<String, dynamic>> _featResults = [];
  bool _searching = false;

  // ── Preview player (listen before you upload) ────────────
  final AudioPlayer _preview = AudioPlayer();
  StreamSubscription? _previewSub;
  _Track? _previewTrack;

  // ── Step 3: tags ─────────────────────────────────────────
  String _genre = 'Afrobeats';
  final List<String> _moods = [];
  final List<String> _categories = [];
  final List<String> _regions = [];

  // ── Step 4: details ──────────────────────────────────────
  final _description = TextEditingController();
  final _lyrics = TextEditingController();
  final _studio = TextEditingController();
  final _credits = TextEditingController();
  final List<TextEditingController> _producers = [TextEditingController()];
  final List<TextEditingController> _writers = [TextEditingController()];

  // ── Step 5: review ───────────────────────────────────────
  bool _termsAccepted = false;
  bool _starting = false; // true while the draft copy is being saved
  late final TapGestureRecognizer _termsTap = TapGestureRecognizer()
    ..onTap = _openTerms;
  late final TapGestureRecognizer _privacyTap = TapGestureRecognizer()
    ..onTap = _openPrivacy;
  DateTime? _releaseAt; // null = go live right after upload

  static const _genres = [
    'Afrobeats', 'Bongo Flava', 'Dancehall', 'Gospel', 'Hip Hop',
    'R&B', 'Reggae', 'Afropop', 'Traditional', 'Luganda', 'Swahili',
    'Amapiano', 'Spoken Word', 'Educational', 'Other',
  ];
  static const _moodOptions = [
    '😌 Chill', '🔥 Hype', '💕 Romantic', '😢 Sad', '🎉 Party',
    '💪 Motivational', '✨ Spiritual', '🎞️ Nostalgic', '😤 Angry',
    '😊 Happy', '🎯 Focus', '🌙 Late Night',
  ];
  static const _categoryOptions = [
    '🎵 Default', '📚 School Songs', '🙏 Religious Songs',
    '🎙️ Podcasts/Audio Books',
  ];
  static const _regionOptions = [
    '🧭 Northern Region', '🏙️ Central Region', '🌅 Eastern Region',
    '🌄 Western Region', '🌊 Southern Region',
  ];
  // The emoji is only for display; the saved value is the name
  String _plain(String s) => s.substring(s.indexOf(' ') + 1);

  static const _blue = Color(0xFF5AA9FF);

  @override
  void initState() {
    super.initState();
    final d = widget.draft;
    _draftId = (d?['id'] as String?) ??
        DateTime.now().millisecondsSinceEpoch.toString();
    if (d != null) _restoreDraft(d);
    _page = PageController(initialPage: _step);
    _previewSub = _preview.playerStateStream.listen((s) {
      // When a preview reaches the end, rewind it so Play starts again
      if (s.processingState == ProcessingState.completed && s.playing) {
        _preview.pause();
        _preview.seek(Duration.zero);
      }
      if (mounted) setState(() {});
    });
    _loadContext();
  }

  Future<void> _loadContext() async {
    if (_isLabel) {
      final rows = await LibraryService.getLabelArtists(_libId);
      if (!mounted) return;
      setState(() {
        _roster = rows.where((r) => r['status'] == 'accepted').toList();
        final fa = _pendingForArtistId;
        if (fa != null) {
          for (final r in _roster) {
            if (r['id'].toString() == fa) {
              _forArtist = r;
              break;
            }
          }
        }
      });
    } else {
      final label = await LibraryService.getMyLabel(_libId);
      if (!mounted) return;
      setState(() => _myLabelId = label?['id']?.toString());
    }
  }

  @override
  void dispose() {
    _previewSub?.cancel();
    _preview.dispose();
    _termsTap.dispose();
    _privacyTap.dispose();
    _page.dispose();
    _releaseTitle.dispose();
    _featSearch.dispose();
    _description.dispose();
    _lyrics.dispose();
    _studio.dispose();
    _credits.dispose();
    for (final t in _tracks) t.dispose();
    for (final c in _producers) c.dispose();
    for (final c in _writers) c.dispose();
    super.dispose();
  }

  // ── Who the song belongs to ──────────────────────────────
  String get _artistName => _forArtist != null
      ? (_forArtist!['stage_name'] ?? _libName) as String
      : _libName;
  String get _songLibraryId =>
      (_forArtist?['artist_library_id'])?.toString() ?? _libId;
  String? get _songLabelId => _isLabel ? _libId : _myLabelId;

  // ═════════════════════════════════════════════════════════
  // PREVIEW PLAYER
  // ═════════════════════════════════════════════════════════
  void _stopPreview() {
    _previewTrack = null;
    _preview.stop();
  }

  Future<void> _togglePreview(_Track t) async {
    try {
      if (_previewTrack == t) {
        if (_preview.playing) {
          await _preview.pause();
        } else {
          _preview.play();
        }
        return;
      }
      // Pause the main WER player so two songs don't play together
      try {
        audioHandler.pause();
      } catch (_) {}
      await _preview.setFilePath(t.audio.path);
      _previewTrack = t;
      if (mounted) setState(() {});
      _preview.play();
    } catch (e) {
      _snack('Could not play this file.');
    }
  }

  // ═════════════════════════════════════════════════════════
  // DRAFTS
  // ═════════════════════════════════════════════════════════
  void _restoreDraft(Map<String, dynamic> d) {
    _type = (d['type'] ?? d['release_type'] ?? 'Single') as String;
    if (!_types.any((t) => t['name'] == _type)) _type = 'Single';
    _releaseTitle.text = (d['release_title'] ?? '') as String;
    _genre = (d['genre'] ?? 'Afrobeats') as String;
    _moods.addAll(List<String>.from(d['moods'] ?? const []));
    _categories.addAll(List<String>.from(d['categories'] ?? const []));
    _regions.addAll(List<String>.from(d['regions'] ?? const []));
    _description.text = (d['description'] ?? '') as String;
    _lyrics.text = (d['lyrics'] ?? '') as String;
    _studio.text = (d['studio'] ?? '') as String;
    _credits.text = (d['credits_text'] ?? '') as String;
    _pendingForArtistId = d['for_artist_id']?.toString();

    for (final raw in (d['featured'] as List?) ?? const []) {
      _featured.add(Map<String, dynamic>.from(raw as Map));
    }

    final producers = List<String>.from(d['producers'] ?? const []);
    if (producers.isNotEmpty) {
      for (final c in _producers) c.dispose();
      _producers
        ..clear()
        ..addAll(producers.map((p) => TextEditingController(text: p)));
    }
    final writers = List<String>.from(d['song_writers'] ?? const []);
    if (writers.isNotEmpty) {
      for (final c in _writers) c.dispose();
      _writers
        ..clear()
        ..addAll(writers.map((p) => TextEditingController(text: p)));
    }

    final coverPath = d['cover_path'] as String?;
    if (coverPath != null && File(coverPath).existsSync()) {
      _cover = File(coverPath);
    }

    final saved = (d['tracks'] as List?) ?? const [];
    for (final raw in saved) {
      final m = Map<String, dynamic>.from(raw as Map);
      final p = m['audio_path'] as String?;
      if (p == null || !File(p).existsSync()) continue;
      final t = _Track(
          audio: File(p),
          fileName: (m['name'] ?? 'audio') as String,
          initialTitle: (m['title'] ?? '') as String);
      final ip = m['image_path'] as String?;
      if (ip != null && File(ip).existsSync()) t.image = File(ip);
      _tracks.add(t);
    }
    // Drafts saved by the older single-song wizard
    if (saved.isEmpty) {
      final p = d['audio_path'] as String?;
      if (p != null && File(p).existsSync()) {
        _tracks.add(_Track(
            audio: File(p),
            fileName: (d['audio_name'] ?? 'audio') as String,
            initialTitle: (d['title'] ?? '') as String));
      }
    }
    _step = _tracks.isEmpty ? 0 : math.min((d['step'] as int?) ?? 0, 3);
    final ra = d['release_at'] as int?;
    if (ra != null) {
      final when = DateTime.fromMillisecondsSinceEpoch(ra);
      if (when.isAfter(DateTime.now())) _releaseAt = when;
    }
  }

  bool get _hasProgress =>
      _tracks.isNotEmpty ||
      _cover != null ||
      _releaseTitle.text.trim().isNotEmpty ||
      _description.text.trim().isNotEmpty;

  Future<void> _saveDraft() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final tracks = <Map<String, dynamic>>[];
    for (var i = 0; i < _tracks.length; i++) {
      final t = _tracks[i];
      final a = await DraftService.copyFile(
          user.uid, _draftId, t.audio, 'audio_$i');
      final im = t.image == null
          ? null
          : await DraftService.copyFile(
              user.uid, _draftId, t.image!, 'image_$i');
      tracks.add({
        'audio_path': a,
        'name': t.fileName,
        'title': t.title.text.trim(),
        'image_path': im,
      });
    }
    final coverPath = _cover == null
        ? null
        : await DraftService.copyFile(user.uid, _draftId, _cover!, 'cover');
    await DraftService.save(user.uid, {
      'id': _draftId,
      'type': _type,
      'title': _isRelease
          ? _releaseTitle.text.trim()
          : (_tracks.isEmpty ? '' : _tracks.first.title.text.trim()),
      'release_title': _releaseTitle.text.trim(),
      'genre': _genre,
      'moods': _moods,
      'categories': _categories,
      'regions': _regions,
      'description': _description.text.trim(),
      'lyrics': _lyrics.text.trim(),
      'studio': _studio.text.trim(),
      'credits_text': _credits.text.trim(),
      'producers': _clean(_producers),
      'song_writers': _clean(_writers),
      'for_artist_id': _forArtist?['id']?.toString(),
      'featured': _featured,
      'tracks': tracks,
      'cover_path': coverPath,
      'release_at': _releaseAt?.millisecondsSinceEpoch,
      'step': math.min(_step, 3),
    });
  }

  Future<void> _handleClose() async {
    if (!_hasProgress) {
      Navigator.pop(context);
      return;
    }
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: WerColors.darkBg2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Leave upload?',
            style: GoogleFonts.manrope(
                color: WerColors.gold, fontWeight: FontWeight.w800)),
        content: const Text(
            'Save this as a draft on your phone and finish it later?',
            style: TextStyle(color: Colors.white70, height: 1.5)),
        actionsAlignment: MainAxisAlignment.spaceBetween,
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, 'discard'),
              child: Text(widget.draft != null ? 'Discard changes' : 'Discard',
                  style: const TextStyle(color: Colors.redAccent))),
          TextButton(
              onPressed: () => Navigator.pop(ctx, 'keep'),
              child: const Text('Keep editing',
                  style: TextStyle(color: WerColors.darkTextSub))),
          GestureDetector(
            onTap: () => Navigator.pop(ctx, 'save'),
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: goldButtonDecoration(radius: 20),
              child: const Text('Save draft',
                  style: TextStyle(
                      color: Colors.black, fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
    );
    if (!mounted || choice == null || choice == 'keep') return;
    final messenger = ScaffoldMessenger.of(context);
    if (choice == 'save') {
      try {
        await _saveDraft();
        if (!mounted) return;
        Navigator.pop(context);
        messenger.showSnackBar(SnackBar(
          content: const Text('Saved to Drafts'),
          backgroundColor: WerColors.darkBg2,
          behavior: SnackBarBehavior.floating,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ));
      } catch (e) {
        _snack('Could not save draft: $e');
      }
    } else {
      Navigator.pop(context);
    }
  }

  // ═════════════════════════════════════════════════════════
  // NAVIGATION
  // ═════════════════════════════════════════════════════════
  void _snack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg,
          style: const TextStyle(
              color: Color(0xFFFF0000), fontWeight: FontWeight.w600)),
      backgroundColor: WerColors.darkBg2,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ));
  }

  void _go(int to) {
    _stopPreview();
    setState(() => _step = to);
    _page.animateToPage(to,
        duration: const Duration(milliseconds: 300), curve: Curves.easeInOut);
  }

  void _next() {
    if (_step == 1) {
      final err = _validateFiles();
      if (err != null) {
        _snack(err);
        return;
      }
    }
    if (_step == 4) {
      if (!_termsAccepted) {
        _snack('Please accept the Terms & Conditions to upload.');
        return;
      }
      _startUpload();
      return;
    }
    _go(_step + 1);
  }

  void _prev() {
    if (_step > 0) _go(_step - 1);
  }

  String? _validateFiles() {
    if (_isRelease) {
      if (_releaseTitle.text.trim().isEmpty) {
        return 'Please enter the $_type title.';
      }
      if (_tracks.isEmpty) return 'Add at least one song.';
      for (var i = 0; i < _tracks.length; i++) {
        if (_tracks[i].title.text.trim().isEmpty) {
          return 'Song ${i + 1} needs a title.';
        }
      }
    } else {
      if (_tracks.isEmpty) return 'Please select an audio file first.';
      if (_tracks.first.title.text.trim().isEmpty) {
        return 'Please enter a title.';
      }
      if (_isCollab && _featured.isEmpty) {
        return 'Tag at least one artist for a collabo.';
      }
    }
    return null;
  }

  void _setType(String type) {
    HapticFeedback.selectionClick();
    final wasRelease = _isRelease;
    setState(() {
      _type = type;
      if (wasRelease != _isRelease) {
        _stopPreview();
        for (final t in _tracks) t.dispose();
        _tracks.clear();
      }
      if (!_isCollab) {
        _featured.clear();
        _featResults = [];
      }
    });
  }

  // ═════════════════════════════════════════════════════════
  // PICKERS
  // ═════════════════════════════════════════════════════════
  Future<void> _pickAudio() async {
    final res = await FilePicker.platform
        .pickFiles(type: FileType.audio, allowMultiple: _isRelease);
    if (res == null) return;
    _stopPreview();

    final batch = <_Track>[];
    for (final f in res.files) {
      if (f.path == null) continue;
      batch.add(_Track(
          audio: File(f.path!),
          fileName: f.name,
          initialTitle: _cleanTitle(f.name)));
    }

    // Album / EP: put the new songs in order by the number at the start of
    // the file name (01, 02, 03...). You can still drag to reorder.
    if (_isRelease) {
      final indexed = batch.asMap().entries.toList();
      indexed.sort((a, b) {
        final na = _leadingNumber(a.value.fileName) ?? 9999;
        final nb = _leadingNumber(b.value.fileName) ?? 9999;
        final c = na.compareTo(nb);
        return c != 0 ? c : a.key.compareTo(b.key);
      });
      batch
        ..clear()
        ..addAll(indexed.map((e) => e.value));
    }

    setState(() {
      if (!_isRelease) {
        for (final t in _tracks) t.dispose();
        _tracks.clear();
      }
      _tracks.addAll(batch);
    });
  }

  Future<File?> _pickCropped() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.image);
    if (res == null || res.files.single.path == null) return null;
    final cropped = await ImageCropper().cropImage(
      sourcePath: res.files.single.path!,
      aspectRatio: const CropAspectRatio(ratioX: 1, ratioY: 1),
      uiSettings: [
        AndroidUiSettings(
          toolbarTitle: 'Crop Cover',
          toolbarColor: WerColors.darkBg2,
          toolbarWidgetColor: WerColors.gold,
          activeControlsWidgetColor: WerColors.gold,
          backgroundColor: WerColors.darkBg1,
          lockAspectRatio: true,
          hideBottomControls: false,
        ),
        IOSUiSettings(
          title: 'Crop Cover',
          doneButtonTitle: 'Done',
          cancelButtonTitle: 'Cancel',
          aspectRatioLockEnabled: true,
        ),
      ],
    );
    return cropped == null ? null : File(cropped.path);
  }

  Future<void> _pickCover() async {
    final f = await _pickCropped();
    if (f != null) setState(() => _cover = f);
  }

  Future<void> _pickTrackImage(_Track t) async {
    final f = await _pickCropped();
    if (f != null) setState(() => t.image = f);
  }

  Future<void> _searchFeatured(String q) async {
    if (q.trim().length < 2) {
      setState(() => _featResults = []);
      return;
    }
    setState(() => _searching = true);
    final r = await ReleaseService.searchArtists(q, excludeLibraryId: _libId);
    if (!mounted) return;
    setState(() {
      _featResults = r
          .where((a) => !_featured.any((f) => f['id'] == a['id']))
          .toList();
      _searching = false;
    });
  }

  // ═════════════════════════════════════════════════════════
  // UPLOAD: hand everything to UploadManager, then close
  // ═════════════════════════════════════════════════════════
  List<String> _clean(List<TextEditingController> l) =>
      l.map((c) => c.text.trim()).where((t) => t.isNotEmpty).toList();

  Future<void> _startUpload() async {
    if (_starting) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _snack('Please login to upload music.');
      return;
    }
    if (UploadManager.instance.busy) {
      _snack('Another upload is still running. Please wait for it to finish.');
      return;
    }
    if (_releaseAt != null &&
        _releaseAt!.isBefore(DateTime.now().add(const Duration(minutes: 2)))) {
      setState(() => _releaseAt = null);
      _snack('The release time has passed, so it will go live right after upload. Pick a new time if you still want to schedule it.');
      return;
    }
    _stopPreview();

    // Keep a draft copy BEFORE uploading. If the upload fails, the whole
    // thing stays in Drafts; if it works, the manager deletes the draft.
    _starting = true;
    String? draftId = widget.draft != null ? _draftId : null;
    try {
      await _saveDraft();
      draftId = _draftId;
    } catch (e) {
      debugPrint('Draft safety copy failed: $e');
    }
    _starting = false;
    if (!mounted) return;

    final collabNames = _featured
        .map((a) => (a['stage_name'] ?? '') as String)
        .where((s) => s.isNotEmpty)
        .join(', ');
    final collabIds = _isCollab
        ? _featured.map((a) => a['id'].toString()).toList()
        : <String>[];

    final job = UploadJob(
      draftId: draftId,
      type: _type,
      releaseTitle: _releaseTitle.text.trim(),
      artistName: _artistName,
      libraryId: _songLibraryId,
      labelLibraryId: _songLabelId,
      genre: _genre,
      moods: List<String>.from(_moods),
      categories: List<String>.from(_categories),
      regions: List<String>.from(_regions),
      producers: _clean(_producers),
      songWriters: _clean(_writers),
      description: _description.text.trim(),
      lyrics: _lyrics.text.trim(),
      studioName: _studio.text.trim(),
      credits: _credits.text,
      collaboratorNames: collabNames,
      collaboratorIds: collabIds,
      cover: _cover,
      releaseAt: _releaseAt,
      tracks: _tracks
          .map((t) => UploadTrack(
              audio: t.audio,
              title: t.title.text.trim(),
              image: t.image))
          .toList(),
    );

    // Grab the app-wide overlay BEFORE closing, so the WER badge and the
    // message keep showing after this screen is gone.
    final overlay = Navigator.of(context, rootNavigator: true).overlay;
    UploadManager.instance.start(job, overlay);
    Navigator.pop(context);
  }

  // ═════════════════════════════════════════════════════════
  // BUILD
  // ═════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final text = isDark ? WerColors.darkText : Colors.black87;
    final sub = isDark ? WerColors.darkTextSub : Colors.black54;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _handleClose();
      },
      child: Scaffold(
        backgroundColor: isDark ? WerColors.darkBg1 : const Color(0xFFF5F5F5),
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.close_rounded, color: WerColors.gold),
            onPressed: _handleClose,
          ),
          title: Text('Upload to WER',
              style: GoogleFonts.manrope(
                  color: WerColors.gold,
                  fontWeight: FontWeight.w700,
                  fontSize: 18)),
          centerTitle: true,
        ),
        body: Column(children: [
          _indicator(isDark, sub),
          Expanded(
              child: PageView(
            controller: _page,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              _stepType(isDark, text, sub),
              _stepFiles(isDark, text, sub),
              _stepTags(isDark, text, sub),
              _stepDetails(isDark, text, sub),
              _stepReview(isDark, text, sub),
            ],
          )),
          _navButtons(isDark),
        ]),
      ),
    );
  }

  Widget _indicator(bool isDark, Color sub) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(
        children: _stepNames.asMap().entries.map((e) {
          final active = e.key == _step;
          final done = e.key < _step;
          return Expanded(
              child: Row(children: [
            Expanded(
                child: Column(children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: active || done
                      ? const LinearGradient(
                          colors: [WerColors.goldLight, WerColors.gold])
                      : null,
                  color: active || done
                      ? null
                      : (isDark ? Colors.white12 : Colors.black12),
                ),
                child: Center(
                    child: done
                        ? const Icon(Icons.check, color: Colors.black, size: 14)
                        : Text('${e.key + 1}',
                            style: TextStyle(
                                color: active ? Colors.black : sub,
                                fontWeight: FontWeight.bold,
                                fontSize: 12))),
              ),
              const SizedBox(height: 3),
              Text(e.value,
                  style: TextStyle(
                      color: active ? WerColors.gold : sub,
                      fontSize: 9,
                      fontWeight:
                          active ? FontWeight.bold : FontWeight.normal)),
            ])),
            if (e.key < _stepNames.length - 1)
              Expanded(
                  child: Container(
                height: 2,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  gradient: e.key < _step
                      ? const LinearGradient(
                          colors: [WerColors.goldLight, WerColors.gold])
                      : null,
                  color: e.key < _step
                      ? null
                      : (isDark ? Colors.white12 : Colors.black12),
                  borderRadius: BorderRadius.circular(2),
                ),
              )),
          ]));
        }).toList(),
      ),
    );
  }

  Widget _navButtons(bool isDark) {
    final lastLocked = _step == 4 && !_termsAccepted;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Row(children: [
        if (_step > 0) ...[
          Expanded(
              child: GestureDetector(
            onTap: _prev,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 16),
              decoration: BoxDecoration(
                color:
                    isDark ? Colors.white10 : Colors.black.withOpacity(0.06),
                borderRadius: BorderRadius.circular(30),
                border:
                    Border.all(color: isDark ? Colors.white24 : Colors.black12),
              ),
              child: Center(
                  child: Text('← Back',
                      style: TextStyle(
                          color: isDark ? WerColors.gold : Colors.black87,
                          fontWeight: FontWeight.w700))),
            ),
          )),
          const SizedBox(width: 12),
        ],
        Expanded(
            flex: 2,
            child: GestureDetector(
              onTap: _next,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 16),
                decoration: lastLocked
                    ? BoxDecoration(
                        borderRadius: BorderRadius.circular(30),
                        color: Colors.grey.withOpacity(0.3))
                    : goldButtonDecoration(radius: 30),
                child: Center(
                    child: Text(
                  _step == 4
                      ? (_releaseAt != null ? 'Upload & schedule' : 'Upload now')
                      : 'Next →',
                  style: TextStyle(
                      color: lastLocked ? Colors.grey : Colors.black,
                      fontWeight: FontWeight.bold,
                      fontSize: 16),
                )),
              ),
            )),
      ]),
    );
  }

  // ═════════════════════════════════════════════════════════
  // STEP 1 — TYPE
  // ═════════════════════════════════════════════════════════
  Widget _stepType(bool isDark, Color text, Color sub) {
    final divider = isDark ? Colors.white12 : Colors.black12;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _title('What are you releasing?', 'Choose one to get started', sub),
        const SizedBox(height: 12),
        ..._types.asMap().entries.map((e) {
          final t = e.value;
          final sel = _type == t['name'];
          final isLast = e.key == _types.length - 1;
          return InkWell(
            onTap: () => _setType(t['name'] as String),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 18),
              decoration: BoxDecoration(
                border: isLast
                    ? null
                    : Border(bottom: BorderSide(color: divider, width: 1)),
              ),
              child: Row(children: [
                Icon(t['icon'] as IconData,
                    color: sel ? WerColors.gold : sub, size: 26),
                const SizedBox(width: 18),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(t['name'] as String,
                          style: TextStyle(
                              color: sel ? WerColors.gold : text,
                              fontWeight:
                                  sel ? FontWeight.bold : FontWeight.w600,
                              fontSize: 17)),
                      const SizedBox(height: 2),
                      Text(t['sub'] as String,
                          style: TextStyle(color: sub, fontSize: 12)),
                    ])),
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 200),
                  opacity: sel ? 1 : 0,
                  child: const Icon(Icons.check_rounded,
                      color: WerColors.gold, size: 24),
                ),
              ]),
            ),
          );
        }),
        if (_isLabel) ...[
          const SizedBox(height: 28),
          _label('Upload for', text),
          Text('Pick one of your signed artists, or release under the label',
              style: TextStyle(color: sub, fontSize: 11)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            _chip('🏷️ $_libName (label)', _forArtist == null, isDark, text,
                () => setState(() => _forArtist = null)),
            ..._roster.map((r) => _chip(
                (r['stage_name'] ?? '') as String,
                _forArtist != null && _forArtist!['id'] == r['id'],
                isDark,
                text,
                () => setState(() => _forArtist = r))),
          ]),
        ],
      ]),
    );
  }

  // ═════════════════════════════════════════════════════════
  // STEP 2 — FILES
  // ═════════════════════════════════════════════════════════
  Widget _stepFiles(bool isDark, Color text, Color sub) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _title(
            _isRelease ? 'Your $_type' : 'Your song',
            _isRelease
                ? 'Add the cover and all the songs'
                : 'Add the audio and the cover',
            sub),
        const SizedBox(height: 16),
        _rightsNotice(),
        const SizedBox(height: 20),

        // Small cover square, with the title (album/EP) beside it
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 104, child: _coverBox(isDark, sub)),
          const SizedBox(width: 14),
          Expanded(
            child: _isRelease
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                        _label('$_type title *', text),
                        const SizedBox(height: 8),
                        _field(_releaseTitle, 'e.g. Kampala Nights',
                            Icons.album_outlined, isDark,
                            maxLength: 60),
                      ])
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                        _label('Cover image', text),
                        const SizedBox(height: 4),
                        Text('Square crop. Tap the box to add or change it.',
                            style: TextStyle(
                                color: sub, fontSize: 11, height: 1.4)),
                      ]),
          ),
        ]),
        const SizedBox(height: 24),

        if (!_isRelease) ...[
          _label('🎵 Audio file *', text),
          const SizedBox(height: 8),
          _audioBox(isDark, sub),
          if (_tracks.isNotEmpty) ...[
            const SizedBox(height: 10),
            Align(
                alignment: Alignment.centerLeft,
                child: _previewButton(_tracks.first)),
            const SizedBox(height: 16),
            _label('Title *', text),
            const SizedBox(height: 8),
            _field(_tracks.first.title, 'Song title', Icons.title, isDark,
                maxLength: 60),
          ],
        ] else ...[
          Row(children: [
            Expanded(child: _label('🎵 Songs * (${_tracks.length})', text)),
            GestureDetector(
              onTap: _pickAudio,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: goldButtonDecoration(radius: 20),
                child: const Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.add, color: Colors.black, size: 16),
                  SizedBox(width: 4),
                  Text('Add songs',
                      style: TextStyle(
                          color: Colors.black,
                          fontWeight: FontWeight.bold,
                          fontSize: 12)),
                ]),
              ),
            ),
          ]),
          const SizedBox(height: 4),
          Text(
              'Select several files at once. Drag to reorder. Tap play to listen. Each song can have its own image; without one it uses the $_type cover.',
              style: TextStyle(color: sub, fontSize: 11, height: 1.4)),
          const SizedBox(height: 10),
          if (_tracks.isEmpty)
            GestureDetector(
              onTap: _pickAudio,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(28),
                decoration: _boxDeco(isDark, false),
                child: Column(children: [
                  const Icon(Icons.cloud_upload_outlined,
                      color: WerColors.gold, size: 36),
                  const SizedBox(height: 8),
                  Text('Tap to select your songs',
                      style: TextStyle(color: sub)),
                ]),
              ),
            )
          else
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              itemCount: _tracks.length,
              onReorder: (oldI, newI) {
                setState(() {
                  if (newI > oldI) newI -= 1;
                  final t = _tracks.removeAt(oldI);
                  _tracks.insert(newI, t);
                });
              },
              itemBuilder: (_, i) => _trackTile(i, isDark, text, sub),
            ),
        ],

        if (_isCollab) ...[
          const SizedBox(height: 24),
          _label('👥 Featured artists *', text),
          Text('Tag WER artists. Their names open their profile.',
              style: TextStyle(color: sub, fontSize: 11)),
          const SizedBox(height: 10),
          _field(_featSearch, 'Search artist by name...', Icons.search, isDark,
              onChanged: _searchFeatured),
          if (_searching)
            const Padding(
                padding: EdgeInsets.all(8),
                child: Center(
                    child: CircularProgressIndicator(
                        color: WerColors.gold, strokeWidth: 2))),
          if (_featResults.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 4),
              decoration: BoxDecoration(
                  color: isDark ? WerColors.darkBg2 : Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                      color: Colors.white.withOpacity(isDark ? 0.1 : 0.4))),
              child: Column(
                  children: _featResults
                      .map((a) => ListTile(
                            leading: _avatar(a['photo_url'] as String?,
                                (a['stage_name'] ?? 'A') as String, 18),
                            title: Text((a['stage_name'] ?? '') as String,
                                style: TextStyle(
                                    color: text, fontWeight: FontWeight.w600)),
                            subtitle: Text((a['based_town'] ?? '') as String,
                                style: TextStyle(color: sub, fontSize: 12)),
                            onTap: () => setState(() {
                              _featured.add(a);
                              _featResults = [];
                              _featSearch.clear();
                            }),
                          ))
                      .toList()),
            ),
          if (_featured.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _featured
                  .map((a) => Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                            color: WerColors.gold.withOpacity(0.12),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                                color: WerColors.gold.withOpacity(0.4))),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          _avatar(a['photo_url'] as String?,
                              (a['stage_name'] ?? 'A') as String, 12),
                          const SizedBox(width: 6),
                          Text((a['stage_name'] ?? '') as String,
                              style: const TextStyle(
                                  color: WerColors.gold,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12)),
                          const SizedBox(width: 4),
                          GestureDetector(
                              onTap: () =>
                                  setState(() => _featured.remove(a)),
                              child: const Icon(Icons.close,
                                  color: WerColors.gold, size: 14)),
                        ]),
                      ))
                  .toList(),
            ),
          ],
        ],
      ]),
    );
  }

  Widget _trackTile(int i, bool isDark, Color text, Color sub) {
    final t = _tracks[i];
    final playing = _previewTrack == t && _preview.playing;
    return Container(
      key: ObjectKey(t),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
      decoration: _boxDeco(isDark, false),
      child: Row(children: [
        ReorderableDragStartListener(
          index: i,
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 6),
            child: Icon(Icons.drag_indicator, color: WerColors.gold, size: 22),
          ),
        ),
        Text('${i + 1}',
            style: TextStyle(color: sub, fontWeight: FontWeight.bold)),
        const SizedBox(width: 8),
        GestureDetector(
          onTap: () => _pickTrackImage(t),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              width: 46,
              height: 46,
              child: t.image != null
                  ? Image.file(t.image!, fit: BoxFit.cover)
                  : (_cover != null
                      ? Opacity(
                          opacity: 0.45,
                          child: Image.file(_cover!, fit: BoxFit.cover))
                      : Container(
                          color: WerColors.gold.withOpacity(0.12),
                          child: const Icon(Icons.add_photo_alternate_outlined,
                              color: WerColors.gold, size: 20))),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: TextField(
            controller: t.title,
            style: TextStyle(color: text, fontSize: 14),
            decoration: InputDecoration(
              hintText: 'Song title',
              hintStyle: TextStyle(color: sub),
              isDense: true,
              border: InputBorder.none,
            ),
          ),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          icon: Icon(
              playing
                  ? Icons.pause_circle_filled_rounded
                  : Icons.play_circle_fill_rounded,
              color: WerColors.gold,
              size: 30),
          onPressed: () => _togglePreview(t),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.close, color: Colors.redAccent, size: 18),
          onPressed: () => setState(() {
            if (_previewTrack == t) _stopPreview();
            _tracks.removeAt(i).dispose();
          }),
        ),
      ]),
    );
  }

  Widget _previewButton(_Track t) {
    final playing = _previewTrack == t && _preview.playing;
    return GestureDetector(
      onTap: () => _togglePreview(t),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
            color: WerColors.gold.withOpacity(0.08),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: WerColors.gold.withOpacity(0.3))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              color: WerColors.gold, size: 18),
          const SizedBox(width: 6),
          Text(playing ? 'Pause preview' : 'Play preview',
              style: const TextStyle(
                  color: WerColors.gold,
                  fontSize: 12,
                  fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }

  Widget _audioBox(bool isDark, Color sub) {
    final has = _tracks.isNotEmpty;
    return GestureDetector(
      onTap: _pickAudio,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(22),
        decoration: _boxDeco(isDark, has),
        child: Column(children: [
          Icon(has ? Icons.audio_file_rounded : Icons.cloud_upload_outlined,
              color: WerColors.gold, size: 34),
          const SizedBox(height: 8),
          Text(has ? _tracks.first.fileName : 'Tap to select audio file',
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  color: has ? WerColors.gold : sub,
                  fontWeight: has ? FontWeight.bold : FontWeight.normal)),
        ]),
      ),
    );
  }

  // Small square cover box
  Widget _coverBox(bool isDark, Color sub) {
    return GestureDetector(
      onTap: _pickCover,
      child: AspectRatio(
        aspectRatio: 1,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Container(
            decoration: _boxDeco(isDark, _cover != null),
            child: _cover == null
                ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(Icons.add_photo_alternate_outlined,
                        color: WerColors.gold.withOpacity(0.7), size: 30),
                    const SizedBox(height: 6),
                    Text('Add cover',
                        style: TextStyle(color: sub, fontSize: 11)),
                  ])
                : Stack(fit: StackFit.expand, children: [
                    Image.file(_cover!, fit: BoxFit.cover),
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Container(
                        padding: const EdgeInsets.all(5),
                        decoration: goldButtonDecoration(radius: 14),
                        child: const Icon(Icons.crop,
                            color: Colors.black, size: 13),
                      ),
                    ),
                  ]),
          ),
        ),
      ),
    );
  }

  Widget _rightsNotice() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: WerColors.gold.withOpacity(0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: WerColors.gold.withOpacity(0.3)),
        ),
        child: Row(children: [
          const Icon(Icons.verified_user_rounded,
              color: WerColors.gold, size: 16),
          const SizedBox(width: 10),
          const Expanded(
              child: Text(
            'By uploading, you confirm: I own this work or have full rights to distribute it.',
            style: TextStyle(color: _blue, fontSize: 12, height: 1.4),
          )),
        ]),
      );

  // ═════════════════════════════════════════════════════════
  // STEP 3 — TAGS
  // ═════════════════════════════════════════════════════════
  Widget _stepTags(bool isDark, Color text, Color sub) {
    Widget group(String title, String note, List<String> options,
        List<String> selected) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _label(title, text),
        Text(note, style: TextStyle(color: sub, fontSize: 11)),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: options.map((o) {
            final name = _plain(o);
            final sel = selected.contains(name);
            return _chip(o, sel, isDark, text, () {
              HapticFeedback.selectionClick();
              setState(() => sel ? selected.remove(name) : selected.add(name));
            });
          }).toList(),
        ),
        const SizedBox(height: 22),
      ]);
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _title('Tags', 'Help fans discover your music', sub),
        const SizedBox(height: 18),
        _label('🎼 Genre *', text),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _genres
              .map((g) => _chip(g, _genre == g, isDark, text, () {
                    HapticFeedback.selectionClick();
                    setState(() => _genre = g);
                  }))
              .toList(),
        ),
        const SizedBox(height: 22),
        group('🎭 Mood / Vibe', 'Used for discovery only, not shown publicly',
            _moodOptions, _moods),
        group('📂 Category', 'Used for discovery only, not shown publicly',
            _categoryOptions, _categories),
        group('🗺️ Regions', 'Used for discovery only, not shown publicly',
            _regionOptions, _regions),
      ]),
    );
  }

  // ═════════════════════════════════════════════════════════
  // STEP 4 — DETAILS
  // ═════════════════════════════════════════════════════════
  Widget _stepDetails(bool isDark, Color text, Color sub) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _title('Details', 'All optional. The more you add, the better it looks',
            sub),
        const SizedBox(height: 18),
        _label('📝 Description', text),
        Text('Shown in the player while the song plays',
            style: TextStyle(color: sub, fontSize: 11)),
        const SizedBox(height: 8),
        _multiline(_description, 'Tell fans the story behind this...', 3,
            isDark),
        const SizedBox(height: 20),
        _nameList('🎛️ Producers', _producers, 'Producer name', 'Add producer',
            Icons.person_outline, isDark),
        const SizedBox(height: 16),
        _nameList('✍️ Song writers', _writers, 'Song writer name',
            'Add song writer', Icons.edit_outlined, isDark),
        const SizedBox(height: 16),
        _label('🏠 Studio name', text),
        const SizedBox(height: 8),
        _field(_studio, 'e.g. Studio One Kampala', Icons.business_outlined,
            isDark),
        const SizedBox(height: 16),
        _label('🙌 Credits & shout-outs', text),
        const SizedBox(height: 8),
        _multiline(_credits, 'Thank people, mention who helped...', 3, isDark),
        if (!_isRelease) ...[
          const SizedBox(height: 16),
          _label('🎤 Lyrics', text),
          const SizedBox(height: 8),
          _multiline(_lyrics,
              'Add lyrics (supports LRC format for auto-sync)...', 5, isDark),
        ],
      ]),
    );
  }

  Widget _nameList(String title, List<TextEditingController> ctrls,
      String hint, String addLabel, IconData icon, bool isDark) {
    final text = isDark ? WerColors.darkText : Colors.black87;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _label(title, text),
      const SizedBox(height: 8),
      ...ctrls.asMap().entries.map((e) => Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              Expanded(child: _field(e.value, hint, icon, isDark)),
              if (e.key > 0) ...[
                const SizedBox(width: 8),
                GestureDetector(
                    onTap: () => setState(() {
                          ctrls[e.key].dispose();
                          ctrls.removeAt(e.key);
                        }),
                    child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.red.withOpacity(0.15),
                            border:
                                Border.all(color: Colors.red.withOpacity(0.4))),
                        child:
                            const Icon(Icons.remove, color: Colors.red, size: 18))),
              ],
            ]),
          )),
      GestureDetector(
        onTap: () => setState(() => ctrls.add(TextEditingController())),
        child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
                color: WerColors.gold.withOpacity(0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: WerColors.gold.withOpacity(0.3))),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.add, color: WerColors.gold, size: 16),
              const SizedBox(width: 6),
              Text(addLabel,
                  style: const TextStyle(
                      color: WerColors.gold,
                      fontSize: 12,
                      fontWeight: FontWeight.w600)),
            ])),
      ),
    ]);
  }

  // ═════════════════════════════════════════════════════════
  // STEP 5 — REVIEW & TERMS
  // ═════════════════════════════════════════════════════════
  Widget _releaseChoice(String label, bool on, bool isDark, Color text,
      VoidCallback onTap) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      child: Container(
        height: 46,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? WerColors.gold.withOpacity(0.18) : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
              color: on ? WerColors.gold : Colors.white.withOpacity(0.2)),
        ),
        child: Text(label,
            style: TextStyle(
                color: on ? WerColors.gold : text,
                fontWeight: FontWeight.w700,
                fontSize: 14)),
      ),
    );
  }

  Widget _stepReview(bool isDark, Color text, Color sub) {
    final title = _isRelease
        ? _releaseTitle.text.trim()
        : (_tracks.isEmpty ? '' : _tracks.first.title.text.trim());
    Widget row(String k, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
                width: 82,
                child: Text(k, style: TextStyle(color: sub, fontSize: 12))),
            Expanded(
                child: Text(v,
                    style: TextStyle(
                        color: text,
                        fontSize: 13,
                        fontWeight: FontWeight.w600))),
          ]),
        );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _title('Review & publish', 'Check everything before it goes live', sub),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: _boxDeco(isDark, false),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: 84,
                height: 84,
                child: _cover != null
                    ? Image.file(_cover!, fit: BoxFit.cover)
                    : Container(
                        color: WerColors.gold.withOpacity(0.15),
                        child: const Icon(Icons.music_note,
                            color: WerColors.gold, size: 36)),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
              row('Type', _type),
              row('Title', title),
              row('Artist', _artistName),
              if (_isRelease) row('Songs', '${_tracks.length}'),
              if (_isCollab && _featured.isNotEmpty)
                row('With',
                    _featured.map((a) => a['stage_name']).join(', ')),
              row('Genre', _genre),
              row('Access', 'Free to stream'),
              row('Release',
                  _releaseAt == null
                      ? 'Right after upload'
                      : ScheduleService.label(_releaseAt!)),
            ])),
          ]),
        ),
        const SizedBox(height: 20),
        _label('When should it go live?', text),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: _releaseChoice('Right away', _releaseAt == null, isDark, text, () {
            setState(() => _releaseAt = null);
          })),
          const SizedBox(width: 10),
          Expanded(child: _releaseChoice('Schedule', _releaseAt != null, isDark, text, () async {
            final picked = await ScheduleService.pickReleaseTime(context,
                initial: _releaseAt);
            if (picked != null && mounted) setState(() => _releaseAt = picked);
          })),
        ]),
        if (_releaseAt != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: _boxDeco(isDark, false),
            child: Row(children: [
              const Icon(Icons.schedule_rounded, color: WerColors.gold, size: 20),
              const SizedBox(width: 10),
              Expanded(
                  child: Text(
                      'Goes live ${ScheduleService.label(_releaseAt!)}. Until then only you can see it.',
                      style: TextStyle(color: text, fontSize: 12.5, height: 1.4))),
              GestureDetector(
                onTap: () async {
                  final picked = await ScheduleService.pickReleaseTime(context,
                      initial: _releaseAt);
                  if (picked != null && mounted) setState(() => _releaseAt = picked);
                },
                child: const Text('Change',
                    style: TextStyle(
                        color: WerColors.gold, fontWeight: FontWeight.w700, fontSize: 12.5)),
              ),
            ]),
          ),
        ],
        const SizedBox(height: 20),
        _label('Before you upload', text),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
          decoration: BoxDecoration(
            color: isDark
                ? Colors.white.withOpacity(0.04)
                : Colors.black.withOpacity(0.03),
            borderRadius: BorderRadius.circular(16),
            border:
                Border.all(color: Colors.white.withOpacity(isDark ? 0.08 : 0.3)),
          ),
          child: Column(children: [
            _termPoint('You keep full ownership of your music.', text),
            _termPoint(
                'WER can host, stream and promote it inside the app, with no extra payment.',
                text),
            _termPoint(
                'You confirm you own this work or have permission to release it.',
                text),
            _termPoint(
                'WER is free to use and does not guarantee earnings.', text),
          ]),
        ),
        const SizedBox(height: 16),
        GestureDetector(
          onTap: () {
            HapticFeedback.lightImpact();
            setState(() => _termsAccepted = !_termsAccepted);
          },
          child: Row(children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                gradient: _termsAccepted
                    ? const LinearGradient(
                        colors: [WerColors.goldLight, WerColors.gold])
                    : null,
                border: Border.all(
                    color: _termsAccepted
                        ? WerColors.gold
                        : Colors.white.withOpacity(isDark ? 0.3 : 0.5),
                    width: 2),
              ),
              child: _termsAccepted
                  ? const Icon(Icons.check, color: Colors.black, size: 16)
                  : null,
            ),
            const SizedBox(width: 12),
            Expanded(
                child: Text.rich(
              TextSpan(
                style: TextStyle(
                    color: text,
                    fontSize: 13,
                    height: 1.5,
                    fontWeight: FontWeight.w500),
                children: [
                  const TextSpan(text: 'I have read and agree to the WER '),
                  TextSpan(
                      text: 'Terms & Conditions',
                      recognizer: _termsTap,
                      style: const TextStyle(
                          color: _blue,
                          decoration: TextDecoration.underline,
                          decorationColor: _blue)),
                  const TextSpan(text: ' and '),
                  TextSpan(
                      text: 'Privacy Policy',
                      recognizer: _privacyTap,
                      style: const TextStyle(
                          color: _blue,
                          decoration: TextDecoration.underline,
                          decorationColor: _blue)),
                  const TextSpan(text: '.'),
                ],
              ),
            )),
          ]),
        ),
        if (!_termsAccepted) ...[
          const SizedBox(height: 8),
          Text('You must accept the terms to upload.',
              style:
                  TextStyle(color: Colors.red.withOpacity(0.8), fontSize: 11)),
        ],
      ]),
    );
  }

  // Short plain-words point in the "Before you upload" card
  Widget _termPoint(String t, Color text) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Container(
                width: 5,
                height: 5,
                decoration: const BoxDecoration(
                    color: WerColors.gold, shape: BoxShape.circle)),
          ),
          const SizedBox(width: 10),
          Expanded(
              child: Text(t,
                  style: TextStyle(color: text, fontSize: 12.5, height: 1.45))),
        ]),
      );

  void _openTerms() {
    Navigator.push(
        context, MaterialPageRoute(builder: (_) => const _TermsScreen()));
  }

  Future<void> _openPrivacy() async {
    var opened = false;
    if (kPrivacyPolicyUrl.isNotEmpty) {
      try {
        opened = await launchUrl(Uri.parse(kPrivacyPolicyUrl),
            mode: LaunchMode.externalApplication);
      } catch (_) {}
    }
    if (!opened && mounted) _snack('Could not open the Privacy Policy.');
  }

  // ═════════════════════════════════════════════════════════
  // SMALL HELPERS
  // ═════════════════════════════════════════════════════════
  Widget _title(String t, String s, Color sub) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(t,
            style: GoogleFonts.manrope(
                color: WerColors.gold,
                fontSize: 22,
                fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(s, style: TextStyle(color: sub, fontSize: 13)),
      ]);

  Widget _label(String t, Color text) => Text(t,
      style:
          TextStyle(color: text, fontWeight: FontWeight.bold, fontSize: 14));

  BoxDecoration _boxDeco(bool isDark, bool highlighted) => BoxDecoration(
        color: isDark
            ? Colors.white.withOpacity(0.05)
            : Colors.black.withOpacity(0.03),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
            color: highlighted
                ? WerColors.gold
                : WerColors.gold.withOpacity(0.3),
            width: highlighted ? 2 : 1),
      );

  Widget _chip(String label, bool sel, bool isDark, Color text,
      VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          // Selected: solid white (dark theme) or dark (light theme).
          // No gold, no glow.
          color: sel
              ? (isDark ? Colors.white : Colors.black87)
              : (isDark
                  ? Colors.white.withOpacity(0.06)
                  : Colors.black.withOpacity(0.05)),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
              color: sel
                  ? (isDark ? Colors.white : Colors.black87)
                  : (isDark ? Colors.white24 : Colors.black26)),
        ),
        child: Text(label,
            style: TextStyle(
                color: sel ? (isDark ? Colors.black : Colors.white) : text,
                fontWeight: sel ? FontWeight.bold : FontWeight.normal,
                fontSize: 13)),
      ),
    );
  }

  Widget _avatar(String? url, String name, double radius) {
    if (url != null && url.isNotEmpty) {
      return CircleAvatar(
          radius: radius, backgroundImage: CachedNetworkImageProvider(url));
    }
    return CircleAvatar(
        radius: radius,
        backgroundColor: WerColors.purple.withOpacity(0.3),
        child: Text(name.isEmpty ? 'A' : name[0].toUpperCase(),
            style: TextStyle(color: WerColors.gold, fontSize: radius * 0.8)));
  }

  Widget _field(TextEditingController c, String hint, IconData icon,
      bool isDark,
      {int? maxLength, void Function(String)? onChanged}) {
    return TextField(
      controller: c,
      maxLength: maxLength,
      onChanged: onChanged ?? (_) => setState(() {}),
      style: TextStyle(color: isDark ? WerColors.darkText : Colors.black87),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle:
            TextStyle(color: isDark ? WerColors.darkTextSub : Colors.black38),
        prefixIcon: Icon(icon, color: WerColors.gold),
        counterText: '',
        filled: true,
        fillColor: isDark
            ? Colors.white.withOpacity(0.06)
            : Colors.black.withOpacity(0.04),
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide:
                BorderSide(color: isDark ? Colors.white12 : Colors.black12)),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: WerColors.gold, width: 2)),
      ),
    );
  }

  Widget _multiline(TextEditingController c, String hint, int lines,
      bool isDark) {
    return TextField(
      controller: c,
      maxLines: lines,
      style: TextStyle(color: isDark ? WerColors.darkText : Colors.black87),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle:
            TextStyle(color: isDark ? WerColors.darkTextSub : Colors.black38),
        filled: true,
        fillColor: isDark
            ? Colors.white.withOpacity(0.06)
            : Colors.black.withOpacity(0.04),
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: WerColors.gold, width: 2)),
        contentPadding: const EdgeInsets.all(16),
      ),
    );
  }
}

// Full Terms & Conditions, opened from the link on the Review step
class _TermsScreen extends StatelessWidget {
  const _TermsScreen();
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final text = isDark ? WerColors.darkText : Colors.black87;
    return Scaffold(
      backgroundColor: isDark ? WerColors.darkBg1 : null,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: WerColors.gold),
        title: Text('Terms & Conditions',
            style: GoogleFonts.manrope(
                color: WerColors.gold, fontWeight: FontWeight.w800)),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 30),
          child: Text(_kTerms,
              style: TextStyle(color: text, fontSize: 13, height: 1.7)),
        ),
      ),
    );
  }
}

const String _kTerms = '''WER APP – ARTIST UPLOAD TERMS & CONDITIONS

Effective Date: Immediate upon upload.

1. ACCEPTANCE OF TERMS
By using the Platform, you confirm that you have read, understood, and agreed to these Terms. If you do not agree, you must not upload content.

2. OWNERSHIP & LICENSE
You retain full ownership of your content. By uploading, you grant WER App a non-exclusive, worldwide, royalty-free license to host, store, stream, and distribute your content within the Platform. This includes use in ads, social media, playlists and promotional campaigns. No additional compensation is required for such use.

3. GLOBAL DISTRIBUTION
You agree that your content may be available worldwide without geographic restriction.

4. CONTENT RESPONSIBILITY
You are fully responsible for your content. You confirm that you own all rights OR have full permission to upload, and your content does not violate any laws or third-party rights. Prohibited content includes copyright infringement, fraudulent or misleading material, and harmful or abusive content. WER App is not liable for your content.

5. ANTI-PIRACY & DOWNLOAD DISCLAIMER
WER App does not authorize illegal downloading or redistribution. However, users may attempt to copy or share content outside the Platform. WER App is not responsible for piracy or unauthorized distribution. By uploading, you accept the risks of digital distribution.

6. FREE PLATFORM CLAUSE
WER App currently provides free uploads and distribution. No earnings are guaranteed. No payment obligations exist unless explicitly stated. WER App may introduce paid features in the future.

7. MONETIZATION & REVENUE FLEXIBILITY
WER App reserves the right to introduce or modify monetization systems including ads, subscriptions, and digital tipping (e.g., roots, shells, or similar systems). WER App may change how earnings are calculated at any time. No retroactive payments are owed for past activity.

8. EARNINGS & REVENUE SOURCES
If monetization is introduced, artists may earn revenue through user tipping, paid downloads, and artist-set pricing. Earnings are not guaranteed. Revenue depends on user activity and engagement. WER App has final authority over how revenue is calculated, distributed, or adjusted.

9. FRAUD & SYSTEM ABUSE
You agree not to use bots or fake streams, manipulate plays, tips, or engagement, or abuse platform systems. Violations may result in immediate content removal, account suspension, or loss of any earnings.

10. AI & DATA USAGE
WER App may use platform data to improve recommendations, enhance user experience, and optimize platform performance. Your content will not be sold to third parties without notice.

11. CONTENT REMOVAL
WER App may remove content or suspend accounts at any time for legal complaints, policy violations, or platform abuse.

12. COPYRIGHT COMPLAINTS
If a valid complaint is received, content may be removed immediately and you may be required to provide proof of ownership. Repeated violations may lead to permanent bans.

13. ACCOUNT & CONTENT DELETION
You may delete your content or account. However, cached or backup copies may remain temporarily. Previously shared content may continue to exist outside the Platform.

14. NO GUARANTEE OF EXPOSURE
WER App does not guarantee streams, listeners, promotion, playlist placement, visibility, or ranking.

15. NO PARTNERSHIP OR EMPLOYMENT
You are an independent user. Nothing in these Terms creates employment, partnership, or joint venture.

16. LIMITATION OF LIABILITY
WER App is provided "as is". WER App is not responsible for data loss, piracy, revenue loss, or service interruptions.

17. DISPUTE RESOLUTION
Any disputes shall be resolved through appropriate legal or arbitration processes as determined by WER App.

18. GOVERNING LAW
These Terms shall be governed by the laws of Uganda.

19. CHANGES TO TERMS
WER App may update these Terms at any time. Continued use means acceptance of updates.

20. CONTACT
For support or legal inquiries: jostarsociety@gmail.com

FINAL AGREEMENT
By uploading content, you confirm that you own or control the rights, you accept these Terms, and you understand WER App is free and offers no guaranteed earnings.''';