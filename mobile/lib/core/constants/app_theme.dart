import 'package:flutter/material.dart';
import '../ui/tokens.dart';

class AppTheme {
  /// The Material theme for the active [DT.palette].
  static ThemeData get current {
    final dark = DT.isDark;
    // Inter is bundled in assets/fonts, so it shows offline and on first launch.
    final base = ThemeData(useMaterial3: true, brightness: dark ? Brightness.dark : Brightness.light, fontFamily: DT.font);
    // Material's own text (dialogs, menus, text buttons) uses our styles too.
    TextStyle f(TextStyle s) => s.copyWith(fontFamily: DT.font);
    final text = base.textTheme.apply(bodyColor: DT.text, displayColor: DT.text, fontFamily: DT.font).copyWith(
          headlineSmall: f(DT.heading),
          titleLarge: f(DT.title),
          titleMedium: f(DT.section),
          titleSmall: f(DT.label),
          bodyLarge: f(DT.input),
          bodyMedium: f(DT.body),
          bodySmall: f(DT.caption),
          labelLarge: f(DT.label),
          labelMedium: f(DT.captionStrong),
          labelSmall: f(DT.captionStrong),
        );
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
        titleTextStyle: text.titleLarge,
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
