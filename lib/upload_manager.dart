import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:path_provider/path_provider.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'theme.dart';
import 'supabase_service.dart';
import 'release_service.dart';
import 'draft_service.dart';

// ─────────────────────────────────────────────────────────────
// What gets uploaded. The wizard fills this in, then closes.
// ─────────────────────────────────────────────────────────────
class UploadTrack {
  final File audio;
  final String title;
  final File? image; // own image, otherwise the release cover is used
  UploadTrack({required this.audio, required this.title, this.image});
}

class UploadJob {
  final String? draftId; // draft to delete once the upload succeeds
  final String type; // Single, Album, EP, Collabo
  final String releaseTitle;
  final String artistName;
  final String libraryId;
  final String? labelLibraryId;
  final String genre;
  final List<String> moods;
  final List<String> categories;
  final List<String> regions;
  final List<String> producers;
  final List<String> songWriters;
  final String description;
  final String lyrics;
  final String studioName;
  final String credits;
  final String collaboratorNames;
  final List<String> collaboratorIds;
  final File? cover;
  final List<UploadTrack> tracks;
  final DateTime? releaseAt; // null = live now

  UploadJob({
    required this.draftId,
    required this.type,
    required this.releaseTitle,
    required this.artistName,
    required this.libraryId,
    required this.labelLibraryId,
    required this.genre,
    required this.moods,
    required this.categories,
    required this.regions,
    required this.producers,
    required this.songWriters,
    required this.description,
    required this.lyrics,
    required this.studioName,
    required this.credits,
    required this.collaboratorNames,
    required this.collaboratorIds,
    required this.cover,
    required this.tracks,
    this.releaseAt,
  });

  bool get isRelease => type == 'Album' || type == 'EP';
}

// ─────────────────────────────────────────────────────────────
// UPLOAD MANAGER
// Keeps uploading in the background after the wizard closes.
// Shows the animated WER badge (top right) while it works, then a
// simple green message at the bottom when it is done.
// ─────────────────────────────────────────────────────────────
class UploadManager extends ChangeNotifier {
  UploadManager._();
  static final UploadManager instance = UploadManager._();

  UploadJob? _job;
  bool busy = false;
  bool failed = false;
  double progress = 0;
  int completedCount = 0; // goes up by one after every finished upload

  // The draft being uploaded right now (so the Drafts box can hide it)
  String? get activeDraftId => busy ? _job?.draftId : null;

  // Kept between tries, so a retry carries on where it stopped
  String? _coverUrl;
  String? _releaseId;
  final Set<int> _doneTracks = {};
  List<Map<String, dynamic>>? _draftTracksBase; // draft songs at upload start

  OverlayState? _overlay;
  OverlayEntry? _badge;
  OverlayEntry? _message;
  Timer? _messageTimer;

  void start(UploadJob job, OverlayState? overlay) {
    if (busy) return;
    _job = job;
    _overlay = overlay;
    _coverUrl = null;
    _releaseId = null;
    _doneTracks.clear();
    _draftTracksBase = null;
    _run();
  }

  void retry() {
    if (busy || _job == null) return;
    _run();
  }

  void dismissFailure() {
    _job = null;
    failed = false;
    _removeMessage();
    notifyListeners();
  }

  // ── The upload itself ────────────────────────────────────
  Future<void> _run() async {
    final job = _job;
    if (job == null) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      failed = true;
      _showMessage('You are logged out. Login and try again', ok: false);
      notifyListeners();
      return;
    }

    busy = true;
    failed = false;
    progress = 0;
    _removeMessage();
    _showBadge();
    notifyListeners();

    try {
      final n = job.tracks.length;
      final ts = DateTime.now().millisecondsSinceEpoch;

      // Cover (single cover, or album/EP cover)
      if (_coverUrl == null && job.cover != null) {
        _setProgress(0.01);
        _coverUrl = await R2Service.upload(
          file: job.cover!,
          folder: 'covers',
          fileName: '${user.uid}_${ts}_cover.jpg',
          contentType: 'image/jpeg',
        );
        if (_coverUrl == null) throw Exception('Cover upload failed.');
      }

      // Album / EP row
      if (job.isRelease && _releaseId == null) {
        _releaseId = await ReleaseService.createRelease(
          uid: user.uid,
          releaseType: job.type.toLowerCase(),
          title: job.releaseTitle,
          libraryId: job.libraryId,
          labelLibraryId: job.labelLibraryId,
          coverUrl: _coverUrl,
        );
      }

      for (var i = 0; i < n; i++) {
        if (_doneTracks.contains(i)) continue;
        final t = job.tracks[i];
        void step(double within) => _setProgress((i + within) / n * 0.97);

        step(0.05);
        final prep = await _prepareAudio(t.audio);

        step(0.3);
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
          step(0.7);
          imageUrl = await R2Service.upload(
            file: t.image!,
            folder: 'covers',
            fileName: '${user.uid}_${ts}_${i}_cover.jpg',
            contentType: 'image/jpeg',
          );
        }

        step(0.85);
        final row = await SongService.uploadSong(
          audioFile: prep.$1,
          title: t.title,
          artist: job.artistName,
          contentType: 'Music',
          genre: job.genre,
          releaseType: job.type,
          isFree: true,
          price: 0,
          description: job.description,
          lyrics: job.isRelease ? null : job.lyrics,
          moods: job.moods,
          categories: job.categories.isEmpty ? ['Default'] : job.categories,
          regions: job.regions,
          producers: job.producers,
          songWriters: job.songWriters,
          studioName: job.studioName.isEmpty ? null : job.studioName,
          collaborators:
              job.collaboratorNames.isEmpty ? null : job.collaboratorNames,
          libraryId: job.libraryId,
          labelLibraryId: job.labelLibraryId,
          originalSizeKB: prep.$2,
          compressedSizeKB: prep.$3,
          preUploadedAudioUrl: audioUrl,
          preUploadedCoverUrl: imageUrl,
          releaseAt: job.releaseAt,
        );
        if (row == null) throw Exception('Could not save the song.');

        await ReleaseService.finishSong(
          songId: row['id'],
          releaseId: _releaseId,
          trackNumber: job.isRelease ? i + 1 : null,
          credits: job.credits,
          collaboratorLibraryIds: job.collaboratorIds,
        );
        _doneTracks.add(i);
      }

      // Done
      progress = 1.0;
      notifyListeners();
      if (job.draftId != null) {
        try {
          await DraftService.delete(user.uid, job.draftId!);
        } catch (_) {}
      }
      await Future.delayed(const Duration(milliseconds: 900));
      busy = false;
      _job = null;
      completedCount++;
      _removeBadge();
      _showMessage(
          job.releaseAt != null
              ? (job.isRelease
                  ? '${job.type} scheduled'
                  : 'Song scheduled')
              : (job.isRelease
                  ? '${job.type} uploaded successfully'
                  : 'Song uploaded successfully'),
          ok: true);
      notifyListeners();
    } catch (e) {
      debugPrint('Upload error: $e');
      busy = false;
      failed = true;
      _removeBadge();
      final done = _doneTracks.length;
      final total = job.tracks.length;
      await _trimDraft(user.uid, job);
      final kept = job.draftId != null ? ' Saved to Drafts.' : '';
      _showMessage(
          done > 0
              ? 'Upload stopped ($done of $total songs saved).$kept'
              : 'Upload failed.$kept',
          ok: false);
      notifyListeners();
    }
  }

  // After a partly finished album: keep only the songs that are NOT
  // uploaded yet in the draft, so reopening it can't upload them twice.
  Future<void> _trimDraft(String uid, UploadJob job) async {
    final id = job.draftId;
    if (id == null || _doneTracks.isEmpty) return;
    try {
      final list = await DraftService.load(uid);
      final i = list.indexWhere((d) => d['id'] == id);
      if (i < 0) return;
      _draftTracksBase ??= ((list[i]['tracks'] as List?) ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      final keep = <Map<String, dynamic>>[];
      for (var k = 0; k < _draftTracksBase!.length; k++) {
        if (!_doneTracks.contains(k)) keep.add(_draftTracksBase![k]);
      }
      list[i]['tracks'] = keep;
      await DraftService.save(uid, list[i]);
    } catch (_) {}
  }

  void _setProgress(double p) {
    progress = p;
    notifyListeners();
  }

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

  // ── Overlay (shows on top of the whole app) ──────────────
  void _showBadge() {
    _removeBadge();
    final overlay = _overlay;
    if (overlay == null || !overlay.mounted) return;
    try {
      _badge = OverlayEntry(builder: (_) => const _UploadBadge());
      overlay.insert(_badge!);
    } catch (_) {}
  }

  void _removeBadge() {
    try {
      _badge?.remove();
      _badge?.dispose();
    } catch (_) {}
    _badge = null;
  }

  void _showMessage(String text, {required bool ok}) {
    _removeMessage();
    final overlay = _overlay;
    if (overlay == null || !overlay.mounted) return;
    try {
      _message = OverlayEntry(
          builder: (_) => _UploadMessage(
              text: text,
              ok: ok,
              onRetry: retry,
              onDismiss: dismissFailure));
      overlay.insert(_message!);
      if (ok) {
        _messageTimer = Timer(const Duration(seconds: 4), _removeMessage);
      }
    } catch (_) {}
  }

  void _removeMessage() {
    _messageTimer?.cancel();
    _messageTimer = null;
    try {
      _message?.remove();
      _message?.dispose();
    } catch (_) {}
    _message = null;
  }
}

// ─────────────────────────────────────────────────────────────
// Animated "WER" with a counting percentage (top right corner)
// ─────────────────────────────────────────────────────────────
Color _cycle(double t) {
  final colors = [
    WerColors.gold,
    const Color(0xFF5AA9FF),
    WerColors.purple,
    WerColors.goldLight,
  ];
  final x = (t % 1.0) * colors.length;
  final i = x.floor() % colors.length;
  final f = x - x.floor();
  return Color.lerp(colors[i], colors[(i + 1) % colors.length], f)!;
}

class _UploadBadge extends StatefulWidget {
  const _UploadBadge();
  @override
  State<_UploadBadge> createState() => _UploadBadgeState();
}

class _UploadBadgeState extends State<_UploadBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(seconds: 3))
        ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top + 8;
    return Positioned(
      top: top,
      right: 12,
      child: IgnorePointer(
        child: Material(
          color: Colors.transparent,
          child: AnimatedBuilder(
            animation: Listenable.merge([_c, UploadManager.instance]),
            builder: (_, __) {
              final t = _c.value;
              return Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: const Color(0xE6101018),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.white12),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  for (var i = 0; i < 3; i++)
                    Text('WER'[i],
                        style: GoogleFonts.manrope(
                            color: _cycle(t + i * 0.12),
                            fontWeight: FontWeight.w900,
                            fontSize: 15,
                            letterSpacing: 1)),
                  const SizedBox(width: 10),
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: UploadManager.instance.progress),
                    duration: const Duration(milliseconds: 500),
                    builder: (_, v, __) => Text('${(v * 100).round()}%',
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 13)),
                  ),
                ]),
              );
            },
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// Simple message at the bottom: green when done, red if it failed
// ─────────────────────────────────────────────────────────────
class _UploadMessage extends StatelessWidget {
  final String text;
  final bool ok;
  final VoidCallback onRetry;
  final VoidCallback onDismiss;
  const _UploadMessage(
      {required this.text,
      required this.ok,
      required this.onRetry,
      required this.onDismiss});

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom + 110;
    return Positioned(
      left: 20,
      right: 20,
      bottom: bottom,
      child: Material(
        color: Colors.transparent,
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xE6101018),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(
                child: Text(text,
                    style: TextStyle(
                        color: ok
                            ? const Color(0xFF3DDC84)
                            : const Color(0xFFFF0000),
                        fontWeight: FontWeight.w600,
                        fontSize: 13)),
              ),
              if (!ok) ...[
                const SizedBox(width: 14),
                GestureDetector(
                  onTap: onRetry,
                  child: const Text('Retry',
                      style: TextStyle(
                          color: WerColors.gold,
                          fontWeight: FontWeight.bold,
                          fontSize: 13)),
                ),
                const SizedBox(width: 14),
                GestureDetector(
                  onTap: onDismiss,
                  child: const Text('Dismiss',
                      style: TextStyle(color: Colors.white54, fontSize: 13)),
                ),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}