import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:audio_service/audio_service.dart' show MediaItem;
import 'favorites_service.dart';
import 'globals.dart' show audioHandler;
import 'theme.dart';
import 'home_screen.dart' show werHeader, werBody;

// ─────────────────────────────────────────────────────────────
// FAVOURITES
// Songs the user hearted in the player. Saved on the phone by
// FavoritesService. Tap a song to play the whole list from there.
// Tap the heart (or swipe left) to remove a song.
// ─────────────────────────────────────────────────────────────
const Color _sub = Color(0xFFA39E94);

class FavouritesScreen extends StatefulWidget {
  const FavouritesScreen({super.key});
  @override
  State<FavouritesScreen> createState() => _FavouritesScreenState();
}

class _FavouritesScreenState extends State<FavouritesScreen> {
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    FavoritesService.load().then((_) {
      if (mounted) setState(() => _ready = true);
    });
  }

  void _play(List<MediaItem> items, int index) {
    HapticFeedback.selectionClick();
    audioHandler.playFromList(items, index);
  }

  Future<void> _remove(MediaItem item) async {
    HapticFeedback.lightImpact();
    await FavoritesService.toggle(item); // already a favourite, so this removes it
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: WerColors.charcoal,
      appBar: AppBar(
        backgroundColor: WerColors.charcoal,
        elevation: 0,
        iconTheme: const IconThemeData(color: WerColors.warmWhite),
        title: Text('Favourites',
            style: werHeader(fontSize: 18, color: WerColors.warmWhite)),
      ),
      body: !_ready
          ? const Center(
              child: CircularProgressIndicator(
                  color: WerColors.gold, strokeWidth: 2))
          : ValueListenableBuilder<Set<String>>(
              valueListenable: FavoritesService.ids,
              builder: (context, _, __) {
                final items = FavoritesService.mediaItems;
                if (items.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 40),
                      child: Text(
                          'Tap the heart in the player and your favourite songs will show here',
                          textAlign: TextAlign.center,
                          style: werBody(color: _sub, fontSize: 13)),
                    ),
                  );
                }
                return ListView.builder(
                  padding: const EdgeInsets.only(bottom: 160),
                  itemCount: items.length,
                  itemBuilder: (_, i) => _tile(items, i),
                );
              },
            ),
    );
  }

  Widget _tile(List<MediaItem> items, int i) {
    final item = items[i];
    final cover = item.artUri?.toString() ?? '';
    return Dismissible(
      key: ValueKey(item.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        color: const Color(0xFFFF0000).withOpacity(0.85),
        child: const Icon(Icons.heart_broken_rounded, color: Colors.white),
      ),
      onDismissed: (_) => _remove(item),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        InkWell(
          onTap: () => _play(items, i),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: cover.isNotEmpty
                    ? Image.network(cover,
                        width: 52,
                        height: 52,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => _coverBox())
                    : _coverBox(),
              ),
              const SizedBox(width: 12),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                Text(item.title,
                    style: werBody(
                        fontSize: 14,
                        color: WerColors.warmWhite,
                        fontWeight: FontWeight.w700),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
                Text(item.artist ?? '',
                    style: werBody(fontSize: 12, color: _sub),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
              ])),
              IconButton(
                onPressed: () => _remove(item),
                icon: const Icon(Icons.favorite_rounded,
                    color: WerColors.gold, size: 22),
              ),
            ]),
          ),
        ),
        const Divider(
            height: 1,
            thickness: 0.6,
            indent: 80,
            endIndent: 16,
            color: Colors.white12),
      ]),
    );
  }

  Widget _coverBox() => Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
          gradient: LinearGradient(colors: [
            WerColors.gold.withOpacity(0.4),
            WerColors.purple.withOpacity(0.6)
          ]),
          borderRadius: BorderRadius.circular(10)),
      child: const Icon(Icons.music_note, color: WerColors.gold, size: 24));
}