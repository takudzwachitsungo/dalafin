import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/core/constants/app_colors.dart';
import 'package:dalafin/core/ui/tokens.dart';
import 'package:dalafin/features/log_spend/presentation/screens/log_spend_screen.dart';

double contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  test('tokens_match_spec', () {
    DT.palette = DTPalette.dark;
    expect(DT.bg, const Color(0xFF0A0A0D));
    expect(DT.lime, const Color(0xFFC8F04B));
    expect(DT.categoryColor('Food & Dining'), DT.coral);
    expect(DT.categoryColor('Bills & Utilities'), DT.purple);
    expect(DT.categoryColor('Weird'), DT.text2);
    DT.palette = DTPalette.light;
  });

  test('light_is_default', () {
    expect(DT.palette.brightness, Brightness.light);
    expect(DTPalette.light.lime, DTPalette.dark.lime, reason: 'the hero lime is the same in both');
  });

  for (final (name, p) in [('dark', DTPalette.dark), ('light', DTPalette.light)]) {
    test('text_contrast_readable_$name', () {
      expect(contrast(p.text, p.bg), greaterThanOrEqualTo(7));
      expect(contrast(p.text2, p.surface), greaterThanOrEqualTo(4.5));
      expect(contrast(p.limeInk, p.surface), greaterThanOrEqualTo(4.5), reason: 'accent text on cards');
      expect(contrast(p.onLime, p.lime), greaterThanOrEqualTo(7));
    });
  }

  test('app_colors_follow_palette', () {
    DT.palette = DTPalette.dark;
    expect(AppColors.background.computeLuminance(), lessThan(0.02));
    DT.palette = DTPalette.light;
    expect(AppColors.background.computeLuminance(), greaterThan(0.8));
    expect(AppColors.textPrimary, DT.text);
  });

  test('every_expense_category_has_colour_and_icon', () {
    for (final c in expenseCategories.where((c) => c != 'Other')) {
      expect(DT.categoryColor(c), isNot(DT.text2), reason: c);
      expect(DT.categoryIcon(c), isNot(Icons.more_horiz_rounded), reason: c);
    }
  });

  test('categories_in_everyday_order', () {
    expect(expenseCategories, [
      'Food & Dining',
      'Groceries',
      'Transport',
      'Airtime & Data',
      'Bills & Utilities',
      'Rent',
      'School fees',
      'Family support',
      'Gifts & Birthdays',
      'Entertainment',
      'Shopping',
      'Health & Fitness',
      'Other',
    ]);
  });

  test('every_category_has_its_own_icon', () {
    final icons = [for (final c in expenseCategories) DT.categoryIcon(c)];
    expect(icons.toSet(), hasLength(expenseCategories.length));
  });

  for (final (name, p) in [('dark', DTPalette.dark), ('light', DTPalette.light)]) {
    test('every_category_has_its_own_colour_$name', () {
      DT.palette = p;
      final colours = [for (final c in expenseCategories) DT.categoryColor(c)];
      expect(colours.toSet(), hasLength(expenseCategories.length), reason: 'the budget ring tells them apart by colour');
      DT.palette = DTPalette.light;
    });
  }
}
