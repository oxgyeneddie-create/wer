import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ─────────────────────────────────────────────────────────────
// FONT PROVIDER
// ─────────────────────────────────────────────────────────────
class WerFontProvider extends ChangeNotifier {
  static const _key = 'wer_font';

  // Options shown in the profile picker.
  // 'Default' = WER's own look: Manrope headings + Inter body (via google_fonts).
  static const List<String> fontOptions = [
    'Default',
    'Poppins',
    'Montserrat',
    'Roboto Mono',
    'Syne',
  ];

  String _current = 'Default';
  String get current => _current;

  WerFontProvider() {
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_key) ?? 'Default';
    // Old saved values (like 'Inter') fall back to Default
    _current = fontOptions.contains(saved) ? saved : 'Default';
    notifyListeners();
  }

  // Called from ProfilePage _openFontPicker onSelect callback
  Future<void> setFont(String name) async {
    _current = name;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, name);
  }

  // WER default: Manrope for headings/titles, Inter for everything else
  static TextTheme _werDefaultTheme() {
    final base = GoogleFonts.interTextTheme();
    TextStyle? h(TextStyle? s, FontWeight w) => s == null
        ? null
        : GoogleFonts.manrope(textStyle: s, fontWeight: w);
    return base.copyWith(
      displayLarge: h(base.displayLarge, FontWeight.w800),
      displayMedium: h(base.displayMedium, FontWeight.w800),
      displaySmall: h(base.displaySmall, FontWeight.w800),
      headlineLarge: h(base.headlineLarge, FontWeight.w800),
      headlineMedium: h(base.headlineMedium, FontWeight.w700),
      headlineSmall: h(base.headlineSmall, FontWeight.w700),
      titleLarge: h(base.titleLarge, FontWeight.w700),
      titleMedium: h(base.titleMedium, FontWeight.w700),
      titleSmall: h(base.titleSmall, FontWeight.w600),
    );
  }

  // Returns a TextTheme for the selected font.
  TextTheme get textTheme {
    switch (_current) {
      case 'Poppins':
        return GoogleFonts.poppinsTextTheme();
      case 'Montserrat':
        return GoogleFonts.montserratTextTheme();
      case 'Roboto Mono':
        return GoogleFonts.robotoMonoTextTheme();
      case 'Syne':
        return GoogleFonts.syneTextTheme();
      case 'Default':
      default:
        return _werDefaultTheme();
    }
  }

  // Helper: returns a single TextStyle respecting the active font.
  // In the default font, bold text (w700+) uses Manrope and
  // everything lighter uses Inter.
  TextStyle style({
    double fontSize = 14,
    FontWeight fontWeight = FontWeight.normal,
    Color color = Colors.white,
    double? letterSpacing,
    double? height,
  }) {
    switch (_current) {
      case 'Poppins':
        return GoogleFonts.poppins(
            fontSize: fontSize,
            fontWeight: fontWeight,
            color: color,
            letterSpacing: letterSpacing,
            height: height);
      case 'Montserrat':
        return GoogleFonts.montserrat(
            fontSize: fontSize,
            fontWeight: fontWeight,
            color: color,
            letterSpacing: letterSpacing,
            height: height);
      case 'Roboto Mono':
        return GoogleFonts.robotoMono(
            fontSize: fontSize,
            fontWeight: fontWeight,
            color: color,
            letterSpacing: letterSpacing,
            height: height);
      case 'Syne':
        return GoogleFonts.syne(
            fontSize: fontSize,
            fontWeight: fontWeight,
            color: color,
            letterSpacing: letterSpacing,
            height: height);
      case 'Default':
      default:
        final isHeading = fontWeight.value >= FontWeight.w700.value;
        return isHeading
            ? GoogleFonts.manrope(
                fontSize: fontSize,
                fontWeight: fontWeight,
                color: color,
                letterSpacing: letterSpacing,
                height: height)
            : GoogleFonts.inter(
                fontSize: fontSize,
                fontWeight: fontWeight,
                color: color,
                letterSpacing: letterSpacing,
                height: height);
    }
  }
}

// ─────────────────────────────────────────────────────────────
// ACCENT COLOR PROVIDER
// ─────────────────────────────────────────────────────────────
class WerAccentProvider extends ChangeNotifier {
  static const _key = 'wer_accent_color';

  Color _accent = const Color(0xFFD4A017); // WER gold default
  Color get accent => _accent;

  WerAccentProvider() {
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final val = prefs.getInt(_key);
    if (val != null) {
      _accent = Color(val);
      notifyListeners();
    }
  }

  Future<void> setAccent(Color color) async {
    _accent = color;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_key, color.value);
  }

  ThemeData buildTheme({
    required ThemeMode mode,
    required TextTheme textTheme,
  }) {
    final isDark = mode == ThemeMode.dark;
    final base = isDark ? ThemeData.dark() : ThemeData.light();
    return base.copyWith(
      textTheme: textTheme,
      colorScheme: (isDark
              ? const ColorScheme.dark()
              : const ColorScheme.light())
          .copyWith(
        primary: _accent,
        secondary: _accent,
        onPrimary: _accent.computeLuminance() > 0.5
            ? Colors.black
            : Colors.white,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? _accent : null),
        trackColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected)
                ? _accent.withOpacity(0.4)
                : null),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: _accent,
        thumbColor: _accent,
        overlayColor: _accent.withOpacity(0.2),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: _accent),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? _accent : null),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? _accent : null),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(backgroundColor: _accent),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// PLAYER STYLE PROVIDER
// ─────────────────────────────────────────────────────────────
class WerPlayerStyleProvider extends ChangeNotifier {
  static const _key = 'wer_player_style';

  String _style = 'Full';
  String get style => _style;

  WerPlayerStyleProvider() {
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    _style = prefs.getString(_key) ?? 'Full';
    notifyListeners();
  }

  Future<void> setStyle(String s) async {
    _style = s;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, s);
  }
}