# Dual-currency wallets, regular income, bills and quick spends: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task by task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Three changes to Dalafin:
- Wallets hold USD and ZiG balances together, and Get started asks what the person has right now.
- Regular income (salary) logs itself.
- Bills can be picked from a priced catalog with plans, and they stay out of the daily number. Quick-spend buttons such as "Kombi $1" log in one tap.

**Architecture:**
- A wallet is one or more `accounts` rows that share `wallet_id`, with one row per currency. Transactions, fees and balances stay per row, untouched.
- Recurring rules gain an income type and a fixed-bill flag. Fixed transactions are left out of daily spending.
- A bill catalog JSON is bundled in the app and refreshed from a new `/api/v1/bills` endpoint, the same way the fee tariffs are.

**Tech Stack:** Flutter, Riverpod, sqflite (ffi in tests), shared_preferences, Dio; FastAPI backend.

**Spec:** `docs/superpowers/specs/2026-12-30-dual-currency-wallets-design.md` (parts 1 and 2).

## Global Constraints

- Schema v6 → v7, additive only. A v6 database and a v6 backup must read exactly as before.
- Money is integer cents. The code says `ZWG`; the UI says "ZiG". The UI says "Dalafin".
- No new packages, on the phone or on the server.
- Get started order: Your money now → Your income → Your bills and everyday spends → Your plan → Reminder → Your daily number. The "first spend" step is removed.
- Recurring income and bills set up today start tomorrow (`startDay = today + 1 day`).
- Fixed transactions (`fixed = 1`) are not daily spending. Reports by category still count them.
- Monthly equivalent: daily ×365/12, weekdays ×261/12, weekly ×52/12, monthly ×1, rounded to the cent. ZiG converts at `Rates.toUsdCents`.
- Bill catalog v1 `checked_on` is "2026-12-29", with the exact prices from the spec. Unconfirmed prices are `null`.
- Phone tests: `cd mobile && flutter test --no-pub -j 1`. Backend tests: `python -m unittest discover -s backend/tests`.
- Commit trailer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. Commit only on `feat/v1-local-first`.
- The app version becomes `1.0.0+2`.

## Review Focus

1. **ZiG with no exchange rate:**
   - Totals leave it out and say so.
   - A ZiG bill adds nothing to the plan, and the toast says to add it yourself.
   - Test: Task 10 `zig_bill_without_rate_adds_nothing_and_says_so`.
2. **"Balance now" on a wallet that already has transactions** changes only the opening balance.
   Test: Task 3 `set_balance_now_keeps_transactions`.
3. **Adding a ZiG balance to a pre-v7 wallet** (`wallet_id` null) groups both rows under the old row's id.
   Test: Task 3 `add_balance_to_old_wallet_groups_both`.
4. **Pausing a bill that is already paused** must not subtract twice.
   Test: Task 10 `pausing_twice_takes_it_off_once`.
5. **A quick spend whose balance row is gone** (archived or restored away) opens the editor instead of crashing.
   Test: Task 12 `quick_spend_with_missing_wallet_opens_editor`.

---

## Part 1: wallets with two balances, Get started, regular income

### Task 1: Schema v7, models, backup

**Files:**
- Modify: `mobile/lib/core/storage/app_database.dart`
- Modify: `mobile/lib/domain/models.dart` (Account, Txn)
- Modify: `mobile/lib/domain/recurring.dart`
- Create: `mobile/lib/domain/quick_spend.dart`
- Modify: `mobile/lib/data/backup_service.dart`
- Test: `mobile/test/data/app_database_test.dart`, `mobile/test/data/backup_service_test.dart`

**Interfaces:**
- Produces:
  - `AppDatabase.schemaVersion == 7`.
  - `Account.walletId` (`String?`, map key `wallet_id`), plus `copyWith(walletId:)`.
  - `Txn.fixed` (`bool`, default false, map key `fixed` as 0/1), plus `copyWith(fixed:)`.
  - `enum RecurringType { expense, income }`.
  - `RecurringRule.type` (default `expense`, map `type`), `.fixed` (bool, default false, map `fixed`) and `.planCents` (int, default 0, map `plan_cents`).
  - `RecurringRule.copyWith({bool? paused, DateTime? lastRunDay, int? amountCents, int? planCents})`.
  - `class QuickSpend { id, label, amountCents, category, accountId, position }` with `toMap` / `fromMap` (columns `id, label, amount_cents, category, account_id, position`).
  - `BackupService.optionalTables` now includes `'quick_spends'`.

- [ ] **Step 1: Write the failing tests**
  - `upgrades_v6_to_v7_keeps_rows_and_adds_columns`:
    - Build a v6 database the way the existing upgrade tests do: open at version 6 with the current
      `_createV2` and v3–v6 steps, insert one account, one transaction and one recurring rule, then
      close it.
    - Open it with `AppDatabase`. Expect:
      - `user_version == 7`.
      - The account reads back with `walletId == null` and the same `openingBalanceCents`.
      - The transaction has `fixed == false`.
      - The rule has `type == RecurringType.expense`, `fixed == false` and `planCents == 0`.
      - The table `quick_spends` exists.
  - `restores_a_v6_backup_without_new_columns`:
    - Restore a JSON backup whose `accounts` rows have no `wallet_id` and whose `recurring` rows have
      no `type`, `fixed` or `plan_cents`.
    - Expect that `AccountRepository.listWithBalances()` returns the same balances, and that the
      rule reads back as an expense.
  - `backup_round_trips_quick_spends`: export, then restore, keeps a `quick_spends` row.
- [ ] **Step 2: Run** `cd mobile && flutter test --no-pub -j 1 test/data/app_database_test.dart test/data/backup_service_test.dart`
  Expected: FAIL (no `walletId`, no `quick_spends`).
- [ ] **Step 3: Implement `_upgradeTo7(Database db)`**
  - Add `accounts.wallet_id TEXT`.
  - Add `recurring.type TEXT NOT NULL DEFAULT 'expense'`, `recurring.fixed INTEGER NOT NULL DEFAULT 0` and `recurring.plan_cents INTEGER NOT NULL DEFAULT 0`.
  - Add `transactions.fixed INTEGER NOT NULL DEFAULT 0`.
  - `CREATE TABLE IF NOT EXISTS quick_spends (id TEXT PRIMARY KEY, label TEXT NOT NULL, amount_cents INTEGER NOT NULL, category TEXT NOT NULL, account_id TEXT NOT NULL, position INTEGER NOT NULL DEFAULT 0)`.
  - Guard each `ALTER` with `PRAGMA table_info`, as `_upgradeTo5` does.
  - Call it from `onCreate` and from `_onUpgrade` (`if (oldVersion < 7)`).
  - Then the model fields, and the backup list.
- [ ] **Step 4: Run** the same command. Expected: PASS. Then run the whole phone suite. Expected: all pass.
- [ ] **Step 5: Commit** `feat(db): v7 adds wallet groups, recurring income and fixed bills, quick spends`.

### Task 2: Wallet grouping

**Files:**
- Create: `mobile/lib/domain/wallets.dart`
- Test: `mobile/test/domain/wallets_test.dart`

**Interfaces:**
- Consumes: `Account.walletId` (Task 1).
- Produces:
  - `class Wallet { final String id; final String name; final String accountType; final List<AccountWithBalance> balances; AccountWithBalance? balanceIn(String currency); bool get isDual; /* balances.length > 1 */ List<String> get currencies; }`
  - `List<Wallet> groupWallets(List<AccountWithBalance> rows)`:
    - The group id is `walletId ?? account.id`.
    - Wallets are ordered by the first appearance in `rows`, which is already in `created_at` order.
    - Balances within a wallet are ordered USD, then ZWG, then the rest alphabetically.
    - `name` and `accountType` come from the first balance.
  - `int totalIn(List<AccountWithBalance> rows, String currency)`: the sum of `balanceCents` over the rows in `currency`.
  - `TariffType defaultTariff(String accountType, String currency)`:
    - `mobile_money` gives `ecocashUsd` for USD and `ecocashZig` for ZWG.
    - `bank` gives `imtt2Percent`.
    - Anything else gives `none`.

- [ ] **Step 1: Write the failing tests**
  - `rows_sharing_wallet_id_become_one_wallet`: rows e1 (USD, walletId 'e1') and e2 (ZWG, walletId 'e1') give one wallet with id 'e1', `isDual` true, and `currencies == ['USD','ZWG']`.
  - `row_without_wallet_id_stands_alone`.
  - `balances_order_usd_then_zig_then_others`: the input order ZAR, ZWG, USD comes out as USD, ZWG, ZAR.
  - `wallet_order_follows_first_row`.
  - `total_in_sums_one_currency`.
  - `default_tariff_by_type_and_currency`: covers all three types and both currencies.
- [ ] **Step 2: Run** `flutter test --no-pub test/domain/wallets_test.dart`. Expected: FAIL (file missing).
- [ ] **Step 3: Implement** the four functions above in `wallets.dart`.
- [ ] **Step 4: Run** the same command. Expected: PASS.
- [ ] **Step 5: Commit** `feat(domain): group balance rows into wallets`.

### Task 3: AccountRepository: create, edit and extend wallets

**Files:**
- Modify: `mobile/lib/data/account_repository.dart`
- Test: `mobile/test/data/repositories_test.dart`

**Interfaces:**
- Consumes: `defaultTariff` (Task 2).
- Produces:
  - `Future<List<Account>> createWallet({required String name, required String accountType, required Map<String, int> openingByCurrency, Map<String, TariffType>? tariffByCurrency, required DateTime now})`:
    - Creates one row per currency, in the order USD, then ZWG, then the rest.
    - Tariff: `tariffByCurrency?[c] ?? defaultTariff(type, c)`. Investment rows always get `none`.
    - When there is more than one row, `walletId` is the first row's id on every row. With one row, it is null.
    - `createdAt` is `now` plus `i` ms for row `i`.
  - `Future<void> setBalanceNow(String accountId, int targetCents)`: sets `opening += target − currentBalance`.
  - `Future<Account> addBalance(Account existing, {required String currency, int openingCents = 0, required DateTime now})`:
    - The new row gets `walletId = existing.walletId ?? existing.id`, the same name and type, `tariff = defaultTariff(type, currency)`, and `createdAt = now`.
    - If `existing.walletId` was null, the existing row is updated to that id.
  - `Future<void> renameWallet(String walletId, String name)`: updates rows `WHERE wallet_id = ? OR id = ?`.

- [ ] **Step 1: Write the failing tests**
  - `create_wallet_with_two_currencies_groups_them`: the EcoCash rows get USD 4000 and ZWG 35000, tariffs `ecocashUsd`/`ecocashZig`, the same walletId, and the USD row is first.
  - `create_wallet_with_one_currency_has_no_wallet_id`.
  - `set_balance_now_keeps_transactions`:
    - Opening 1000, an expense of 300 and an income of 200, so the balance is 900. Call `setBalanceNow` with 2500.
    - The balance becomes 2500, the opening becomes 2600, and both transactions are still there, unchanged.
  - `add_balance_to_old_wallet_groups_both`: a row created with walletId null, then `addBalance(ZWG)`, gives both rows `walletId == old.id`.
  - `rename_wallet_renames_every_balance`.
- [ ] **Step 2: Run** `flutter test --no-pub test/data/repositories_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** the four methods.
- [ ] **Step 4: Run** the same command. Expected: PASS.
- [ ] **Step 5: Commit** `feat(wallets): create, edit and extend wallets with two balances`.

### Task 4: BalancePicker, used for Spend, Income and Transfer

**Files:**
- Create: `mobile/lib/features/wallets/balance_picker.dart`
- Modify: `mobile/lib/features/log_spend/presentation/screens/log_spend_screen.dart` (the From row)
- Modify: `mobile/lib/features/wallets/money_movement_sheet.dart`
- Modify: `mobile/lib/features/rounds/round_screen.dart` (list only the balances in the round's currency)
- Test: `mobile/test/features/log_spend_test.dart`, `mobile/test/features/wallets_test.dart`

**Interfaces:**
- Consumes: `Wallet` and `groupWallets` (Task 2).
- Produces:
  - `class BalancePicker extends ConsumerWidget { const BalancePicker({super.key, required this.wallets, required this.selectedAccountId, required this.onPick, this.keyPrefix = 'bp', this.color}); final List<Wallet> wallets; final String? selectedAccountId; final ValueChanged<AccountWithBalance> onPick; ... }`
    - One `SelectPill` per wallet, keyed `'${keyPrefix}_wallet_${wallet.id}'`.
    - When the picked wallet `isDual`, a `ChoiceChips<String>` row shows "USD" and "ZiG", keyed `'${keyPrefix}_cur_<CODE>'`.
  - `AccountWithBalance rememberedBalance(Wallet w, SharedPreferences prefs)`: the balance in `prefs.getString('cur_${w.id}')`, else USD, else the first balance. Picking a currency writes that pref.
  - Transfer error copy: `'Transfers stay in one currency for now.'`

- [ ] **Step 1: Write the failing tests**
  - `dual_wallet_shows_currency_toggle_and_logs_to_zig_balance` (log_spend_test):
    - Seed EcoCash with USD and ZWG rows that share a walletId.
    - Open Spend. There is one EcoCash pill, and `bp_cur_ZWG` is visible. Tap it, enter 100, then save.
    - The transaction's `accountId` is the ZWG row, and the fee equals the `ecocash`/ZWG quote.
  - `remembers_last_currency_per_wallet`: after logging in ZiG, reopening Spend has ZiG already picked.
  - `single_currency_wallet_has_no_toggle`.
  - `transfer_between_currencies_is_refused` (wallets_test): pick From EcoCash USD and To EcoCash ZiG. Save is disabled, and the error text is shown.
- [ ] **Step 2: Run** `flutter test --no-pub test/features/log_spend_test.dart test/features/wallets_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** the picker, and swap it into the three screens. Existing pill keys that tests use (for example `from_<id>` and `to_<id>`) may change: update those tests.
- [ ] **Step 4: Run** the whole phone suite. Expected: PASS.
- [ ] **Step 5: Commit** `feat(wallets): pick a wallet, then USD or ZiG, when spending or moving money`.

### Task 5: Wallets screen, wallet History, Edit wallet, Add wallet

**Files:**
- Modify: `mobile/lib/features/wallets/wallets_screen.dart`
- Create: `mobile/lib/features/wallets/edit_wallet_sheet.dart`
- Modify: `mobile/lib/features/history/history_screen.dart`
- Test: `mobile/test/features/wallets_test.dart`, `mobile/test/features/history_test.dart`

**Interfaces:**
- Consumes: Tasks 2–3.
- Produces:
  - `HistoryScreen({String? walletId})` and `historyProvider(String? walletId)`: filter to every row in that wallet, as either `accountId` or `toAccountId`.
  - `EditWalletSheet({required Wallet wallet})`, with these keys:
    - `ew_name`
    - `ew_balance_<CODE>` for each balance
    - `ew_add_ZWG` or `ew_add_USD`, whichever is missing (only for non-investment wallets)
    - `ew_save`
  - It opens from History's app-bar action, `edit_wallet`, shown only when `walletId != null`.

- [ ] **Step 1: Write the failing tests**
  - `wallet_row_shows_both_balances`: EcoCash USD 4000 and ZWG 35000 show one row containing `$40.00` and `ZiG 350.00`.
  - `hero_shows_usd_and_zig_totals`:
    - `total_usd` shows the sum of the USD rows.
    - `total_zig` shows the sum of the ZWG rows.
    - `total_zig` is absent when there are no ZWG rows.
    - With a ZWG rate of 25, `total_all` shows "About $X in all at today's rate".
  - `usd_only_wallet_shows_no_zig_line`.
  - `edit_wallet_sets_balance_now`: type 75.00 into `ew_balance_USD` and save. The row's balance is 7500.
  - `edit_wallet_adds_zig_balance`: tap `ew_add_ZWG`, type 100, save. The wallet is now dual.
  - `add_wallet_holds_usd_and_zig`: choose `wholds_both`, fill `wallet_opening_USD` and `wallet_opening_ZWG`, and save. Two grouped rows exist with mobile-money default tariffs.
  - `wallet_history_lists_both_balances` (history_test).
- [ ] **Step 2: Run** `flutter test --no-pub test/features/wallets_test.dart test/features/history_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement:**
  - Hero:
    - Big `MoneyText` with key `total_usd`.
    - `Text` with key `total_zig`.
    - The caption, with key `total_all`: the existing "No rate yet…" logic, or the "About … in all" text.
    - `total_worth` stays as an alias on the caption's figure, so older tests break visibly rather than silently.
  - Rows come from `groupWallets`.
  - The Add wallet sheet gets "Holds" chips: `wholds_usd`, `wholds_zig`, `wholds_both` and `wholds_other`. `wholds_other` shows the old currency chips, minus USD and ZWG.
  - Investment wallets keep a single currency and the old chips.
  - Saving goes through `createWallet`.
- [ ] **Step 4: Run** the whole phone suite. Expected: PASS.
- [ ] **Step 5: Commit** `feat(wallets): one row per wallet with USD and ZiG, edit balances, add a ZiG side`.

### Task 6: Recurring income

**Files:**
- Modify: `mobile/lib/features/recurring/recurring.dart` (RecurringRunner)
- Modify: `mobile/lib/domain/recurring.dart`, adding `monthlyEquivalentCents`
- Create: `mobile/lib/features/recurring/income_rule_sheet.dart`
- Modify: `mobile/lib/features/recurring/recurring_screen.dart`
- Modify: wherever a `RecurringRun` is reported to the person (find the uses of `recurringRunnerProvider`)
- Test: `mobile/test/domain/recurring_test.dart`, `mobile/test/features/recurring_test.dart`

**Interfaces:**
- Consumes: `RecurringType` (Task 1) and `BalancePicker` (Task 4).
- Produces:
  - `int monthlyEquivalentCents(int amountCents, Repeat repeat)`, using the Global Constraints factors, rounded.
  - The runner logs `type == income` rules as `Txn(type: TxnType.income, accountId: rule.accountId, amountCents, feeCents: 0, category: null, note: rule.title)`.
  - Expense rules log as today, plus `fixed: rule.fixed`.
  - `IncomeRuleSheet()`, with these keys:
    - `ir_title`, which defaults to "Salary" when left empty
    - `ir_amount`
    - a BalancePicker with the prefix `ir`
    - `ir_rep_monthly` and `ir_rep_weekly`
    - `ir_day` (1–31) for monthly, or `ir_wd_<1..7>` for weekly
    - `ir_save`
  - Saving creates `RecurringRule(type: income, category: 'Income', note: title, startDay: tomorrow)`.
  - Recurring screen:
    - The "Income" and "Spending" section headers are shown only when the section has rules.
    - Actions: `rec_add_income`.
    - New empty-state copy: "Nothing repeats yet. Add your salary or a bill here, or tap Repeat when you log a spend."

- [ ] **Step 1: Write the failing tests**
  - `monthly_equivalent_factors`: 10000 weekly gives 43333, 100 daily gives 3042, 100 on weekdays gives 2175, and 500 monthly gives 500.
  - `income_rule_logs_income_into_its_balance_without_fee`: a monthly rule on day 10 runs on Nov 10. One income transaction is logged, with fee 0 and note "Salary", and the balance goes up by the amount.
  - `add_income_sheet_creates_rule_starting_tomorrow`: open Recurring, tap `rec_add_income`, enter 600 and day 29 with the clock on Dec 29, and save. The rule has startDay Dec 30, and no transaction is logged today.
  - `recurring_screen_groups_income_and_spending`.
- [ ] **Step 2: Run** `flutter test --no-pub test/domain/recurring_test.dart test/features/recurring_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** everything listed above.
- [ ] **Step 4: Run** the whole phone suite. Expected: PASS.
- [ ] **Step 5: Commit** `feat(recurring): salary and other regular income log themselves`.

### Task 7: Get started: money now, income, plan

**Files:**
- Modify: `mobile/lib/features/onboarding/onboarding_screen.dart`
- Test: `mobile/test/features/onboarding_test.dart`

**Interfaces:**
- Consumes: `createWallet`, `addBalance`, `monthlyEquivalentCents`, `RecurringRepository.create` and `ratesProvider`.
- Produces: pages `[money, income, plan, reminder, summary]`. Task 13 inserts the bills page at index 2. The first-spend page and its state are deleted.
  - **Money page:**
    - Drafts Cash (`cash`), EcoCash (`mobile_money`) and Bank (`bank`), all enabled by default.
    - Toggle keys `ob_wallet_cash`, `ob_wallet_ecocash` and `ob_wallet_bank`.
    - Field keys `ob_<slug>_USD` and `ob_<slug>_ZWG`.
    - On finish, an enabled draft always creates USD. It creates ZWG only when that field's text is not empty.
  - **Income page:**
    - `ob_add_income` adds an `_IncomeDraft { title='Salary', amountCents, currency='USD', repeat=monthly, monthDay=today.day, weekday=today.weekday, walletSlug=first enabled }`.
    - Keys for draft `i`:
      - `ob_inc_title_i`
      - `ob_inc_amount_i`
      - `ob_inc_cur_i_USD` and `ob_inc_cur_i_ZWG`
      - `ob_inc_rep_i_monthly` and `ob_inc_rep_i_weekly`
      - `ob_inc_day_i`
      - `ob_inc_wallet_i_<slug>`
      - `ob_inc_remove_i`
    - The page can be skipped.
  - **Plan page:**
    - Until the person types in it, the income field shows the sum of `monthlyEquivalentCents`, converted to USD.
    - A ZiG draft with no rate is left out of the sum, and `ob_no_zig_rate` shows "No ZiG rate yet, so ZiG income isn't included".
  - **Finish:**
    - Wallets are created first.
    - An income draft in ZWG going into a wallet with no ZWG row calls `addBalance`.
    - Income rules get `startDay = tomorrow`.
    - Then settings are saved.

- [ ] **Step 1: Write the failing tests** (rewrite the existing onboarding tests for the new order)
  - `money_now_creates_dual_ecocash_wallet`: EcoCash USD 40 and ZiG 350 give two rows sharing a walletId, with tariffs `ecocashUsd` and `ecocashZig`.
  - `usd_only_wallet_gets_no_zig_balance`: Cash USD 25 with the ZiG field empty gives one row.
  - `salary_rule_starts_tomorrow_and_prefills_plan`:
    - Salary 600 monthly on today's day shows `600.00` in the plan's income field.
    - After finish, one income rule exists with startDay tomorrow, and there are no income transactions.
  - `weekly_income_prefills_monthly_equivalent`: 100 weekly gives `433.33`.
  - `zig_income_without_rate_is_left_out_and_says_so`.
  - `onboarding_has_no_first_spend_step`.
- [ ] **Step 2: Run** `flutter test --no-pub test/features/onboarding_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** the pages and the finish steps above.
- [ ] **Step 4: Run** the whole phone suite. Expected: PASS. Other tests that walked through onboarding may need the new keys.
- [ ] **Step 5: Commit** `feat(onboarding): what you have now in USD and ZiG, and your regular income`.

---

## Part 2: categories, bill catalog, fixed bills, quick spends

### Task 8: Categories

**Files:**
- Modify: `mobile/lib/features/log_spend/presentation/screens/log_spend_screen.dart` (`expenseCategories`)
- Modify: `mobile/lib/core/ui/tokens.dart` (category colour and icon)
- Test: `mobile/test/core/tokens_test.dart`

**Interfaces:**
- Produces: `expenseCategories` in exactly this order:
  1. Food & Dining
  2. Groceries
  3. Transport
  4. Airtime & Data
  5. Bills & Utilities
  6. Rent
  7. School fees
  8. Family support
  9. Gifts & Birthdays
  10. Entertainment
  11. Shopping
  12. Health & Fitness
  13. Other

- [ ] **Step 1: Write the failing tests**
  - `every_category_has_its_own_icon`: for each category, the icon differs from the fallback that 'Other' uses, except for 'Other' itself.
  - `gifts_and_birthdays_is_a_category`.
- [ ] **Step 2: Run** `flutter test --no-pub test/core/tokens_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** the list and the token entries, choosing Iconsax icons that fit each category.
- [ ] **Step 4: Run** the whole phone suite. Expected: PASS.
- [ ] **Step 5: Commit** `feat: groceries, airtime and data, rent, school fees, family support, gifts and birthdays`.

### Task 9: Bill catalog, served and bundled

**Files:**
- Create: `backend/app/bills/__init__.py` (`load_catalog()`, cached, which reads `catalog.json` next to it)
- Create: `backend/app/bills/catalog.json`
- Create: `backend/app/api/v1/endpoints/bills.py`
- Modify: `backend/app/api/v1/router.py` (prefix `/bills`)
- Create: `mobile/assets/bills/catalog.json`, byte-identical to the server copy
- Modify: `mobile/pubspec.yaml` assets
- Create: `mobile/lib/core/bills/bill_catalog.dart`
- Modify: `mobile/lib/main.dart` (refresh next to the fee rules), `mobile/test/helpers/test_app.dart` (`FakeBillsApi` override)
- Test: `backend/tests/test_bills.py`, `mobile/test/core/bill_catalog_test.dart`

**Interfaces:**
- Produces:
  - `GET /api/v1/bills`: 200, returning the JSON, with `ETag: "<version>"` and `Cache-Control: public, max-age=3600`. It returns 304 when `If-None-Match` matches.
  - Dart:
    - `class BillPlan { id, name, int? priceCents }`
    - `class BillService { id, name, group, category, currency, source, List<BillPlan> plans }`
    - `class BillCatalog { int version; String checkedOn; List<BillService> services; factory BillCatalog.fromJson(Map<String,dynamic>) }`
    - `abstract class BillsApi { Future<TariffsResponse> fetch(String? etag); }`. This reuses the `TariffsResponse` shape. If it isn't public, add `BillsResponse` with the same fields.
    - `HttpBillsApi(baseUrl)`.
    - `BillCatalogNotifier(prefs, api, clock, bundled)`:
      - `refreshIfStale({bool force})` waits 24 h between fetches and keeps the higher `version`.
      - It stores `bills_json`, `bills_etag` and `bills_at`.
    - Providers: `billsApiProvider`, `bundledBillCatalogProvider` (loaded and overridden in `main()` the way `bundledFeeRulesProvider` is) and `billCatalogProvider`.
- Catalog content, version 1:
  - It holds exactly the services, plans, groups and categories listed in the spec's "The bill catalog" section.
  - Plan ids are snake_case, for example `spotify` / `family`.
  - Each service's `source` field is the page the price came from:
    - spotify.com/zw/premium
    - netflixindex.com/country/zimbabwe
    - dstv.com/en-zw/news/151904
    - starlink-prices.com/country/zw/usd
    - support.apple.com/en-us/108047
    - `null` where there's no price

- [ ] **Step 1: Write the failing tests**
  - Backend:
    - `test_bills_served_with_etag`
    - `test_bills_304_when_unchanged`
    - `test_spotify_plans_and_prices`: `[('student',169),('individual',329),('duo',449),('family',579)]`
    - `test_netflix_prices`: `[299,399,799,999]`
    - `test_every_service_has_a_plan_and_a_known_category`, checked against the Task 8 list, copied into the test
  - Phone:
    - `bundled_catalog_matches_server_copy`: read `../backend/app/bills/catalog.json` from `mobile/` and compare it to `assets/bills/catalog.json`.
    - `keeps_newer_server_catalog`
    - `ignores_older_server_catalog`
    - `offline_keeps_cached_catalog`
- [ ] **Step 2: Run** `python -m unittest backend.tests.test_bills` and `cd mobile && flutter test --no-pub test/core/bill_catalog_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** the endpoint by mirroring `tariffs.py`, and the notifier by mirroring `FeeRulesNotifier`.
- [ ] **Step 4: Run** both full suites. Expected: PASS.
- [ ] **Step 5: Commit** `feat(bills): priced bill catalog with plans, bundled and refreshed from /api/v1/bills`.

### Task 10: Fixed bills stay out of the day, and the plan keeps count

**Files:**
- Modify: `mobile/lib/data/transaction_repository.dart`
- Create: `mobile/lib/features/recurring/recurring_actions.dart`
- Modify: `mobile/lib/features/recurring/recurring_screen.dart`, so pause and delete go through the actions
- Test: `mobile/test/data/repositories_test.dart`, `mobile/test/features/recurring_test.dart`

**Interfaces:**
- Consumes: `RecurringRule.fixed` and `.planCents`, `monthlyEquivalentCents`, `settingsProvider` and `ratesProvider`.
- Produces:
  - `_spendFilter` adds `AND t.fixed = 0`. `expenseByCategory` uses a filter without that clause, so reports still count bills.
  - `int? planCentsFor(RecurringRule r, Rates rates)`: `monthlyEquivalentCents` converted to USD, or null when there's no rate.
  - `class RecurringActions` (`recurringActionsProvider`). Its methods:
    - `Future<int?> addRule(RecurringRule r)`:
      - When `r.fixed`, it computes planCents (null becomes 0), saves it on the rule, and adds it to `settings.fixedExpensesCents`.
      - It returns the planCents added, or null when there was no rate.
    - `Future<void> deleteRule(RecurringRule r)`
    - `Future<void> setPaused(RecurringRule r, bool paused)`: a no-op when it is already in that state.
    - `Future<void> updateAmount(RecurringRule r, int amountCents)`
    - Every subtraction is floored at 0. Every method bumps `dataVersionProvider`.

- [ ] **Step 1: Write the failing tests**
  - `fixed_bill_spend_does_not_count_against_the_day`: a fixed expense of 579 and a normal one of 100 give `expenseSpentOn == 100`, and `expenseByCategory` includes both.
  - `adding_a_fixed_bill_adds_its_monthly_cost_to_the_plan`: fixed 0 plus Spotify Family 579 monthly gives fixed 579, and the rule has planCents 579.
  - `zig_bill_converts_at_todays_rate`: ZWG 25000 monthly at a rate of 25 gives planCents 1000.
  - `zig_bill_without_rate_adds_nothing_and_says_so`: `addRule` returns null, fixed is unchanged, and the toast shown on the add screen reads "No ZiG rate yet; add it to your fixed bills in Plan".
  - `deleting_and_pausing_take_it_back_off_never_below_zero`
  - `pausing_twice_takes_it_off_once`
  - `runner_marks_bill_spends_fixed`
- [ ] **Step 2: Run** `flutter test --no-pub test/data/repositories_test.dart test/features/recurring_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** the filters, `planCentsFor` and the actions class.
- [ ] **Step 4: Run** the whole phone suite. Expected: PASS.
- [ ] **Step 5: Commit** `feat(bills): bills logged by a rule are fixed, and the plan keeps their monthly cost`.

### Task 11: Add a bill: service, then plan, then details

**Files:**
- Create: `mobile/lib/features/recurring/add_bill_screen.dart`
- Modify: `mobile/lib/features/recurring/recurring_screen.dart` (action `rec_add_bill`)
- Test: `mobile/test/features/recurring_test.dart`

**Interfaces:**
- Consumes: `billCatalogProvider` (Task 9), `RecurringActions.addRule` (Task 10) and `BalancePicker` (Task 4).
- Produces:
  - `class BillChoice { name, category, amountCents, currency, monthDay }`.
  - `AddBillScreen({bool pickOnly = false})`:
    - Services are grouped by `group`, with keys `bill_svc_<id>`. "Something else" has the key `bill_custom`.
    - Plan chips have keys `bill_plan_<planId>`. Each shows its price, or "Type your price" when there is none.
    - Caption, key `bill_checked`: "Prices checked 29 Dec 2026".
    - `bill_amount` is filled in from the plan, and the currency comes from the service.
    - The custom path adds `bill_name` and category chips.
    - `bill_day` defaults to today's day.
    - The BalancePicker uses the prefix `bill` and is hidden when `pickOnly`.
    - `bill_save` is enabled only when the amount is above 0.
  - Saving when `pickOnly` is false:
    - It calls `addRule(RecurringRule(type: expense, fixed: true, category, note: '<Service> <Plan>' or the custom name, repeat: monthly, monthDay, startDay: tomorrow, accountId))`.
    - The toast reads "Added $5.79 a month to your fixed bills", or the no-rate text from Task 10.
  - When `pickOnly` is true: it pops with a `BillChoice`.

- [ ] **Step 1: Write the failing tests**
  - `add_bill_picks_spotify_family_and_saves_fixed_rule`: the rule has note "Spotify Family", amount 579, `fixed`, category Entertainment and startDay tomorrow, and the plan's fixed bills went up by 579.
  - `plan_without_price_needs_typed_amount`: ChatGPT Plus leaves save disabled until 23.00 is typed.
  - `custom_bill_takes_name_amount_category`
  - `shows_when_prices_were_checked`
- [ ] **Step 2: Run** `flutter test --no-pub test/features/recurring_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** the screen.
- [ ] **Step 4: Run** the whole phone suite. Expected: PASS.
- [ ] **Step 5: Commit** `feat(bills): add a bill by picking the service and your plan`.

### Task 12: Quick spends

**Files:**
- Create: `mobile/lib/data/quick_spend_repository.dart`
- Create: `mobile/lib/features/quick_spends/quick_spends_row.dart` and `mobile/lib/features/quick_spends/quick_spend_sheet.dart`
- Modify: `mobile/lib/features/dashboard/presentation/screens/today_dashboard_screen.dart` (under `_quickActions`)
- Modify: `log_spend_screen.dart` (the row above the keypad, plus a `LogSpendScreen({QuickSpend? prefill})` that sets the amount, category and balance)
- Modify: `mobile/lib/core/ui/kit.dart`, only if `showToast` has no action: add `{String? actionLabel, VoidCallback? onAction}`
- Test: `mobile/test/features/dashboard_test.dart`, `mobile/test/data/repositories_test.dart`

**Interfaces:**
- Consumes: `QuickSpend` (Task 1) and `BalancePicker` (Task 4).
- Produces:
  - `QuickSpendRepository` has `list()` (ordered by position), `create`, `update` and `delete`.
  - `quickSpendRepositoryProvider` and `quickSpendsProvider` (which watches `dataVersionProvider`).
  - `QuickSpendsRow()`:
    - Chips `qs_<id>` show "<label> <money>", followed by `qs_add`.
    - A tap calls `logQuickSpend`. A long press opens `QuickSpendSheet(existing)`.
  - `Future<void> logQuickSpend(BuildContext, WidgetRef, QuickSpend q)`:
    - If the balance row is missing, it opens the editor.
    - If the amount is at least `emergencyPauseThresholdCents` and the category isn't 'Bills & Utilities', it pushes `LogSpendScreen(prefill: q)`.
    - Otherwise it adds an expense now, with the fee from `quoteFee(..., kindsFor(provider).first, currency)`, and shows the toast "Logged Kombi $1.00" with the action "Undo", key `qs_undo`, which deletes it.
    - On the Spend screen, a tap logs and then pops.
  - `QuickSpendSheet` keys:
    - `qse_label` and `qse_amount`
    - category chips
    - a BalancePicker with the prefix `qse`
    - `qse_save`, and `qse_delete` when editing

- [ ] **Step 1: Write the failing tests**
  - `tapping_kombi_logs_it_now_and_undo_removes_it`
  - `big_quick_spend_opens_spend_screen_instead`
  - `quick_spend_with_missing_wallet_opens_editor`
  - `add_quick_spend_from_plus_chip`
  - `quick_spends_keep_their_order`, in the repo
- [ ] **Step 2: Run** `flutter test --no-pub test/features/dashboard_test.dart test/data/repositories_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** the repository, the row, the sheet and the two screen hooks.
- [ ] **Step 4: Run** the whole phone suite. Expected: PASS.
- [ ] **Step 5: Commit** `feat: quick spends, one tap to log Kombi, lunch, airtime`.

### Task 13: Get started: bills and everyday spends

**Files:**
- Modify: `mobile/lib/features/onboarding/onboarding_screen.dart`
- Test: `mobile/test/features/onboarding_test.dart`

**Interfaces:**
- Consumes: `AddBillScreen(pickOnly: true)` and `BillChoice` (Task 11), `planCentsFor` (Task 10), `QuickSpendRepository` (Task 12) and `RecurringRepository.create`.
- Produces: the page at index 2, titled "Your bills and everyday spends".
  - Bills:
    - `ob_add_bill` opens `AddBillScreen(pickOnly: true)`.
    - The chosen bills are listed, with `ob_bill_remove_<i>`.
  - Everyday spends:
    - Four suggestions, each off by default: Kombi 1.00 Transport, Lunch 3.00 Food & Dining, Airtime 1.00 Airtime & Data, and Bread 1.00 Groceries.
    - Keys: toggle `ob_qs_<i>` and amount `ob_qs_amount_<i>`.
  - Plan page: until the person types in it, the fixed-bills field shows the sum of the bills' `planCentsFor`.
  - Finish:
    - A bill goes to the first enabled wallet's balance in the bill's currency. `addBalance` runs if that currency is missing.
    - Bill rules are created with `fixed: true`, `planCents` and `startDay = tomorrow`, through the repository directly, not through `RecurringActions`. The plan field already includes them.
    - Quick spends go to the first enabled wallet's USD balance, numbered in order.

- [ ] **Step 1: Write the failing tests**
  - `bills_step_prefills_fixed_bills_and_creates_fixed_rules`:
    - Netflix Standard shows a plan fixed field of `7.99`.
    - After finish there is one rule, with fixed=1 and planCents 799, and `fixedExpensesCents == 799`, not counted twice.
  - `everyday_spends_become_quick_spends`: turning on Kombi and Lunch (3.50) gives two quick spends in order, with the amounts 100 and 350.
  - `bills_step_can_be_skipped`
- [ ] **Step 2: Run** `flutter test --no-pub test/features/onboarding_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** the page and the finish steps above.
- [ ] **Step 4: Run** the whole phone suite. Expected: PASS.
- [ ] **Step 5: Commit** `feat(onboarding): pick your bills and everyday spends`.

### Task 14: Version and full verification

**Files:**
- Modify: `mobile/pubspec.yaml` (`version: 1.0.0+2`)

- [ ] **Step 1:** Set the version. Run `cd mobile && flutter test --no-pub -j 1` and `python -m unittest discover -s backend/tests`. Expected: everything passes.
- [ ] **Step 2: Commit** `chore: version 1.0.0+2`.
- [ ] **Step 3:** Stop and ask the owner before deploying the backend (the new `/api/v1/bills`) and building the release bundle. The Play upload is theirs.
