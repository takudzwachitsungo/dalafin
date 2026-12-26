import 'package:flutter/material.dart';
import '../ui/tokens.dart';

/// Legacy colour names, re-pointed at the dark design tokens ([DT]).
/// New code should use [DT] directly.
class AppColors {
  static Color get background => DT.bg;
  static Color get surface => DT.surface;
  static Color get surfaceLight => DT.surfaceHigh;

  static Color get safeGreen => DT.lime;
  static const Color safeBg = Color(0x1FC8F04B);
  static Color get warningOrange => DT.amber;
  static const Color warningBg = Color(0x1FFFB547);
  static Color get dangerRed => DT.danger;
  static const Color dangerBg = Color(0x1FFF5A5F);
  static Color get neutralText => DT.text;

  static Color get primaryEmerald => DT.lime;
  static Color get warningAmber => DT.amber;
  static Color get dangerRose => DT.danger;
  static Color get infoIndigo => DT.purple;

  static Color get textPrimary => DT.text;
  static Color get textSecondary => DT.text2;
  static Color get textMuted => DT.text3;

  static Color get glassBorder => DT.stroke;
  static Color get glassHighlight => DT.surfaceHigh;
}
