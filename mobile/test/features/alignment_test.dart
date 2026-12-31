import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/data/account_repository.dart';
import 'package:dalafin/data/transaction_repository.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/features/wallets/wallets_screen.dart';
import '../helpers/test_app.dart';
import '../helpers/test_db.dart';

void main() {
  testWidgets('wallet balances and the card currency sit on the right edge', (tester) async {
    final h = await TestHarness.create(tester);
    await AccountRepository(h.db).create(testAccount('cash', opening: 4200));
    await h.pumpScreen(tester, const WalletsScreen(), size: const Size(390, 844));
    // The page has the same gutter on both sides.
    final gutter = tester.getTopLeft(find.text('Your wallets')).dx;
    final balance = find.descendant(of: find.byType(FittedBox), matching: find.text(r'$42.00')).last;
    expect(tester.getTopRight(balance).dx, moreOrLessEquals(390 - gutter, epsilon: 1));
    expect(tester.getTopRight(find.text('USD')).dx, moreOrLessEquals(390 - gutter - 24, epsilon: 1));
  });

  testWidgets('the month chip on Home uses the free space instead of cutting its text', (tester) async {
    final h = await TestHarness.create(tester);
    await h.prefsSave(tester);
    await AccountRepository(h.db).create(testAccount('cash', opening: 50000));
    await TransactionRepository(h.db).add(testTxn('t', TxnType.expense, 'cash', amount: 450, at: DateTime(2026, 11, 10, 9)));
    // Test letters are square and much wider than Inter, so this width stands in for a phone.
    await h.pumpApp(tester, size: const Size(620, 1200));
    final chip = tester.getRect(find.byKey(const Key('month_chip')));
    final streak = tester.getRect(find.textContaining('day streak'));
    final text = tester.renderObject<RenderBox>(
        find.descendant(of: find.byKey(const Key('month_chip')), matching: find.byType(RichText)).last);
    expect(text.size.width, greaterThanOrEqualTo(text.getMaxIntrinsicWidth(double.infinity) - 0.5));
    expect(chip.right, lessThan(streak.left));
  });
}
