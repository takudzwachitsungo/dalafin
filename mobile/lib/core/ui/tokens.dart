import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';

/// Dalafin design tokens (dark only). See docs/superpowers/specs/2026-12-14-dalafin-dark-ui-design.md.
///
/// Text styles carry no font family: they inherit Inter from the app theme,
/// so widget tests (which use a plain theme) never fetch fonts.
/// One full set of colours. [DT] reads from whichever is active.
class DTPalette {
  const DTPalette({
    required this.brightness,
    required this.bg,
    required this.surface,
    required this.surfaceHigh,
    required this.stroke,
    required this.lime,
    required this.onLime,
    required this.limeInk,
    required this.purple,
    required this.coral,
    required this.sky,
    required this.amber,
    required this.danger,
    required this.pink,
    required this.teal,
    required this.text,
    required this.text2,
    required this.text3,
  });
  final Brightness brightness;
  final Color bg, surface, surfaceHigh, stroke;
  final Color lime, onLime, limeInk;
  final Color purple, coral, sky, amber, danger, pink, teal;
  final Color text, text2, text3;

  static const dark = DTPalette(
    brightness: Brightness.dark,
    bg: Color(0xFF0A0A0D),
    surface: Color(0xFF15151A),
    surfaceHigh: Color(0xFF1E1E25),
    stroke: Color(0xFF26262E),
    lime: Color(0xFFC8F04B),
    onLime: Color(0xFF0A0A0D),
    limeInk: Color(0xFFC8F04B),
    purple: Color(0xFF8B7CF6),
    coral: Color(0xFFFF7A59),
    sky: Color(0xFF4CC2F1),
    amber: Color(0xFFFFB547),
    danger: Color(0xFFFF5A5F),
    pink: Color(0xFFF472B6),
    teal: Color(0xFF2DD4BF),
    text: Color(0xFFF4F4F6),
    text2: Color(0xFF8E8E99),
    text3: Color(0xFF5E5E68),
  );

  /// Same accents, deepened where they sit on white so text stays readable.
  static const light = DTPalette(
    brightness: Brightness.light,
    bg: Color(0xFFF3F4EF),
    surface: Color(0xFFFFFFFF),
    surfaceHigh: Color(0xFFECEEE7),
    stroke: Color(0xFFE2E4DC),
    lime: Color(0xFFC8F04B),
    onLime: Color(0xFF0A0A0D),
    limeInk: Color(0xFF4D7C0F),
    purple: Color(0xFF7564F0),
    coral: Color(0xFFEF5F3C),
    sky: Color(0xFF1A93C9),
    amber: Color(0xFFD08506),
    danger: Color(0xFFE0393E),
    pink: Color(0xFFD9468E),
    teal: Color(0xFF0E9686),
    text: Color(0xFF0D0E0B),
    text2: Color(0xFF5F625A),
    text3: Color(0xFF9A9D94),
  );
}

/// Dalafin design tokens. Colours come from the active [DTPalette] (light by
/// default); the app root switches it and rebuilds when the user changes theme.
///
/// Text styles carry no font family: they inherit Inter from the app theme,
/// so widget tests (which use a plain theme) never fetch fonts.
abstract final class DT {
  static DTPalette palette = DTPalette.light;
  static bool get isDark => palette.brightness == Brightness.dark;

  static Color get bg => palette.bg;
  static Color get surface => palette.surface;
  static Color get surfaceHigh => palette.surfaceHigh;
  static Color get stroke => palette.stroke;

  /// Bright fill colour (hero card, active tab, primary buttons).
  static Color get lime => palette.lime;
  static Color get onLime => palette.onLime;

  /// The accent for text and icons on surfaces; lime in dark, deep green in light.
  static Color get limeInk => palette.limeInk;
  static Color get purple => palette.purple;
  static Color get coral => palette.coral;
  static Color get sky => palette.sky;
  static Color get amber => palette.amber;
  static Color get danger => palette.danger;
  static Color get pink => palette.pink;
  static Color get teal => palette.teal;

  static Color get text => palette.text;
  static Color get text2 => palette.text2;
  static Color get text3 => palette.text3;

  static const rCard = 24.0;
  static const rHero = 28.0;
  static const rSmall = 14.0;

  /// Side padding of every screen.
  static const gutter = 16.0;

  /// One colour per category: the budget ring and bars tell them apart by it.
  static Color categoryColor(String category) => switch (category) {
        'Food & Dining' => coral,
        'Groceries' => _either(0xFF5BD07A, 0xFF2E8B47),
        'Transport' => sky,
        'Airtime & Data' => _either(0xFF7AA2FF, 0xFF3B6FD8),
        'Bills & Utilities' => purple,
        'Rent' => _either(0xFFC9996B, 0xFF97683A),
        'School fees' => _either(0xFFE0D25C, 0xFF857A10),
        'Family support' => _either(0xFFD58CFF, 0xFFA74BD6),
        'Gifts & Birthdays' => _either(0xFFFF8FA0, 0xFFC93D5E),
        'Shopping' => amber,
        'Entertainment' => pink,
        'Health & Fitness' || 'Health' => teal,
        'Loans' => amber,
        _ => text2,
      };

  static Color _either(int dark, int light) => Color(isDark ? dark : light);

  static IconData categoryIcon(String category) => switch (category) {
        'Food & Dining' => Iconsax.coffee_copy,
        'Groceries' => Iconsax.shopping_cart_copy,
        'Transport' => Iconsax.bus_copy,
        'Airtime & Data' => Iconsax.simcard_copy,
        'Bills & Utilities' => Iconsax.receipt_item_copy,
        'Rent' => Iconsax.house_2_copy,
        'School fees' => Iconsax.teacher_copy,
        'Family support' => Iconsax.people_copy,
        'Gifts & Birthdays' => Iconsax.gift_copy,
        'Shopping' => Iconsax.shopping_bag_copy,
        'Entertainment' => Iconsax.video_play_copy,
        'Health & Fitness' || 'Health' => Iconsax.heart_copy,
        'Loans' => Iconsax.money_change_copy,
        _ => Iconsax.more_copy,
      };

  static const _tab = [FontFeature.tabularFigures()];

  /// Bundled fonts (see pubspec): Inter for text, Inter Display for big numbers.
  static const font = 'Inter';
  static const displayFont = 'InterDisplay';

  // The only sizes and weights in the app (type_scale_test checks this). Three weights:
  // 400 to read, 600 to pick out, 700 for headings and big numbers. Screens change the
  // colour, never the size or weight. Letter spacing is always set: left out, text
  // picks up Android's wide default and looks like another font.

  /// The amount being typed on the Spend screen.
  static TextStyle get amount => hero.copyWith(fontSize: 64, letterSpacing: -2);

  /// The one big number on a lime card.
  static TextStyle get display => hero.copyWith(fontSize: 46, letterSpacing: -1.4);
  static TextStyle get hero => TextStyle(
      fontFamily: displayFont, fontSize: 34, fontWeight: FontWeight.w700, letterSpacing: -1.0, color: text,
      fontFeatures: _tab, height: 1.1);

  /// The opening line of a full page, such as a Get started step.
  static TextStyle get headline => hero.copyWith(fontSize: 30, letterSpacing: -0.8, height: 1.15);

  /// Page titles.
  static TextStyle get title => TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.4, color: text);

  /// Titles of sheets and dialogs, and headings inside a page.
  static TextStyle get heading => title.copyWith(fontSize: 18, letterSpacing: -0.3);
  static TextStyle get cardNumber => TextStyle(
      fontFamily: displayFont, fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.5, color: text,
      fontFeatures: _tab);

  /// Names of sections and cards. Rows in a list use [label].
  static TextStyle get section => label.copyWith(fontSize: 16, letterSpacing: -0.2);

  /// Main buttons and the text typed into fields.
  static TextStyle get button => label.copyWith(fontSize: 15);
  static TextStyle get input => body.copyWith(fontSize: 15);
  static TextStyle get body => TextStyle(fontSize: 14, fontWeight: FontWeight.w400, letterSpacing: 0, color: text);
  static TextStyle get bodyStrong => TextStyle(fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: 0, color: text, fontFeatures: _tab);
  static TextStyle get caption => TextStyle(fontSize: 12, fontWeight: FontWeight.w400, letterSpacing: 0, color: text2);
  static TextStyle get captionStrong => TextStyle(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0, color: text2);
  static TextStyle get label => TextStyle(fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: 0, color: text);
}
