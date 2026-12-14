import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/core/ui/kit.dart';

Future<void> pumpIn(WidgetTester tester, Widget child, {double width = 400}) => tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(body: Center(child: SizedBox(width: width, child: child))),
    ));

void main() {
  testWidgets('pill_nav_taps', (tester) async {
    int? tapped;
    var added = false;
    await pumpIn(
      tester,
      PillNav(
        index: 0,
        items: const [
          PillNavItem(Icons.home_rounded, 'Home'),
          PillNavItem(Icons.pie_chart_rounded, 'Budget'),
          PillNavItem(Icons.auto_awesome_rounded, 'Insights'),
          PillNavItem(Icons.account_balance_wallet_rounded, 'Wallets'),
        ],
        onTap: (i) => tapped = i,
        onAdd: () => added = true,
      ),
    );
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Budget'), findsNothing, reason: 'only the active item shows its label');
    await tester.tap(find.byKey(const Key('nav_budget')));
    expect(tapped, 1);
    await tester.tap(find.byKey(const Key('nav_add')));
    expect(added, isTrue);
  });

  testWidgets('charts_handle_empty', (tester) async {
    await pumpIn(
      tester,
      SingleChildScrollView(child: Column(children: [
        const SpendLine(values: []),
        const SpendLine(values: [0, 0, 0]),
        const SpendLine(values: [500]),
        BudgetRing(segments: const [], center: const Text('x')),
        BudgetRing(segments: const [(DT.coral, 0)], center: const Text('y')),
      ])),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('money_text_scales_down', (tester) async {
    await pumpIn(tester, const MoneyText(123456789, style: DT.hero), width: 120);
    expect(tester.takeException(), isNull);
    expect(find.text(r'$1,234,567.89'), findsOneWidget);
  });

  testWidgets('category_bar_over_limit_is_danger', (tester) async {
    await pumpIn(tester, const CategoryBar(category: 'Food & Dining', spentCents: 900, limitCents: 500));
    final fill = tester.widget<DecoratedBox>(find.byKey(const Key('category_bar_fill')));
    expect((fill.decoration as BoxDecoration).color, DT.danger);

    await pumpIn(tester, CategoryBar(category: 'x' * 60, spentCents: 100), width: 300);
    expect(tester.takeException(), isNull);
  });
}
