import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/data/account_repository.dart';
import 'package:dalafin/data/rounds_repository.dart';
import 'package:dalafin/data/transaction_repository.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/domain/rounds.dart';
import 'package:dalafin/features/rounds/rounds_screen.dart';
import 'package:dalafin/features/wallets/wallets_screen.dart';
import '../helpers/test_app.dart';
import '../helpers/test_db.dart';

final now = DateTime(2027, 1, 5, 12);

Round family() => Round(
      id: 'r1',
      name: 'Family round',
      members: const ['Rudo', 'Tendai', 'Me', 'Chipo'],
      myIndex: 2,
      contributionCents: 10000,
      currency: 'USD',
      frequency: RoundFrequency.monthly,
      startDate: DateTime(2027, 1, 5),
    );

Future<TestHarness> setup(WidgetTester tester, {bool addon = true}) async {
  final h = await TestHarness.create(tester,
      now: now,
      settings: BudgetSettings(monthlyIncomeCents: 60000, fixedExpensesCents: 15000, onboarded: true, startDate: DateTime(2027, 1, 1)));
  await h.prefs.setBool('addon_rounds', addon);
  await AccountRepository(h.db).create(testAccount('cash', opening: 50000));
  return h;
}

Future<void> enter(WidgetTester tester, String key, String text) async {
  await tester.enterText(find.byKey(Key(key)), text);
  await tester.pump();
}

Future<void> tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('rounds_card_hidden_until_addon_on', (tester) async {
    final h = await setup(tester, addon: false);
    await h.pumpScreen(tester, const WalletsScreen());
    expect(find.byKey(const Key('rounds_card')), findsNothing);
  });

  testWidgets('create_round_shows_position', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const RoundsScreen());
    await tap(tester, 'add_round');
    await enter(tester, 'round_name', 'Family round');
    await enter(tester, 'round_amount', '100');
    await tap(tester, 'round_freq_monthly');
    for (final name in ['Rudo', 'Tendai', 'Chipo']) {
      await enter(tester, 'round_member_field', name);
      await tap(tester, 'round_member_add');
    }
    await tap(tester, 'round_member_down_0'); // Me after Rudo
    await tap(tester, 'round_member_down_1'); // Me after Tendai
    await tap(tester, 'round_save');
    final r = (await RoundsRepository(h.db).list()).single;
    expect(r.members, ['Rudo', 'Tendai', 'Me', 'Chipo']);
    expect(r.myIndex, 2);
    expect(r.contributionCents, 10000);
    await tap(tester, 'round_${r.id}');
    expect(find.text('You receive \$400.00 on 5 Mar 2027 (3rd of 4)'), findsOneWidget);
  });

  testWidgets('pay_contribution_is_not_daily_spending', (tester) async {
    final h = await setup(tester);
    await RoundsRepository(h.db).save(family());
    await h.pumpScreen(tester, const RoundsScreen());
    await tap(tester, 'round_r1');
    await tap(tester, 'round_pay');
    await tap(tester, 'round_wallet_cash');
    final txns = TransactionRepository(h.db);
    final t = (await txns.inRange(DateTime(2027, 1, 1), DateTime(2027, 2, 1))).single;
    expect((t.type, t.kind, t.amountCents, t.category), (TxnType.expense, 'round', 10000, 'Rounds'));
    expect(await txns.expenseSpentOn('2027-01-05'), 0);
    final e = (await RoundsRepository(h.db).events('r1')).single;
    expect((e.type, e.periodIndex, e.txnId), (RoundEventType.paid, 0, t.id));
    expect(find.textContaining('Paid for 5 Jan'), findsOneWidget);
  });

  testWidgets('payout_received_into_wallet', (tester) async {
    final h = await setup(tester);
    h.now = DateTime(2027, 3, 5, 12);
    await RoundsRepository(h.db).save(family());
    await h.pumpScreen(tester, const RoundsScreen());
    await tap(tester, 'round_r1');
    await tap(tester, 'round_received');
    await tap(tester, 'round_wallet_cash');
    final t = (await TransactionRepository(h.db).inRange(DateTime(2027, 3, 1), DateTime(2027, 4, 1))).single;
    expect((t.type, t.kind, t.amountCents), (TxnType.income, 'round', 40000));
    final e = (await RoundsRepository(h.db).events('r1')).single;
    expect((e.type, e.periodIndex), (RoundEventType.received, 2));
  });

  testWidgets('reminders_scheduled_for_next_contribution', (tester) async {
    final h = await setup(tester);
    h.now = DateTime(2027, 1, 20, 12);
    await RoundsRepository(h.db).save(family());
    await h.pumpScreen(tester, const RoundsScreen());
    await tap(tester, 'round_r1');
    await tap(tester, 'round_pay'); // pays the 5 Feb turn
    await tap(tester, 'round_wallet_cash');
    final at = h.reminders.once.map((o) => o.$2).toList();
    // paid for 5 Feb: the next one is 5 Mar, 2 days before and on the day, plus your payout day
    expect(at, containsAll([DateTime(2027, 3, 3, 9), DateTime(2027, 3, 5, 9)]));
    expect(at, isNot(contains(DateTime(2027, 2, 5, 9))));
    expect(h.reminders.once.any((o) => o.$3.contains('Family round')), isTrue);
  });

  testWidgets('wallet_list_shows_only_the_rounds_currency', (tester) async {
    final h = await setup(tester);
    await AccountRepository(h.db).create(Account(
        id: 'zig', name: 'EcoCash', accountType: 'mobile_money', currency: 'ZWG', openingBalanceCents: 0, createdAt: DateTime(2026, 1, 5)));
    await RoundsRepository(h.db).save(family());
    await h.pumpScreen(tester, const RoundsScreen());
    await tap(tester, 'round_r1');
    await tap(tester, 'round_pay');
    expect(find.byKey(const Key('round_wallet_cash')), findsOneWidget);
    expect(find.byKey(const Key('round_wallet_zig')), findsNothing);
  });
}
