import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../ui/tokens.dart';

class AppTheme {
  /// The Material theme for the active [DT.palette].
  static ThemeData get current {
    final dark = DT.isDark;
    final base = dark ? ThemeData.dark(useMaterial3: true) : ThemeData.light(useMaterial3: true);
    final text = GoogleFonts.interTextTheme(base.textTheme).apply(bodyColor: DT.text, displayColor: DT.text);
    return base.copyWith(
      scaffoldBackgroundColor: DT.bg,
      canvasColor: DT.bg,
      colorScheme: (dark ? ColorScheme.dark : ColorScheme.light)(
        primary: DT.lime,
        onPrimary: DT.onLime,
        secondary: DT.purple,
        surface: DT.surface,
        onSurface: DT.text,
        error: DT.danger,
      ),
      textTheme: text,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        foregroundColor: DT.text,
        titleTextStyle: text.titleLarge?.copyWith(fontSize: 24, fontWeight: FontWeight.w700, color: DT.text),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: DT.surfaceHigh,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(DT.rCard)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: DT.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(DT.rHero))),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: DT.surfaceHigh,
        contentTextStyle: text.bodyMedium?.copyWith(color: DT.text),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(DT.rSmall)),
      ),
      dividerTheme: DividerThemeData(color: DT.stroke, thickness: 1),
      splashFactory: InkSparkle.splashFactory,
    );
  }
}
