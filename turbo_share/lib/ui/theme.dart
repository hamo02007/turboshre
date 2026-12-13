import 'package:flutter/material.dart';

/// OLED black + gold, minimal.
class K {
  static const bg = Color(0xFF000000);
  static const card = Color(0xFF0E0E10);
  static const card2 = Color(0xFF18181B);
  static const line = Color(0x33D4AF37);
  static const gold = Color(0xFFD4AF37);
  static const goldSoft = Color(0x22D4AF37);
  static const text = Color(0xFFF5F5F0);
  static const sub = Color(0xFF8E8E93);
  static const danger = Color(0xFFFF5E5B);
  static const ok = Color(0xFF34C759);
  static const veil = Color(0xCC000000);
}

ThemeData buildTheme() {
  final base = ThemeData(brightness: Brightness.dark, useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: K.bg,
    colorScheme: const ColorScheme.dark(
      primary: K.gold,
      onPrimary: Colors.black,
      secondary: K.gold,
      onSecondary: Colors.black,
      surface: K.card,
      onSurface: K.text,
      error: K.danger,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: K.bg,
      foregroundColor: K.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
    ),
    dividerColor: K.line,
  );
}
