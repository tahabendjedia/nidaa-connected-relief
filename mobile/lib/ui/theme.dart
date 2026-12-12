import 'package:flutter/material.dart';

/// Brand tokens, the same values as the web dashboard (dashboard/src/index.css).
abstract final class NColors {
  static const background = Color(0xFFF1F4F7);
  static const foreground = Color(0xFF0B141A);
  static const card = Color(0xFFFFFFFF);
  static const primary = Color(0xFF004B88);
  static const muted = Color(0xFFEEF3F5);
  static const mutedForeground = Color(0xFF6B7C86);
  static const accent = Color(0xFFE6FBF8);
  static const accentForeground = Color(0xFF006D63);
  static const border = Color(0xFFDDE6EA);
  static const brand = Color(0xFF00D5BF);
  static const ring = Color(0xFF14B3ED);
  static const sos = Color(0xFFDC2626);
  static const p1 = Color(0xFFD92D20);
  static const p2 = Color(0xFFC4570A);
  static const success = Color(0xFF067647);
  static const successBg = Color(0xFFECFDF3);
  static const infoBg = Color(0xFFE7F6FD);
  static const info = Color(0xFF006788);
}

abstract final class NRadius {
  static const sm = 8.0;
  static const md = 10.0;
  static const lg = 14.0;
}

const kHeading = 'NidaaHeading';
const kBody = 'NidaaBody';
const kFallback = ['Roboto'];

ThemeData buildTheme() {
  final base = ThemeData(
    useMaterial3: true,
    fontFamily: kBody,
    // The Arabic body font has no Latin letters or symbols (Wi‑Fi names,
    // "SMS", "±"): Android's Roboto fills them in.
    fontFamilyFallback: kFallback,
    scaffoldBackgroundColor: NColors.background,
    colorScheme: ColorScheme.fromSeed(
      seedColor: NColors.primary,
      primary: NColors.primary,
      error: NColors.sos,
      surface: NColors.background,
    ),
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(
      fontFamily: kBody,
      bodyColor: NColors.foreground,
      displayColor: NColors.foreground,
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

/// Text styles used across the app. Arabic text is never below 13 px.
abstract final class NText {
  static const display = TextStyle(fontFamily: kHeading, fontSize: 34, fontWeight: FontWeight.w500, height: 1.3, color: NColors.foreground);
  static const title = TextStyle(fontFamily: kHeading, fontSize: 26, fontWeight: FontWeight.w500, height: 1.35, color: NColors.foreground);
  static const heading = TextStyle(fontFamily: kBody, fontSize: 18, fontWeight: FontWeight.w600, height: 1.5, color: NColors.foreground);
  static const label = TextStyle(fontFamily: kBody, fontSize: 16, fontWeight: FontWeight.w600, height: 1.5, color: NColors.foreground);
  static const body = TextStyle(fontFamily: kBody, fontSize: 15, height: 1.6, color: NColors.foreground);
  static const muted = TextStyle(fontFamily: kBody, fontSize: 14, height: 1.5, color: NColors.mutedForeground);
  static const small = TextStyle(fontFamily: kBody, fontSize: 13, height: 1.5, color: NColors.mutedForeground);
}
