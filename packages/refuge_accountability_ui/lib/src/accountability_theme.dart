// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Calm-tech Material 3 theme for the standalone Refuge Accountability module.
///
/// Uses muted sage and warm stone neutrals with no harsh red overdue accents,
/// streaks, or gamified badges.
abstract final class RefugeAccountabilityTheme {
  static const Color calmSage = Color(0xFF4E7A65);
  static const Color warmSurface = Color(0xFFF7F8F6);
  static const Color softCard = Color(0xFFFFFFFF);
  static const Color gentleTint = Color(0xFFEAF1ED);
  static const Color graceTint = Color(0xFFF3EFE6);

  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(seedColor: calmSage, surface: warmSurface);
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: warmSurface,
      cardTheme: const CardThemeData(
        color: softCard,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
          side: BorderSide(color: Color(0xFFE1E6E2)),
        ),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: softCard,
        border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
      ),
    );
  }
}
