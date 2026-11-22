import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:ui';
import 'dart:io';
import 'dart:math' as math;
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
import 'library_register_screen.dart';
import 'draft_service.dart';

String _ago(int ms) {
  final diff = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
  if (diff.inMinutes < 1) return 'just now';
  if (diff.inHours < 1) return '${diff.inMinutes} min ago';
  if (diff.inDays < 1) return '${diff.inHours} h ago';
  return '${diff.inDays} d ago';
}

// ─────────────────────────────────────────────────────────────
// STUDIO SCREEN — Open a Library (first time), then My Catalog,
// Drafts and the floating "+" to upload
// ─────────────────────────────────────────────────────────────
class StudioScreen extends StatefulWidget {
  const StudioScreen({super.key});
  @override
  State<StudioScreen> createState() => _StudioScreenState();
}

class _StudioScreenState extends State<StudioScreen> {
  Map<String, dynamic>? _library;
  List<Map<String, dynamic>> _drafts = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final lib = await LibraryService.getMyLibrary(user.uid);
    final drafts = await DraftService.load(user.uid);
    if (!mounted) return;
    setState(() {
      _library = lib;
      _drafts = drafts;
      _loading = false;
    });
  }

  Future<void> _loadDrafts() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final drafts = await DraftService.load(user.uid);
    if (mounted) setState(() => _drafts = drafts);
  }

  Future<void> _openRegister() async {
    HapticFeedback.mediumImpact();
    final created = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
            builder: (_) => const LibraryRegisterScreen()));
    if (created == true) {
      setState(() => _loading = true);
      await _load();
    }
  }

  Future<void> _openUpload({Map<String, dynamic>? draft}) async {
    final lib = _library;
    if (lib == null) return;
    HapticFeedback.mediumImpact();
    await Navigator.push(
        context,
        PageRouteBuilder(
          pageBuilder: (_, a, __) =>
              UploadWizardScreen(library: lib, draft: draft),
          transitionsBuilder: (_, anim, __, child) => SlideTransition(
            position: Tween<Offset>(
                    begin: const Offset(0, 1), end: Offset.zero)
                .animate(CurvedAnimation(
                    parent: anim, curve: Curves.easeOutCubic)),
            child: child,
          ),
        ));
    await _loadDrafts();
  }

  Future<void> _deleteDraft(Map<String, dynamic> d) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
              backgroundColor: WerColors.darkBg2,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20)),
              title: const Text('Delete draft',
                  style: TextStyle(color: WerColors.gold)),
              content: const Text('This draft will be removed from your phone.',
                  style: TextStyle(color: Colors.white70)),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Cancel',
                        style: TextStyle(color: WerColors.darkTextSub))),
                ElevatedButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.red,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20))),
                    child: const Text('Delete',
                        style: TextStyle(color: Colors.white))),
              ],
            ));
    if (confirm == true) {
      await DraftService.delete(user.uid, d['id'] as String);
      await _loadDrafts();
    }
  }

  Widget _noLibrary(bool isDark) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 90,
            height: 90,
            decoration: goldButtonDecoration(radius: 45),
            child: const Icon(Icons.library_music_rounded,
                color: Colors.black, size: 44),
          ),
          const SizedBox(height: 20),
          Text('Open your Library',
              style: GoogleFonts.manrope(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: WerColors.gold)),
          const SizedBox(height: 8),
          Text(
              'Register once as an Artist or a Label. After that you can upload songs in a few taps.',
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: isDark ? WerColors.darkTextSub : Colors.black54,
                  height: 1.5)),
          const SizedBox(height: 24),
          GestureDetector(
            onTap: _openRegister,
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 32, vertical: 14),
              decoration: goldButtonDecoration(radius: 30),
              child: const Text('Open a Library',
                  style: TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.bold,
                      fontSize: 15)),
            ),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final lib = _library;

    Widget body;
    if (_loading) {
      body = const Center(
          child: CircularProgressIndicator(color: WerColors.gold));
    } else if (FirebaseAuth.instance.currentUser == null) {
      body = Center(
          child: Text('Please login to use the Studio.',
              style: TextStyle(
                  color: isDark ? WerColors.darkTextSub : Colors.black54)));
    } else if (lib == null) {
      body = _noLibrary(isDark);
    } else {
      body = Stack(children: [
        Column(children: [
          // ── Header ───────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('🎙️ My Catalog',
                        style: GoogleFonts.manrope(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: WerColors.gold)),
                    const SizedBox(height: 2),
                    Text(
                        '${lib['stage_name']} · ${lib['from_label']}',
                        style: TextStyle(
                            color: isDark
                                ? WerColors.darkTextSub
                                : Colors.black54,
                            fontSize: 12)),
                  ]),
            ),
          ),
          if (_drafts.isNotEmpty)
            _DraftsSection(
                drafts: _drafts,
                isDark: isDark,
                onOpen: (d) => _openUpload(draft: d),
                onDelete: _deleteDraft),
          Expanded(child: _MyCatalogList(isDark: isDark)),
        ]),

        // ── Floating plus button (above mini player + nav bar) ──
        Positioned(
          right: 20,
          bottom: 160,
          child: GestureDetector(
            onTap: () => _openUpload(),
            child: Container(
              width: 58,
              height: 58,
              decoration: goldButtonDecoration(radius: 29),
              child: const Icon(Icons.add_rounded,
                  color: Colors.black, size: 32),
            ),
          ),
        ),
      ]);
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(bottom: false, child: body),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// DRAFTS SECTION — unfinished uploads saved on this phone
// ─────────────────────────────────────────────────────────────
class _DraftsSection extends StatelessWidget {
  final List<Map<String, dynamic>> drafts;
  final bool isDark;
  final void Function(Map<String, dynamic>) onOpen;
  final void Function(Map<String, dynamic>) onDelete;
  const _DraftsSection(
      {required this.drafts,
      required this.isDark,
      required this.onOpen,
      required this.onDelete});

  @override
  Widget build(BuildContext context) {
    final titleColor = isDark ? WerColors.darkText : Colors.black87;
    final subColor = isDark ? WerColors.darkTextSub : Colors.black54;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      decoration: BoxDecoration(
        color: WerColors.gold.withOpacity(0.07),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: WerColors.gold.withOpacity(0.25)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 2),
          child: Text('📝 Drafts (${drafts.length})',
              style: TextStyle(
                  color: WerColors.gold,
                  fontWeight: FontWeight.bold,
                  fontSize: 13)),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 170),
          child: ListView.builder(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: 6),
            itemCount: drafts.length,
            itemBuilder: (_, i) {
              final d = drafts[i];
              final title = ((d['title'] as String?) ?? '').trim();
              return ListTile(
                dense: true,
                onTap: () => onOpen(d),
                leading: const Icon(Icons.edit_note_rounded,
                    color: WerColors.gold),
                title: Text(title.isEmpty ? 'Untitled draft' : title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: titleColor, fontWeight: FontWeight.w600)),
                subtitle: Text(
                    'Saved ${_ago((d['saved_at'] as int?) ?? 0)} · tap to continue',
                    style: TextStyle(color: subColor, fontSize: 11)),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline,
                      color: Colors.redAccent, size: 20),
                  onPressed: () => onDelete(d),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// UPLOAD WIZARD
// ─────────────────────────────────────────────────────────────
class UploadWizardScreen extends StatefulWidget {
  final Map<String, dynamic> library; // the user's registered library
  final Map<String, dynamic>? draft; // a saved draft to continue (or null)
  const UploadWizardScreen({super.key, required this.library, this.draft});
  @override
  State<UploadWizardScreen> createState() => _UploadWizardScreenState();
}

class _UploadWizardScreenState extends State<UploadWizardScreen> {
  int _currentStep = 0;
  late final PageController _pageController;
  late final String _draftId;

  // Artist libraries upload under their locked stage name.
  // Label libraries can type the artist's name for each song.
  bool get _isArtistLibrary => widget.library['type'] == 'artist';
  String get _libraryName => (widget.library['stage_name'] ?? '') as String;

  // ── Step 1 — Files ───────────────────────────────────────
  File? _audioFile;
  File? _compressedAudioFile;
  String? _audioFileName;
  File? _coverImage;
  bool _isCompressing = false;
  String _compressionStatus = '';
  int _originalSizeKB = 0;
  int _compressedSizeKB = 0;

  // ── Step 2 — Details ─────────────────────────────────────
  final _titleCtrl  = TextEditingController();
  final _artistCtrl = TextEditingController();
  String _selectedGenre = 'Afrobeats';
  String _releaseType   = 'Single';

  // ── Step 3 — Tags ─────────────────────────────────────────
  final List<String> _selectedMoods      = [];
  final List<String> _selectedCategories = [];
  final List<String> _selectedRegions    = [];
  final _descriptionCtrl = TextEditingController();
  final _lyricsCtrl      = TextEditingController();

  // Credits
  final List<Map<String, dynamic>> _credits = [];
  final _creditSearchCtrl = TextEditingController();
  List<Map<String, dynamic>> _creditSearchResults = [];
  bool _searchingCredits = false;

  // Description subsections
  final List<TextEditingController> _producerCtrls    = [TextEditingController()];
  final List<TextEditingController> _songwriterCtrls  = [TextEditingController()];
  final _studioCtrl = TextEditingController();

  // ── Step 4 — Pricing ─────────────────────────────────────
  bool _isFree        = true;
  int  _downloadPrice = 2;
  final _priceCtrl    = TextEditingController(text: '2');

  // ── Step 5 — Terms ───────────────────────────────────────
  bool _termsAccepted = false;

  // ── Upload ───────────────────────────────────────────────
  bool   _isUploading    = false;
  double _uploadProgress = 0;
  String _uploadStatus   = '';

  final List<String> _genres = [
    'Afrobeats', 'Bongo Flava', 'Dancehall', 'Gospel', 'Hip Hop',
    'R&B', 'Reggae', 'Afropop', 'Traditional', 'Luganda', 'Swahili',
    'Amapiano', 'Spoken Word', 'Educational', 'Other',
  ];

  final List<Map<String, dynamic>> _moods = [
    {'name': 'Chill',        'icon': '😌'},
    {'name': 'Hype',         'icon': '🔥'},
    {'name': 'Romantic',     'icon': '💕'},
    {'name': 'Sad',          'icon': '😢'},
    {'name': 'Party',        'icon': '🎉'},
    {'name': 'Motivational', 'icon': '💪'},
    {'name': 'Spiritual',    'icon': '✨'},
    {'name': 'Nostalgic',    'icon': '🎞️'},
    {'name': 'Angry',        'icon': '😤'},
    {'name': 'Happy',        'icon': '😊'},
    {'name': 'Focus',        'icon': '🎯'},
    {'name': 'Late Night',   'icon': '🌙'},
  ];

  final List<Map<String, dynamic>> _categories = [
    {'name': 'Default',              'icon': '🎵'},
    {'name': 'School Songs',         'icon': '📚'},
    {'name': 'Religious Songs',      'icon': '🙏'},
    {'name': 'Podcasts/Audio Books', 'icon': '🎙️'},
  ];

  final List<Map<String, dynamic>> _regions = [
    {'name': 'Northern Region', 'icon': '🧭'},
    {'name': 'Central Region',  'icon': '🏙️'},
    {'name': 'Eastern Region',  'icon': '🌅'},
    {'name': 'Western Region',  'icon': '🌄'},
    {'name': 'Southern Region', 'icon': '🌊'},
  ];

  final List<String> _releaseTypes = [
    'Single', 'EP', 'Album', 'Podcast', 'Mix'
  ];

  @override
  void initState() {
    super.initState();
    final d = widget.draft;
    _draftId = (d?['id'] as String?) ??
        DateTime.now().millisecondsSinceEpoch.toString();
    // Artist libraries: the name is always the stage name.
    if (_isArtistLibrary) _artistCtrl.text = _libraryName;
    if (d != null) _restoreDraft(d);
    _pageController = PageController(initialPage: _currentStep);
  }

  // ── Drafts ───────────────────────────────────────────────
  void _restoreDraft(Map<String, dynamic> d) {
    _titleCtrl.text = (d['title'] ?? '') as String;
    if (!_isArtistLibrary) _artistCtrl.text = (d['artist'] ?? '') as String;
    _selectedGenre = (d['genre'] ?? 'Afrobeats') as String;
    _releaseType   = (d['release_type'] ?? 'Single') as String;
    _selectedMoods.addAll(List<String>.from(d['moods'] ?? const []));
    _selectedCategories.addAll(List<String>.from(d['categories'] ?? const []));
    _selectedRegions.addAll(List<String>.from(d['regions'] ?? const []));
    _descriptionCtrl.text = (d['description'] ?? '') as String;
    _lyricsCtrl.text      = (d['lyrics'] ?? '') as String;
    _studioCtrl.text      = (d['studio'] ?? '') as String;

    final producers = List<String>.from(d['producers'] ?? const []);
    if (producers.isNotEmpty) {
      for (final c in _producerCtrls) c.dispose();
      _producerCtrls
        ..clear()
        ..addAll(producers.map((p) => TextEditingController(text: p)));
    }
    final writers = List<String>.from(d['song_writers'] ?? const []);
    if (writers.isNotEmpty) {
      for (final c in _songwriterCtrls) c.dispose();
      _songwriterCtrls
        ..clear()
        ..addAll(writers.map((p) => TextEditingController(text: p)));
    }
    _credits.addAll((d['credits'] as List? ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map)));

    _isFree = (d['is_free'] as bool?) ?? true;
    _downloadPrice = (d['price'] as int?) ?? 2;
    _priceCtrl.text = '$_downloadPrice';

    final audioPath = d['audio_path'] as String?;
    if (audioPath != null && File(audioPath).existsSync()) {
      _audioFile = File(audioPath);
      _audioFileName = (d['audio_name'] ?? 'audio') as String;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _audioFile != null) _compressAudio(_audioFile!);
      });
    }
    final coverPath = d['cover_path'] as String?;
    if (coverPath != null && File(coverPath).existsSync()) {
      _coverImage = File(coverPath);
    }
    // If the audio file is gone, start again at step 1
    _currentStep =
        _audioFile == null ? 0 : math.min((d['step'] as int?) ?? 0, 4);
  }

  bool get _hasProgress =>
      _audioFile != null ||
      _coverImage != null ||
      _titleCtrl.text.trim().isNotEmpty ||
      _descriptionCtrl.text.trim().isNotEmpty ||
      _lyricsCtrl.text.trim().isNotEmpty;

  Future<void> _saveDraft() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    String? audioPath;
    String? coverPath;
    if (_audioFile != null) {
      audioPath =
          await DraftService.copyFile(user.uid, _draftId, _audioFile!, 'audio');
    }
    if (_coverImage != null) {
      coverPath =
          await DraftService.copyFile(user.uid, _draftId, _coverImage!, 'cover');
    }
    List<String> clean(List<TextEditingController> l) => l
        .map((c) => c.text.trim())
        .where((t) => t.isNotEmpty)
        .toList();
    await DraftService.save(user.uid, {
      'id': _draftId,
      'title': _titleCtrl.text.trim(),
      'artist': _artistCtrl.text.trim(),
      'genre': _selectedGenre,
      'release_type': _releaseType,
      'moods': _selectedMoods,
      'categories': _selectedCategories,
      'regions': _selectedRegions,
      'description': _descriptionCtrl.text.trim(),
      'lyrics': _lyricsCtrl.text.trim(),
      'studio': _studioCtrl.text.trim(),
      'producers': clean(_producerCtrls),
      'song_writers': clean(_songwriterCtrls),
      'credits': _credits,
      'is_free': _isFree,
      'price': _downloadPrice,
      'audio_path': audioPath,
      'audio_name': _audioFileName,
      'cover_path': coverPath,
      'step': math.min(_currentStep, 4),
    });
  }

  Future<void> _handleClose() async {
    if (_isUploading) {
      _showSnack('Please wait, your song is uploading...');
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
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ));
      } catch (e) {
        _showSnack('Could not save draft: $e');
      }
    } else {
      Navigator.pop(context);
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    _titleCtrl.dispose();
    _artistCtrl.dispose();
    _descriptionCtrl.dispose();
    _lyricsCtrl.dispose();
    _creditSearchCtrl.dispose();
    _studioCtrl.dispose();
    _priceCtrl.dispose();
    for (final c in _producerCtrls) c.dispose();
    for (final c in _songwriterCtrls) c.dispose();
    super.dispose();
  }

  void _nextStep() {
    if (_currentStep == 0 && _audioFile == null) {
      _showSnack('Please select an audio file first!');
      return;
    }
    if (_currentStep == 1 && _titleCtrl.text.trim().isEmpty) {
      _showSnack('Please enter a title!');
      return;
    }
    if (_currentStep == 4 && !_termsAccepted) {
      _showSnack('Please accept the Terms & Conditions to upload.');
      return;
    }
    if (_currentStep == 4 && _isCompressing) {
      _showSnack('Your audio is still being prepared. Try again in a moment.');
      return;
    }
    if (_currentStep < 4) {
      setState(() => _currentStep++);
      _pageController.nextPage(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut);
    } else {
      _uploadSong();
    }
  }

  void _prevStep() {
    if (_currentStep > 0) {
      setState(() => _currentStep--);
      _pageController.previousPage(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut);
    }
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: WerColors.darkBg2,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ));
  }

  // ── FFmpeg compression ───────────────────────────────────
  Future<void> _compressAudio(File inputFile) async {
    setState(() {
      _isCompressing    = true;
      _compressionStatus = 'Compressing...';
      _originalSizeKB   = (inputFile.lengthSync() / 1024).round();
    });
    try {
      final tempDir    = await getTemporaryDirectory();
      final outputPath =
          '${tempDir.path}/wer_${DateTime.now().millisecondsSinceEpoch}.m4a';
      final session = await FFmpegKit.execute(
          '-i "${inputFile.path}" -c:a aac -b:a 128k -map_metadata -1 -vn "$outputPath" -y');
      final rc = await session.getReturnCode();
      if (ReturnCode.isSuccess(rc)) {
        final compressed = File(outputPath);
        setState(() {
          _compressedAudioFile = compressed;
          _compressedSizeKB    = (compressed.lengthSync() / 1024).round();
          _compressionStatus   = 'Compressed ✅';
          _isCompressing       = false;
        });
      } else {
        setState(() {
          _compressedAudioFile = inputFile;
          _isCompressing       = false;
          _compressionStatus   = 'Using original';
        });
      }
    } catch (_) {
      setState(() {
        _compressedAudioFile = inputFile;
        _isCompressing       = false;
        _compressionStatus   = 'Using original';
      });
    }
  }

  String _savingsPercent() {
    if (_originalSizeKB == 0) return '0';
    return ((_originalSizeKB - _compressedSizeKB) / _originalSizeKB * 100)
        .round()
        .toString();
  }

  Future<void> _pickAudio() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.audio);
    if (result != null && result.files.single.path != null) {
      final file = File(result.files.single.path!);
      setState(() {
        _audioFile           = file;
        _audioFileName       = result.files.single.name;
        _compressedAudioFile = null;
        if (_titleCtrl.text.isEmpty) {
          _titleCtrl.text = result.files.single.name.replaceAll(
              RegExp(r'\.(mp3|m4a|wav|flac|ogg)$', caseSensitive: false), '');
        }
      });
      await _compressAudio(file);
    }
  }

  Future<void> _pickAndCropImage() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.image);
    if (result == null || result.files.single.path == null) return;
    final cropped = await ImageCropper().cropImage(
      sourcePath: result.files.single.path!,
      uiSettings: [
        AndroidUiSettings(
          toolbarTitle:                'Crop Cover',
          toolbarColor:                WerColors.darkBg2,
          toolbarWidgetColor:          WerColors.gold,
          activeControlsWidgetColor:   WerColors.gold,
          backgroundColor:             WerColors.darkBg1,
          lockAspectRatio:             false,
          hideBottomControls:          false,
        ),
        IOSUiSettings(
          title:             'Crop Cover',
          doneButtonTitle:   'Done',
          cancelButtonTitle: 'Cancel',
        ),
      ],
    );
    if (cropped != null) setState(() => _coverImage = File(cropped.path));
  }

  // ── Credit search ─────────────────────────────────────────
  Future<void> _searchCredits(String query) async {
    if (query.trim().isEmpty) {
      setState(() => _creditSearchResults = []);
      return;
    }
    setState(() => _searchingCredits = true);
    try {
      final results = await UserService.searchUsers(query);
      setState(() {
        _creditSearchResults = results;
        _searchingCredits    = false;
      });
    } catch (_) {
      setState(() => _searchingCredits = false);
    }
  }

  void _addCredit(Map<String, dynamic> user) {
    if (_credits.any((c) => c['id'] == user['id'])) return;
    setState(() {
      _credits.add(user);
      _creditSearchResults = [];
      _creditSearchCtrl.clear();
    });
  }

  void _removeCredit(String userId) {
    setState(() => _credits.removeWhere((c) => c['id'] == userId));
  }

  // The name saved on the song
  String get _artistName {
    if (_isArtistLibrary) return _libraryName;
    final typed = _artistCtrl.text.trim();
    return typed.isEmpty ? _libraryName : typed;
  }

  // ── Upload ───────────────────────────────────────────────
  Future<void> _uploadSong() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _showSnack('Please login to upload music.');
      return;
    }

    setState(() {
      _isUploading    = true;
      _uploadProgress = 0;
      _uploadStatus   = 'Preparing...';
      _currentStep    = 5;
    });
    _pageController.jumpToPage(5);

    try {
      final fileToUpload = _compressedAudioFile ?? _audioFile!;
      final ts           = DateTime.now().millisecondsSinceEpoch;

      // ── Step 1: Upload cover to R2 ────────────────────────
      setState(() {
        _uploadProgress = 0.1;
        _uploadStatus   = 'Uploading cover...';
      });

      String? coverUrl;
      if (_coverImage != null) {
        coverUrl = await R2Service.upload(
          file:        _coverImage!,
          folder:      'covers',
          fileName:    '${user.uid}_${ts}_cover.jpg',
          contentType: 'image/jpeg',
        );
      }

      setState(() => _uploadProgress = 0.3);

      // ── Step 2: Upload audio to R2 ────────────────────────
      setState(() {
        _uploadProgress = 0.35;
        _uploadStatus   = 'Uploading audio...';
      });

      final ext            = fileToUpload.path.split('.').last.toLowerCase();
      final audioFileExt   = ext.isEmpty ? 'm4a' : ext;
      final audioContentType = switch (audioFileExt) {
        'mp3'  => 'audio/mpeg',
        'wav'  => 'audio/wav',
        'ogg'  => 'audio/ogg',
        'flac' => 'audio/flac',
        'm4a'  => 'audio/mp4',
        'mp4'  => 'audio/mp4',
        _      => 'application/octet-stream',
      };

      final audioFileName = '${user.uid}_${ts}_audio.$audioFileExt';

      // Kick off upload + animate progress simultaneously
      final uploadFuture = R2Service.upload(
        file:        fileToUpload,
        folder:      'songs',
        fileName:    audioFileName,
        contentType: audioContentType,
      );

      for (int i = 35; i < 85; i += 5) {
        await Future.delayed(const Duration(milliseconds: 200));
        if (mounted) setState(() => _uploadProgress = i / 100);
      }

      final audioUrl = await uploadFuture;

      if (audioUrl == null) {
        throw Exception(
            'Audio upload to R2 failed. Check your Cloudflare Worker logs.');
      }

      // ── Step 3: Save row to Supabase ──────────────────────
      setState(() {
        _uploadProgress = 0.9;
        _uploadStatus   = 'Saving to WER...';
      });

      // ✅ Pass the already-uploaded URLs — no re-upload inside SongService
      await SongService.uploadSong(
        audioFile:           fileToUpload,
        coverImage:          _coverImage,
        title:               _titleCtrl.text.trim(),
        artist:              _artistName,
        contentType:         'Music',
        genre:               _selectedGenre,
        releaseType:         _releaseType,
        isFree:              _isFree,
        price:               _isFree ? 0 : _downloadPrice,
        description:         _descriptionCtrl.text.trim(),
        lyrics:              _lyricsCtrl.text.trim(),
        moods:               _selectedMoods,
        categories:          _selectedCategories.isEmpty
            ? ['Default']
            : _selectedCategories,
        originalSizeKB:      _originalSizeKB,
        compressedSizeKB:    _compressedSizeKB,
        preUploadedAudioUrl: audioUrl,   // ✅ already on R2 — don't re-upload
        preUploadedCoverUrl: coverUrl,   // ✅ already on R2 — don't re-upload
        regions:             _selectedRegions,
        producers:           _producerCtrls
            .map((c) => c.text.trim())
            .where((t) => t.isNotEmpty)
            .toList(),
        songWriters:         _songwriterCtrls
            .map((c) => c.text.trim())
            .where((t) => t.isNotEmpty)
            .toList(),
        studioName:          _studioCtrl.text.trim().isEmpty
            ? null
            : _studioCtrl.text.trim(),
        collaborators:       _credits.isEmpty
            ? null
            : _credits
                .map((c) => (c['display_name'] ?? '') as String)
                .where((n) => n.isNotEmpty)
                .join(', '),
        libraryId:           widget.library['id'] as String?,
      );

      // The song is live, so the draft (if this came from one) is not needed
      if (widget.draft != null) {
        await DraftService.delete(user.uid, _draftId);
      }

      setState(() {
        _uploadProgress = 1.0;
        _uploadStatus   = 'Upload complete! 🎉';
      });

      await Future.delayed(const Duration(seconds: 2));

      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: const Text('🎵 Uploaded to WER successfully!'),
          backgroundColor: WerColors.darkBg2,
          behavior: SnackBarBehavior.floating,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ));
      }
    } catch (e) {
      setState(() {
        _isUploading = false;
        _currentStep = 4;
      });
      if (_pageController.hasClients) _pageController.jumpToPage(4);
      _showSnack('Upload failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark     = Theme.of(context).brightness == Brightness.dark;
    final textColor  = isDark ? WerColors.darkText : Colors.black87;
    final subColor   = isDark ? WerColors.darkTextSub : Colors.black54;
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
          if (!_isUploading)
            _buildStepIndicator(isDark, textColor, subColor),
          Expanded(
              child: PageView(
            controller: _pageController,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              _buildStep1(isDark, textColor, subColor),
              _buildStep2(isDark, textColor, subColor),
              _buildStep3(isDark, textColor, subColor),
              _buildStep4(isDark, textColor, subColor),
              _buildStep5(isDark, textColor, subColor),
              _buildUploadingStep(isDark, textColor, subColor),
            ],
          )),
          if (!_isUploading) _buildNavButtons(isDark),
        ]),
      ),
    );
  }

  // ── Step indicator ────────────────────────────────────────
  Widget _buildStepIndicator(
      bool isDark, Color textColor, Color subColor) {
    final steps = ['Files', 'Details', 'Tags', 'Price', 'Terms'];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(
        children: steps.asMap().entries.map((e) {
          final isActive = e.key == _currentStep;
          final isDone   = e.key < _currentStep;
          return Expanded(
              child: Row(children: [
            Expanded(
                child: Column(children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                width: 32, height: 32,
                decoration: BoxDecoration(
                  shape:    BoxShape.circle,
                  gradient: isActive || isDone
                      ? const LinearGradient(
                          colors: [WerColors.goldLight, WerColors.gold])
                      : null,
                  color: isActive || isDone
                      ? null
                      : (isDark ? Colors.white12 : Colors.black12),
                ),
                child: Center(
                    child: isDone
                        ? const Icon(Icons.check,
                            color: Colors.black, size: 14)
                        : Text('${e.key + 1}',
                            style: TextStyle(
                                color: isActive ? Colors.black : subColor,
                                fontWeight: FontWeight.bold,
                                fontSize: 12))),
              ),
              const SizedBox(height: 3),
              Text(e.value,
                  style: TextStyle(
                      color:      isActive ? WerColors.gold : subColor,
                      fontSize:   9,
                      fontWeight: isActive
                          ? FontWeight.bold
                          : FontWeight.normal)),
            ])),
            if (e.key < steps.length - 1)
              Expanded(
                  child: Container(
                height: 2,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  gradient: e.key < _currentStep
                      ? const LinearGradient(
                          colors: [WerColors.goldLight, WerColors.gold])
                      : null,
                  color: e.key < _currentStep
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

  // ── Nav buttons ───────────────────────────────────────────
  Widget _buildNavButtons(bool isDark) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Row(children: [
        if (_currentStep > 0) ...[
          Expanded(
              child: GestureDetector(
            onTap: _prevStep,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 16),
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white10
                    : Colors.black.withOpacity(0.06),
                borderRadius: BorderRadius.circular(30),
                border: Border.all(
                    color: isDark ? Colors.white24 : Colors.black12),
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
          onTap: _nextStep,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 16),
            decoration: _currentStep == 4 && !_termsAccepted
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(30),
                    color: Colors.grey.withOpacity(0.3))
                : goldButtonDecoration(radius: 30),
            child: Center(
                child: Text(
              _currentStep == 4 ? '🎵 Upload Now' : 'Next →',
              style: TextStyle(
                  color: _currentStep == 4 && !_termsAccepted
                      ? Colors.grey
                      : Colors.black,
                  fontWeight: FontWeight.bold,
                  fontSize: 16),
            )),
          ),
        )),
      ]),
    );
  }

  // ── STEP 1: Files ─────────────────────────────────────────
  Widget _buildStep1(bool isDark, Color textColor, Color subColor) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _stepTitle('Upload Files', 'Add your audio and cover art', textColor,
            subColor),
        const SizedBox(height: 16),
        Container(
          padding:    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color:        WerColors.gold.withOpacity(0.08),
            borderRadius: BorderRadius.circular(12),
            border:       Border.all(color: WerColors.gold.withOpacity(0.3)),
          ),
          child: Row(children: [
            const Icon(Icons.verified_user_rounded,
                color: WerColors.gold, size: 16),
            const SizedBox(width: 10),
            Expanded(
                child: Text(
              'By uploading, you confirm: I own this work or have full rights to distribute it.',
              style:
                  TextStyle(color: subColor, fontSize: 12, height: 1.4),
            )),
          ]),
        ),
        const SizedBox(height: 16),
        _sectionLabel('🎵 Audio File', required: true, textColor: textColor),
        const SizedBox(height: 8),
        GestureDetector(
          onTap: _isCompressing ? null : _pickAudio,
          child: AnimatedContainer(
            duration:    const Duration(milliseconds: 300),
            width:       double.infinity,
            padding:     const EdgeInsets.all(24),
            decoration:  BoxDecoration(
              color:        isDark
                  ? Colors.white.withOpacity(0.05)
                  : Colors.black.withOpacity(0.03),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                  color: _audioFile != null
                      ? WerColors.gold
                      : WerColors.gold.withOpacity(0.3),
                  width: _audioFile != null ? 2 : 1),
            ),
            child: Column(children: [
              Icon(
                  _audioFile != null
                      ? Icons.audio_file_rounded
                      : Icons.cloud_upload_outlined,
                  color: WerColors.gold,
                  size: 36),
              const SizedBox(height: 10),
              Text(
                _audioFileName ?? 'Tap to select audio file',
                style: TextStyle(
                    color: _audioFile != null ? WerColors.gold : subColor,
                    fontWeight: _audioFile != null
                        ? FontWeight.bold
                        : FontWeight.normal,
                    fontSize: 14),
                textAlign:  TextAlign.center,
                maxLines:   2,
                overflow:   TextOverflow.ellipsis,
              ),
              if (_isCompressing) ...[
                const SizedBox(height: 12),
                ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      backgroundColor:
                          Colors.white.withOpacity(0.1),
                      valueColor:
                          const AlwaysStoppedAnimation(WerColors.gold),
                      minHeight: 4,
                    )),
                const SizedBox(height: 6),
                Text(_compressionStatus,
                    style: const TextStyle(
                        color:      WerColors.gold,
                        fontSize:   11,
                        fontWeight: FontWeight.w600)),
              ],
              if (!_isCompressing &&
                  _compressedAudioFile != null &&
                  _originalSizeKB > 0) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                      color: WerColors.green.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                          color: WerColors.green.withOpacity(0.3))),
                  child: Text(
                      '${_originalSizeKB}KB → ${_compressedSizeKB}KB (${_savingsPercent()}% saved)',
                      style: const TextStyle(
                          color:      WerColors.green,
                          fontSize:   11,
                          fontWeight: FontWeight.w700)),
                ),
              ],
            ]),
          ),
        ),
        const SizedBox(height: 24),
        _sectionLabel('🖼️ Cover Image',
            required: false, textColor: textColor),
        const SizedBox(height: 8),
        GestureDetector(
          onTap: _pickAndCropImage,
          child: AspectRatio(
            aspectRatio: 1.0,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white.withOpacity(0.04)
                      : Colors.black.withOpacity(0.03),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: _coverImage != null
                        ? WerColors.gold.withOpacity(0.6)
                        : WerColors.gold.withOpacity(0.25),
                    width: _coverImage != null ? 2 : 1,
                  ),
                ),
                child: _coverImage == null
                    ? Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.add_photo_alternate_outlined,
                              color: WerColors.gold.withOpacity(0.7),
                              size: 56),
                          const SizedBox(height: 12),
                          Text('Tap to add cover image',
                              style:
                                  TextStyle(color: subColor, fontSize: 15)),
                          const SizedBox(height: 4),
                          Text('Free crop',
                              style:
                                  TextStyle(color: subColor, fontSize: 12)),
                        ],
                      )
                    : Stack(fit: StackFit.expand, children: [
                        Image.file(_coverImage!, fit: BoxFit.cover),
                        Positioned(
                          top: 10, right: 10,
                          child: GestureDetector(
                            onTap: _pickAndCropImage,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 6),
                              decoration: goldButtonDecoration(radius: 20),
                              child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.crop,
                                        color: Colors.black, size: 14),
                                    SizedBox(width: 4),
                                    Text('Re-crop',
                                        style: TextStyle(
                                            color:      Colors.black,
                                            fontSize:   12,
                                            fontWeight: FontWeight.bold)),
                                  ]),
                            ),
                          ),
                        ),
                      ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  // ── STEP 2: Details ───────────────────────────────────────
  Widget _buildStep2(bool isDark, Color textColor, Color subColor) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _stepTitle(
            'Details', 'Tell us about your content', textColor, subColor),
        const SizedBox(height: 20),
        _sectionLabel('Title', required: true, textColor: textColor),
        const SizedBox(height: 8),
        _glassField(
            controller: _titleCtrl,
            hint:       'e.g. Kyuma ft. Fik Fameica',
            icon:       Icons.title,
            isDark:     isDark,
            maxLength:  60),
        const SizedBox(height: 16),
        _sectionLabel(
            _isArtistLibrary ? 'Artist Name' : 'Artist / Creator Name',
            required: false,
            textColor: textColor),
        Text(
            _isArtistLibrary
                ? 'Locked to your stage name'
                : 'Leave empty to use your label name',
            style: TextStyle(color: subColor, fontSize: 11)),
        const SizedBox(height: 8),
        _glassField(
            controller: _artistCtrl,
            hint:       _isArtistLibrary ? _libraryName : 'Artist name',
            icon:       _isArtistLibrary ? Icons.lock_outline : Icons.person,
            isDark:     isDark,
            maxLength:  40,
            readOnly:   _isArtistLibrary),
        const SizedBox(height: 16),
        _sectionLabel('Genre', required: true, textColor: textColor),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8, runSpacing: 8,
          children: _genres.map((g) {
            final isSel = _selectedGenre == g;
            return GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _selectedGenre = g);
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(
                    horizontal: 12, vertical: 8),
                decoration: isSel
                    ? goldButtonDecoration(radius: 20)
                    : BoxDecoration(
                        color: isDark
                            ? Colors.white.withOpacity(0.06)
                            : Colors.black.withOpacity(0.05),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: WerColors.gold.withOpacity(0.3)),
                      ),
                child: Text(g,
                    style: TextStyle(
                        color: isSel ? Colors.black : textColor,
                        fontWeight: isSel
                            ? FontWeight.bold
                            : FontWeight.normal,
                        fontSize: 13)),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 16),
        _sectionLabel('Release Type',
            required: true, textColor: textColor),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
              children: _releaseTypes.map((type) {
            final isSel = _releaseType == type;
            return GestureDetector(
              onTap: () => setState(() => _releaseType = type),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                margin:   const EdgeInsets.only(right: 10),
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: isSel
                    ? goldButtonDecoration(radius: 16)
                    : BoxDecoration(
                        color: isDark
                            ? Colors.white.withOpacity(0.06)
                            : Colors.black.withOpacity(0.05),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                            color: WerColors.gold.withOpacity(0.3)),
                      ),
                child: Text(type,
                    style: TextStyle(
                        color: isSel ? Colors.black : textColor,
                        fontWeight:
                            isSel ? FontWeight.bold : FontWeight.normal,
                        fontSize: 13)),
              ),
            );
          }).toList()),
        ),
      ]),
    );
  }

  // ── STEP 3: Tags & Credits ─────────────────────────────────
  Widget _buildStep3(bool isDark, Color textColor, Color subColor) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _stepTitle('Tags & Credits', 'Help fans find your content',
            textColor, subColor),
        const SizedBox(height: 16),

        // Moods
        _sectionLabel('🎭 Mood / Vibe',
            required: false, textColor: textColor),
        Text('Used for discovery only — not shown publicly',
            style: TextStyle(color: subColor, fontSize: 11)),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8, runSpacing: 8,
          children: _moods.map((m) {
            final isSel = _selectedMoods.contains(m['name']);
            return GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() {
                  if (isSel)
                    _selectedMoods.remove(m['name']);
                  else
                    _selectedMoods.add(m['name']!);
                });
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(
                    horizontal: 12, vertical: 8),
                decoration: isSel
                    ? goldButtonDecoration(radius: 20)
                    : BoxDecoration(
                        color: isDark
                            ? Colors.white.withOpacity(0.06)
                            : Colors.black.withOpacity(0.05),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: WerColors.gold.withOpacity(0.3)),
                      ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(m['icon']!, style: const TextStyle(fontSize: 13)),
                  const SizedBox(width: 5),
                  Text(m['name']!,
                      style: TextStyle(
                          color: isSel ? Colors.black : textColor,
                          fontWeight:
                              isSel ? FontWeight.bold : FontWeight.normal,
                          fontSize: 12)),
                ]),
              ),
            );
          }).toList(),
        ),

        const SizedBox(height: 20),

        // Category
        _sectionLabel('📂 Category',
            required: false, textColor: textColor),
        Text('Used for discovery only — not shown publicly',
            style: TextStyle(color: subColor, fontSize: 11)),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8, runSpacing: 8,
          children: _categories.map((cat) {
            final isSel = _selectedCategories.contains(cat['name']);
            return GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() {
                  if (isSel)
                    _selectedCategories.remove(cat['name']);
                  else
                    _selectedCategories.add(cat['name']!);
                });
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(
                    horizontal: 12, vertical: 8),
                decoration: isSel
                    ? BoxDecoration(
                        color:        WerColors.purple.withOpacity(0.8),
                        borderRadius: BorderRadius.circular(20),
                        border:       Border.all(color: WerColors.purple))
                    : BoxDecoration(
                        color: isDark
                            ? Colors.white.withOpacity(0.06)
                            : Colors.black.withOpacity(0.05),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: WerColors.purple.withOpacity(0.4)),
                      ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(cat['icon']!, style: const TextStyle(fontSize: 13)),
                  const SizedBox(width: 5),
                  Text(cat['name']!,
                      style: TextStyle(
                          color: isSel ? Colors.white : textColor,
                          fontWeight:
                              isSel ? FontWeight.bold : FontWeight.normal,
                          fontSize: 12)),
                ]),
              ),
            );
          }).toList(),
        ),

        const SizedBox(height: 20),

        // Regional
        _sectionLabel('🗺️ Regional',
            required: false, textColor: textColor),
        Text('Used for discovery only — not shown publicly',
            style: TextStyle(color: subColor, fontSize: 11)),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8, runSpacing: 8,
          children: _regions.map((r) {
            final isSel = _selectedRegions.contains(r['name']);
            return GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() {
                  if (isSel)
                    _selectedRegions.remove(r['name']);
                  else
                    _selectedRegions.add(r['name']!);
                });
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(
                    horizontal: 12, vertical: 8),
                decoration: isSel
                    ? BoxDecoration(
                        gradient: const LinearGradient(colors: [
                          Color(0xFF22C55E),
                          Color(0xFF0E5A30)
                        ]),
                        borderRadius: BorderRadius.circular(20))
                    : BoxDecoration(
                        color: isDark
                            ? Colors.white.withOpacity(0.06)
                            : Colors.black.withOpacity(0.05),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: Colors.green.withOpacity(0.4)),
                      ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(r['icon']!, style: const TextStyle(fontSize: 13)),
                  const SizedBox(width: 5),
                  Text(r['name']!,
                      style: TextStyle(
                          color: isSel ? Colors.white : textColor,
                          fontWeight:
                              isSel ? FontWeight.bold : FontWeight.normal,
                          fontSize: 12)),
                ]),
              ),
            );
          }).toList(),
        ),

        const SizedBox(height: 24),

        // Credits
        _sectionLabel('👥 Credits', required: false, textColor: textColor),
        Text('Tag WER artists — shown on song cover',
            style: TextStyle(color: subColor, fontSize: 11)),
        const SizedBox(height: 10),
        _glassField(
          controller: _creditSearchCtrl,
          hint:       'Search artist by name...',
          icon:       Icons.search,
          isDark:     isDark,
          onChanged:  _searchCredits,
        ),
        if (_searchingCredits)
          const Padding(
              padding: EdgeInsets.all(8),
              child: Center(
                  child: CircularProgressIndicator(
                      color: WerColors.gold, strokeWidth: 2))),
        if (_creditSearchResults.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 4),
            decoration: BoxDecoration(
                color:        isDark ? WerColors.darkBg2 : Colors.white,
                borderRadius: BorderRadius.circular(16),
                border:       Border.all(
                    color: Colors.white
                        .withOpacity(isDark ? 0.1 : 0.4))),
            child: Column(
                children: _creditSearchResults
                    .map((user) => ListTile(
                          leading: CircleAvatar(
                            backgroundColor:
                                WerColors.purple.withOpacity(0.3),
                            backgroundImage: user['photo_url'] != null
                                ? CachedNetworkImageProvider(
                                    user['photo_url'])
                                : null,
                            child: user['photo_url'] == null
                                ? Text(
                                    (user['display_name'] ?? 'U')[0]
                                        .toUpperCase(),
                                    style: const TextStyle(
                                        color: WerColors.gold))
                                : null,
                          ),
                          title: Text(
                              user['display_name'] ?? 'Unknown',
                              style: TextStyle(
                                  color: isDark
                                      ? Colors.white
                                      : Colors.black87,
                                  fontWeight: FontWeight.w600)),
                          subtitle: Text(
                              user['is_artist'] == true
                                  ? '🎤 Artist'
                                  : '🎧 Listener',
                              style: TextStyle(
                                  color: isDark
                                      ? WerColors.darkTextSub
                                      : Colors.black45,
                                  fontSize: 12)),
                          onTap: () => _addCredit(user),
                        ))
                    .toList()),
          ),
        if (_credits.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8, runSpacing: 8,
            children: _credits
                .map((credit) => Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                          color:        WerColors.gold.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(20),
                          border:       Border.all(
                              color: WerColors.gold.withOpacity(0.4))),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (credit['photo_url'] != null)
                          CircleAvatar(
                              radius: 12,
                              backgroundImage: CachedNetworkImageProvider(
                                  credit['photo_url']))
                        else
                          CircleAvatar(
                              radius: 12,
                              backgroundColor:
                                  WerColors.purple.withOpacity(0.3),
                              child: Text(
                                  (credit['display_name'] ?? 'U')[0]
                                      .toUpperCase(),
                                  style: const TextStyle(
                                      color:    WerColors.gold,
                                      fontSize: 10))),
                        const SizedBox(width: 6),
                        Text(credit['display_name'] ?? 'Unknown',
                            style: const TextStyle(
                                color:      WerColors.gold,
                                fontWeight: FontWeight.w600,
                                fontSize:   12)),
                        const SizedBox(width: 4),
                        GestureDetector(
                            onTap: () =>
                                _removeCredit(credit['id']),
                            child: const Icon(Icons.close,
                                color: WerColors.gold, size: 14)),
                      ]),
                    ))
                .toList(),
          ),
        ],

        const SizedBox(height: 24),

        // Description
        _sectionLabel('📝 Description',
            required: false, textColor: textColor),
        Text('Shown in the player while song plays',
            style: TextStyle(color: subColor, fontSize: 11)),
        const SizedBox(height: 8),
        _glassMultiline(
            controller: _descriptionCtrl,
            hint:       'Tell fans the story behind this...',
            maxLines:   3,
            isDark:     isDark),

        const SizedBox(height: 16),

        // Producers
        _sectionLabel('🎛️ Producers',
            required: false, textColor: textColor),
        const SizedBox(height: 8),
        ..._producerCtrls.asMap().entries.map((e) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                Expanded(
                    child: _glassField(
                        controller: e.value,
                        hint:       'Producer name',
                        icon:       Icons.person_outline,
                        isDark:     isDark)),
                if (e.key > 0) ...[
                  const SizedBox(width: 8),
                  GestureDetector(
                      onTap: () => setState(() {
                            _producerCtrls[e.key].dispose();
                            _producerCtrls.removeAt(e.key);
                          }),
                      child: Container(
                          width: 36, height: 36,
                          decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.red.withOpacity(0.15),
                              border: Border.all(
                                  color: Colors.red.withOpacity(0.4))),
                          child: const Icon(Icons.remove,
                              color: Colors.red, size: 18))),
                ],
              ]),
            )),
        GestureDetector(
          onTap: () =>
              setState(() => _producerCtrls.add(TextEditingController())),
          child: Container(
              padding: const EdgeInsets.symmetric(
                  horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                  color:        WerColors.gold.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: WerColors.gold.withOpacity(0.3))),
              child: const Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.add, color: WerColors.gold, size: 16),
                SizedBox(width: 6),
                Text('Add Producer',
                    style: TextStyle(
                        color:      WerColors.gold,
                        fontSize:   12,
                        fontWeight: FontWeight.w600)),
              ])),
        ),

        const SizedBox(height: 16),

        // Song Writers
        _sectionLabel('✍️ Song Writers',
            required: false, textColor: textColor),
        const SizedBox(height: 8),
        ..._songwriterCtrls.asMap().entries.map((e) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                Expanded(
                    child: _glassField(
                        controller: e.value,
                        hint:       'Song writer name',
                        icon:       Icons.edit_outlined,
                        isDark:     isDark)),
                if (e.key > 0) ...[
                  const SizedBox(width: 8),
                  GestureDetector(
                      onTap: () => setState(() {
                            _songwriterCtrls[e.key].dispose();
                            _songwriterCtrls.removeAt(e.key);
                          }),
                      child: Container(
                          width: 36, height: 36,
                          decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.red.withOpacity(0.15),
                              border: Border.all(
                                  color: Colors.red.withOpacity(0.4))),
                          child: const Icon(Icons.remove,
                              color: Colors.red, size: 18))),
                ],
              ]),
            )),
        GestureDetector(
          onTap: () => setState(
              () => _songwriterCtrls.add(TextEditingController())),
          child: Container(
              padding: const EdgeInsets.symmetric(
                  horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                  color:        WerColors.gold.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: WerColors.gold.withOpacity(0.3))),
              child: const Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.add, color: WerColors.gold, size: 16),
                SizedBox(width: 6),
                Text('Add Song Writer',
                    style: TextStyle(
                        color:      WerColors.gold,
                        fontSize:   12,
                        fontWeight: FontWeight.w600)),
              ])),
        ),

        const SizedBox(height: 16),

        // Studio
        _sectionLabel('🏠 Studio Name',
            required: false, textColor: textColor),
        const SizedBox(height: 8),
        _glassField(
            controller: _studioCtrl,
            hint:       'e.g. Studio One Kampala',
            icon:       Icons.business_outlined,
            isDark:     isDark),

        const SizedBox(height: 16),

        // Lyrics
        _sectionLabel('🎤 Lyrics', required: false, textColor: textColor),
        const SizedBox(height: 8),
        _glassMultiline(
            controller: _lyricsCtrl,
            hint:
                'Add lyrics (supports LRC format for auto-sync)...',
            maxLines: 5,
            isDark:   isDark),
      ]),
    );
  }

  // ── STEP 4: Pricing ───────────────────────────────────────
  Widget _buildStep4(bool isDark, Color textColor, Color subColor) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _stepTitle('Pricing', 'How do you want to monetize?', textColor,
            subColor),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
              color:        WerColors.gold.withOpacity(0.07),
              borderRadius: BorderRadius.circular(16),
              border:
                  Border.all(color: WerColors.gold.withOpacity(0.25))),
          child: Row(children: [
            const Icon(Icons.info_outline,
                color: WerColors.gold, size: 18),
            const SizedBox(width: 10),
            Expanded(
                child: Text(
              'Streaming is always free. Choose how fans access offline downloads.',
              style: TextStyle(
                  color: subColor, fontSize: 12, height: 1.5),
            )),
          ]),
        ),
        const SizedBox(height: 20),
        // Free
        GestureDetector(
          onTap: () => setState(() => _isFree = true),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.all(20),
            decoration: _isFree
                ? goldButtonDecoration(radius: 20)
                : BoxDecoration(
                    color: isDark
                        ? Colors.white.withOpacity(0.05)
                        : Colors.black.withOpacity(0.04),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                        color: WerColors.gold.withOpacity(0.3))),
            child: Row(children: [
              Icon(Icons.lock_open_rounded,
                  color:  _isFree ? Colors.black : WerColors.gold,
                  size:   28),
              const SizedBox(width: 16),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text('Free Streaming + Paid Downloads',
                        style: TextStyle(
                            color:      _isFree ? Colors.black : textColor,
                            fontWeight: FontWeight.bold,
                            fontSize:   15)),
                    Text('Fans stream free. Downloads cost Roots.',
                        style: TextStyle(
                            color: _isFree ? Colors.black54 : subColor,
                            fontSize: 12)),
                  ])),
              if (_isFree)
                const Icon(Icons.check_circle,
                    color: Colors.black, size: 22),
            ]),
          ),
        ),
        const SizedBox(height: 12),
        // Paid
        GestureDetector(
          onTap: () => setState(() => _isFree = false),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.all(20),
            decoration: !_isFree
                ? goldButtonDecoration(radius: 20)
                : BoxDecoration(
                    color: isDark
                        ? Colors.white.withOpacity(0.05)
                        : Colors.black.withOpacity(0.04),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                        color: WerColors.gold.withOpacity(0.3))),
            child: Row(children: [
              Icon(Icons.lock_rounded,
                  color:  !_isFree ? Colors.black : WerColors.gold,
                  size:   28),
              const SizedBox(width: 16),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text('Paid Streaming + Free Downloads',
                        style: TextStyle(
                            color: !_isFree ? Colors.black : textColor,
                            fontWeight: FontWeight.bold,
                            fontSize:   15)),
                    Text(
                        'Set a price. Fans who pay get free downloads.',
                        style: TextStyle(
                            color: !_isFree ? Colors.black54 : subColor,
                            fontSize: 12)),
                  ])),
              if (!_isFree)
                const Icon(Icons.check_circle,
                    color: Colors.black, size: 22),
            ]),
          ),
        ),
        if (_isFree) ...[
          const SizedBox(height: 20),
          _sectionLabel('Download Price (Roots)',
              required: true, textColor: textColor),
          const SizedBox(height: 8),
          _glassField(
              controller:   _priceCtrl,
              hint:         'Minimum 2 Roots',
              icon:         Icons.download_rounded,
              isDark:       isDark,
              keyboardType: TextInputType.number,
              onChanged:    (val) =>
                  setState(() => _downloadPrice = int.tryParse(val) ?? 2)),
          const SizedBox(height: 8),
          Text(
              'Minimum 2 Roots = 200 UGX. You earn 80%, WER takes 20%.',
              style: TextStyle(color: subColor, fontSize: 12)),
        ],
        if (!_isFree) ...[
          const SizedBox(height: 20),
          _sectionLabel('Stream Price (Roots)',
              required: true, textColor: textColor),
          const SizedBox(height: 8),
          _glassField(
              controller:   _priceCtrl,
              hint:         'Minimum 1 Root',
              icon:         Icons.monetization_on,
              isDark:       isDark,
              keyboardType: TextInputType.number,
              onChanged:    (val) =>
                  setState(() => _downloadPrice = int.tryParse(val) ?? 1)),
          const SizedBox(height: 8),
          Text(
              'Fans pay this to stream. Downloads are free for them. You earn 80%.',
              style: TextStyle(color: subColor, fontSize: 12)),
        ],
      ]),
    );
  }

  // ── STEP 5: Terms ─────────────────────────────────────────
  Widget _buildStep5(bool isDark, Color textColor, Color subColor) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _stepTitle('Terms & Conditions', 'Please read before uploading',
            textColor, subColor),
        const SizedBox(height: 16),
        Container(
          height: 420,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isDark
                ? Colors.white.withOpacity(0.04)
                : Colors.black.withOpacity(0.03),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
                color: Colors.white.withOpacity(isDark ? 0.08 : 0.3)),
          ),
          child: SingleChildScrollView(
            child: Text(
              '''WER APP – ARTIST UPLOAD TERMS & CONDITIONS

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
By uploading content, you confirm that you own or control the rights, you accept these Terms, and you understand WER App is free and offers no guaranteed earnings.''',
              style: TextStyle(
                  color: textColor, fontSize: 12, height: 1.7),
            ),
          ),
        ),
        const SizedBox(height: 20),
        GestureDetector(
          onTap: () {
            HapticFeedback.lightImpact();
            setState(() => _termsAccepted = !_termsAccepted);
          },
          child: Row(children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 24, height: 24,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                gradient: _termsAccepted
                    ? const LinearGradient(
                        colors: [WerColors.goldLight, WerColors.gold])
                    : null,
                color:  _termsAccepted ? null : Colors.transparent,
                border: Border.all(
                    color: _termsAccepted
                        ? WerColors.gold
                        : Colors.white
                            .withOpacity(isDark ? 0.3 : 0.5),
                    width: 2),
              ),
              child: _termsAccepted
                  ? const Icon(Icons.check,
                      color: Colors.black, size: 16)
                  : null,
            ),
            const SizedBox(width: 12),
            Expanded(
                child: Text(
              'I have read and agree to the WER Artist Upload Terms & Conditions',
              style: TextStyle(
                  color:      textColor,
                  fontSize:   13,
                  fontWeight: FontWeight.w500),
            )),
          ]),
        ),
        if (!_termsAccepted) ...[
          const SizedBox(height: 8),
          Text('You must accept the terms to upload.',
              style: TextStyle(
                  color: Colors.red.withOpacity(0.8), fontSize: 11)),
        ],
      ]),
    );
  }

  // ── Uploading step ────────────────────────────────────────
  Widget _buildUploadingStep(
      bool isDark, Color textColor, Color subColor) {
    return Center(
        child: Padding(
      padding: const EdgeInsets.all(40),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        if (_uploadProgress < 1.0) ...[
          SizedBox(
              width: 130, height: 130,
              child: Stack(alignment: Alignment.center, children: [
                CircularProgressIndicator(
                    value: _uploadProgress,
                    strokeWidth: 6,
                    backgroundColor:
                        isDark ? Colors.white12 : Colors.black12,
                    valueColor: const AlwaysStoppedAnimation<Color>(
                        WerColors.gold)),
                Text('${(_uploadProgress * 100).toInt()}%',
                    style: GoogleFonts.manrope(
                        color:      WerColors.gold,
                        fontSize:   26,
                        fontWeight: FontWeight.bold)),
              ])),
        ] else
          const Text('🎉', style: TextStyle(fontSize: 90)),
        const SizedBox(height: 30),
        Text(
            _uploadProgress < 1.0
                ? 'Uploading to WER...'
                : 'Upload Complete!',
            style: GoogleFonts.manrope(
                color:      textColor,
                fontSize:   22,
                fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        Text(_uploadStatus,
            style: TextStyle(color: subColor, fontSize: 13),
            textAlign: TextAlign.center),
        const SizedBox(height: 30),
        ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: LinearProgressIndicator(
              value: _uploadProgress,
              backgroundColor:
                  isDark ? Colors.white12 : Colors.black12,
              valueColor:
                  const AlwaysStoppedAnimation<Color>(WerColors.gold),
              minHeight: 8,
            )),
      ]),
    ));
  }

  // ── Helpers ───────────────────────────────────────────────
  Widget _stepTitle(
      String title, String subtitle, Color textColor, Color subColor) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title,
          style: GoogleFonts.manrope(
              color:      WerColors.gold,
              fontSize:   22,
              fontWeight: FontWeight.w800)),
      const SizedBox(height: 4),
      Text(subtitle, style: TextStyle(color: subColor, fontSize: 13)),
    ]);
  }

  Widget _sectionLabel(String text,
      {required bool required, required Color textColor}) {
    return Row(children: [
      Text(text,
          style: TextStyle(
              color:      textColor,
              fontWeight: FontWeight.bold,
              fontSize:   14)),
      if (required) ...[
        const SizedBox(width: 4),
        const Text('*',
            style: TextStyle(color: WerColors.gold, fontSize: 16)),
      ],
    ]);
  }

  Widget _glassField({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    required bool isDark,
    int? maxLength,
    bool readOnly = false,
    TextInputType keyboardType = TextInputType.text,
    void Function(String)? onChanged,
  }) {
    return TextField(
      controller:   controller,
      keyboardType: keyboardType,
      maxLength:    maxLength,
      readOnly:     readOnly,
      onChanged:    onChanged ?? (_) => setState(() {}),
      style:        TextStyle(
          color: isDark ? WerColors.darkText : Colors.black87),
      decoration: InputDecoration(
        hintText:  hint,
        hintStyle: TextStyle(
            color: isDark ? WerColors.darkTextSub : Colors.black38),
        prefixIcon: Icon(icon, color: WerColors.gold),
        filled:     true,
        fillColor: isDark
            ? Colors.white.withOpacity(0.06)
            : Colors.black.withOpacity(0.04),
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide:   BorderSide.none),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide(
                color: isDark ? Colors.white12 : Colors.black12)),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide:
                const BorderSide(color: WerColors.gold, width: 2)),
        counterStyle: TextStyle(
            color: isDark ? WerColors.darkTextSub : Colors.black38),
      ),
    );
  }

  Widget _glassMultiline({
    required TextEditingController controller,
    required String hint,
    required int maxLines,
    required bool isDark,
  }) {
    return TextField(
      controller: controller,
      maxLines:   maxLines,
      style: TextStyle(
          color: isDark ? WerColors.darkText : Colors.black87),
      decoration: InputDecoration(
        hintText:  hint,
        hintStyle: TextStyle(
            color: isDark ? WerColors.darkTextSub : Colors.black38),
        filled:    true,
        fillColor: isDark
            ? Colors.white.withOpacity(0.06)
            : Colors.black.withOpacity(0.04),
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide:   BorderSide.none),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide:
                const BorderSide(color: WerColors.gold, width: 2)),
        contentPadding: const EdgeInsets.all(16),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// MY CATALOG — modern list (cover, title, artist, stats, menu)
// ─────────────────────────────────────────────────────────────
class _MyCatalogList extends StatelessWidget {
  final bool isDark;
  const _MyCatalogList({required this.isDark});

  @override
  Widget build(BuildContext context) {
    final titleColor = isDark ? WerColors.darkText : WerColors.lightText;
    final subColor = isDark ? WerColors.darkTextSub : Colors.black54;

    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: SongService.streamMySongs(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
              child: CircularProgressIndicator(color: WerColors.gold));
        }
        final songs = snapshot.data ?? [];
        if (songs.isEmpty) {
          return Center(
              child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                Icon(Icons.music_off,
                    color: WerColors.gold.withOpacity(0.5), size: 70),
                const SizedBox(height: 16),
                Text('No songs uploaded yet',
                    style: TextStyle(
                        color: isDark ? Colors.white70 : Colors.black87,
                        fontSize: 18,
                        fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Text('Tap + to share your music! 🎵',
                    style: TextStyle(color: subColor)),
              ]));
        }
        return ListView.builder(
          padding: const EdgeInsets.only(bottom: 200),
          itemCount: songs.length + 1,
          itemBuilder: (context, index) {
            // First row: song count
            if (index == 0) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                    '${songs.length} ${songs.length == 1 ? 'song' : 'songs'}',
                    style: TextStyle(
                        color: subColor,
                        fontSize: 13,
                        fontWeight: FontWeight.w600)),
              );
            }
            final song = songs[index - 1];
            final isFree = song['is_free'] == true;
            final plays = song['plays'] ?? 0;
            final artist = (song['artist'] ?? '') as String;
            final genre = (song['genre'] ?? '') as String;
            final subtitle = genre.isEmpty ? artist : '$artist · $genre';

            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(children: [
                // Cover
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: song['cover_url'] != null
                      ? CachedNetworkImage(
                          imageUrl: song['cover_url'],
                          width: 56,
                          height: 56,
                          fit: BoxFit.cover,
                          errorWidget: (_, __, ___) => _defaultCover())
                      : _defaultCover(),
                ),
                const SizedBox(width: 12),

                // Title + artist · genre + plays
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                  Text(song['title'] ?? 'Unknown',
                      style: TextStyle(
                          color: titleColor,
                          fontWeight: FontWeight.w700,
                          fontSize: 15),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text(subtitle,
                      style: TextStyle(color: subColor, fontSize: 12),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Row(children: [
                    Icon(Icons.play_arrow_rounded, color: subColor, size: 14),
                    const SizedBox(width: 2),
                    Text('$plays',
                        style: TextStyle(color: subColor, fontSize: 11)),
                  ]),
                ])),

                // Free / price badge
                _badge(isFree ? 'Free' : '${song['price']} Roots',
                    isFree ? WerColors.green : WerColors.gold),

                // 3-dot menu
                PopupMenuButton<String>(
                  icon: Icon(Icons.more_vert, color: subColor),
                  color: WerColors.darkBg2,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                  onSelected: (value) async {
                    if (value == 'delete') {
                      final confirm = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                                backgroundColor: WerColors.darkBg2,
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(20)),
                                title: const Text('Delete Song',
                                    style: TextStyle(color: WerColors.gold)),
                                content: const Text(
                                    'Are you sure? This cannot be undone.',
                                    style: TextStyle(color: Colors.white70)),
                                actions: [
                                  TextButton(
                                      onPressed: () =>
                                          Navigator.pop(ctx, false),
                                      child: const Text('Cancel',
                                          style: TextStyle(
                                              color: WerColors.darkTextSub))),
                                  ElevatedButton(
                                      onPressed: () =>
                                          Navigator.pop(ctx, true),
                                      style: ElevatedButton.styleFrom(
                                          backgroundColor: Colors.red,
                                          shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(20))),
                                      child: const Text('Delete',
                                          style: TextStyle(
                                              color: Colors.white))),
                                ],
                              ));
                      if (confirm == true) {
                        await SongService.deleteSong(song['id'],
                            song['url'] ?? '', song['cover_url']);
                      }
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                        value: 'delete',
                        child: Row(children: [
                          Icon(Icons.delete_outline,
                              color: Colors.red, size: 20),
                          SizedBox(width: 10),
                          Text('Delete', style: TextStyle(color: Colors.red)),
                        ]))
                  ],
                ),
              ]),
            );
          },
        );
      },
    );
  }

  Widget _defaultCover() => Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
          gradient: const LinearGradient(
              colors: [WerColors.goldLight, WerColors.purple]),
          borderRadius: BorderRadius.circular(10)),
      child: const Icon(Icons.music_note, color: Colors.black, size: 28));

  Widget _badge(String text, Color color) => Container(
      margin: const EdgeInsets.only(left: 8),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
          color: color.withOpacity(0.15),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withOpacity(0.6))),
      child: Text(text,
          style: TextStyle(
              color: color, fontSize: 9, fontWeight: FontWeight.bold)));
}