import 'package:flutter/material.dart';
import '../ui/tokens.dart';

/// Legacy colour names, re-pointed at the dark design tokens ([DT]).
/// New code should use [DT] directly.
class AppColors {
  static const Color background = DT.bg;
  static const Color surface = DT.surface;
  static const Color surfaceLight = DT.surfaceHigh;

  static const Color safeGreen = DT.lime;
  static const Color safeBg = Color(0x1FC8F04B);
  static const Color warningOrange = DT.amber;
  static const Color warningBg = Color(0x1FFFB547);
  static const Color dangerRed = DT.danger;
  static const Color dangerBg = Color(0x1FFF5A5F);
  static const Color neutralText = DT.text;

  static const Color primaryEmerald = DT.lime;
  static const Color warningAmber = DT.amber;
  static const Color dangerRose = DT.danger;
  static const Color infoIndigo = DT.purple;

  static const Color textPrimary = DT.text;
  static const Color textSecondary = DT.text2;
  static const Color textMuted = DT.text3;

  static const Color glassBorder = DT.stroke;
  static const Color glassHighlight = DT.surfaceHigh;
}
