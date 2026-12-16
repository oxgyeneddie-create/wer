import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'theme.dart';

// ─────────────────────────────────────────────────────────────
// SCHEDULE SERVICE — songs that go live at a chosen date and time.
// A song with songs.release_at in the future is hidden from listeners
// (SongService / BlockService.allows check isLive) and appears by
// itself once the time passes. The owner always sees it in My Catalog.
// Run profiles_schedule.sql in Supabase first.
// ─────────────────────────────────────────────────────────────
class ScheduleService {
  static SupabaseClient get _db => Supabase.instance.client;

  /// The go-live time of a song row, or null when it is not scheduled.
  static DateTime? releaseAt(Map<String, dynamic> song) {
    final raw = song['release_at'];
    if (raw == null) return null;
    return DateTime.tryParse(raw.toString())?.toLocal();
  }

  /// True when the song is already visible to listeners.
  static bool isLive(Map<String, dynamic> song) {
    final at = releaseAt(song);
    return at == null || !at.isAfter(DateTime.now());
  }

  /// True when the song is still waiting for its release time.
  static bool isScheduled(Map<String, dynamic> song) => !isLive(song);

  /// "Tue 22 Dec, 18:00"
  static String label(DateTime d) {
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    final hh = d.hour.toString().padLeft(2, '0');
    final mm = d.minute.toString().padLeft(2, '0');
    return '${days[d.weekday - 1]} ${d.day} ${months[d.month - 1]}, $hh:$mm';
  }

  /// "in 3 days", "in 5 hours", "in 12 minutes"
  static String countdown(DateTime d) {
    final diff = d.difference(DateTime.now());
    if (diff.inDays >= 1) {
      return 'in ${diff.inDays} ${diff.inDays == 1 ? 'day' : 'days'}';
    }
    if (diff.inHours >= 1) {
      return 'in ${diff.inHours} ${diff.inHours == 1 ? 'hour' : 'hours'}';
    }
    final m = diff.inMinutes < 1 ? 1 : diff.inMinutes;
    return 'in $m ${m == 1 ? 'minute' : 'minutes'}';
  }

  /// Change the go-live time of one song (or of every song in an album).
  static Future<void> setReleaseAt({
    required List<dynamic> songIds,
    required DateTime? when, // null = release right now
  }) async {
    try {
      final value = when?.toUtc().toIso8601String();
      for (final id in songIds) {
        await _db.from('songs').update({'release_at': value}).eq('id', id);
      }
    } on PostgrestException catch (e) {
      throw Exception(e.message);
    }
  }

  /// Date then time picker. Returns null if the person cancels.
  /// The time must be at least 5 minutes from now.
  static Future<DateTime?> pickReleaseTime(BuildContext context,
      {DateTime? initial}) async {
    final now = DateTime.now();
    final start = (initial != null && initial.isAfter(now))
        ? initial
        : now.add(const Duration(days: 1));
    ThemeData pickerTheme(BuildContext c) => Theme.of(c).copyWith(
          colorScheme: const ColorScheme.dark(
            primary: WerColors.beige,
            onPrimary: WerColors.charcoal,
            surface: WerColors.charcoalRaised,
            onSurface: WerColors.warmWhite,
          ),
        );
    final date = await showDatePicker(
      context: context,
      initialDate: start,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
      helpText: 'Release date',
      builder: (c, child) => Theme(data: pickerTheme(c), child: child!),
    );
    if (date == null || !context.mounted) return null;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(start),
      helpText: 'Release time',
      builder: (c, child) => Theme(data: pickerTheme(c), child: child!),
    );
    if (time == null) return null;
    final picked =
        DateTime(date.year, date.month, date.day, time.hour, time.minute);
    if (picked.isBefore(now.add(const Duration(minutes: 5)))) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: const Text('Pick a time at least 5 minutes from now.',
              style: TextStyle(
                  color: Color(0xFFFF0000), fontWeight: FontWeight.w600)),
          backgroundColor: WerColors.charcoalRaised,
          behavior: SnackBarBehavior.floating,
        ));
      }
      return null;
    }
    return picked;
  }
}