import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/data/account_repository.dart';
import 'package:dalafin/data/portfolio_repository.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/domain/portfolio.dart';
import 'package:dalafin/features/portfolio/portfolio_screen.dart';
import 'package:dalafin/features/wallets/wallets_screen.dart';
import '../helpers/test_app.dart';
import '../helpers/test_db.dart';

final now = DateTime(2026, 12, 27, 12);

Map<String, dynamic> board() => {
      'fetched_at': '2026-12-27T09:00:00+00:00',
      'boards': {'ZSE': '2026-12-24', 'VFEX': '2026-12-24'},
      'prices': [
        {'exchange': 'ZSE', 'symbol': 'DLTA', 'name': 'Delta Corporation Limited', 'close_cents': 326995,
         'change_cents': -58, 'change_bp': -2, 'board_date': '2026-12-24'},
        {'exchange': 'VFEX', 'symbol': 'CMC', 'name': 'Caledonia Mining', 'close_cents': 2419,
         'change_cents': -38, 'change_bp': -153, 'board_date': '2026-12-24'},
      ],
    };

Future<TestHarness> setup(WidgetTester tester, {bool addon = true}) async {
  final h = await TestHarness.create(tester,
      now: now,
      settings: BudgetSettings(monthlyIncomeCents: 60000, fixedExpensesCents: 15000, onboarded: true, startDate: DateTime(2026, 12, 1)));
  await h.prefs.setBool('addon_investments', addon);
  h.prices.board = board();
  await AccountRepository(h.db).create(testAccount('cash', opening: 10000));
  return h;
}

Future<void> enter(WidgetTester tester, String key, String text) async {
  await tester.enterText(find.byKey(Key(key)), text);
  await tester.pump();
}

void main() {
  testWidgets('shares_card_hidden_until_addon_on', (tester) async {
    final h = await setup(tester, addon: false);
    await h.pumpScreen(tester, const WalletsScreen());
    expect(find.byKey(const Key('shares_card')), findsNothing);
  });

  testWidgets('add_buy_shows_holding_value', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const PortfolioScreen());
    await tester.tap(find.byKey(const Key('add_buy')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('buy_exchange_vfex')));
    await tester.pump();
    await enter(tester, 'buy_symbol', 'cm');
    await tester.tap(find.byKey(const Key('buy_pick_CMC')));
    await tester.pump();
    await enter(tester, 'buy_shares', '100');
    await enter(tester, 'buy_price', '20');
    await enter(tester, 'buy_fees', '1.50');
    await tester.tap(find.byKey(const Key('buy_save')));
    await tester.pumpAndSettle();
    final lot = (await PortfolioRepository(h.db).lots()).single;
    expect((lot.exchange, lot.symbol, lot.shares, lot.priceCents, lot.feesCents), ('VFEX', 'CMC', 100, 2000, 150));
    final row = find.byKey(const Key('holding_VFEX_CMC'));
    expect(row, findsOneWidget);
    expect(find.descendant(of: row, matching: find.text('\$2,419.00')), findsOneWidget);
    expect(find.descendant(of: row, matching: find.textContaining('+20.9%')), findsOneWidget,
        reason: 'cost 100 × 20.00 + 1.50 = 2,001.50; value 100 × 24.19 = 2,419.00; gain 417.50 = 20.86%');
    expect(find.textContaining('Close 24 Dec'), findsWidgets);
  });

  testWidgets('sell_too_many_shows_error', (tester) async {
    final h = await setup(tester);
    await PortfolioRepository(h.db).addLot(
        ShareLot(id: 'l', exchange: 'VFEX', symbol: 'CMC', date: DateTime(2026, 12, 1), shares: 10, priceCents: 2000));
    await h.pumpScreen(tester, const PortfolioScreen());
    await tester.tap(find.byKey(const Key('holding_VFEX_CMC')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sell_button')));
    await tester.pumpAndSettle();
    await enter(tester, 'sell_shares', '11');
    await enter(tester, 'sell_price', '25');
    expect(find.text('You only have 10 CMC shares.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('sell_save')));
    await tester.pumpAndSettle();
    expect(await PortfolioRepository(h.db).sales(), isEmpty);
  });

  testWidgets('typed_price_updates_value', (tester) async {
    final h = await setup(tester);
    h.prices.board = {'fetched_at': null, 'boards': <String, dynamic>{}, 'prices': <dynamic>[]};
    await PortfolioRepository(h.db).addLot(
        ShareLot(id: 'l', exchange: 'ZSE', symbol: 'XYZ', date: DateTime(2026, 12, 1), shares: 10, priceCents: 1000));
    await h.pumpScreen(tester, const PortfolioScreen());
    expect(find.textContaining('No price yet'), findsOneWidget);
    await tester.tap(find.byKey(const Key('holding_ZSE_XYZ')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('set_price_button')));
    await tester.pumpAndSettle();
    await enter(tester, 'price_field', '12');
    await tester.tap(find.byKey(const Key('price_save')));
    await tester.pumpAndSettle();
    expect((await PortfolioRepository(h.db).typedPrices())['ZSE:XYZ']!.priceCents, 1200);
    expect(find.text('ZiG 120.00'), findsWidgets);
  });

  testWidgets('zig_holding_counts_in_usd_total', (tester) async {
    final h = await setup(tester);
    await h.prefs.setString('rates_json', '{"ZWG": 26.0}');
    await PortfolioRepository(h.db).addLot(
        ShareLot(id: 'l', exchange: 'ZSE', symbol: 'DLTA', date: DateTime(2026, 12, 1), shares: 100, priceCents: 300000));
    await h.pumpScreen(tester, const WalletsScreen());
    // 100 × ZiG 3,269.95 = ZiG 326,995 ÷ 26 = $12,576.73; plus $100 cash
    final card = find.byKey(const Key('shares_card'));
    expect(find.descendant(of: card, matching: find.text('\$12,576.73')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('total_worth')), matching: find.text('\$12,676.73')), findsOneWidget);
  });
}
