# Phase 1: Server clean-up and fee engine v2 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fees computed by payment kind (send, merchant, cash out, transfer, swipe…) from a versioned rule table that the server serves and the phone caches, identical on both.

**Architecture:** One JSON rule table and one JSON list of golden cases live in `backend/app/fees/`; byte-identical copies live in the Flutter app (`assets/fees/`, `test/fixtures/`), and a Python test fails if they drift. Python `quote()` and Dart `FeeEngine.quote()` implement the same algorithm and both run the golden cases. The phone keeps fee-by-tariff wallets but maps each tariff to a provider, and each spend records a kind.

**Tech Stack:** FastAPI + SQLAlchemy (server, `unittest`), Flutter + Riverpod + sqflite (phone).

**Spec:** `docs/superpowers/specs/2026-12-26-dura-server-engine-design.md` (sections 1 and 7).

## Global Constraints
- Money is integer cents everywhere; percentages are basis points; rounding is half-up: `(amount * bp + 5000) // 10000`.
- A stored transaction's fee never changes when rules change; it is recomputed only when the person edits amount, wallet or kind.
- Unknown provider/kind → fee 0, tax 0, `rule_found = false`, shown as "Fee unknown".
- Over a provider limit warns, never blocks.
- Phone works offline: bundled rule table, server copy cached in prefs.
- User-facing name "Dura"; internal ids stay `dalafin`.
- Commit trailer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Rule table (exact seed, `tariffs.json`)
```json
{
  "version": 2026122701,
  "as_of": "2026-12-27",
  "source": "EcoCash published tariffs as reported by Techzim, iBZim, Zimpricecheck (Dec 2026)",
  "rules": [
    {"provider": "ecocash", "kind": "send",     "currency": "USD", "fee": {"percent_bp": 130}, "tax": {"imtt_bp": 200, "exempt_below_cents": 500}, "limit_cents": 50000},
    {"provider": "ecocash", "kind": "cash_out", "currency": "USD", "fee": {"percent_bp": 170}, "limit_cents": 50000},
    {"provider": "ecocash", "kind": "merchant", "currency": "USD", "fee": {"percent_bp": 200}, "tax": {"imtt_bp": 200, "exempt_below_cents": 500}, "limit_cents": 100000},
    {"provider": "ecocash", "kind": "bill",     "currency": "USD", "fee": {"percent_bp": 200}, "tax": {"imtt_bp": 200, "exempt_below_cents": 500}, "limit_cents": 100000},
    {"provider": "ecocash", "kind": "send",     "currency": "ZWG", "fee": {"percent_bp": 250}, "tax": {"imtt_bp": 200}},
    {"provider": "ecocash", "kind": "cash_out", "currency": "ZWG", "fee": {"percent_bp": 250}},
    {"provider": "ecocash", "kind": "merchant", "currency": "ZWG", "fee": {"percent_bp": 250}, "tax": {"imtt_bp": 200}},
    {"provider": "ecocash", "kind": "bill",     "currency": "ZWG", "fee": {"percent_bp": 250}, "tax": {"imtt_bp": 200}},
    {"provider": "bank", "kind": "transfer", "currency": "*", "fee": {}, "tax": {"imtt_bp": 200, "exempt_below_cents": 500}},
    {"provider": "bank", "kind": "swipe",    "currency": "*", "fee": {}, "tax": {"imtt_bp": 200, "exempt_below_cents": 500}},
    {"provider": "cash", "kind": "cash",     "currency": "*", "fee": {}}
  ]
}
```
Fee object keys (all optional): `tiers` (list of `[upper_cents_inclusive, fee_cents]`), `percent_bp`, `flat_cents`, `min_cents`, `max_cents`. Tax keys: `imtt_bp`, `exempt_below_cents`, `cap_cents`. `currency: "*"` matches any; an exact currency match wins over `*`.

## Algorithm (both languages)
```
quote(amount, provider, kind, currency, rules):
  if amount <= 0: all zero, rule_found = true
  rule = exact (provider, kind, currency) else (provider, kind, "*") else none
  none -> fee 0, tax 0, rule_found false
  fee: if tiers and amount <= some bound -> that tier's fee (first bound >= amount)
       else round(amount * percent_bp) + flat_cents   (missing keys = 0)
       clamp to [min_cents, max_cents] when present
  tax: imtt_bp present and amount >= exempt_below_cents (default 0)
       -> round(amount * imtt_bp), then min(tax, cap_cents) when present
  total = amount + fee + tax; over_limit = limit_cents present and amount > limit_cents
```

## Golden cases (exact seed, `fee_cases.json`)
| amount | provider | kind | cur | fee | tax | total | over_limit | rule_found |
|---|---|---|---|---|---|---|---|---|
| 1000 | ecocash | send | USD | 13 | 20 | 1033 | false | true |
| 499 | ecocash | send | USD | 6 | 0 | 505 | false | true |
| 500 | ecocash | send | USD | 7 | 10 | 517 | false | true |
| 2000 | ecocash | cash_out | USD | 34 | 0 | 2034 | false | true |
| 1000 | ecocash | merchant | USD | 20 | 20 | 1040 | false | true |
| 60000 | ecocash | send | USD | 780 | 1200 | 61980 | true | true |
| 10000 | ecocash | send | ZWG | 250 | 200 | 10450 | false | true |
| 10000 | bank | transfer | USD | 0 | 200 | 10200 | false | true |
| 300 | bank | swipe | USD | 0 | 0 | 300 | false | true |
| 1000 | cash | cash | USD | 0 | 0 | 1000 | false | true |
| 1000 | onemoney | send | USD | 0 | 0 | 1000 | false | false |
| 0 | ecocash | send | USD | 0 | 0 | 0 | false | true |
Plus three cases against an inline test table (tests only): tiers `[[200,5],[500,12]]` + `percent_bp 200` at 500 → 12, at 501 → 10; `min_cents 50` on percent 100bp at 1000 → 50; tax `cap_cents 100` at 10000 with 200bp → 100.

## Phone mapping
- Wallet tariff → provider: `none` → `cash`, `ecocashUsd` / `ecocashZig` → `ecocash`, `imtt2Percent` → `bank`. Currency comes from the wallet.
- Kinds offered per provider, first = default: `ecocash`: merchant, send, bill, cash_out; `bank`: swipe, transfer; `cash`: cash.
- Labels: merchant "Pay merchant", send "Send money", bill "Pay bill", cash_out "Cash out", swipe "Card swipe", transfer "Bank transfer", cash "Cash".
- Last kind per wallet in prefs `kind_<accountId>`.
- Wallet transfers (money movement sheet) use `send` for ecocash, `transfer` for bank, `cash` for cash.
- Recurring rules and the tour's first spend use the wallet's default kind.

## Review Focus
1. Editing an old spend without touching amount, wallet or kind keeps its stored fee even if the rules changed (Task 5 test `edit_keeps_frozen_fee`).
2. A malformed or older-version server table never replaces a good cached one (Task 4 test `ignores_bad_or_older_tables`).
3. Restoring a backup made before `kind` existed still works and those spends show their stored fee (Task 3 test `restores_backup_without_kind`).
4. ZiG wallet spend uses the ZWG rule, not USD (golden case 7, both languages).
5. Amount over the EcoCash limit still saves, with the warning shown (Task 5 test `over_limit_warns_but_saves`).

---

### Task 1: Server clean-up

**Files:**
- Delete: `backend/main.py`, `backend/routes/`, `backend/services/`, `backend/models/`, `backend/utils/`, `backend/config.py`, `backend/database.py`, `backend/schemas.py`, `backend/seed.py`, `backend/tests/test_tariff_engine.py`
- Modify: `backend/docker-compose.yml` (add `restart: unless-stopped` to `db` and `api`)

- [ ] **Step 1:** `grep -rn "from \(models\|routes\|services\|utils\|database\|config\|schemas\)\b" backend/app backend/alembic backend/tests` returns nothing except the test file being deleted.
- [ ] **Step 2:** Delete the files above; add the restart policies.
- [ ] **Step 3:** Run `python -m unittest discover -s tests` in `backend/`. Expected: OK (the 19 auth/sync tests minus the 0 tariff tests in that file count — all remaining pass).
- [ ] **Step 4:** Commit `chore(api): remove the old unused server; restart containers after reboot`.

### Task 2: Server fee engine and `/tariffs`

**Files:**
- Create: `backend/app/fees/__init__.py`, `backend/app/fees/engine.py`, `backend/app/fees/tariffs.json`, `backend/app/fees/fee_cases.json`, `backend/app/api/v1/endpoints/tariffs.py`
- Modify: `backend/app/api/v1/router.py`
- Test: `backend/tests/test_fee_engine.py`

**Interfaces:**
- Produces: `load_rules() -> dict` (reads `tariffs.json`, cached); `quote(amount_cents: int, provider: str, kind: str, currency: str, rules: dict | None = None) -> dict` with keys `fee_cents, tax_cents, total_cents, over_limit, rule_found`. `GET /api/v1/tariffs` (no auth) returns the table with `ETag: "<version>"`, `304` when `If-None-Match` matches, `Cache-Control: public, max-age=3600`.

- [ ] **Step 1: Write failing tests** in `test_fee_engine.py`:
  - `test_golden_cases`: every row of `fee_cases.json` equals `quote(...)`.
  - `test_tiers_min_and_cap`: the three inline-table cases above.
  - `test_exact_currency_beats_wildcard`: a table with `bank/transfer/*` 0bp tax and `bank/transfer/ZWG` 300bp tax → ZWG 10000 tax 300, USD 10000 tax 0.
  - `test_tariffs_endpoint_etag`: TestClient GET → 200, body `version == 2026122701`, header `etag == '"2026122701"'`; GET with `If-None-Match: "2026122701"` → 304.
  - `test_phone_copies_match`: if `../mobile/assets/fees/tariffs.json` and `../mobile/test/fixtures/fee_cases.json` exist, their bytes equal the server files; else `skipTest`.
- [ ] **Step 2:** Run `python -m unittest tests.test_fee_engine -v`. Expected: ImportError / FAIL.
- [ ] **Step 3:** Write `tariffs.json` and `fee_cases.json` exactly as above (cases as a JSON list of objects with the table's column names: `amount_cents, provider, kind, currency, fee_cents, tax_cents, total_cents, over_limit, rule_found`); implement `engine.py` per the Algorithm; add the endpoint and register it under prefix `/tariffs` tag `tariffs`.
- [ ] **Step 4:** Run the file. Expected: all pass except `test_phone_copies_match` skipped.
- [ ] **Step 5:** Commit `feat(api): fee engine v2 with a versioned rule table at /tariffs`.

### Task 3: Phone fee engine, rule loading and data model

**Files:**
- Create: `mobile/lib/core/fees/fee_engine.dart`, `mobile/assets/fees/tariffs.json` (copy), `mobile/test/fixtures/fee_cases.json` (copy), `mobile/test/core/fee_engine_test.dart`
- Modify: `mobile/pubspec.yaml` (asset `assets/fees/tariffs.json`), `mobile/lib/domain/models.dart` (`Txn.kind`), `mobile/lib/core/storage/app_database.dart` (v5: `ALTER TABLE transactions ADD COLUMN kind TEXT`), `mobile/test/data/app_database_test.dart`, `mobile/test/data/backup_service_test.dart`
- Delete: `mobile/lib/core/utils/tariff_calculator.dart`'s calculator class and `mobile/test/core/tariff_calculator_test.dart` (keep `TariffType` enum, moved into `fee_engine.dart` or left in place and re-exported)

**Interfaces:**
- Produces:
  - `class FeeRules { final int version; final String asOf; final String source; factory FeeRules.fromJson(Map<String, dynamic>); }` (throws `FormatException` on bad shape)
  - `class FeeQuote { final int feeCents, taxCents, totalCents; final bool overLimit, ruleFound; }`
  - `FeeQuote quoteFee(FeeRules rules, int amountCents, String provider, String kind, String currency)`
  - `String providerFor(TariffType t)`; `List<String> kindsFor(String provider)`; `String kindLabel(String kind)`
  - `Txn.kind` (`String?`), persisted as column `kind`.

- [ ] **Step 1: Write failing tests** in `fee_engine_test.dart`: `golden_cases_match_server` (load both fixture files from disk with `File`), `tiers_min_and_cap` (same three inline cases), `provider_mapping_and_kinds` (`providerFor(TariffType.imtt2Percent) == 'bank'`, `kindsFor('ecocash').first == 'merchant'`, `kindsFor('nope')` == `['cash']`), `bad_json_throws` (`FeeRules.fromJson({'rules': 3})` throws `FormatException`). In `app_database_test.dart`: `upgrades_v4_to_v5_adds_kind`. In `backup_service_test.dart`: `restores_backup_without_kind`.
- [ ] **Step 2:** Run `flutter test -j 1 test/core/fee_engine_test.dart`. Expected: compile failure.
- [ ] **Step 3:** Copy the two JSON files byte-for-byte; implement per the Algorithm and Phone mapping; add DB v5 and `kind` to `Txn` (`toMap`/`fromMap`/`copyWith`, missing key → null).
- [ ] **Step 4:** Run the three test files; also `python -m unittest tests.test_fee_engine` in `backend/` now runs `test_phone_copies_match` (not skipped) and passes.
- [ ] **Step 5:** Commit `feat(app): fee engine v2 on the phone, matching the server case for case`.

### Task 4: Rules provider (bundled + cached server copy)

**Files:**
- Create: `mobile/lib/core/fees/fee_rules_provider.dart`
- Modify: `mobile/lib/main.dart` (refresh in the post-frame callback next to rates), `mobile/test/helpers/test_app.dart` (`FakeTariffsApi tariffs` + override)
- Test: `mobile/test/core/fee_rules_test.dart`

**Interfaces:**
- Produces: `abstract class TariffsApi { Future<(int status, String? etag, Map<String, dynamic>? body)> fetch(String? etag); }`, `HttpTariffsApi` (GET `$apiBase/api/v1/tariffs`, `If-None-Match`), `tariffsApiProvider`; `class FeeRulesNotifier extends StateNotifier<FeeRules>` with `Future<void> init()` (bundled asset, then prefs `fee_rules_json` if its version is higher) and `Future<bool> refreshIfStale({bool force = false})` (once per 24 h via prefs `fee_rules_at`; stores `fee_rules_etag`); `feeRulesProvider`. Bundled table loaded at startup in `main()` and passed as the initial state (`feeRulesInitialProvider` override), so tests can override it with the fixture table.

- [ ] **Step 1: Write failing tests:** `uses_bundled_table_offline` (api offline → state version 2026122701), `takes_newer_server_table` (api returns version 2026122801 → state and prefs updated, etag stored), `ignores_bad_or_older_tables` (body `{"rules": 3}` and body with version 2026010101 → state unchanged), `304_keeps_cached` (status 304 → unchanged, `fee_rules_at` updated), `refreshes_once_a_day` (two calls → one fetch).
- [ ] **Step 2:** Run. Expected: compile failure.
- [ ] **Step 3:** Implement; harness override uses the fixture table and a fake api.
- [ ] **Step 4:** Run `test/core/fee_rules_test.dart`. Expected: pass.
- [ ] **Step 5:** Commit `feat(app): fee rules refresh daily from the server, bundled copy offline`.

### Task 5: Log spend by kind, breakdown, fee edit; other callers

**Files:**
- Modify: `mobile/lib/features/log_spend/presentation/screens/log_spend_screen.dart`, `mobile/lib/features/wallets/money_movement_sheet.dart`, `mobile/lib/features/recurring/recurring.dart`, `mobile/lib/features/onboarding/onboarding_screen.dart`, `mobile/lib/features/wallets/wallets_screen.dart` (labels: "EcoCash", "Bank card / transfer", "Cash, no fees"), tests that used `TariffCalculator` (`log_spend_test`, `recurring_test`, `wallets_test`, `small_screen_test`, `test_db.dart`)
- Test: `mobile/test/features/log_spend_test.dart`

**Interfaces:**
- Consumes: `quoteFee`, `providerFor`, `kindsFor`, `kindLabel`, `feeRulesProvider`, `Txn.kind`.

UI: under "From", a row of `SelectPill`s for `kindsFor(provider)` with keys `kind_<kind>`; the amount area shows `fee_breakdown` text: `"<Provider> <x.x>% $a + IMTT $b"` (omit zero parts; "No fees" when both zero; "Fee unknown" when `!ruleFound`); `over_limit` chip "Over EcoCash's $500 limit" (limit from the rule) when `overLimit`; tapping the breakdown opens a FormSheet `fee_edit` (field `fee_field`, save `fee_save`) whose value overrides fee+tax for this spend (stored as `fee_cents`, tax folded in).

- [ ] **Step 1: Write failing tests** in `log_spend_test.dart`: `ecocash_merchant_default_and_breakdown` ($10 from an EcoCash USD wallet → `kind_merchant` selected, breakdown "EcoCash 2.0% $0.20 + IMTT $0.20", saved txn `fee_cents == 40`, `kind == 'merchant'`), `switching_to_send_recomputes` (tap `kind_send` → fee 33 saved), `kind_remembered_per_wallet` (second open preselects `kind_send`), `over_limit_warns_but_saves` ($600 send → `over_limit` shown, save works), `manual_fee_override` (fee_edit 0.50 → saved fee 50), `edit_keeps_frozen_fee` (existing txn fee 99, kind merchant, rules say 40; open edit, change note only, save → fee still 99), `zig_wallet_uses_zwg_rule` (ZiG 100.00 send → fee 450).
- [ ] **Step 2:** Run. Expected: fails.
- [ ] **Step 3:** Implement; replace every `TariffCalculator.calculate` call with `quoteFee(...)` using the mapping (recurring and tour use `kindsFor(provider).first`; transfers use the Phone mapping); store `kind` on new txns.
- [ ] **Step 4:** Run `log_spend_test`, `recurring_test`, `wallets_test`, `onboarding_test`, `small_screen_test`. Expected: pass (update their expected fee numbers to the new rules where they asserted old tier fees, computing each with the Algorithm).
- [ ] **Step 5:** Commit `feat(app): log spends by how you paid, with a fee breakdown and fee edit`.

### Task 6: Verify end to end and ship

- [ ] **Step 1:** Backend: `python -m unittest discover -s tests` → OK; `docker compose up -d --build` → `curl -s -o /dev/null -w "%{http_code}" localhost:8000/api/v1/tariffs` → `200`.
- [ ] **Step 2:** Phone: `dart analyze lib test` → no issues; full suite in background chunks → all pass.
- [ ] **Step 3:** Push `feat/v1-local-first`; build the debug APK with `--dart-define=DALAFIN_API=http://192.168.1.224:8000`; install if the phone is connected.
