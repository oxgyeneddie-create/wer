import 'package:supabase_flutter/supabase_flutter.dart';

// ─────────────────────────────────────────────────────────────
// BANNERS — images for the Featured hero card on Home.
// Images live in R2; the table only stores their links.
// If the table is empty or the call fails, Home shows the
// plain placeholder card instead.
// ─────────────────────────────────────────────────────────────
class BannerService {
  static Future<List<Map<String, dynamic>>> getActive() async {
    try {
      final rows = await Supabase.instance.client
          .from('banners')
          .select()
          .eq('active', true)
          .order('sort_order', ascending: true);
      return List<Map<String, dynamic>>.from(rows);
    } catch (_) {
      return [];
    }
  }
}