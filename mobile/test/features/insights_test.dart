import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/data/account_repository.dart';
import 'package:dalafin/data/transaction_repository.dart';
import 'package:dalafin/data/wishlist_repository.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/features/insights/insights_screen.dart';
import 'package:dalafin/features/wishlist/presentation/screens/wishlist_screen.dart';
import '../helpers/test_app.dart';
import '../helpers/test_db.dart';

void main() {
  final now = DateTime(2026, 12, 14, 12);

  testWidgets('empty_state_for_new_user', (tester) async {
    final h = await TestHarness.create(tester, now: now);
    await h.prefsSave(tester);
    await h.pumpScreen(tester, const InsightsScreen());
    expect(find.text('Log a few days of spending and your insights show up here.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows_category_up_card', (tester) async {
    final h = await TestHarness.create(tester, now: now);
    await h.prefsSave(tester);
    await AccountRepository(h.db).create(testAccount('A', opening: 100000));
    final txns = TransactionRepository(h.db);
    await txns.add(testTxn('l', TxnType.expense, 'A', amount: 3100, at: DateTime(2026, 12, 3, 9)));
    await txns.add(testTxn('t', TxnType.expense, 'A', amount: 4100, at: DateTime(2026, 12, 12, 9)));
    await h.pumpScreen(tester, const InsightsScreen());
    expect(find.textContaining('32% more', findRichText: true), findsOneWidget);
  });

  testWidgets('a_monthly_bill_is_not_a_spending_jump', (tester) async {
    final h = await TestHarness.create(tester, now: now);
    await h.prefsSave(tester);
    await AccountRepository(h.db).create(testAccount('A', opening: 100000));
    final txns = TransactionRepository(h.db);
    await txns.add(testTxn('l', TxnType.expense, 'A', amount: 1000, category: 'Entertainment', at: DateTime(2026, 12, 3, 9)));
    await txns.add(testTxn('t', TxnType.expense, 'A', amount: 1000, category: 'Entertainment', at: DateTime(2026, 12, 12, 9)));
    await txns.add(testTxn('dstv', TxnType.expense, 'A', amount: 6000, category: 'Entertainment', at: DateTime(2026, 12, 12, 10))
        .copyWith(fixed: true));
    await h.pumpScreen(tester, const InsightsScreen());
    expect(find.textContaining('% more', findRichText: true), findsNothing);
  });

  testWidgets('icebox_action_opens_wishlist', (tester) async {
    final h = await TestHarness.create(tester, now: now);
    await h.prefsSave(tester);
    await WishlistRepository(h.db).add(
        WishlistItem(id: 'r', name: 'Jacket', priceCents: 6000, cooldownDays: 14, addedAt: DateTime(2026, 11, 1)));
    await h.pumpScreen(tester, const InsightsScreen());
    await tester.tap(find.byKey(const Key('insight_action_icebox')));
    await tester.pumpAndSettle();
    expect(find.byType(WishlistScreen), findsOneWidget);
  });
}
