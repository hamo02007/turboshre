import 'package:flutter/material.dart';

/// Minimalist dark design system.
class K {
  static const bg = Color(0xFF0D0F12);
  static const card = Color(0xFF161A20);
  static const card2 = Color(0xFF1C212A);
  static const line = Color(0xFF252A34);
  static const cyan = Color(0xFF00E5FF);
  static const blue = Color(0xFF3B82F6);
  static const accent = cyan;
  static const accentSoft = Color(0x2200E5FF);
  static const blueSoft = Color(0x223B82F6);
  static const text = Color(0xFFE6EDF3);
  static const sub = Color(0xFF8B95A5);
  static const ok = Color(0xFF10B981);
  static const danger = Color(0xFFEF4444);
  static const warn = Color(0xFFF59E0B);
  static const veil = Color(0xCC0D0F12);
  static const onAccent = Color(0xFF001018);

  static const LinearGradient grad = LinearGradient(
    colors: [cyan, blue],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const List<List<Color>> avatars = [
    [Color(0xFF00E5FF), Color(0xFF3B82F6)],
    [Color(0xFF10B981), Color(0xFF0EA5E9)],
    [Color(0xFFA855F7), Color(0xFF6366F1)],
    [Color(0xFFF59E0B), Color(0xFFEF4444)],
    [Color(0xFFEC4899), Color(0xFF8B5CF6)],
    [Color(0xFF22D3EE), Color(0xFF10B981)],
  ];
}

ThemeData buildTheme() {
  final base = ThemeData(brightness: Brightness.dark, useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: K.bg,
    colorScheme: const ColorScheme.dark(
      primary: K.cyan,
      onPrimary: K.onAccent,
      secondary: K.blue,
      onSecondary: Colors.white,
      surface: K.card,
      onSurface: K.text,
      error: K.danger,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: K.bg,
      foregroundColor: K.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    dividerColor: K.line,
    splashFactory: InkRipple.splashFactory,
  );
}
