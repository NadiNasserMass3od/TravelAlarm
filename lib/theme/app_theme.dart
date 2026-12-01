import 'package:flutter/material.dart';

abstract final class BrandColors {
  static const midnight = Color(0xFF171428);
  static const plum = Color(0xFF292141);
  static const mint = Color(0xFF54E0B2);
  static const amber = Color(0xFFFFC96B);
  static const canvas = Color(0xFFF7F5FB);
  static const surface = Color(0xFFFFFFFF);
  static const softMint = Color(0xFFE4F8F1);
  static const outline = Color(0xFFE5E0ED);
}

abstract final class AppTheme {
  static ThemeData get light {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: BrandColors.mint,
      brightness: Brightness.light,
    ).copyWith(
      primary: BrandColors.midnight,
      onPrimary: Colors.white,
      primaryContainer: BrandColors.softMint,
      onPrimaryContainer: BrandColors.midnight,
      secondary: BrandColors.mint,
      onSecondary: BrandColors.midnight,
      tertiary: BrandColors.amber,
      onTertiary: BrandColors.midnight,
      surface: BrandColors.surface,
      onSurface: BrandColors.midnight,
      outline: BrandColors.outline,
      error: const Color(0xFFB42318),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: BrandColors.canvas,
      appBarTheme: const AppBarTheme(
        centerTitle: false,
        backgroundColor: BrandColors.canvas,
        foregroundColor: BrandColors.midnight,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        titleTextStyle: TextStyle(
          color: BrandColors.midnight,
          fontSize: 21,
          fontWeight: FontWeight.w700,
        ),
      ),
      cardTheme: CardThemeData(
        color: BrandColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 1,
        shadowColor: BrandColors.midnight.withValues(alpha: 0.07),
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: BrandColors.outline),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 52),
          backgroundColor: BrandColors.midnight,
          foregroundColor: Colors.white,
          disabledBackgroundColor: const Color(0xFFE7E4EC),
          disabledForegroundColor: const Color(0xFF9B96A5),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 50),
          foregroundColor: BrandColors.midnight,
          side: const BorderSide(color: BrandColors.outline),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: BrandColors.mint,
        foregroundColor: BrandColors.midnight,
        elevation: 2,
        extendedTextStyle: TextStyle(fontWeight: FontWeight.w700),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFFFAF9FC),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: BrandColors.outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: BrandColors.outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: BrandColors.mint, width: 2),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return BrandColors.midnight;
          }
          return Colors.white;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return BrandColors.mint;
          return const Color(0xFFD9D5DF);
        }),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: BrandColors.midnight,
        contentTextStyle: const TextStyle(color: Colors.white),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      dividerTheme: const DividerThemeData(color: BrandColors.outline),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: BrandColors.midnight,
      ),
    );
  }
}
