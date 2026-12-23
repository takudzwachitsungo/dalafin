import 'dart:math' as math;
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
      ),
    );
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Budget'), findsNothing, reason: 'only the active item shows its label');
    await tester.tap(find.byKey(const Key('nav_budget')));
    expect(tapped, 1);
  });

  testWidgets('charts_handle_empty', (tester) async {
    await pumpIn(
      tester,
      SingleChildScrollView(
        child: Column(children: [
          SpendLine(values: []),
          SpendLine(values: [0, 0, 0]),
          SpendLine(values: [500]),
          BudgetRing(segments: [], center: Text('x')),
          BudgetRing(segments: [(DT.coral, 0)], center: Text('y')),
        ]),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('money_text_scales_down', (tester) async {
    await pumpIn(tester, MoneyText(123456789, style: DT.hero), width: 120);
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

  test('ring_fills_to_share_of_budget', () {
    final half = ringSweeps([300, 100], budgetCents: 800);
    final full = ringSweeps([300, 100], budgetCents: 0);
    final over = ringSweeps([600, 400], budgetCents: 800);
    double sum(List<double> l) => l.fold(0, (a, b) => a + b);
    expect(sum(half), closeTo(sum(full) / 2, 0.001), reason: r'$4 of $8 spent fills half');
    expect(half[0], closeTo(half[1] * 3, 0.001), reason: 'segments keep their proportions');
    expect(sum(over), closeTo(sum(full), 0.001), reason: 'over budget fills the ring');
    expect(sum(full), lessThan(2 * math.pi));
  });
}
