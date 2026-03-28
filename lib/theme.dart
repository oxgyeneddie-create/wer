import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:ui';

// ─── COLORS ───────────────────────────────────────────────────
class WerColors {
  static const gold        = Color(0xFFD4A017);
  static const goldLight   = Color(0xFFF0C84A);
  static const goldGlow    = Color(0x55D4A017);
  static const purple      = Color(0xFF8B2FC9);
  static const blue        = Color(0xFF3B82F6);
  static const green       = Color(0xFF22C55E);

  // Dark theme
  static const darkBg1     = Color(0xFF060408);
  static const darkBg2     = Color(0xFF0E0812);
  static const darkBg3     = Color(0xFF160F1E);
  static const darkText    = Color(0xFFF5F0FF);
  static const darkTextSub = Color(0x8CF5F0FF);

  // Light theme
  static const lightBg1    = Color(0xFFF8F4FF);
  static const lightBg2    = Color(0xFFEDE6FA);
  static const lightBg3    = Color(0xFFE2D8F5);
  static const lightText   = Color(0xFF0D0612);
  static const lightTextSub= Color(0x8C0D0612);
}

// ─── THEME NOTIFIER (global) ──────────────────────────────────
final ValueNotifier<ThemeMode> themeNotifier =
    ValueNotifier(ThemeMode.dark);

// ─── SAVE THEME ───────────────────────────────────────────────
Future<void> saveTheme(ThemeMode mode) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(
      'theme', mode == ThemeMode.dark ? 'dark' : 'light');
}

// ─── LOAD THEME ───────────────────────────────────────────────
Future<ThemeMode> loadTheme() async {
  final prefs = await SharedPreferences.getInstance();
  final saved = prefs.getString('theme');
  return saved == 'light' ? ThemeMode.light : ThemeMode.dark;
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

// ─── GOLD BUTTON DECORATION ───────────────────────────────────
BoxDecoration goldButtonDecoration({double radius = 30}) =>
    BoxDecoration(
      gradient: const LinearGradient(
        colors: [WerColors.goldLight, WerColors.gold],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      borderRadius: BorderRadius.circular(radius),
      boxShadow: [
        BoxShadow(
          color: WerColors.goldGlow,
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
class AmbientBlobs extends StatefulWidget {
  const AmbientBlobs({super.key});

  @override
  State<AmbientBlobs> createState() => _AmbientBlobsState();
}

class _AmbientBlobsState extends State<AmbientBlobs>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _anim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    )..repeat(reverse: true);
    _anim = Tween<double>(begin: 1.0, end: 1.2).animate(
      CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _anim,
      builder: (_, __) => Stack(
        children: [
          Positioned(
            top: -80, left: -80,
            child: Transform.scale(
              scale: _anim.value,
              child: _blob(300, WerColors.gold.withOpacity(0.13)),
            ),
          ),
          Positioned(
            bottom: 120, right: -60,
            child: Transform.scale(
              scale: 2.2 - _anim.value,
              child: _blob(260, WerColors.purple.withOpacity(0.10)),
            ),
          ),
          Positioned(
            top: 280, left: 80,
            child: Transform.scale(
              scale: _anim.value * 0.9,
              child: _blob(200, WerColors.blue.withOpacity(0.07)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _blob(double size, Color color) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [color, Colors.transparent],
            stops: const [0.0, 0.7],
          ),
        ),
      );
}

// ─── DARK THEME ───────────────────────────────────────────────
ThemeData werDarkTheme() => ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: WerColors.darkBg1,
      primaryColor: WerColors.gold,
      colorScheme: const ColorScheme.dark(
        primary: WerColors.gold,
        secondary: WerColors.purple,
        surface: WerColors.darkBg2,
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
          borderSide: const BorderSide(color: WerColors.gold),
        ),
        hintStyle:
            TextStyle(color: WerColors.darkText.withOpacity(0.4)),
        labelStyle: const TextStyle(color: WerColors.gold),
      ),
    );

// ─── LIGHT THEME ──────────────────────────────────────────────
ThemeData werLightTheme() => ThemeData(
      brightness: Brightness.light,
      scaffoldBackgroundColor: WerColors.lightBg1,
      primaryColor: WerColors.gold,
      colorScheme: const ColorScheme.light(
        primary: WerColors.gold,
        secondary: WerColors.purple,
        surface: WerColors.lightBg2,
      ),
      textTheme: GoogleFonts.dmSansTextTheme(
        ThemeData.light().textTheme.apply(
              bodyColor: WerColors.lightText,
              displayColor: WerColors.lightText,
            ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white.withOpacity(0.6),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide:
              BorderSide(color: Colors.black.withOpacity(0.08)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide:
              BorderSide(color: Colors.black.withOpacity(0.08)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: WerColors.gold),
        ),
        hintStyle: TextStyle(
            color: WerColors.lightText.withOpacity(0.4)),
        labelStyle: const TextStyle(color: WerColors.gold),
      ),
    );