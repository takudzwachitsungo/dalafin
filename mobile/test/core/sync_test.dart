import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dalafin/core/auth/auth.dart';
import 'package:dalafin/core/providers.dart';
import 'package:dalafin/core/storage/app_database.dart';
import 'package:dalafin/core/sync/sync.dart';
import 'package:dalafin/data/account_repository.dart';
import 'package:dalafin/domain/models.dart';
import '../helpers/fake_auth.dart';
import '../helpers/test_db.dart';

void main() {
  late AppDatabase db;
  late SharedPreferences prefs;
  late FakeSnapshotApi remote;
  late FakeAuthApi api;
  late MemoryTokenStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'auth_email': 'tk@example.com'});
    prefs = await SharedPreferences.getInstance();
    db = await openTestDb();
    final raw = await db.db;
    for (final t in ['transactions', 'day_closes', 'wishlist_items', 'category_limits', 'reflections', 'accounts']) {
      await raw.delete(t);
    }
    remote = FakeSnapshotApi();
    api = FakeAuthApi();
    store = MemoryTokenStore(const AuthTokens('access', 'refresh'));
  });

  ProviderContainer make({bool signedIn = true}) => ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
        clockProvider.overrideWithValue(() => DateTime(2026, 12, 25, 9)),
        authApiProvider.overrideWithValue(api),
        tokenStoreProvider.overrideWithValue(store),
        initialTokensProvider.overrideWithValue(signedIn ? store.tokens : null),
        snapshotApiProvider.overrideWithValue(remote),
        autoSyncProvider.overrideWithValue(false),
      ]);

  Future<void> onboard(ProviderContainer c) async {
    await c.read(settingsProvider.notifier).save(BudgetSettings(
        monthlyIncomeCents: 60000, fixedExpensesCents: 15000, onboarded: true, startDate: DateTime(2026, 12, 1)));
    await AccountRepository(db).create(Account(
        id: 'cash', name: 'Cash', accountType: 'cash', openingBalanceCents: 1000, createdAt: DateTime(2026, 12, 1)));
  }

  test('push sends this phone\'s backup and records the time', () async {
    final c = make();
    await onboard(c);
    await c.read(syncProvider.notifier).push();
    final sent = jsonDecode(remote.data!) as Map;
    expect(sent['format'], 'dalafin-backup');
    expect((sent['tables']['accounts'] as List).single['name'], 'Cash');
    expect(c.read(syncProvider).phase, SyncPhase.done);
    expect(prefs.getString('sync_last_at'), isNotNull);
    expect(remote.puts, 1);
  });

  test('an unchanged phone is not sent again', () async {
    final c = make();
    await onboard(c);
    await c.read(syncProvider.notifier).push();
    await c.read(syncProvider.notifier).push();
    expect(remote.puts, 1);
    await c.read(syncProvider.notifier).push(force: true);
    expect(remote.puts, 2);
  });

  test('a new phone takes the account\'s data on sign in', () async {
    final c1 = make();
    await onboard(c1);
    await c1.read(syncProvider.notifier).push();
    final saved = remote.data;

    // Wipe the phone: no budget, no wallets.
    SharedPreferences.setMockInitialValues({'auth_email': 'tk@example.com'});
    prefs = await SharedPreferences.getInstance();
    await (await db.db).delete('accounts');
    final c = make();
    expect(c.read(settingsProvider).onboarded, isFalse);
    await c.read(syncProvider.notifier).afterSignIn();
    expect(c.read(settingsProvider).onboarded, isTrue, reason: 'skips setup');
    expect((await AccountRepository(db).listWithBalances()).single.account.name, 'Cash');
    expect(remote.data, saved, reason: 'nothing pushed over the account copy');
    expect(c.read(syncProvider).phase, SyncPhase.done);
  });

  test('a phone already in use sends its data on sign in', () async {
    final c = make();
    await onboard(c);
    remote.data = '{"format":"dalafin-backup","version":2,"settings":{},"tables":{}}';
    await c.read(syncProvider.notifier).afterSignIn();
    expect(jsonDecode(remote.data!)['tables']['accounts'], isNotEmpty);
  });

  test('a new phone with no account copy goes to setup', () async {
    final c = make();
    await c.read(syncProvider.notifier).afterSignIn();
    expect(c.read(settingsProvider).onboarded, isFalse);
    expect(c.read(syncProvider).phase, SyncPhase.idle);
  });

  test('a failed pull never lets a fresh setup overwrite the account copy', () async {
    final c1 = make();
    await onboard(c1);
    await c1.read(syncProvider.notifier).push();
    final saved = remote.data;
    remote.puts = 0;

    SharedPreferences.setMockInitialValues({'auth_email': 'tk@example.com'});
    prefs = await SharedPreferences.getInstance();
    await (await db.db).delete('accounts');
    remote.error = const AuthException("Can't reach the server at h:8000.");
    final c = make();
    await c.read(syncProvider.notifier).afterSignIn();
    expect(c.read(syncProvider).phase, SyncPhase.failed);

    remote.error = null; // back online, but the person set the phone up from scratch meanwhile
    await onboard(c);
    await c.read(syncProvider.notifier).push(force: true);
    expect(remote.puts, 0);
    expect(remote.data, saved);
    expect(c.read(syncProvider).phase, SyncPhase.failed);
    expect(c.read(syncProvider).message, contains('already has data'));
    expect(make().read(syncProvider.notifier), isNotNull);
  });

  test('after a failed pull with nothing on the account, pushing resumes', () async {
    remote.error = const AuthException("Can't reach the server at h:8000.");
    final c = make();
    await c.read(syncProvider.notifier).afterSignIn();
    remote.error = null;
    await onboard(c);
    await c.read(syncProvider.notifier).push(force: true);
    expect(remote.puts, 1);
    expect(c.read(syncProvider).phase, SyncPhase.done);
  });

  test('data from another account is never sent', () async {
    await prefs.setString('sync_owner', 'someone@else.com');
    final c = make();
    await onboard(c);
    await c.read(syncProvider.notifier).push(force: true);
    expect(remote.puts, 0);
    expect(c.read(syncProvider).phase, SyncPhase.otherAccount);
    expect(c.read(syncProvider).message, contains('someone@else.com'));
  });

  test('an expired session asks to sign in again', () async {
    remote.unauthorized = true;
    api.refreshError = const AuthException('Session expired. Sign in again.', statusCode: 401);
    final c = make();
    await onboard(c);
    await c.read(syncProvider.notifier).push();
    expect(c.read(syncProvider).phase, SyncPhase.needsSignIn);
  });

  test('a server error is shown and nothing is recorded', () async {
    remote.error = const AuthException("Can't reach the server at h:8000.");
    final c = make();
    await onboard(c);
    await c.read(syncProvider.notifier).push();
    expect(c.read(syncProvider).phase, SyncPhase.failed);
    expect(c.read(syncProvider).message, contains("Can't reach"));
    expect(prefs.getString('sync_last_at'), isNull);
  });

  test('signed out never syncs', () async {
    final c = make(signedIn: false);
    await onboard(c);
    await c.read(syncProvider.notifier).push(force: true);
    expect(remote.puts, 0);
  });
}
