# Phase 3: Add-ons (rounds, ZSE/VFEX portfolio) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Optional add-ons for rotating savings rounds and a ZSE/VFEX share portfolio whose prices the server reads daily from EFE Securities' public price sheet.

**Architecture:** The server reads `https://www.efesecurities.com/pricesheet` at most every 6 hours (on request), stores each counter's close per board date, and serves the latest board and per-counter history to signed-in phones. The phone keeps holdings, rounds and typed prices locally (offline), caches the latest board, and computes values and gains itself.

**Tech Stack:** FastAPI, SQLAlchemy, Alembic, httpx, stdlib `html.parser` (no new packages); Flutter, Riverpod, sqflite.

**Spec:** `docs/superpowers/specs/2026-12-26-dura-server-engine-design.md` (sections 4, 6b, 6c).

## Global Constraints
- Money in integer minor units. ZSE prices are ZiG cents (currency `ZWG`), VFEX prices are USD cents.
- Prices always show their board date ("Close 24 Dec"); older than 3 weekdays = stale.
- A typed price for a counter wins over the fetched one when its date is the same or newer.
- Read EFE at most once per 6 hours, User-Agent `DuraPriceReader/1.0`, 20 s timeout; on failure keep the last good board.
- No buy/sell advice anywhere in copy.
- Add-ons off by default; turning one off hides it and keeps its data.
- Round contributions and payouts (kind `round`) are not daily spending or budget income.
- New backup tables are optional on restore (older backups have none).
- Commit trailer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus
1. EFE page shape changes or a row has blank cells → those rows are skipped, the rest still parse; zero rows parsed = failure, last good board kept (Task 1 `blank_rows_skipped`, `empty_page_is_a_failure`).
2. Selling more shares than held → blocked with a message (Task 2 `sell_more_than_held_rejected`).
3. Round with keep-going off ends after everyone has received; on, cycle 2 repeats the order (Task 2 `round_schedule_stops_or_repeats`).
4. A counter with no fetched price and no typed price → valued at cost, marked "No price yet" (Task 2 `no_price_values_at_cost`).
5. Restoring a backup made before these tables existed (Task 3 `restores_backup_without_addon_tables`).

---

### Task 1: Server prices (parser, storage, endpoints)

**Files:** Create `backend/app/prices/__init__.py`, `backend/app/prices/efe.py`, `backend/app/prices/service.py`, `backend/app/models/share_price.py`, `backend/app/api/v1/endpoints/prices.py`, `backend/alembic/versions/b7d2e4f1a9c3_add_share_prices.py`; modify `backend/app/api/v1/router.py`, `backend/app/models/__init__.py` (if it registers models), `backend/app/api/v1/endpoints/auth.py` not needed. Test `backend/tests/test_prices.py` with fixture `tests/fixtures/efe_pricesheet.html`.

**Interfaces:**
- `parse_pricesheet(html: str) -> tuple[list[dict], dict[str, date]]` — rows `{exchange: 'ZSE'|'VFEX', symbol, name, close_cents, change_cents, change_bp}`; exchange from the company link path (`/companies/zse/`, `/companies/vfex/`; `finsec` skipped); symbol upper-cased without suffix (`DLTA.zw` → `DLTA`); prices like `3,269.95` → `326995`; `+2.00%` → `200`; rows with a blank price skipped. Board dates from "<Exchange> Market Summary … Aggregates for Closing Board (24 Dec 2026)".
- Models: `SharePrice(exchange, symbol, board_date, name, close_cents, change_cents, change_bp)` PK (exchange, symbol, board_date); `PriceFetch(id, at, ok, rows, error)`.
- `refresh_if_stale(db, now, fetch=http_fetch) -> bool` — no fetch if the newest `PriceFetch.at` is under 6 h old; else fetch, parse, upsert, record the attempt; zero rows = failure.
- `GET /api/v1/prices/latest` (auth) → `{"fetched_at", "boards": {"ZSE": "2026-12-24", "VFEX": "2026-12-24"}, "prices": [{exchange, symbol, name, close_cents, change_cents, change_bp, board_date}]}` — calls `refresh_if_stale` first, then returns each counter's newest row. `GET /api/v1/prices/history?exchange=ZSE&symbol=DLTA&days=365` (auth) → `[{board_date, close_cents}]` oldest first.

- [ ] Tests first: `parses_zse_and_vfex_rows` (DLTA 326995 / -58 / -2 bp, CBZ 480000, SEED from `.ZW` is ZSE 42500, CMC VFEX 2419 / -38 / -153, AXIA 17; no FINSEC row), `board_dates` (ZSE and VFEX 2026-12-24), `blank_rows_skipped` (AFDS absent), `empty_page_is_a_failure` (refresh with `fetch` returning `"<html></html>"` → False, a failed PriceFetch row, old prices kept), `refresh_at_most_every_six_hours` (two calls 1 h apart → one fetch), `latest_and_history_endpoints` (fake fetch; two boards stored → latest returns newest close; history returns both oldest first; unauthenticated → 401).
- [ ] Run, see failures; implement; run `python -m unittest tests.test_prices -v` → pass; full backend suite OK; commit `feat(api): daily ZSE and VFEX closing prices from EFE Securities`.

### Task 2: Phone domain (portfolio and rounds maths)

**Files:** Create `mobile/lib/domain/portfolio.dart`, `mobile/lib/domain/rounds.dart`; tests `mobile/test/domain/portfolio_test.dart`, `mobile/test/domain/rounds_test.dart`.

**Interfaces:**
- `class ShareLot {id, exchange, symbol, date, shares (int), priceCents, feesCents}`; `class ShareSale {id, exchange, symbol, date, shares, priceCents, feesCents}`; `class Dividend {id, exchange, symbol, date, amountCents}`; `class SharePriceQuote {exchange, symbol, name, closeCents, changeCents, changeBp, boardDate, typed}`.
- `class Holding {exchange, symbol, name, shares, costCents (remaining lots incl. fees), valueCents, dayChangeCents, gainCents, gainBp, realisedCents, dividendsCents, priced (bool), priceDate}`.
- `List<Holding> holdingsFrom(lots, sales, dividends, Map<String, SharePriceQuote> prices)` keyed `"$exchange:$symbol"`; FIFO sales; realised = sale proceeds − sale fees − FIFO cost.
- `String? validateSale(lots, sales, exchange, symbol, shares)` → error text when shares > held.
- `bool isStale(DateTime boardDate, DateTime today)` → more than 3 weekdays old.
- Rounds: `enum RoundFrequency {weekly, fortnightly, monthly}`; `class Round {id, name, members (List<String>), myIndex, contributionCents, currency, frequency, startDate, keepGoing}`; `class RoundPeriod {index, date, recipientIndex, cycle}`; `List<RoundPeriod> roundSchedule(Round r, {int maxPeriods = 60})` (monthly = same day next month, clamped to month end); `RoundPeriod? nextPeriod(Round r, DateTime today)`; `RoundPeriod? myPayout(Round r, DateTime today)`; `int payoutCents(Round r) => contributionCents * members.length`.
- [ ] Tests first: `fifo_sale_and_realised_gain` (buy 100 @ 10.00 fee 1.00 then 100 @ 12.00; sell 150 @ 15.00 fee 2.00 → 50 left cost 600; realised 2250 − 200 − (1000+100) − (600) = 350 cents… compute exactly in the test), `value_day_change_and_gain`, `no_price_values_at_cost`, `typed_price_wins_when_newer`, `sell_more_than_held_rejected`, `dividends_counted`, `stale_after_three_weekdays` (Fri board stale on following Thu, not on Wed), `round_schedule_stops_or_repeats`, `monthly_round_clamps_to_month_end`, `next_period_and_my_payout`.
- [ ] Run, fail; implement; pass; commit `feat(app): portfolio and rounds maths`.

### Task 3: Phone data, add-ons and backup

**Files:** Modify `mobile/lib/core/storage/app_database.dart` (v6: `share_lots`, `share_sales`, `dividends`, `typed_prices(exchange, symbol, date, price_cents)`, `rounds(id, name, members_json, my_index, contribution_cents, currency, frequency, start_date, keep_going, created_at)`, `round_events(id, round_id, period_index, type ('paid'|'received'|'member_paid'), member_index, amount_cents, date, txn_id)`), `mobile/lib/data/backup_service.dart` (these tables optional on restore, exported always), `mobile/lib/data/transaction_repository.dart` (spend filter excludes kind `round`); create `mobile/lib/data/portfolio_repository.dart`, `mobile/lib/data/rounds_repository.dart`, `mobile/lib/features/addons/addons.dart` (`addonsProvider` with `investments` and `rounds` bools, prefs `addon_investments`, `addon_rounds`). Tests: `test/data/app_database_test.dart` (`upgrades_v5_to_v6_adds_addon_tables`), `test/data/backup_service_test.dart` (`restores_backup_without_addon_tables`, round trip includes a lot and a round), `test/data/addons_repos_test.dart`.
- [ ] Tests first; fail; implement; pass; commit `feat(app): storage for shares and rounds; add-on switches`.

### Task 4: Phone prices

**Files:** Create `mobile/lib/features/portfolio/prices.dart` (`PricesApi` GET `/api/v1/prices/latest` and `/history` with the session token via the same authorized-request path as sync; `PricesNotifier` caching prefs `share_prices_json` + `share_prices_at`, refresh when older than 6 h and signed in; merges typed prices). Harness fake + override. Test `mobile/test/features/prices_test.dart`: `caches_board_offline`, `typed_price_overrides`, `signed_out_uses_cache_only`.
- [ ] Tests first; fail; implement; pass; commit `feat(app): share prices from the server, cached offline`.

### Task 5: Portfolio screens

**Files:** Create `mobile/lib/features/portfolio/portfolio_screen.dart`, `holding_screen.dart`, `share_forms.dart`; modify `mobile/lib/features/wallets/wallets_screen.dart` (a "Shares" card, key `shares_card`, when investments add-on is on: total in USD, day change, "Close 24 Dec"). Keys: `add_buy`, buy form `buy_exchange_zse|vfex`, `buy_symbol` (picker from the latest board, free text allowed), `buy_shares`, `buy_price`, `buy_fees`, `buy_save`; holding row `holding_<EX>_<SYM>`; holding screen `sell_button`, `dividend_button`, `set_price_button`, history chart `price_chart`; stale marker text "Price from <date>".
- Tests `mobile/test/features/portfolio_test.dart`: `shares_card_hidden_until_addon_on`, `add_buy_shows_holding_value`, `sell_too_many_shows_error`, `typed_price_updates_value`, `zig_holding_counts_in_usd_total`.
- [ ] Tests first; fail; implement; pass; commit `feat(app): share portfolio with daily prices`.

### Task 6: Rounds screens and reminders

**Files:** Create `mobile/lib/features/rounds/rounds_screen.dart`, `round_screen.dart`, `round_form.dart`; modify `mobile/lib/core/notifications/reminders.dart` (`scheduleOnce(int id, DateTime at, {title, body})`), the harness fake, `wallets_screen.dart` ("Rounds" card `rounds_card` when the add-on is on). Keys: `add_round`, form `round_name`, `round_amount`, `round_freq_<f>`, `round_member_field` + `round_member_add`, `round_me_<i>`, `round_keep_going`, `round_save`; round screen `round_pay` (pick wallet → expense kind `round`, category `Rounds`), `round_received` (income kind `round`), `member_paid_<i>`. Reminders 2 days before and on the day at 09:00 for the next contribution (ids `1000 + hash`), rescheduled after every change and on app open.
- Tests `mobile/test/features/rounds_test.dart`: `rounds_card_hidden_until_addon_on`, `create_round_shows_position` ("You receive on 5 Mar 2027 (3rd of 4)"), `pay_contribution_is_not_daily_spending`, `payout_received_into_wallet`, `reminders_scheduled_for_next_contribution`.
- [ ] Tests first; fail; implement; pass; commit `feat(app): rounds with turns, payments and reminders`.

### Task 7: Add-on switches in Profile; verify and ship

**Files:** Modify `mobile/lib/features/settings/preferences.dart` or `settings_screen.dart`: section "Add-ons" with `addon_investments` and `addon_rounds` switches. Test in `profile_settings_test.dart`: `addon_switches_show_and_hide_cards`.
- [ ] Test first; implement; pass; commit.
- [ ] Backend suite OK; rebuild Docker; `GET /api/v1/prices/latest` with a signed-in token → 200 and prices. Phone analyze clean, full suite green; push; build; install.
