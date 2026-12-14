import 'package:flutter/material.dart';

/// Dalafin design tokens (dark only). See docs/superpowers/specs/2026-12-14-dalafin-dark-ui-design.md.
///
/// Text styles carry no font family: they inherit Inter from the app theme,
/// so widget tests (which use a plain theme) never fetch fonts.
abstract final class DT {
  static const bg = Color(0xFF0A0A0D);
  static const surface = Color(0xFF15151A);
  static const surfaceHigh = Color(0xFF1E1E25);
  static const stroke = Color(0xFF26262E);

  static const lime = Color(0xFFC8F04B);
  static const onLime = Color(0xFF0A0A0D);
  static const purple = Color(0xFF8B7CF6);
  static const coral = Color(0xFFFF7A59);
  static const sky = Color(0xFF4CC2F1);
  static const amber = Color(0xFFFFB547);
  static const danger = Color(0xFFFF5A5F);
  static const pink = Color(0xFFF472B6);
  static const teal = Color(0xFF2DD4BF);

  static const text = Color(0xFFF4F4F6);
  static const text2 = Color(0xFF8E8E99);
  static const text3 = Color(0xFF5E5E68);

  static const rCard = 24.0;
  static const rHero = 28.0;
  static const rSmall = 14.0;

  static Color categoryColor(String category) => switch (category) {
        'Food & Dining' => coral,
        'Transport' => sky,
        'Bills & Utilities' => purple,
        'Shopping' => amber,
        'Entertainment' => pink,
        'Health & Fitness' || 'Health' => teal,
        _ => text2,
      };

  static IconData categoryIcon(String category) => switch (category) {
        'Food & Dining' => Icons.restaurant_rounded,
        'Transport' => Icons.directions_bus_rounded,
        'Bills & Utilities' => Icons.receipt_long_rounded,
        'Shopping' => Icons.shopping_bag_rounded,
        'Entertainment' => Icons.movie_rounded,
        'Health & Fitness' || 'Health' => Icons.favorite_rounded,
        _ => Icons.more_horiz_rounded,
      };

  static const _tab = [FontFeature.tabularFigures()];

  static const hero = TextStyle(fontSize: 40, fontWeight: FontWeight.w700, letterSpacing: -1.2, color: text, fontFeatures: _tab, height: 1.1);
  static const title = TextStyle(fontSize: 24, fontWeight: FontWeight.w700, letterSpacing: -0.4, color: text);
  static const cardNumber = TextStyle(fontSize: 26, fontWeight: FontWeight.w700, letterSpacing: -0.6, color: text, fontFeatures: _tab);
  static const body = TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: text);
  static const bodyStrong = TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: text, fontFeatures: _tab);
  static const caption = TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: text2);
  static const label = TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: text);
}
