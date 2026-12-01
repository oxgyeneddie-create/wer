import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:path_provider/path_provider.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'theme.dart';
import 'supabase_service.dart';
import 'library_service.dart';
import 'release_service.dart';
import 'draft_service.dart';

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

String _cleanName(String n) => n.replaceAll(
    RegExp(r'\.(mp3|m4a|wav|flac|ogg|aac)$', caseSensitive: false), '');

// ─────────────────────────────────────────────────────────────
// UPLOAD WIZARD
// 1 Type · 2 Files · 3 Tags · 4 Details · 5 Review & publish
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
  String? _myLabelId; // artist: the label that signed them

  // ── Step 2: files ────────────────────────────────────────
  final List<_Track> _tracks = [];
  File? _cover; // single cover, or album/EP cover
  final _releaseTitle = TextEditingController();
  final List<Map<String, dynamic>> _featured = [];
  final _featSearch = TextEditingController();
  List<Map<String, dynamic>> _featResults = [];
  bool _searching = false;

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

  // ── Upload ───────────────────────────────────────────────
  bool _uploading = false;
  double _progress = 0;
  String _status = '';
  String? _coverUrl;
  String? _releaseId;
  final Set<int> _doneTracks = {};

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

  @override
  void initState() {
    super.initState();
    final d = widget.draft;
    _draftId = (d?['id'] as String?) ??
        DateTime.now().millisecondsSinceEpoch.toString();
    if (d != null) _restoreDraft(d);
    _page = PageController(initialPage: _step);
    _loadContext();
  }

  Future<void> _loadContext() async {
    if (_isLabel) {
      final rows = await LibraryService.getLabelArtists(_libId);
      if (!mounted) return;
      setState(() =>
          _roster = rows.where((r) => r['status'] == 'accepted').toList());
    } else {
      final label = await LibraryService.getMyLabel(_libId);
      if (!mounted) return;
      setState(() => _myLabelId = label?['id']?.toString());
    }
  }

  @override
  void dispose() {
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
    List<String> clean(List<TextEditingController> l) =>
        l.map((c) => c.text.trim()).where((t) => t.isNotEmpty).toList();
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
      'producers': clean(_producers),
      'song_writers': clean(_writers),
      'tracks': tracks,
      'cover_path': coverPath,
      'step': math.min(_step, 3),
    });
  }

  Future<void> _handleClose() async {
    if (_uploading) {
      _snack('Please wait, your upload is in progress...');
      return;
    }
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
          content: const Text('Saved to Drafts 📝'),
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
      content: Text(msg),
      backgroundColor: WerColors.darkBg2,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ));
  }

  void _go(int to) {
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
      _upload();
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
    setState(() {
      if (!_isRelease) {
        for (final t in _tracks) t.dispose();
        _tracks.clear();
      }
      for (final f in res.files) {
        if (f.path == null) continue;
        _tracks.add(_Track(
            audio: File(f.path!),
            fileName: f.name,
            initialTitle: _cleanName(f.name)));
      }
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
  // UPLOAD
  // ═════════════════════════════════════════════════════════
  Future<(File, int, int)> _prepareAudio(File input) async {
    final origKB = (input.lengthSync() / 1024).round();
    try {
      final tmp = await getTemporaryDirectory();
      final out =
          '${tmp.path}/wer_${DateTime.now().millisecondsSinceEpoch}.m4a';
      final session = await FFmpegKit.execute(
          '-i "${input.path}" -c:a aac -b:a 128k -map_metadata -1 -vn "$out" -y');
      final rc = await session.getReturnCode();
      if (ReturnCode.isSuccess(rc)) {
        final f = File(out);
        return (f, origKB, (f.lengthSync() / 1024).round());
      }
    } catch (_) {}
    return (input, origKB, 0);
  }

  String _mime(String ext) => switch (ext) {
        'mp3' => 'audio/mpeg',
        'wav' => 'audio/wav',
        'ogg' => 'audio/ogg',
        'flac' => 'audio/flac',
        'm4a' || 'mp4' || 'aac' => 'audio/mp4',
        _ => 'application/octet-stream',
      };

  List<String> _clean(List<TextEditingController> l) =>
      l.map((c) => c.text.trim()).where((t) => t.isNotEmpty).toList();

  Future<void> _upload() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _snack('Please login to upload music.');
      return;
    }
    setState(() {
      _uploading = true;
      _progress = 0;
      _status = 'Preparing...';
      _step = 5;
    });
    _page.jumpToPage(5);

    try {
      final n = _tracks.length;
      final ts = DateTime.now().millisecondsSinceEpoch;

      // Cover (single cover, or album/EP cover)
      if (_coverUrl == null && _cover != null) {
        setState(() => _status = 'Uploading cover...');
        _coverUrl = await R2Service.upload(
          file: _cover!,
          folder: 'covers',
          fileName: '${user.uid}_${ts}_cover.jpg',
          contentType: 'image/jpeg',
        );
        if (_coverUrl == null) throw Exception('Cover upload failed.');
      }

      // Album / EP row
      if (_isRelease && _releaseId == null) {
        _releaseId = await ReleaseService.createRelease(
          uid: user.uid,
          releaseType: _type.toLowerCase(),
          title: _releaseTitle.text.trim(),
          libraryId: _songLibraryId,
          labelLibraryId: _songLabelId,
          coverUrl: _coverUrl,
        );
      }

      final collabNames = _featured
          .map((a) => (a['stage_name'] ?? '') as String)
          .where((s) => s.isNotEmpty)
          .join(', ');
      final collabIds = _isCollab
          ? _featured.map((a) => a['id'].toString()).toList()
          : <String>[];

      for (var i = 0; i < n; i++) {
        if (_doneTracks.contains(i)) continue;
        final t = _tracks[i];
        final label = n == 1 ? '' : 'Song ${i + 1} of $n: ';
        void setProgress(double within, String msg) {
          if (!mounted) return;
          setState(() {
            _progress = (i + within) / n * 0.97;
            _status = '$label$msg';
          });
        }

        setProgress(0.05, 'preparing audio...');
        final prep = await _prepareAudio(t.audio);

        setProgress(0.3, 'uploading audio...');
        final ext = prep.$1.path.split('.').last.toLowerCase();
        final audioUrl = await R2Service.upload(
          file: prep.$1,
          folder: 'songs',
          fileName: '${user.uid}_${ts}_${i}_audio.${ext.isEmpty ? 'm4a' : ext}',
          contentType: _mime(ext),
        );
        if (audioUrl == null) {
          throw Exception('Audio upload failed. Check your connection.');
        }

        String? imageUrl = _coverUrl;
        if (t.image != null) {
          setProgress(0.7, 'uploading image...');
          imageUrl = await R2Service.upload(
            file: t.image!,
            folder: 'covers',
            fileName: '${user.uid}_${ts}_${i}_cover.jpg',
            contentType: 'image/jpeg',
          );
        }

        setProgress(0.85, 'saving...');
        final row = await SongService.uploadSong(
          audioFile: prep.$1,
          title: t.title.text.trim(),
          artist: _artistName,
          contentType: 'Music',
          genre: _genre,
          releaseType: _type,
          isFree: true,
          price: 0,
          description: _description.text.trim(),
          lyrics: _isRelease ? null : _lyrics.text.trim(),
          moods: _moods,
          categories: _categories.isEmpty ? ['Default'] : _categories,
          regions: _regions,
          producers: _clean(_producers),
          songWriters: _clean(_writers),
          studioName:
              _studio.text.trim().isEmpty ? null : _studio.text.trim(),
          collaborators: collabNames.isEmpty ? null : collabNames,
          libraryId: _songLibraryId,
          labelLibraryId: _songLabelId,
          originalSizeKB: prep.$2,
          compressedSizeKB: prep.$3,
          preUploadedAudioUrl: audioUrl,
          preUploadedCoverUrl: imageUrl,
        );
        if (row == null) throw Exception('Could not save the song.');

        await ReleaseService.finishSong(
          songId: row['id'],
          releaseId: _releaseId,
          trackNumber: _isRelease ? i + 1 : null,
          credits: _credits.text,
          collaboratorLibraryIds: collabIds,
        );
        _doneTracks.add(i);
      }

      if (widget.draft != null) {
        await DraftService.delete(user.uid, _draftId);
      }
      if (!mounted) return;
      setState(() {
        _progress = 1.0;
        _status = 'Upload complete! 🎉';
      });
      await Future.delayed(const Duration(seconds: 2));
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: const Text('🎵 Uploaded to WER successfully!'),
        backgroundColor: WerColors.darkBg2,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _uploading = false;
        _step = 4;
      });
      if (_page.hasClients) _page.jumpToPage(4);
      final done = _doneTracks.length;
      _snack(done > 0
          ? '$done of ${_tracks.length} songs already uploaded. Tap Upload to finish the rest. ($e)'
          : 'Upload failed: $e');
    }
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
          if (!_uploading) _indicator(isDark, sub),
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
              _uploadingView(isDark, text, sub),
            ],
          )),
          if (!_uploading) _navButtons(isDark),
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
                  _step == 4 ? '🎵 Upload Now' : 'Next →',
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
        _rightsNotice(sub),
        const SizedBox(height: 20),

        if (_isRelease) ...[
          _label('$_type title *', text),
          const SizedBox(height: 8),
          _field(_releaseTitle, 'e.g. Kampala Nights', Icons.album_outlined,
              isDark,
              maxLength: 60),
          const SizedBox(height: 20),
        ],

        _label(_isRelease ? '🖼️ $_type cover' : '🖼️ Cover image', text),
        const SizedBox(height: 8),
        Center(
          child: SizedBox(
            width: 220,
            child: _coverBox(isDark, sub),
          ),
        ),
        const SizedBox(height: 24),

        if (!_isRelease) ...[
          _label('🎵 Audio file *', text),
          const SizedBox(height: 8),
          _audioBox(isDark, sub),
          if (_tracks.isNotEmpty) ...[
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
              'Select several files at once. Drag to reorder. Each song can have its own image; without one it uses the $_type cover.',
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
          icon: const Icon(Icons.close, color: Colors.redAccent, size: 18),
          onPressed: () => setState(() {
            _tracks.removeAt(i).dispose();
          }),
        ),
      ]),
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

  Widget _coverBox(bool isDark, Color sub) {
    return GestureDetector(
      onTap: _pickCover,
      child: AspectRatio(
        aspectRatio: 1,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Container(
            decoration: _boxDeco(isDark, _cover != null),
            child: _cover == null
                ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(Icons.add_photo_alternate_outlined,
                        color: WerColors.gold.withOpacity(0.7), size: 48),
                    const SizedBox(height: 8),
                    Text('Add cover', style: TextStyle(color: sub)),
                    Text('Square crop',
                        style: TextStyle(color: sub, fontSize: 11)),
                  ])
                : Stack(fit: StackFit.expand, children: [
                    Image.file(_cover!, fit: BoxFit.cover),
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: goldButtonDecoration(radius: 20),
                        child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.crop, color: Colors.black, size: 13),
                              SizedBox(width: 4),
                              Text('Change',
                                  style: TextStyle(
                                      color: Colors.black,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold)),
                            ]),
                      ),
                    ),
                  ]),
          ),
        ),
      ),
    );
  }

  Widget _rightsNotice(Color sub) => Container(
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
          Expanded(
              child: Text(
            'By uploading, you confirm: I own this work or have full rights to distribute it.',
            style: TextStyle(color: sub, fontSize: 12, height: 1.4),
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
            ])),
          ]),
        ),
        const SizedBox(height: 20),
        _label('Terms & Conditions', text),
        const SizedBox(height: 8),
        Container(
          height: 260,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isDark
                ? Colors.white.withOpacity(0.04)
                : Colors.black.withOpacity(0.03),
            borderRadius: BorderRadius.circular(20),
            border:
                Border.all(color: Colors.white.withOpacity(isDark ? 0.08 : 0.3)),
          ),
          child: SingleChildScrollView(
            child: Text(_kTerms,
                style: TextStyle(color: text, fontSize: 12, height: 1.7)),
          ),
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
                child: Text(
              'I have read and agree to the WER Artist Upload Terms & Conditions',
              style: TextStyle(
                  color: text, fontSize: 13, fontWeight: FontWeight.w500),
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

  // ═════════════════════════════════════════════════════════
  // UPLOADING VIEW
  // ═════════════════════════════════════════════════════════
  Widget _uploadingView(bool isDark, Color text, Color sub) {
    return Center(
        child: Padding(
      padding: const EdgeInsets.all(40),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        if (_progress < 1.0)
          SizedBox(
              width: 130,
              height: 130,
              child: Stack(alignment: Alignment.center, children: [
                CircularProgressIndicator(
                    value: _progress,
                    strokeWidth: 6,
                    backgroundColor: isDark ? Colors.white12 : Colors.black12,
                    valueColor:
                        const AlwaysStoppedAnimation<Color>(WerColors.gold)),
                Text('${(_progress * 100).toInt()}%',
                    style: GoogleFonts.manrope(
                        color: WerColors.gold,
                        fontSize: 26,
                        fontWeight: FontWeight.bold)),
              ]))
        else
          const Text('🎉', style: TextStyle(fontSize: 90)),
        const SizedBox(height: 30),
        Text(_progress < 1.0 ? 'Uploading to WER...' : 'Upload Complete!',
            style: GoogleFonts.manrope(
                color: text, fontSize: 22, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        Text(_status,
            style: TextStyle(color: sub, fontSize: 13),
            textAlign: TextAlign.center),
        const SizedBox(height: 30),
        ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: LinearProgressIndicator(
              value: _progress,
              backgroundColor: isDark ? Colors.white12 : Colors.black12,
              valueColor: const AlwaysStoppedAnimation<Color>(WerColors.gold),
              minHeight: 8,
            )),
      ]),
    ));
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
        decoration: sel
            ? goldButtonDecoration(radius: 20)
            : BoxDecoration(
                color: isDark
                    ? Colors.white.withOpacity(0.06)
                    : Colors.black.withOpacity(0.05),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: WerColors.gold.withOpacity(0.3)),
              ),
        child: Text(label,
            style: TextStyle(
                color: sel ? Colors.black : text,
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