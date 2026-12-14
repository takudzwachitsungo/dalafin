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
    expect(DT.bg, const Color(0xFF0A0A0D));
    expect(DT.lime, const Color(0xFFC8F04B));
    expect(DT.categoryColor('Food & Dining'), DT.coral);
    expect(DT.categoryColor('Bills & Utilities'), DT.purple);
    expect(DT.categoryColor('Weird'), DT.text2);
  });

  test('text_contrast_readable', () {
    expect(contrast(DT.text2, DT.surface), greaterThanOrEqualTo(4.5));
    expect(contrast(DT.onLime, DT.lime), greaterThanOrEqualTo(7));
  });

  test('app_colors_are_dark', () {
    expect(AppColors.background.computeLuminance(), lessThan(0.02));
    expect(AppColors.textPrimary, DT.text);
  });

  test('every_expense_category_has_colour_and_icon', () {
    for (final c in expenseCategories.where((c) => c != 'Other')) {
      expect(DT.categoryColor(c), isNot(DT.text2), reason: c);
      expect(DT.categoryIcon(c), isNot(Icons.more_horiz_rounded), reason: c);
    }
  });
}
