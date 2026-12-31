import 'package:cached_network_image/cached_network_image.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'theme.dart';

/// Put your website or Play Store link here once you have one
const String inviteLink = '';

/// Row of Studio accounts, with an invite button first
class PeopleYouFollow extends StatefulWidget {
  final ValueChanged<Map<String, dynamic>> onTap;
  const PeopleYouFollow({super.key, required this.onTap});
  @override
  State<PeopleYouFollow> createState() => _PeopleYouFollowState();
}

class _PeopleYouFollowState extends State<PeopleYouFollow> {
  late final Future<List<Map<String, dynamic>>> _people = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return [];
    // Only accounts registered in Studio (they have a library)
    final db = Supabase.instance.client;
    final libs = await db
        .from('libraries')
        .select('user_id, stage_name, photo_url')
        .neq('user_id', uid)
        .limit(50);
    final followed = {
      for (final f in await db
          .from('follows')
          .select('artist_id')
          .eq('follower_id', uid))
        f['artist_id']
    };
    final people = [
      for (final l in libs)
        {
          'id': l['user_id'],
          'display_name': l['stage_name'],
          'photo_url': l['photo_url'],
        }
    ];
    // people I follow come first
    return [
      ...people.where((p) => followed.contains(p['id'])),
      ...people.where((p) => !followed.contains(p['id'])),
    ];
  }

  Future<void> _invite() async {
    final name = FirebaseAuth.instance.currentUser?.displayName ?? '';
    final find = name.isEmpty ? '' : ' Search for "$name" to chat with me.';
    await SharePlus.instance.share(
        ShareParams(text: 'Chat with me on WeR.$find $inviteLink'.trim()));
  }

  Widget _item(String name, Widget avatar, VoidCallback onTap) =>
      GestureDetector(
        onTap: onTap,
        child: SizedBox(
          width: 88,
          child: Column(children: [
            avatar,
            const SizedBox(height: 4),
            Text(name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: WerColors.warmWhite, fontSize: 11)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 108,
      child: FutureBuilder<List<Map<String, dynamic>>>(
        future: _people,
        builder: (context, snap) => ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          children: [
            _item(
                'Invite',
                const CircleAvatar(
                    radius: 36,
                    backgroundColor: WerColors.beige,
                    child: Icon(Icons.share, color: WerColors.charcoal)),
                _invite),
            for (final u in snap.data ?? <Map<String, dynamic>>[])
              _item(
                  u['display_name'] as String? ?? 'User',
                  CircleAvatar(
                    radius: 36,
                    backgroundColor: WerColors.charcoalCard,
                    backgroundImage:
                        (u['photo_url'] as String? ?? '').isNotEmpty
                            ? CachedNetworkImageProvider(
                                u['photo_url'] as String)
                            : null,
                    child: (u['photo_url'] as String? ?? '').isEmpty
                        ? const Icon(Icons.person, color: WerColors.beige)
                        : null,
                  ),
                  () => widget.onTap(u)),
          ],
        ),
      ),
    );
  }
}