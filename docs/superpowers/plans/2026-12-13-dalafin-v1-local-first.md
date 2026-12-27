# Dalafin v1 (Local-First) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Turn the Flutter app from a seeded UI demo into a shippable, fully offline v1: real onboarding, correct money math, wallets with transfers and income, editable history, on-device rollover and streaks, a working wishlist icebox, real reports, and backup/export.

**Architecture:** A layered design inside `mobile/lib`. Pure Dart domain engines (money, tariffs, budget, day-close, reports) have no Flutter or sqflite imports. Repositories wrap sqflite and expose typed models. Riverpod providers connect repositories to screens. Screens keep the existing visual design (AppColors, Inter, React-matched layouts) but read their data from providers instead of seeds or hardcoded lists. There are no network calls in v1. The backend, sync and AI return in v2.

**Tech Stack:** Flutter 3.47.5 / Dart ≥3.0, sqflite, flutter_riverpod, shared_preferences, uuid, intl, share_plus, file_picker, path_provider; tests use flutter_test and sqflite_common_ffi.

**Spec:** The "Design Decisions" section below. It records the scope agreed in conversation on 2026-12-13: v1 is local-only, as recommended in the project review.

## Design Decisions (the spec)

1. **Money is stored as integer cents everywhere** (`int` in Dart, `INTEGER` in SQLite). Doubles appear only at the UI formatting edge.
2. **Wallet balances are computed, not stored.** `balance = opening_balance + income credits + transfers in − (expense amount + fee) − (transfers out amount + fee)`. Edit and delete then need no balance bookkeeping.
3. **One `transactions` table with `type ∈ {expense, income, transfer}`.** Only `expense` rows count toward daily spending. Daily spending includes fees (`amount + fee`).
4. **Pre-release schema reset:** DB version 2's `onUpgrade` from v1 drops the demo tables and recreates them. The app has no real users yet. Later versions use additive migrations.
5. **No seeded accounts.** Onboarding creates the wallets the user picks.
6. **Daily limit** = `floor((monthlyIncome − fixedExpenses − savingsTarget) / daysInMonth)`, minimum 0. It is recomputed each day from the current settings.
7. **Day close (rollover and streak), computed on the device.** For each day: `available = limit + rolloverIn`; `rolloverOut = min(max(0, available − spent), 3 × limit)`; `wasSafe = spent ≤ available`. An overspent day gets `rolloverOut = 0` and breaks the streak. A day with no logged spending counts as safe. Missed days are closed when the app opens or resumes.
8. **Streak** = number of consecutive `wasSafe` closed days, counting back from yesterday.
9. **Emergency Pause:** an expense ≥ $50 outside "Bills & Utilities" asks the user to either write a justification of at least 20 characters, which saves it as `is_impulse=1` with `emergency_reason`, or choose "Wait 24h", which saves nothing and adds a wishlist item with a 1-day cooldown.
10. **Wishlist cooldown:** price ≤ $50 → 14 days; ≤ $150 → 30 days; more → 45 days. Items created by a pause → 1 day. Statuses: `waiting` → `ready` (computed from date) → `purchased` | `let_go`.
11. **Transfers** charge a fee from the **source** wallet's tariff (through `TariffCalculator`), and the user can override it.
12. **Backup** is a single JSON file (`{"format":"dalafin-backup","version":2,...}`). Restore replaces all data inside one DB transaction. A separate CSV export covers transactions only. These replace the fake "Excel report" button.
13. **Reflections are saved locally.** The Minimax call is removed until v2.

## Global Constraints

- Money values in code and in the DB are `int` cents. Never store a `double` amount.
- No HTTP calls in v1 code paths. `ApiClient` stays in the repo but nothing imports it.
- Keep the existing look: `AppColors`, `AppTheme` and the Inter font. Do not restyle screens; only rewire their data.
- Domain files under `lib/domain/` must not import `package:flutter` or `package:sqflite`.
- Every task ends with `flutter analyze` clean and `flutter test` passing, run from `mobile/`.
- Dates for day logic are local calendar dates formatted as `yyyy-MM-dd`.
- Commit messages follow the repo style (`feat:`, `fix:`, `refactor:`) and end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

- **A transaction is added, edited or deleted on a day that's already closed.** Rollover and streak for that day and every later day should be recomputed. Pinned by the `recompute_from_backdated_edit` test in Task 5.
- **The app goes unopened for many days, or the device clock moves backwards.** Every missed day should be closed exactly once. A clock earlier than the last close should do nothing and not crash. Pinned by the `catch_up_many_days` and `clock_moved_backwards` tests in Task 5.
- **A wallet's balance goes below zero** (e.g. unrecorded cash). It should be allowed and shown in red, never blocked or turned into an exception. Pinned by the `negative_balance_allowed` test in Task 3.
- **Junk amount input** (`""`, `"."`, `"0"`, `"0.00"`, `"1.234"`, `"abc"`). Save should stay disabled, and `parseToCents` should return null or 0. Pinned by the `parse_rejects_junk` test in Task 1.
- **A malformed, foreign or newer-version backup is restored.** It should be rejected with a message and leave existing data untouched. Pinned by the `restore_rejects_bad_file_and_keeps_data` test in Task 13.

---

## File Structure

```
mobile/lib/
  main.dart                         # ProviderScope + onboarding gate + 5-tab nav
  core/
    money/money.dart                # parseToCents, formatCents
    utils/tariff_calculator.dart    # TariffType, TariffResult, TariffCalculator (cents)
    storage/app_database.dart       # schema v2, migrations, injectable factory/path
    providers.dart                  # all Riverpod providers
  domain/
    models.dart                     # Account, AccountWithBalance, Txn, WishlistItem, DayClose, BudgetSettings, Reflection
    budget_engine.dart              # dailyLimitCents, closeDay, currentStreak
    wishlist_rules.dart             # cooldownDaysFor, effectiveStatus, daysRemaining
    reports_engine.dart             # weeklyWins, heatMap, categoryProgress
  data/
    account_repository.dart
    transaction_repository.dart
    wishlist_repository.dart
    settings_repository.dart        # shared_preferences-backed BudgetSettings
    day_close_service.dart          # catch-up + recomputeFrom
    backup_service.dart             # JSON backup/restore, CSV export
  features/
    onboarding/onboarding_screen.dart
    dashboard/.../today_dashboard_screen.dart     (rewire)
    log_spend/.../log_spend_screen.dart           (rewire, edit mode, pause)
    wallets/wallets_screen.dart                   # balances, income, transfer
    wallets/money_movement_sheet.dart             # income + transfer forms
    history/history_screen.dart                   # list, edit, delete
    wishlist/.../wishlist_screen.dart             (rewire)
    reports/.../trends_reports_screen.dart        (rewire)
    settings/settings_screen.dart                 # budget edit, backup, restore, CSV
    reflections/.../nightly_reflection_dialog.dart (local save)
mobile/test/  mirrors lib/ (domain/, data/, features/)
```

Deleted: `core/storage/preferences_helper.dart` (replaced by `SettingsRepository`) and `core/network/sync_service.dart` (it uses the old schema; v2 rebuilds it against `/api/v1/sync`).

---

### Task 1: Money parsing and cents-based tariff calculator (fixes the total bug)

**Files:**
- Create: `mobile/lib/core/money/money.dart`
- Modify: `mobile/lib/core/utils/tariff_calculator.dart` (full rewrite)
- Test: `mobile/test/core/money_test.dart`, `mobile/test/core/tariff_calculator_test.dart`

**Interfaces:**
- Produces: `int? parseToCents(String input)`, `String formatCents(int cents)` (`1025` → `"$10.25"`, `-50` → `"-$0.50"`); `enum TariffType { none, ecocashUsd, ecocashZig, imtt2Percent }` with `String get key` (`'none'`, `'ecocash_usd'`, `'ecocash_zig'`, `'imtt_2percent'`) and `static TariffType fromKey(String)` (unknown → `none`); `class TariffResult { final int feeCents; final int totalCents; }`; `static TariffResult TariffCalculator.calculate(int amountCents, TariffType type)`.

- [ ] **Step 1: Write the failing tests**

```dart
// money_test.dart
test('parse_valid', () {
  expect(parseToCents('12'), 1200);
  expect(parseToCents('12.5'), 1250);
  expect(parseToCents('0.05'), 5);
});
test('parse_rejects_junk', () {
  for (final s in ['', '.', 'abc', '1.234', '-3']) { expect(parseToCents(s), isNull); }
  expect(parseToCents('0'), 0);
  expect(parseToCents('0.00'), 0);
});
test('format', () { expect(formatCents(1025), r'$10.25'); expect(formatCents(-50), r'-$0.50'); });

// tariff_calculator_test.dart
void expectFee(int amt, TariffType t, int fee) {
  final r = TariffCalculator.calculate(amt, t);
  expect(r.feeCents, fee); expect(r.totalCents, amt + fee);
}
test('ecocash_usd_tiers', () {
  expectFee(200, TariffType.ecocashUsd, 5);    expectFee(201, TariffType.ecocashUsd, 12);
  expectFee(1000, TariffType.ecocashUsd, 25);  expectFee(10000, TariffType.ecocashUsd, 185);
  expectFee(10001, TariffType.ecocashUsd, 200); expectFee(20000, TariffType.ecocashUsd, 400);
});
test('percent_tariffs_round_half_up', () {
  expectFee(1234, TariffType.imtt2Percent, 25);  // 24.68c -> 25c
  expectFee(1000, TariffType.ecocashZig, 25);
});
test('none_and_zero', () { expectFee(5000, TariffType.none, 0); expect(TariffCalculator.calculate(0, TariffType.ecocashUsd).totalCents, 0); });
test('regression_total_is_amount_plus_fee', () { expect(TariffCalculator.calculate(1000, TariffType.ecocashUsd).totalCents, 1025); });
```

- [ ] **Step 2: Run** `flutter test test/core` and confirm it fails because the symbols are missing.
- [ ] **Step 3: Implement.** `parseToCents` accepts `^\d+(\.\d{0,2})?$` and uses integer math only (no `double.parse`). Percentage tariffs use basis points: `fee = (amountCents * bp + 5000) ~/ 10000`, with `bp = 200` (IMTT, and EcoCash USD above $100) or `250` (ZiG). Tier upper bounds in cents: 200, 500, 1000, 2000, 5000, 10000 → 5, 12, 25, 45, 95, 185.
- [ ] **Step 4: Run** `flutter test test/core` and confirm it passes. Callers in `log_spend_screen.dart` will now fail to compile. Make the minimal adaptation: convert with `parseToCents(_amountStr) ?? 0` and display with `formatCents`. Task 7 rewires that screen properly.
- [ ] **Step 5: Commit** `fix: compute tariffs in integer cents and correct total (amount + fee)`

---

### Task 2: Riverpod, schema v2, and injectable database

**Files:**
- Modify: `mobile/pubspec.yaml` (add `flutter_riverpod: ^2.5.1`, `share_plus`, `file_picker`, `path_provider`; dev: `sqflite_common_ffi`)
- Modify: `mobile/lib/core/storage/app_database.dart` (rewrite)
- Create: `mobile/lib/domain/models.dart`
- Delete: `mobile/lib/core/network/sync_service.dart`
- Test: `mobile/test/data/app_database_test.dart`, `mobile/test/helpers/test_db.dart`

**Interfaces:**
- Produces: `class AppDatabase { AppDatabase({required DatabaseFactory factory, required String path}); Future<Database> get db; Future<void> close(); static const int schemaVersion = 2; }`. Tests get a fresh database from `Future<AppDatabase> openTestDb()` in `test/helpers/test_db.dart`, which uses `databaseFactoryFfi` and `inMemoryDatabasePath`.
- Produces the models in `domain/models.dart` (immutable, with `toMap()`/`fromMap()`):
  - `Account { String id, name; String accountType /*cash|mobile_money|bank*/; String currency; int openingBalanceCents; TariffType tariff; bool isActive; DateTime createdAt; }`
  - `AccountWithBalance { Account account; int balanceCents; }`
  - `enum TxnType { expense, income, transfer }`; `Txn { String id; TxnType type; String accountId; String? toAccountId; int amountCents, feeCents; String? category; DateTime occurredAt; bool isImpulse; String? note, emergencyReason; }` with `int get totalCents => amountCents + feeCents`
  - `WishlistItem { String id, name; int priceCents, cooldownDays; DateTime addedAt; String status; DateTime? resolvedAt; }`
  - `DayClose { String date; int limitCents, spentCents, rolloverInCents, rolloverOutCents; bool wasSafe; }`
  - `BudgetSettings { int monthlyIncomeCents, fixedExpensesCents, savingsTargetCents; bool onboarded; DateTime? startDate; }`
  - `Reflection { String id; String date; String mood; String? note; DateTime createdAt; }`
- Schema v2 tables: `accounts`, `transactions` (`type TEXT NOT NULL CHECK(type IN ('expense','income','transfer'))`, `occurred_at TEXT`, `is_synced INTEGER DEFAULT 0`, index on `occurred_at`), `wishlist_items`, `day_closes (date TEXT PRIMARY KEY)`, `category_limits (category TEXT PRIMARY KEY, monthly_limit_cents INTEGER)`, `reflections`. Column names are the snake_case of the model fields.

- [ ] **Step 1: Write failing tests** `creates_v2_tables` (query `sqlite_master` and expect all six table names) and `upgrades_v1_to_v2`. The upgrade test opens a file DB at version 1 with the old `CREATE TABLE accounts(...)` and a row, reopens it through `AppDatabase`, then expects `PRAGMA user_version == 2`, an `accounts` table with an `opening_balance_cents` column, and zero rows.
- [ ] **Step 2: Run** `flutter test test/data/app_database_test.dart` and confirm it fails.
- [ ] **Step 3: Implement.** `onCreate` builds v2. `onUpgrade(old<2)` drops the four v1 tables and calls the v2 create. Enable `PRAGMA foreign_keys = ON` in `onConfigure`. Remove the seed inserts. Delete `sync_service.dart`.
- [ ] **Step 4: Run** `flutter pub get && flutter test`. Expect the new tests to pass. Screens still on the old API may break; stub their DB calls to empty lists so it compiles. Tasks 6 to 12 replace those stubs.
- [ ] **Step 5: Commit** `refactor: schema v2 with cents, computed balances and injectable database`

---

### Task 3: Repositories and providers

**Files:**
- Create: `mobile/lib/data/account_repository.dart`, `transaction_repository.dart`, `wishlist_repository.dart`, `settings_repository.dart`, `mobile/lib/core/providers.dart`
- Delete: `mobile/lib/core/storage/preferences_helper.dart`
- Test: `mobile/test/data/repositories_test.dart`

**Interfaces:**
- Consumes: `AppDatabase` and the models (Task 2).
- Produces:
  - `AccountRepository(AppDatabase)`: `Future<List<AccountWithBalance>> listWithBalances()`, `Future<void> create(Account)`, `Future<void> update(Account)`, `Future<void> archive(String id)`
  - `TransactionRepository(AppDatabase)`: `Future<void> add(Txn)`, `Future<void> update(Txn)`, `Future<void> delete(String id)`, `Future<Txn?> byId(String id)`, `Future<List<Txn>> inRange(DateTime fromInclusive, DateTime toExclusive)`, `Future<int> expenseSpentOn(String yyyyMmDd)` (sum of `amount+fee` where `type='expense'`), `Future<Map<String,int>> expenseByCategory(DateTime from, DateTime to)`
  - `WishlistRepository(AppDatabase)`: `add`, `list()`, `setStatus(String id, String status, DateTime at)`
  - `SettingsRepository(SharedPreferences)`: `BudgetSettings load()`, `Future<void> save(BudgetSettings)` (category limits live in the DB, Task 12)
  - `providers.dart`: `databaseProvider` (overridable), `sharedPrefsProvider` (overridden in `main` after `SharedPreferences.getInstance()`), one provider per repository, `accountsProvider = FutureProvider<List<AccountWithBalance>>`, `settingsProvider = StateNotifierProvider<SettingsNotifier, BudgetSettings>`, and `dataVersionProvider = StateProvider<int>`. Every write path increments `dataVersionProvider`, and read providers `ref.watch` it so all screens refresh after any change.

- [ ] **Step 1: Write failing tests.**
  - `balance_reflects_all_types`: wallet A opening 10000, B opening 0; expense 1000 + fee 25 from A; income 5000 to A; transfer 2000 + fee 40 from A to B. Expect A = 10000 − 1025 + 5000 − 2040 = 11935 and B = 2000.
  - `edit_and_delete_change_balance`: update the expense amount to 500, so A goes up by 500. Delete it, so A goes up by a further 525.
  - `negative_balance_allowed`: opening 0, expense 300. Expect balance −300 and no throw.
  - `spent_on_counts_only_expenses_with_fees`.
  - `settings_round_trip` (uses `SharedPreferences.setMockInitialValues({})`).
- [ ] **Step 2: Run** and confirm the failure.
- [ ] **Step 3: Implement.** Compute balances in one SQL query using `SUM(CASE ...)` grouped per account, with `LEFT JOIN`s so wallets with no transactions still appear.
- [ ] **Step 4: Run** `flutter test test/data` and confirm it passes.
- [ ] **Step 5: Commit** `feat: add repositories and riverpod providers`

---

### Task 4: Budget engine (pure)

**Files:**
- Create: `mobile/lib/domain/budget_engine.dart`
- Test: `mobile/test/domain/budget_engine_test.dart`

**Interfaces:**
- Produces: `int dailyLimitCents(BudgetSettings s, DateTime day)`; `DayClose closeDay({required String date, required int limitCents, required int spentCents, required int rolloverInCents})`; `int currentStreak(List<DayClose> newestFirst)`.

- [ ] **Step 1: Write failing tests** (values from Design Decisions 6–8):
  - `limit_uses_days_in_month`: income 60000, fixed 15000, savings 0 → 1500 in Nov (30 days), 1451 in Dec (31 days), 1607 in Feb 2027 (28 days).
  - `limit_never_negative`: fixed greater than income → 0.
  - `close_underspend`: limit 1500, in 0, spent 1000 → out 500, safe.
  - `close_rollover_cap`: limit 1500, in 4000, spent 0 → out 4500 (cap 3 × limit).
  - `close_exact_is_safe`: in 0, spent 1500 → safe, out 0.
  - `close_overspend`: spent 1600 → not safe, out 0.
  - `streak_counts_consecutive_safe`: `[safe, safe, unsafe, safe]` → 2; `[]` → 0.
- [ ] **Step 2: Run** `flutter test test/domain/budget_engine_test.dart` and confirm it fails.
- [ ] **Step 3: Implement** the functions in `budget_engine.dart`.
- [ ] **Step 4: Run** and confirm it passes.
- [ ] **Step 5: Commit** `feat: add on-device budget, rollover and streak engine`

---

### Task 5: Day-close service (catch-up and recompute)

**Files:**
- Create: `mobile/lib/data/day_close_service.dart`
- Modify: `mobile/lib/core/providers.dart` (add `dayCloseServiceProvider`, `todayBudgetProvider`)
- Modify: `mobile/lib/main.dart` (run `catchUp` at startup and on `AppLifecycleState.resumed`)
- Test: `mobile/test/data/day_close_service_test.dart`

**Interfaces:**
- Consumes: `TransactionRepository.expenseSpentOn`, `SettingsRepository.load`, and `closeDay`, `dailyLimitCents`, `currentStreak` (Task 4).
- Produces: `DayCloseService(AppDatabase, TransactionRepository, SettingsRepository, {DateTime Function() clock = DateTime.now})` with `Future<void> catchUp()` (closes every day from `max(lastClose + 1, settings.startDate)` to yesterday) and `Future<void> recomputeFrom(String yyyyMmDd)` (deletes closes on or after that date, then runs `catchUp`). It also provides `Future<TodayBudget> today()`, where `TodayBudget { int limitCents, rolloverCents, spentCents, availableCents, streak; }`.
- Each `TransactionRepository` write (add, update, delete) whose `occurredAt` date is before today calls `recomputeFrom` with that date. Wire this in the providers layer, not inside the repository.

- [ ] **Step 1: Write failing tests** with an injected clock:
  - `catch_up_many_days`: start date 10 days ago, no transactions → 10 closes, rollover capped at 3 × limit, streak 10.
  - `catch_up_idempotent`: calling it twice gives the same rows.
  - `clock_moved_backwards`: the clock is set before the last close → no new rows, no throw.
  - `recompute_from_backdated_edit`: after a catch-up, add an expense 3 days ago that overspends → the close for that day is unsafe, later rollovers are recomputed, and the streak is 2.
- [ ] **Step 2: Run** `flutter test test/data/day_close_service_test.dart` and confirm it fails.
- [ ] **Step 3: Implement.** `catchUp` runs inside a single DB transaction.
- [ ] **Step 4: Run** and confirm it passes.
- [ ] **Step 5: Commit** `feat: close missed days on device and recompute after backdated edits`

---

### Task 6: Onboarding and app gate

**Files:**
- Create: `mobile/lib/features/onboarding/onboarding_screen.dart`
- Modify: `mobile/lib/main.dart` (wrap in `ProviderScope` and override `sharedPrefsProvider` and `databaseProvider`. If `!settings.onboarded`, show `OnboardingScreen`; otherwise show the nav. The nav has 5 tabs: Today, Log, Wallets, Wishlist, Reports)
- Modify: `mobile/test/widget_test.dart`
- Test: `mobile/test/features/onboarding_test.dart`

**Interfaces:**
- Consumes: `SettingsRepository`, `AccountRepository`, `dailyLimitCents`.
- Produces: `OnboardingScreen` as 3 pages in a `PageView`. Page 1 asks for monthly income, fixed bills and savings target. Page 2 lists wallets with on/off switches and editable opening balances. Defaults: "USD Cash" (cash, none), "EcoCash USD" (mobile_money, ecocash_usd), "Bank Card" (bank, imtt_2percent), "EcoCash ZiG" (mobile_money, ecocash_zig, ZWG, off by default). Page 3 shows the summary "Your safe daily spend: $X". Finishing saves the settings (`onboarded=true`, `startDate=today`) and the chosen accounts.

- [ ] **Step 1: Write failing widget tests.**
  - `fresh_install_shows_onboarding`.
  - `completing_onboarding_creates_wallets_and_limit`: enter 600 / 150 / 0, keep the defaults, finish → the dashboard shows `$15.00` in Nov or `$14.51` in Dec. Inject the clock through the provider. Exactly 3 accounts exist.
  - `income_required`: "Next" is disabled while income is empty.
- [ ] **Step 2: Run** `flutter test test/features/onboarding_test.dart` and confirm it fails.
- [ ] **Step 3: Implement** the screen using the existing card and button styles from `today_dashboard_screen.dart`.
- [ ] **Step 4: Run** `flutter test` and confirm everything passes, including the updated smoke test.
- [ ] **Step 5: Commit** `feat: onboarding flow replaces seeded accounts and hardcoded income`

---

### Task 7: Log Spend on providers (create, edit, Emergency Pause)

**Files:**
- Modify: `mobile/lib/features/log_spend/presentation/screens/log_spend_screen.dart`
- Create: `mobile/lib/domain/wishlist_rules.dart` (needed here for the pause option)
- Test: `mobile/test/features/log_spend_test.dart`, `mobile/test/domain/wishlist_rules_test.dart`

**Interfaces:**
- Consumes: `accountsProvider`, `TransactionRepository`, `WishlistRepository`, `settingsProvider` (income for Before-You-Buy), `TariffCalculator`.
- Produces: `LogSpendScreen({Txn? editing, String? prefillName, int? prefillCents, String? fromWishlistId})`. Edit mode preloads all fields and saves with `update`. `fromWishlistId` marks that item `purchased` when the save succeeds. `wishlist_rules.dart`: `int cooldownDaysFor(int priceCents)`, `const int pauseCooldownDays = 1`, `String effectiveStatus(WishlistItem, DateTime now)`, `int daysRemaining(WishlistItem, DateTime now)`.

- [ ] **Step 1: Write failing tests.**
  - `cooldownDaysFor`: 5000 → 14, 5001 → 30, 15000 → 30, 15001 → 45.
  - `effectiveStatus`: a waiting item whose cooldown has passed → `ready`.
  - Widget `saving_debits_wallet_with_fee`: $10 on EcoCash USD → wallet down by 1025, snackbar shown.
  - Widget `pause_requires_20_chars`: $60 Shopping → dialog appears; 19 chars keeps Save disabled; 20 chars saves with `isImpulse=true`.
  - Widget `pause_wait_24h_creates_wishlist_item`: no transaction saved; a wishlist item with `cooldownDays == 1` exists.
  - Widget `bills_skip_pause`: $60 Bills & Utilities saves directly.
- [ ] **Step 2: Run** and confirm the failure.
- [ ] **Step 3: Implement.** `ConsumerStatefulWidget`; keep the keypad and layout. Save is disabled while `parseToCents` returns null or 0. After saving, increment `dataVersionProvider`. Pop only if the screen was pushed (`Navigator.canPop`). On the nav tab, reset the form instead of popping.
- [ ] **Step 4: Run** `flutter test` and confirm it passes.
- [ ] **Step 5: Commit** `feat: wire log spend to repositories with edit mode and 24h pause option`

---

### Task 8: Wallets tab, income and transfers

**Files:**
- Create: `mobile/lib/features/wallets/wallets_screen.dart`, `mobile/lib/features/wallets/money_movement_sheet.dart`
- Test: `mobile/test/features/wallets_test.dart`

**Interfaces:**
- Consumes: `accountsProvider`, `TransactionRepository`, `TariffCalculator`.
- Produces: `WalletsScreen` shows the total across wallets, one card per wallet (negative balances in `AppColors.dangerRed`), and "Add income" and "Transfer" buttons. There's also an "Add wallet" action. `MoneyMovementSheet.income({Txn? editing})` takes an amount, a destination wallet and a note. `MoneyMovementSheet.transfer({Txn? editing})` takes from, to and an amount. The fee is prefilled from the source wallet's tariff and can be edited. From and To must be different, and Save is disabled until they are.

- [ ] **Step 1: Write failing widget tests.**
  - `transfer_moves_money_and_charges_source_fee`: $20 from EcoCash USD to Cash → EcoCash down by 2045, Cash up by 2000.
  - `transfer_same_wallet_blocked`.
  - `income_credits_wallet`.
  - `transfer_not_counted_as_spend`: today's spend is unchanged.
- [ ] **Step 2: Run** and confirm the failure.
- [ ] **Step 3: Implement** the screens.
- [ ] **Step 4: Run** and confirm it passes.
- [ ] **Step 5: Commit** `feat: wallets tab with income logging and fee-aware transfers`

---

### Task 9: History with edit and delete

**Files:**
- Create: `mobile/lib/features/history/history_screen.dart`
- Modify: `mobile/lib/features/dashboard/presentation/screens/today_dashboard_screen.dart` (add a "See all" link that opens History)
- Modify: `mobile/lib/features/wallets/wallets_screen.dart` (tapping a wallet opens `HistoryScreen(accountId:)`)
- Test: `mobile/test/features/history_test.dart`

**Interfaces:**
- Consumes: `TransactionRepository.inRange`, `accountsProvider`, `LogSpendScreen(editing:)`, `MoneyMovementSheet` (Task 8) for non-expense edits.
- Produces: `HistoryScreen({String? accountId})` shows the last 90 days grouped by date, newest first. Tapping a row opens its editor. Swiping deletes after a confirm `AlertDialog`, with an "Undo" snackbar that re-adds the same `Txn`.

- [ ] **Step 1: Write failing widget tests** `delete_with_undo_restores` and `filter_by_account`.
- [ ] **Step 2: Run** and confirm the failure.
- [ ] **Step 3: Implement** the screen.
- [ ] **Step 4: Run** and confirm it passes.
- [ ] **Step 5: Commit** `feat: transaction history with edit, delete and undo`

---

### Task 10: Dashboard on real data

**Files:**
- Modify: `mobile/lib/features/dashboard/presentation/screens/today_dashboard_screen.dart`
- Test: `mobile/test/features/dashboard_test.dart`

**Interfaces:**
- Consumes: `todayBudgetProvider` (Task 5), `accountsProvider`, `TransactionRepository.inRange` for today, `WishlistRepository.list`, `SpendVelocityTracker` (convert its inputs from cents to dollars at the call).
- Produces: the same layout with real values. Available = limit + rollover. Spent includes fees. The rollover gift badge shows only when `rolloverCents > 0`. `impulsesAvoided` = wishlist items marked `let_go` in the last 30 days. Add a settings gear in the AppBar that opens `SettingsScreen` (Task 13).

- [ ] **Step 1: Write failing widget tests.**
  - `shows_available_with_rollover`: seed a close with rollover 500 and limit 1500 → shows `$20.00`.
  - `spent_includes_fees`.
  - `updates_after_logging`: log via the Log tab → the Today tab updates without a manual refresh.
- [ ] **Step 2: Run** and confirm the failure.
- [ ] **Step 3: Implement.** `ConsumerWidget`. Remove `PreferencesHelper` and the hardcoded `impulsesAvoided = 3`.
- [ ] **Step 4: Run** and confirm it passes.
- [ ] **Step 5: Commit** `feat: dashboard reads live budget, rollover, streak and wallets`

---

### Task 11: Wishlist icebox on real data

**Files:**
- Modify: `mobile/lib/features/wishlist/presentation/screens/wishlist_screen.dart`
- Test: `mobile/test/features/wishlist_test.dart`

**Interfaces:**
- Consumes: `WishlistRepository`, `wishlist_rules.dart`, `LogSpendScreen(prefillName:, prefillCents:, fromWishlistId:)`.
- Produces: lists `waiting` and `ready` items. Adding an item uses `cooldownDaysFor`. A ready item has two actions: "Buy it", which pushes Log Spend prefilled, and "Let it go", which sets `let_go`. A waiting item has only "Let it go". The header shows "Saved by letting go: $X" (sum of `let_go` prices).

- [ ] **Step 1: Write failing widget tests.**
  - `add_item_sets_cooldown_by_price`.
  - `ready_after_cooldown` (injected clock).
  - `buy_marks_purchased_after_save`.
  - `let_go_updates_saved_total`.
- [ ] **Step 2: Run** and confirm the failure.
- [ ] **Step 3: Implement** the screen.
- [ ] **Step 4: Run** and confirm it passes.
- [ ] **Step 5: Commit** `feat: persistent wishlist icebox with buy and let-go flows`

---

### Task 12: Reports on real data

**Files:**
- Create: `mobile/lib/domain/reports_engine.dart`
- Modify: `mobile/lib/features/reports/presentation/screens/trends_reports_screen.dart`
- Test: `mobile/test/domain/reports_engine_test.dart`

**Interfaces:**
- Consumes: `day_closes` rows, `TransactionRepository.expenseByCategory`, `category_limits` (add `getCategoryLimits()` and `setCategoryLimit(String, int)` to `TransactionRepository`), and wishlist items.
- Produces:
  - `WeeklyWins weeklyWins({required List<DayClose> last14NewestFirst, required List<WishlistItem> items, required DateTime now})`, where `WeeklyWins { int spentThisWeekCents, spentLastWeekCents; int? percentChange; int impulsesResisted, safeDays, streak; }`. `percentChange` is null when last week was 0.
  - `enum HeatStatus { safe, close, over }`, and `List<(String date, HeatStatus)> heatMap(List<DayClose> last30)`: under 80% of available → safe; 80–100% → close; over 100% → over.
  - `List<CategoryProgress> categoryProgress(Map<String,int> spent, Map<String,int> limits)`.
- The screen replaces every hardcoded number. Each category limit row can be tapped to edit its limit. The fake Excel section is removed; export moves to Settings (Task 13).

- [ ] **Step 1: Write failing tests.**
  - `weekly_change_percent`: this week 8000, last week 10000 → −20.
  - `weekly_change_null_when_no_history`.
  - `heat_thresholds`: available 1000, spent 799 → safe; 800 → close; 1000 → close; 1001 → over.
  - `category_progress_over_limit_flagged`.
- [ ] **Step 2: Run** and confirm the failure.
- [ ] **Step 3: Implement** the engine and rewire the screen.
- [ ] **Step 4: Run** `flutter test` and confirm it passes.
- [ ] **Step 5: Commit** `feat: reports computed from local data`

---

### Task 13: Settings, backup/restore and CSV export

**Files:**
- Create: `mobile/lib/data/backup_service.dart`, `mobile/lib/features/settings/settings_screen.dart`
- Test: `mobile/test/data/backup_service_test.dart`

**Interfaces:**
- Consumes: `AppDatabase`, `SettingsRepository`.
- Produces: `BackupService(AppDatabase, SettingsRepository)`:
  - `Future<String> exportJson()` returns `{"format":"dalafin-backup","version":2,"exported_at":...,"settings":{...},"tables":{"accounts":[...],...}}`.
  - `Future<void> restoreJson(String json)` throws `BackupFormatException(String message)` for wrong format, a version greater than 2, or a missing table. Otherwise it replaces all tables in one transaction, saves the settings, and then calls `DayCloseService.recomputeFrom(settings.startDate)`.
  - `Future<String> exportTransactionsCsv()` writes the header `date,type,wallet,to_wallet,category,amount,fee,total,note` with amounts as `12.50`.
- `SettingsScreen` lets the user edit income, fixed and savings (saving recomputes from today). It has buttons for "Back up" (writes to a temp file, then `Share.shareXFiles`), "Restore" (`FilePicker`, then a confirm dialog saying "This replaces all data on this phone"), and "Export CSV".

- [ ] **Step 1: Write failing tests.**
  - `round_trip_preserves_everything`: seed every table, export, wipe, restore → row counts and balances are equal.
  - `restore_rejects_bad_file_and_keeps_data`: the inputs `"{}"`, `"not json"` and `{"format":"dalafin-backup","version":3}` each throw `BackupFormatException`, and the original rows are still present.
  - `csv_escapes_commas_and_quotes`: a note `Lunch, "big"` is written as `"Lunch, ""big"""`.
- [ ] **Step 2: Run** and confirm the failure.
- [ ] **Step 3: Implement.** Validate the whole file before opening the transaction.
- [ ] **Step 4: Run** and confirm it passes.
- [ ] **Step 5: Commit** `feat: settings with JSON backup/restore and CSV export`

---

### Task 14: Local reflections and docs truth-up

**Files:**
- Modify: `mobile/lib/features/reflections/presentation/screens/nightly_reflection_dialog.dart` (remove the `ApiClient` call and save a `Reflection` to the `reflections` table; one per date, so saving again updates it)
- Modify: `README.md`, `docs/IMPLEMENTATION_ROADMAP.md`, `docs/NEW_FEATURES.md` (light theme, Riverpod, sqflite; v1 = local-only; tick completed items; the pause justification is 20 characters)
- Test: `mobile/test/features/reflection_test.dart`

**Interfaces:**
- Consumes: `databaseProvider`.
- Produces: `ReflectionRepository` methods `upsertForDate(Reflection)` and `forDate(String)`. These can live in `transaction_repository.dart` to avoid a new file for two methods.

- [ ] **Step 1: Write a failing test** `second_save_same_day_updates`.
- [ ] **Step 2: Run** and confirm the failure.
- [ ] **Step 3: Implement** and update the docs.
- [ ] **Step 4: Run** `flutter analyze && flutter test` and confirm both are clean. Then run `flutter build apk --debug` and confirm it succeeds.
- [ ] **Step 5: Commit** `feat: save reflections locally; update docs for v1 local-first`

---

## Out of scope for v1 (tracked for v2)

These are left out deliberately:
- Recurring bills UI and scheduled notifications (8 PM reflection reminder, bill due alerts, wishlist ready). These need `timezone` and `zonedSchedule`.
- SMS auto-capture.
- Backend sync to `/api/v1/sync` and authentication.
- The Minimax AI coach.
- Choosing which backend to keep, and fixing the Docker/DO configuration.
- The ZiG/USD exchange rate.
- Mukando tracking.
- Translations.
