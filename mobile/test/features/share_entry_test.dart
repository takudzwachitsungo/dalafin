import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/data/portfolio_repository.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/domain/portfolio.dart';
import 'package:dalafin/features/portfolio/portfolio_screen.dart';
import '../helpers/test_app.dart';

final now = DateTime(2026, 12, 31, 12);

Map<String, dynamic> price(String ex, String sym, String name, int e4) => {
      'exchange': ex, 'symbol': sym, 'name': name, 'close_cents': (e4 + 50) ~/ 100, 'close_e4': e4,
      'change_cents': 0, 'change_bp': 0, 'board_date': '2026-12-30',
    };

Future<TestHarness> setup(WidgetTester tester, {String? broker}) async {
  final h = await TestHarness.create(tester,
      now: now,
      settings: BudgetSettings(monthlyIncomeCents: 60000, fixedExpensesCents: 15000, onboarded: true, startDate: DateTime(2026, 12, 1)));
  await h.prefs.setBool('addon_investments', true);
  if (broker != null) await h.prefs.setString('share_broker', broker);
  h.prices.board = {
    'fetched_at': '2026-12-30T09:00:00+00:00',
    'boards': {'ZSE': '2026-12-30', 'VFEX': '2026-12-30'},
    'prices': [
      price('ZSE', 'DLTA', 'Delta Corporation Limited', 311321),
      price('VFEX', 'KAV', 'Kavango Resources PLC', 243),
      price('VFEX', 'CMC', 'Caledonia Mining', 241911),
    ],
  };
  return h;
}

Future<void> enter(WidgetTester tester, String key, String text) async {
  await tester.enterText(find.byKey(Key(key)), text);
  await tester.pump();
}

String field(WidgetTester tester, String key) =>
    tester.widget<TextField>(find.descendant(of: find.byKey(Key(key)), matching: find.byType(TextField))).controller!.text;

Future<void> tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

const list = '''
Company    Symbol    Type    Price    Quantity    Value
Delta Corporation Limited
12/23/2026 11:13:04 AM
DLTA.ZW    EQUITY    ZWG 30.00    100    ZWG 3,000.00
Kavango Resources Plc
11/18/2026 9:59:03 AM
KAV.VX    EQUITY    \$0.02    1000    \$22.10
Dangote BDR
12/11/2026 10:55:45 AM
DANREF-BDR    EQUITY    \$0.00    30    \$0.00
''';

Future<void> openPaste(WidgetTester tester, TestHarness h, [String text = list]) async {
  await h.pumpScreen(tester, const PortfolioScreen());
  await tap(tester, 'paste_list');
  await enter(tester, 'paste_text', text);
  await tap(tester, 'paste_read');
}

void main() {
  testWidgets('broker_is_picked_once_and_fees_fill_in', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const PortfolioScreen());
    await tap(tester, 'add_buy');
    await tap(tester, 'buy_exchange_vfex');
    await enter(tester, 'buy_symbol', 'CMC');
    await enter(tester, 'buy_shares', '10');
    await enter(tester, 'buy_price', '20');
    expect(field(tester, 'buy_fees'), '', reason: 'no broker yet');
    await tap(tester, 'broker_pick');
    await tap(tester, 'broker_IH Securities');
    expect(h.prefs.getString('share_broker'), 'IH Securities');
    expect(field(tester, 'buy_fees'), '2.57', reason: r'1.283% of $200.00');
    expect(find.textContaining('1.28%'), findsOneWidget);
    await enter(tester, 'buy_shares', '20');
    expect(field(tester, 'buy_fees'), '5.13');
    await tap(tester, 'buy_save');
    final lot = (await PortfolioRepository(h.db).lots()).single;
    expect((lot.shares, lot.feesCents), (20, 513));
  });

  testWidgets('a_typed_fee_wins_and_clearing_it_goes_back', (tester) async {
    final h = await setup(tester, broker: 'IH Securities');
    await h.pumpScreen(tester, const PortfolioScreen());
    await tap(tester, 'add_buy');
    await enter(tester, 'buy_symbol', 'DLTA');
    await enter(tester, 'buy_shares', '100');
    await enter(tester, 'buy_price', '30');
    expect(field(tester, 'buy_fees'), '50.93');
    await enter(tester, 'buy_fees', '40');
    await enter(tester, 'buy_shares', '200');
    expect(field(tester, 'buy_fees'), '40', reason: 'typed by hand: leave it');
    await enter(tester, 'buy_fees', '');
    expect(field(tester, 'buy_fees'), '', reason: 'it must be possible to clear and type again');
    await tap(tester, 'buy_save');
    expect((await PortfolioRepository(h.db).lots()).single.feesCents, 10186, reason: 'an empty box means the worked-out fee');
  });

  testWidgets('no_broker_means_no_fee', (tester) async {
    final h = await setup(tester, broker: 'IH Securities');
    await h.pumpScreen(tester, const PortfolioScreen());
    await tap(tester, 'add_buy');
    await enter(tester, 'buy_symbol', 'DLTA');
    await enter(tester, 'buy_shares', '100');
    await enter(tester, 'buy_price', '30');
    await tap(tester, 'broker_pick');
    await tap(tester, 'broker_none');
    expect(field(tester, 'buy_fees'), '');
    await tap(tester, 'buy_save');
    expect((await PortfolioRepository(h.db).lots()).single.feesCents, 0);
  });

  testWidgets('selling_uses_the_selling_rate', (tester) async {
    final h = await setup(tester, broker: 'EFE Securities');
    await PortfolioRepository(h.db).addLot(
        ShareLot(id: 'l', exchange: 'ZSE', symbol: 'DLTA', date: DateTime(2026, 12, 1), shares: 100, priceCents: 3000));
    await h.pumpScreen(tester, const PortfolioScreen());
    await tap(tester, 'holding_ZSE_DLTA');
    await tap(tester, 'sell_button');
    await enter(tester, 'sell_shares', '100');
    await enter(tester, 'sell_price', '30');
    expect(field(tester, 'sell_fees'), '73.43', reason: '2.4476% with capital gains tax');
  });

  testWidgets('search_shows_company_names', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const PortfolioScreen());
    await tap(tester, 'add_buy');
    await tap(tester, 'buy_exchange_vfex');
    await enter(tester, 'buy_symbol', 'kavango');
    expect(find.descendant(of: find.byKey(const Key('buy_pick_KAV')), matching: find.text('Kavango Resources PLC')), findsOneWidget);
    await tap(tester, 'buy_pick_KAV');
    expect((field(tester, 'buy_symbol'), field(tester, 'buy_price')), ('KAV', '0.0243'));
    await enter(tester, 'buy_shares', '400');
    await tap(tester, 'buy_save');
    expect((await PortfolioRepository(h.db).lots()).single.priceE4, 243);
  });

  testWidgets('paste_list_paid_these_prices', (tester) async {
    final h = await setup(tester, broker: 'IH Securities');
    await openPaste(tester, h);
    expect(find.text('Delta Corporation Limited'), findsOneWidget);
    final save = find.byKey(const Key('paste_save'));
    expect(tester.widget<ElevatedButton>(save).onPressed, isNull, reason: 'they have to say what the prices are');
    await tap(tester, 'paste_basis_paid');
    await tap(tester, 'paste_save');
    final lots = {for (final l in await PortfolioRepository(h.db).lots()) l.symbol: l};
    expect(lots.keys.toSet(), {'DLTA', 'KAV', 'DANREF-BDR'});
    final d = lots['DLTA']!;
    expect((d.exchange, d.shares, d.priceE4, d.feesCents, d.date), ('ZSE', 100, 300000, 5093, DateTime(2026, 12, 23)));
    expect(lots['KAV']!.priceE4, 221);
    expect(find.byKey(const Key('holding_ZSE_DLTA')), findsOneWidget, reason: 'back on the Shares page');
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  testWidgets('paste_list_start_from_today', (tester) async {
    final h = await setup(tester, broker: 'IH Securities');
    await openPaste(tester, h);
    await tap(tester, 'paste_basis_today');
    await tap(tester, 'paste_save');
    final lots = {for (final l in await PortfolioRepository(h.db).lots()) l.symbol: l};
    expect((lots['DLTA']!.priceE4, lots['DLTA']!.feesCents, lots['DLTA']!.date), (311321, 0, DateTime(2026, 12, 31)));
    expect(find.descendant(of: find.byKey(const Key('holding_ZSE_DLTA')), matching: find.text('+0.00%')), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  testWidgets('counters_you_already_hold_start_unticked', (tester) async {
    final h = await setup(tester);
    await PortfolioRepository(h.db).addLot(
        ShareLot(id: 'l', exchange: 'ZSE', symbol: 'DLTA', date: DateTime(2026, 12, 1), shares: 5, priceCents: 3000));
    await openPaste(tester, h);
    expect(find.textContaining('You already have 5'), findsOneWidget);
    await tap(tester, 'paste_basis_today');
    await tap(tester, 'paste_tick_2');
    final onPressed = tester.widget<ElevatedButton>(find.byKey(const Key('paste_save'))).onPressed!;
    onPressed();
    onPressed(); // a double tap is one save
    await tester.pumpAndSettle();
    final lots = await PortfolioRepository(h.db).lots();
    expect(lots.map((l) => l.symbol).toList()..sort(), ['DLTA', 'KAV']);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  testWidgets('unreadable_text_says_so_and_keeps_it', (tester) async {
    final h = await setup(tester);
    await openPaste(tester, h, 'hello there');
    expect(find.textContaining('No shares found'), findsOneWidget);
    expect(field(tester, 'paste_text'), 'hello there');
  });

  testWidgets('paste_button_reads_the_clipboard', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') return {'text': list};
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final h = await setup(tester);
    await h.pumpScreen(tester, const PortfolioScreen());
    await tap(tester, 'paste_list');
    await tap(tester, 'paste_clipboard');
    expect(find.text('Kavango Resources Plc'), findsOneWidget, reason: 'read straight away');
  });
}
