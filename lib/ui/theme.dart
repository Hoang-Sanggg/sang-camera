import 'package:flutter/material.dart';

/// Bảng màu: xám than, trắng ngà, xanh rêu nhẹ.
abstract final class SangColors {
  static const charcoal = Color(0xFF1E1F1D);
  static const charcoalSurface = Color(0xFF2A2B28);
  static const charcoalHigh = Color(0xFF34352F);
  static const ivory = Color(0xFFF4F1E8);
  static const ivoryDim = Color(0xFFCFCBBF);
  static const moss = Color(0xFF7A8B69);
  static const mossLight = Color(0xFFA3B391);
  static const amber = Color(0xFFD9A441);
  static const danger = Color(0xFFCF6A5A);
}

ThemeData buildDarkTheme() {
  final scheme = ColorScheme(
    brightness: Brightness.dark,
    primary: SangColors.moss,
    onPrimary: SangColors.ivory,
    secondary: SangColors.mossLight,
    onSecondary: SangColors.charcoal,
    error: SangColors.danger,
    onError: SangColors.ivory,
    surface: SangColors.charcoal,
    onSurface: SangColors.ivory,
    surfaceContainerHighest: SangColors.charcoalHigh,
    surfaceContainer: SangColors.charcoalSurface,
  );
  return _base(scheme);
}

ThemeData buildLightTheme() {
  final scheme = ColorScheme(
    brightness: Brightness.light,
    primary: const Color(0xFF5C6E4D),
    onPrimary: SangColors.ivory,
    secondary: SangColors.moss,
    onSecondary: SangColors.ivory,
    error: const Color(0xFFB04A3A),
    onError: Colors.white,
    surface: SangColors.ivory,
    onSurface: SangColors.charcoal,
    surfaceContainerHighest: const Color(0xFFE6E2D6),
    surfaceContainer: const Color(0xFFEDE9DE),
  );
  return _base(scheme);
}

ThemeData _base(ColorScheme scheme) {
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      centerTitle: false,
    ),
    cardTheme: CardThemeData(
      color: scheme.surfaceContainer,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainer,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
