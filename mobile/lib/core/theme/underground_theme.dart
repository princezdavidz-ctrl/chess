import 'package:flutter/material.dart';

abstract final class UndergroundColors {
  static const background = Color(0xFF080A0E);
  static const surface = Color(0xFF141821);
  static const surfaceRaised = Color(0xFF1C222D);
  static const surfaceSoft = Color(0xFF242B37);
  static const gold = Color(0xFFE2B451);
  static const goldBright = Color(0xFFFFD36A);
  static const goldDeep = Color(0xFF9C6B22);
  static const ivory = Color(0xFFF5F0E6);
  static const muted = Color(0xFF9BA3B2);
  static const success = Color(0xFF45C58A);
  static const danger = Color(0xFFE36D6D);
  static const boardLight = Color(0xFFE6C995);
  static const boardDark = Color(0xFF9B6938);
}

abstract final class UndergroundTheme {
  static ThemeData get dark {
    final scheme = const ColorScheme.dark(
      primary: UndergroundColors.gold,
      onPrimary: Color(0xFF17120A),
      secondary: UndergroundColors.goldBright,
      onSecondary: Color(0xFF17120A),
      surface: UndergroundColors.surface,
      onSurface: UndergroundColors.ivory,
      error: UndergroundColors.danger,
    );
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: UndergroundColors.background,
      canvasColor: UndergroundColors.background,
      dividerColor: Colors.white12,
      appBarTheme: const AppBarTheme(
        backgroundColor: UndergroundColors.background,
        foregroundColor: UndergroundColors.ivory,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: UndergroundColors.ivory,
          fontSize: 18,
          fontWeight: FontWeight.w800,
          letterSpacing: .4,
        ),
      ),
      cardTheme: CardThemeData(
        color: UndergroundColors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: Colors.white10),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: const Color(0xFF10141B),
        indicatorColor: UndergroundColors.gold.withValues(alpha: .16),
        height: 70,
        labelTextStyle: WidgetStateProperty.resolveWith((states) =>
          TextStyle(
            fontSize: 11,
            fontWeight: states.contains(WidgetState.selected) ? FontWeight.w800 : FontWeight.w500,
            color: states.contains(WidgetState.selected) ? UndergroundColors.goldBright : UndergroundColors.muted,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith((states) =>
          IconThemeData(
            color: states.contains(WidgetState.selected) ? UndergroundColors.goldBright : UndergroundColors.muted,
            size: 23,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: UndergroundColors.surfaceRaised,
        hintStyle: const TextStyle(color: UndergroundColors.muted),
        labelStyle: const TextStyle(color: UndergroundColors.muted),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: Colors.white12),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: Colors.white12),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: UndergroundColors.gold, width: 1.4),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: UndergroundColors.gold,
          foregroundColor: const Color(0xFF17120A),
          disabledBackgroundColor: UndergroundColors.goldDeep,
          disabledForegroundColor: Colors.white54,
          minimumSize: const Size(48, 50),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
          textStyle: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: .2),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: UndergroundColors.goldBright,
          side: const BorderSide(color: UndergroundColors.goldDeep),
          minimumSize: const Size(44, 46),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: UndergroundColors.goldBright),
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: UndergroundColors.surfaceRaised,
        contentTextStyle: TextStyle(color: UndergroundColors.ivory),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

class UndergroundMark extends StatelessWidget {
  const UndergroundMark({super.key, this.size = 54, this.withGlow = false});
  final double size;
  final bool withGlow;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(size * .24),
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFFFE39A), UndergroundColors.gold, UndergroundColors.goldDeep],
      ),
      boxShadow: withGlow ? [
        BoxShadow(color: UndergroundColors.gold.withValues(alpha: .32), blurRadius: 28, spreadRadius: 2),
      ] : const [],
    ),
    child: Text(
      '♞',
      style: TextStyle(
        color: const Color(0xFF17120A),
        fontSize: size * .72,
        height: 1,
        fontWeight: FontWeight.w900,
      ),
    ),
  );
}

class GoldEyebrow extends StatelessWidget {
  const GoldEyebrow(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Text(
    text.toUpperCase(),
    style: const TextStyle(
      color: UndergroundColors.gold,
      fontSize: 10,
      fontWeight: FontWeight.w900,
      letterSpacing: 1.5,
    ),
  );
}
