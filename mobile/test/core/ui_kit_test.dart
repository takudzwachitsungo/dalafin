import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:blobatar/flutter.dart';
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

  testWidgets('page_header_back_only_when_pushed', (tester) async {
    await pumpIn(tester, const PageHeader(title: 'History'));
    expect(find.text('History'), findsOneWidget);
    expect(tester.widget<Text>(find.text('History')).style!.fontSize, 22);
    expect(find.byKey(const Key('page_back')), findsNothing);
  });

  testWidgets('group_card_divides_rows', (tester) async {
    await pumpIn(
      tester,
      GroupCard(children: [
        GroupRow(icon: Icons.add, color: Colors.green, title: 'One', onTap: () {}),
        GroupRow(icon: Icons.add, color: Colors.green, title: 'Two', subtitle: 'sub', onTap: () {}),
        GroupRow(icon: Icons.add, color: Colors.green, title: 'Three', onTap: () {}),
      ]),
    );
    expect(find.byType(Divider), findsNWidgets(2));
    expect(find.text('sub'), findsOneWidget);
  });

  testWidgets('confirm_dialog_answers', (tester) async {
    bool? answer;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (ctx) => TextButton(
          onPressed: () async => answer = await confirmDialog(ctx,
              icon: Icons.delete, title: 'Delete?', message: 'Gone for good', confirmLabel: 'Delete', danger: true),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Gone for good'), findsOneWidget);
    await tester.tap(find.byKey(const Key('dialog_cancel')));
    await tester.pumpAndSettle();
    expect(answer, isFalse);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('dialog_confirm')));
    await tester.pumpAndSettle();
    expect(answer, isTrue);
  });

  testWidgets('password_field_toggles_visibility', (tester) async {
    final c = TextEditingController(text: 'secret');
    await pumpIn(tester, DTextField(key: const Key('pw'), controller: c, label: 'Password', password: true));
    EditableText field() => tester.widget<EditableText>(find.byType(EditableText));
    expect(field().obscureText, isTrue);
    await tester.tap(find.byKey(const Key('pw_toggle')));
    await tester.pump();
    expect(field().obscureText, isFalse);
  });

  testWidgets('text_field_shows_error', (tester) async {
    await pumpIn(tester, DTextField(controller: TextEditingController(), label: 'Email', errorText: 'Enter an email'));
    expect(find.text('Enter an email'), findsOneWidget);
  });

  testWidgets('buttons_use_inter', (tester) async {
    await pumpIn(tester, Column(children: [PrimaryButton(label: 'Go', onPressed: () {}), GhostButton(label: 'Back', onPressed: () {})]));
    for (final label in ['Go', 'Back']) {
      final style = DefaultTextStyle.of(tester.element(find.text(label))).style;
      expect(style.fontFamily, DT.font, reason: '$label button label');
    }
  });

  testWidgets('toast_shows_then_hides', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(onPressed: () => showToast(context, 'Budget saved'), child: const Text('go')),
        ),
      ),
    ));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('toast')), findsOneWidget);
    expect(find.text('Budget saved'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('toast')), findsNothing);
  });

  testWidgets('toast_action_runs_and_new_toast_replaces_old', (tester) async {
    var undone = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            TextButton(
                onPressed: () => showToast(context, 'Deleted Lunch', actionLabel: 'Undo', onAction: () => undone = true),
                child: const Text('one')),
            TextButton(onPressed: () => showToast(context, 'Second', kind: ToastKind.error), child: const Text('two')),
          ]),
        ),
      ),
    ));
    await tester.tap(find.text('one'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(undone, isTrue);
    expect(find.byKey(const Key('toast')), findsNothing, reason: 'acting closes it');
    await tester.tap(find.text('one'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('two'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('toast')), findsOneWidget);
    expect(find.text('Second'), findsOneWidget);
    expect(find.text('Deleted Lunch'), findsNothing);
  });

  testWidgets('avatar_is_a_blobatar_seeded_by_email', (tester) async {
    await pumpIn(tester, const Center(child: BlobAvatar(seed: 'tk@example.com', size: 56)));
    final b = tester.widget<AnimatedBlobatar>(find.byType(AnimatedBlobatar));
    expect(b.name, 'tk@example.com');
    expect(b.options.background, Backdrop.circle);
    expect(b.animation, BlobatarAnimation.always);
  });

  testWidgets('blob_avatar_paints', (tester) async {
    await pumpIn(tester, const Center(child: BlobAvatar(seed: 'tk@example.com', size: 56)));
    expect(tester.getSize(find.byType(BlobAvatar)), const Size(56, 56));
    expect(tester.takeException(), isNull);
  });
}
