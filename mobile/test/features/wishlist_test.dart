import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/data/account_repository.dart';
import 'package:dalafin/data/transaction_repository.dart';
import 'package:dalafin/data/wishlist_repository.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/features/wishlist/presentation/screens/wishlist_screen.dart';
import 'package:dalafin/core/media/photo_picker.dart';
import '../helpers/test_app.dart';
import '../helpers/test_db.dart';

Future<TestHarness> setup(WidgetTester tester) async {
  final h = await TestHarness.create(tester, now: DateTime(2026, 11, 20, 12));
  await AccountRepository(h.db).create(testAccount('cash', opening: 20000));
  return h;
}

WishlistItem item(String id, String name, int price, int days, DateTime added) =>
    WishlistItem(id: id, name: name, priceCents: price, cooldownDays: days, addedAt: added);

void main() {
  testWidgets('add_item_sets_cooldown_by_price', (tester) async {
    final h = await setup(tester);
    await h.pumpScreen(tester, const WishlistScreen());
    await tester.tap(find.byKey(const Key('add_wishlist')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('wl_name')), 'Headphones');
    await tester.enterText(find.byKey(const Key('wl_price')), '65');
    await tester.pump();
    await tester.tap(find.byKey(const Key('wl_save')));
    await tester.pumpAndSettle();
    final items = await WishlistRepository(h.db).list();
    expect(items.single.cooldownDays, 30);
    expect(items.single.priceCents, 6500);
    expect(find.text('30 days left to cool off'), findsOneWidget);
  });

  testWidgets('ready_after_cooldown', (tester) async {
    final h = await setup(tester);
    await WishlistRepository(h.db).add(item('a', 'Keyboard', 4500, 14, DateTime(2026, 11, 1)));
    await WishlistRepository(h.db).add(item('b', 'Watch', 9000, 30, DateTime(2026, 11, 10)));
    await h.pumpScreen(tester, const WishlistScreen());
    expect(find.text('Ready to buy'), findsOneWidget);
    expect(find.text('20 days left to cool off'), findsOneWidget);
    expect(find.byKey(const Key('buy_a')), findsOneWidget);
    expect(find.byKey(const Key('buy_b')), findsNothing, reason: 'waiting items cannot be bought yet');
    expect(find.byKey(const Key('letgo_b')), findsOneWidget);
  });

  testWidgets('buy_marks_purchased_after_save', (tester) async {
    final h = await setup(tester);
    await WishlistRepository(h.db).add(item('a', 'Keyboard', 4500, 14, DateTime(2026, 11, 1)));
    await h.pumpScreen(tester, const WishlistScreen());
    await tester.tap(find.byKey(const Key('buy_a')));
    await tester.pumpAndSettle();
    expect(find.text('45.00'), findsOneWidget, reason: 'Log Spend prefilled');
    await tester.tap(find.byKey(const Key('save_expense')));
    await tester.pumpAndSettle();
    expect((await WishlistRepository(h.db).list()).single.status, 'purchased');
    final txns = await TransactionRepository(h.db).inRange(DateTime(2000), DateTime(2100));
    expect(txns.single.note, 'Keyboard');
    expect(find.text('Keyboard'), findsNothing, reason: 'purchased items leave the list');
  });

  testWidgets('let_go_updates_saved_total', (tester) async {
    final h = await setup(tester);
    await WishlistRepository(h.db).add(item('b', 'Watch', 9000, 30, DateTime(2026, 11, 10)));
    await h.pumpScreen(tester, const WishlistScreen());
    String saved() => tester.widget<Text>(find.descendant(of: find.byKey(const Key('icebox_saved')), matching: find.byType(Text))).data!;
    expect(saved(), r'$0.00');
    await tester.tap(find.byKey(const Key('letgo_b')));
    await tester.pumpAndSettle();
    expect(saved(), r'$90.00');
    expect(find.text('Watch'), findsNothing);
    final back = (await WishlistRepository(h.db).list()).single;
    expect(back.status, 'let_go');
    expect(back.resolvedAt, h.now);
  });

  testWidgets('add_item_with_photo', (tester) async {
    final h = await setup(tester);
    final file = File('${Directory.systemTemp.createTempSync('wl').path}/shoe.jpg')..writeAsBytesSync([0, 1, 2]);
    h.photos.nextPath = file.path;
    await h.pumpScreen(tester, const WishlistScreen());
    await tester.tap(find.byKey(const Key('add_wishlist')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('wl_photo')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('photo_gallery')));
    await tester.pumpAndSettle();
    expect(h.photos.asked, [PhotoSource.gallery]);
    expect(find.byKey(const Key('wl_photo_preview')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('wl_name')), 'Sneakers');
    await tester.enterText(find.byKey(const Key('wl_price')), '40');
    await tester.pump();
    await tester.tap(find.byKey(const Key('wl_save')));
    await tester.pumpAndSettle();
    final saved = (await WishlistRepository(h.db).list()).single;
    expect(saved.photoPath, file.path);
    expect(find.byKey(Key('wish_photo_${saved.id}')), findsOneWidget);
  });

  testWidgets('missing_photo_file_shows_placeholder', (tester) async {
    final h = await setup(tester);
    await WishlistRepository(h.db).add(WishlistItem(
        id: 'g', name: 'Lamp', priceCents: 3000, cooldownDays: 14, addedAt: DateTime(2026, 11, 15), photoPath: '/nope/gone.jpg'));
    await h.pumpScreen(tester, const WishlistScreen());
    expect(find.byKey(const Key('wish_photo_g')), findsNothing);
    expect(find.byKey(const Key('wish_placeholder_g')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
