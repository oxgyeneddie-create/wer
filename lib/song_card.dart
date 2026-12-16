import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'theme.dart';
import 'home_screen.dart' show werHeader, werBody;

// ─────────────────────────────────────────────────────────────
// WER SONG CARD — the small square card used in the Library
// (2 per row). Cover fills the card, title and artist sit at the
// bottom-left, a plays pill under them, bookmark top-right.
// ─────────────────────────────────────────────────────────────

String formatPlays(num n) {
  if (n >= 1000000) {
    final v = n / 1000000;
    return '${v >= 10 ? v.toStringAsFixed(0) : v.toStringAsFixed(1)}M';
  }
  if (n >= 1000) {
    final v = n / 1000;
    return '${v >= 10 ? v.toStringAsFixed(0) : v.toStringAsFixed(1)}K';
  }
  return '${n.toInt()}';
}

class WerSongCard extends StatelessWidget {
  final String title;
  final String artist;
  final String? imageUrl;
  final Uint8List? imageBytes;
  final String pillText;
  final IconData pillIcon;
  final bool saved;
  final bool playing;
  final VoidCallback onTap;
  final VoidCallback? onSave;

  const WerSongCard({
    super.key,
    required this.title,
    required this.artist,
    required this.onTap,
    this.imageUrl,
    this.imageBytes,
    this.pillText = '',
    this.pillIcon = Icons.play_arrow_rounded,
    this.saved = false,
    this.playing = false,
    this.onSave,
  });

  Widget _background() {
    if (imageBytes != null) {
      return Image.memory(imageBytes!, fit: BoxFit.cover);
    }
    final url = imageUrl;
    if (url != null && url.isNotEmpty) {
      return Image.network(url,
          fit: BoxFit.cover, errorBuilder: (_, __, ___) => _fallback());
    }
    return _fallback();
  }

  Widget _fallback() => Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
              colors: [WerColors.charcoalCard, WerColors.redDeep],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight),
        ),
        child: const Center(
            child: Icon(Icons.music_note_rounded,
                color: Colors.white24, size: 40)),
      );

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: playing
              ? Border.all(color: WerColors.beige, width: 1.5)
              : null,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Stack(fit: StackFit.expand, children: [
            _background(),
            // dark fade at the bottom so the words are readable
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0.35, 1.0],
                  colors: [Colors.transparent, Color(0xDD000000)],
                ),
              ),
            ),
            if (onSave != null)
              Positioned(
                top: 8,
                right: 8,
                child: GestureDetector(
                  onTap: onSave,
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: WerColors.warmWhite,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                        saved
                            ? Icons.bookmark_rounded
                            : Icons.bookmark_border_rounded,
                        size: 18,
                        color: WerColors.charcoal),
                  ),
                ),
              ),
            Positioned(
              left: 10,
              right: 10,
              bottom: 10,
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: werHeader(fontSize: 15, color: Colors.white)
                            .copyWith(letterSpacing: 0)),
                    const SizedBox(height: 1),
                    Text(artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            werBody(fontSize: 12, color: WerColors.beigeLight)),
                    if (pillText.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: WerColors.warmWhite,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(pillIcon, size: 12, color: WerColors.charcoal),
                          const SizedBox(width: 3),
                          Text(pillText,
                              style: werBody(
                                  fontSize: 10.5,
                                  color: WerColors.charcoal,
                                  fontWeight: FontWeight.w600)),
                        ]),
                      ),
                    ],
                  ]),
            ),
          ]),
        ),
      ),
    );
  }
}