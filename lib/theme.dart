import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:ui';

// ─── COLORS ───────────────────────────────────────────────────
// WER palette: charcoal background, vintage beige secondary,
// muted red for small highlights, warm white for buttons.
class WerColors {
  // Charcoal surfaces
  static const charcoal       = Color(0xFF1C1C1E); // main background
  static const charcoalRaised = Color(0xFF262628); // sheets, panels
  static const charcoalCard   = Color(0xFF2E2E31); // cards, deeper panels

  // Vintage beige (secondary)
  static const beige      = Color(0xFFD9C9A8);
  static const beigeLight = Color(0xFFEADFC6);
  static const beigeDim   = Color(0xFF8C8068);
  static const beigeGlow  = Color(0x33D9C9A8);

  // Muted red (small highlights only: active nav, progress, unread dots)
  static const red     = Color(0xFFB05252);
  static const redGlow = Color(0x55B05252);
  static const redDeep = Color(0xFF6B3A3A);

  // Warm white (buttons)
  static const warmWhite    = Color(0xFFF4EFE6);
  static const warmWhiteDim = Color(0xFFE2DAC9);
  static const warmGlow     = Color(0x33F4EFE6);

  // Status
  static const green = Color(0xFF6FA37F); // muted green for "Free"

  // ── Legacy names ────────────────────────────────────────────
  // Other screens still use these names, so they now point at the
  // new palette. Every old "gold" is now beige, every old "purple"
  // is now deep muted red. Rename them screen by screen later.
  static const gold      = beige;
  static const goldLight = beigeLight;
  static const goldGlow  = beigeGlow;
  static const purple    = redDeep;
  static const blue      = Color(0xFF7C8A9A);

  static const darkBg1     = charcoal;
  static const darkBg2     = charcoalRaised;
  static const darkBg3     = charcoalCard;
  static const darkText    = warmWhite;
  static const darkTextSub = Color(0x99F4EFE6);

  // Old light theme (no longer used, kept so old references compile)
  static const lightBg1    = Color(0xFFF8F4FF);
  static const lightBg2    = Color(0xFFEDE6FA);
  static const lightBg3    = Color(0xFFE2D8F5);
  static const lightText   = Color(0xFF0D0612);
  static const lightTextSub= Color(0x8C0D0612);
}

// ─── THEME NOTIFIER (global) ──────────────────────────────────
// WER now has one theme (charcoal). The notifier stays so older
// code keeps compiling; it is always dark.
final ValueNotifier<ThemeMode> themeNotifier =
    ValueNotifier(ThemeMode.dark);

// ─── SAVE THEME ───────────────────────────────────────────────
Future<void> saveTheme(ThemeMode mode) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString('theme', 'dark');
}

// ─── LOAD THEME ───────────────────────────────────────────────
Future<ThemeMode> loadTheme() async {
  return ThemeMode.dark;
}

// ─── GLASS DECORATION ─────────────────────────────────────────
BoxDecoration glassDecoration({
  bool isDark = true,
  double radius = 20,
  Color? borderColor,
  Color? bgColor,
}) {
  return BoxDecoration(
    color: bgColor ??
        (isDark
            ? Colors.white.withOpacity(0.05)
            : Colors.white.withOpacity(0.55)),
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(
      color: borderColor ??
          Colors.white.withOpacity(isDark ? 0.12 : 0.65),
      width: 1,
    ),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withOpacity(isDark ? 0.35 : 0.08),
        blurRadius: 30,
        offset: const Offset(0, 8),
      ),
      BoxShadow(
        color: Colors.white.withOpacity(isDark ? 0.04 : 0.5),
        blurRadius: 0,
        spreadRadius: 0,
        offset: const Offset(0, 1),
      ),
    ],
  );
}

// ─── BUTTON DECORATION (warm white) ───────────────────────────
// Name kept as goldButtonDecoration so every screen that already
// calls it gets the new warm-white button. Use black / charcoal
// text and icons on top of it.
BoxDecoration goldButtonDecoration({double radius = 30}) =>
    BoxDecoration(
      gradient: const LinearGradient(
        colors: [WerColors.warmWhite, WerColors.warmWhiteDim],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      borderRadius: BorderRadius.circular(radius),
      boxShadow: [
        BoxShadow(
          color: WerColors.warmGlow,
          blurRadius: 20,
          offset: const Offset(0, 6),
        ),
      ],
    );

// ─── GLASS CARD WIDGET ────────────────────────────────────────
class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets? padding;
  final double radius;
  final Color? borderColor;
  final Color? bgColor;
  final VoidCallback? onTap;

  const GlassCard({
    super.key,
    required this.child,
    this.padding,
    this.radius = 20,
    this.borderColor,
    this.bgColor,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    Widget card = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          decoration: glassDecoration(
            isDark: isDark,
            radius: radius,
            borderColor: borderColor,
            bgColor: bgColor,
          ),
          padding: padding ?? const EdgeInsets.all(16),
          child: child,
        ),
      ),
    );

    if (onTap != null) {
      card = GestureDetector(onTap: onTap, child: card);
    }

    return card;
  }
}

// ─── AMBIENT BLOBS ────────────────────────────────────────────
// Removed: WER backgrounds are plain charcoal. Kept as an empty
// widget so screens that still use AmbientBlobs() keep compiling.
class AmbientBlobs extends StatelessWidget {
  const AmbientBlobs({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

// ─── WER THEME (the only one) ─────────────────────────────────
ThemeData werDarkTheme() => ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: WerColors.charcoal,
      primaryColor: WerColors.warmWhite,
      colorScheme: const ColorScheme.dark(
        primary: WerColors.warmWhite,
        onPrimary: WerColors.charcoal,
        secondary: WerColors.beige,
        tertiary: WerColors.red,
        surface: WerColors.charcoalRaised,
      ),
      textTheme: GoogleFonts.dmSansTextTheme(
        ThemeData.dark().textTheme.apply(
              bodyColor: WerColors.darkText,
              displayColor: WerColors.darkText,
            ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: WerColors.warmWhite,
          foregroundColor: WerColors.charcoal,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: WerColors.warmWhite,
          foregroundColor: WerColors.charcoal,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white.withOpacity(0.05),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide:
              BorderSide(color: Colors.white.withOpacity(0.12)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide:
              BorderSide(color: Colors.white.withOpacity(0.12)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: WerColors.beige),
        ),
        hintStyle:
            TextStyle(color: WerColors.darkText.withOpacity(0.4)),
        labelStyle: const TextStyle(color: WerColors.beige),
      ),
    );

// Old light theme now just returns the WER theme, so any leftover
// reference still compiles and still looks right.
ThemeData werLightTheme() => werDarkTheme();