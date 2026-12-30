import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/core/utils/tariff_calculator.dart';
import 'package:dalafin/data/account_repository.dart';
import 'package:dalafin/data/quick_spend_repository.dart';
import 'package:dalafin/data/transaction_repository.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/domain/quick_spend.dart';
import 'package:dalafin/features/dashboard/presentation/screens/today_dashboard_screen.dart';
import 'package:dalafin/features/log_spend/presentation/screens/log_spend_screen.dart';
import 'package:dalafin/features/quick_spends/quick_spend_sheet.dart';
import '../helpers/test_app.dart';
import '../helpers/test_db.dart';

const kombi = QuickSpend(id: 'kombi', label: 'Kombi', amountCents: 100, category: 'Transport', accountId: 'cash');

Future<TestHarness> setup(WidgetTester tester, {List<QuickSpend> quick = const [kombi]}) async {
  final h = await TestHarness.create(tester,
      now: DateTime(2026, 11, 10, 12),
      settings: BudgetSettings(
          monthlyIncomeCents: 60000, fixedExpensesCents: 15000, onboarded: true, startDate: DateTime(2026, 11, 9)));
  await AccountRepository(h.db).create(testAccount('cash', opening: 5000));
  for (final q in quick) {
    await QuickSpendRepository(h.db).create(q);
  }
  return h;
}

Future<void> home(WidgetTester tester, TestHarness h, {Size size = const Size(720, 1600)}) =>
    h.pumpScreen(tester, TodayDashboardScreen(onLogSpendPressed: () {}), size: size);

Future<List<Txn>> logged(TestHarness h) => TransactionRepository(h.db).inRange(DateTime(2026), DateTime(2027));

Future<void> tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

String fieldText(WidgetTester tester, String key) => tester
    .widget<TextField>(find.descendant(of: find.byKey(Key(key)), matching: find.byType(TextField)))
    .controller!
    .text;

void main() {
  testWidgets('tapping_kombi_logs_it_now_and_undo_removes_it', (tester) async {
    final h = await setup(tester);
    await home(tester, h);
    expect(find.text(r'Kombi $1.00'), findsOneWidget);
    await tap(tester, 'qs_kombi');

    final t = (await logged(h)).single;
    expect((t.type, t.accountId, t.amountCents, t.category, t.note), (TxnType.expense, 'cash', 100, 'Transport', 'Kombi'));
    expect((t.occurredAt, t.fixed), (DateTime(2026, 11, 10, 12), false));
    expect(find.text(r'Logged Kombi $1.00'), findsOneWidget);
    expect(find.text(r'$1.00'), findsWidgets, reason: 'Home shows it straight away');

    await tester.tap(find.byKey(const Key('qs_undo')));
    await tester.pumpAndSettle();
    expect(await logged(h), isEmpty);
  });

  testWidgets('quick_spend_from_ecocash_adds_its_fee', (tester) async {
    final h = await setup(tester, quick: [
      const QuickSpend(id: 'lunch', label: 'Lunch', amountCents: 1000, category: 'Food & Dining', accountId: 'eco'),
    ]);
    await AccountRepository(h.db).create(testAccount('eco', opening: 5000, tariff: TariffType.ecocashUsd));
    await home(tester, h);
    await tap(tester, 'qs_lunch');
    final t = (await logged(h)).single;
    expect(t.kind, 'merchant');
    expect(t.feeCents, greaterThan(0));
    expect((await AccountRepository(h.db).listWithBalances()).firstWhere((a) => a.account.id == 'eco').balanceCents,
        5000 - 1000 - t.feeCents);
  });

  testWidgets('big_quick_spend_opens_spend_screen_instead', (tester) async {
    final h = await setup(tester, quick: [
      const QuickSpend(id: 'shoes', label: 'Shoes', amountCents: 6000, category: 'Shopping', accountId: 'cash'),
    ]);
    await home(tester, h);
    await tap(tester, 'qs_shoes');
    expect(find.byType(LogSpendScreen), findsOneWidget);
    expect(await logged(h), isEmpty);
    await tap(tester, 'save_expense');
    expect(find.text('Emergency pause'), findsOneWidget, reason: 'filled in with 60 on Shopping');
  });

  testWidgets('big_planned_quick_spend_logs_straight_away', (tester) async {
    final h = await setup(tester, quick: [
      const QuickSpend(id: 'rent', label: 'Rent', amountCents: 15000, category: 'Rent', accountId: 'cash'),
    ]);
    await home(tester, h);
    await tap(tester, 'qs_rent');
    expect((await logged(h)).single.amountCents, 15000);
  });

  testWidgets('quick_spend_with_missing_wallet_opens_editor', (tester) async {
    final h = await setup(tester);
    await AccountRepository(h.db).create(testAccount('bank', opening: 5000));
    await AccountRepository(h.db).archive('cash');
    await home(tester, h);
    await tap(tester, 'qs_kombi');
    expect(find.byType(QuickSpendSheet), findsOneWidget);
    expect(await logged(h), isEmpty);
    await tap(tester, 'qse_save');
    expect((await QuickSpendRepository(h.db).list()).single.accountId, 'bank', reason: 'saved with a wallet that exists');
    await tap(tester, 'qs_kombi');
    expect((await logged(h)).single.accountId, 'bank');
  });

  testWidgets('add_quick_spend_from_plus_chip', (tester) async {
    final h = await setup(tester);
    await home(tester, h);
    await tap(tester, 'qs_add');
    expect(tester.widget<ElevatedButton>(find.byKey(const Key('qse_save'))).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('qse_label')), 'Airtime');
    await tester.enterText(find.byKey(const Key('qse_amount')), '2');
    await tester.pumpAndSettle();
    await tap(tester, 'qse_cat_Airtime & Data');
    await tap(tester, 'qse_save');

    final all = await QuickSpendRepository(h.db).list();
    expect(all.map((q) => q.label), ['Kombi', 'Airtime'], reason: 'new ones go last');
    expect((all.last.amountCents, all.last.category, all.last.accountId), (200, 'Airtime & Data', 'cash'));
    expect(find.text(r'Airtime $2.00'), findsOneWidget);
    expect(await logged(h), isEmpty);
  });

  testWidgets('no_quick_spends_yet_says_what_the_button_does', (tester) async {
    final h = await setup(tester, quick: const []);
    await home(tester, h);
    expect(find.descendant(of: find.byKey(const Key('qs_add')), matching: find.text('Add a quick spend')), findsOneWidget);
  });

  testWidgets('long_press_edits_or_deletes', (tester) async {
    final h = await setup(tester);
    await home(tester, h);
    await tester.longPress(find.byKey(const Key('qs_kombi')));
    await tester.pumpAndSettle();
    expect((fieldText(tester, 'qse_label'), fieldText(tester, 'qse_amount')), ('Kombi', '1.00'));
    await tester.enterText(find.byKey(const Key('qse_amount')), '1.50');
    await tester.pumpAndSettle();
    await tap(tester, 'qse_save');
    expect(find.text(r'Kombi $1.50'), findsOneWidget);
    expect((await QuickSpendRepository(h.db).list()).single.id, 'kombi');

    await tester.longPress(find.byKey(const Key('qs_kombi')));
    await tester.pumpAndSettle();
    await tap(tester, 'qse_delete');
    expect(await QuickSpendRepository(h.db).list(), isEmpty);
    expect(find.byKey(const Key('qs_kombi')), findsNothing);
  });

  testWidgets('zig_quick_spend_shows_and_logs_zig', (tester) async {
    final h = await setup(tester, quick: const []);
    final zig = await AccountRepository(h.db)
        .addBalance(testAccount('cash'), currency: 'ZWG', openingCents: 10000, now: DateTime(2026, 1, 2));
    await QuickSpendRepository(h.db)
        .create(QuickSpend(id: 'z', label: 'Bread', amountCents: 2500, category: 'Groceries', accountId: zig.id));
    await home(tester, h);
    expect(find.text('Bread ZiG 25.00'), findsOneWidget);
    await tap(tester, 'qs_z');
    expect((await logged(h)).single.accountId, zig.id);
  });

  testWidgets('spend_screen_quick_spend_logs_and_closes', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(
        tester,
        Builder(
            builder: (context) => TextButton(
                onPressed: () =>
                    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const LogSpendScreen())),
                child: const Text('go'))));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tap(tester, 'qs_kombi');
    expect(find.byType(LogSpendScreen), findsNothing);
    expect(await logged(h), hasLength(1));
    await tester.tap(find.byKey(const Key('qs_undo')));
    await tester.pumpAndSettle();
    expect(await logged(h), isEmpty, reason: 'undo works after the screen has gone');
  });

  testWidgets('editing_an_expense_shows_no_quick_spends', (tester) async {
    final h = await setup(tester);
    final t = testTxn('t', TxnType.expense, 'cash', amount: 100, at: DateTime(2026, 11, 10, 9));
    await TransactionRepository(h.db).add(t);
    await h.pumpScreen(tester, LogSpendScreen(editing: t));
    expect(find.byKey(const Key('qs_kombi')), findsNothing);
  });

  // Home keeps its top still when there's room; the new row must not push it over the edge.
  for (final size in const [Size(360, 640), Size(360, 720), Size(384, 760), Size(393, 800), Size(393, 851), Size(412, 900)]) {
    testWidgets('home_fits_${size.width.round()}x${size.height.round()}', (tester) async {
      final h = await setup(tester, quick: [
        for (var i = 0; i < 8; i++)
          QuickSpend(id: 'q$i', label: 'Quick spend $i', amountCents: 100, category: 'Transport', accountId: 'cash', position: i),
      ]);
      await TransactionRepository(h.db).add(testTxn('t', TxnType.expense, 'cash', amount: 100, at: DateTime(2026, 11, 10, 9)));
      await home(tester, h, size: size);
      expect(tester.takeException(), isNull);
      final recent = find.byKey(const Key('recent_list'));
      if (recent.evaluate().isNotEmpty) {
        expect(tester.getSize(recent).height, greaterThan(100), reason: 'when only Recent scrolls, show more than one row');
      }
    });
  }
}
