import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dalafin/data/transaction_repository.dart';
import 'package:dalafin/domain/models.dart';
import 'package:dalafin/features/reflections/presentation/screens/nightly_reflection_dialog.dart';
import '../helpers/test_app.dart';
import '../helpers/test_db.dart';

void main() {
  test('second_save_same_day_updates', () async {
    final app = await openTestDb();
    addTearDown(app.close);
    final repo = ReflectionRepository(app);
    await repo.upsertForDate(Reflection(id: 'a', date: '2026-11-20', mood: '😄', note: 'first', createdAt: DateTime(2026, 11, 20, 20)));
    await repo.upsertForDate(Reflection(id: 'b', date: '2026-11-20', mood: '😔', note: 'second', createdAt: DateTime(2026, 11, 20, 21)));
    final r = await repo.forDate('2026-11-20');
    expect(r!.mood, '😔');
    expect(r.note, 'second');
    expect(r.id, 'a', reason: 'keeps the original row');
    final db = await app.db;
    expect((await db.query('reflections')).length, 1);
    expect(await repo.forDate('2026-11-21'), isNull);
  });

  testWidgets('dialog_saves_locally', (tester) async {
    final h = await TestHarness.create(tester, now: DateTime(2026, 11, 20, 20));
    await h.pumpScreen(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog(context: context, builder: (_) => const NightlyReflectionDialog()),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('mood_rough')));
    await tester.enterText(find.byKey(const Key('reflection_regret')), 'Fast food after work');
    await tester.enterText(find.byKey(const Key('reflection_notes')), 'Pack lunch');
    await tester.pump();
    await tester.tap(find.byKey(const Key('reflection_save')));
    await tester.pumpAndSettle();

    final r = await ReflectionRepository(h.db).forDate('2026-11-20');
    expect(r!.mood, 'rough');
    expect(r.note, 'Regret: Fast food after work\nNotes: Pack lunch');
    expect(find.text('Nightly reflection'), findsNothing, reason: 'dialog closed');
  });
}
