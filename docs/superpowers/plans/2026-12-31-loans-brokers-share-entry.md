# Loans, Brokers and Share Entry Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Build the four approved features and ship them as 1.0.0 (3).
**Architecture:** Pure maths in `lib/domain`, storage in `lib/data`, screens in `lib/features`, following Rounds.
Schema v8 is additive. The share fee table rides inside the served `tariffs.json`.
**Tech Stack:** Flutter, Riverpod, sqflite; FastAPI, SQLAlchemy, Alembic.
**Spec:** docs/superpowers/specs/2026-12-31-loans-brokers-share-entry-design.md

## Global Constraints
See "Rules that hold everywhere" in the spec. Commit trailer: `Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>`.

## Review Focus
- A backup made by 1.0.0 (2) (no `price_e4`, no loans) restored on the new version: prices and lots intact.
- Pasted text with tabs, runs of spaces, Windows line ends, thousands commas, or half a table.
- Double taps on every save: one loan, one payment, one set of lots.
- A loan entry or its wallet removed from elsewhere: the loan still opens and its balance still adds up.
- Month ends: a loan starting on the 31st has due dates on the last day of shorter months.

## Tasks
Each: failing test → code → green → commit.

### Task 1: Bills list
`backend/app/bills/catalog.json`, `mobile/assets/bills/catalog.json` (identical), version 2, checked_on 2026-12-31;
`backend/tests/test_bills.py`.

### Task 2: Exact prices on the server
`efe.py` rows gain `close_e4`; `SharePrice.close_e4` (nullable Integer) with migration `f8b2d5e0c3a7`;
`service._refresh` keeps the last finer figure; `/latest` and `/history` add `close_e4`.
Tests: KAV-like row 0.02 with 142.13/6,445 → 221; ZSE 3,269.95 → 326995; value/volume that disagrees → listed price.

### Task 3: Exact prices on the phone, schema v8
Schema v8: `price_e4 INTEGER` on `share_lots`, `share_sales`, `typed_prices`; tables `loans`, `loan_payments`.
`ShareLot/ShareSale/TypedPrice({priceCents, priceE4})`, `SharePriceQuote.closeE4`, `sharesValueCents(int shares, int e4)`,
`parsePriceE4(String)`, `formatPrice(int e4, String currency)`.

### Task 4: Broker fees
`tariffs.json` `shares` block (server and phone copies identical), `lib/domain/broker_fees.dart`:
`ShareFees.fromJson`, `int feeCents(String exchange, {required bool buying, required int amountCents})`,
`int ppm(...)`; `brokerProvider` (prefs `share_broker`); `BrokerFeeField` used by BuyForm and SellForm.

### Task 5: Paste a list
`lib/domain/holdings_paste.dart`: `PastedHolding`, `ParsedPaste parseHoldings(String, Map<String, SharePriceQuote>)`;
`PortfolioRepository.addLots(List<ShareLot>)` in one transaction; `paste_holdings_screen.dart`.

### Task 6: What I have now
`lib/features/wallets/balances_now_screen.dart`; `AccountRepository.setBalancesNow(Map<String,int>)` in one transaction.

### Task 7: Loan maths and storage
`lib/domain/loans.dart` (`Loan`, `LoanPayment`, `loanSchedule`, `loanStatus`), `lib/data/loans_repository.dart`,
`countsAsSpending`/SQL exclude kind `loan`, backup tables.

### Task 8: Loan screens and reminders
`lib/features/loans/loans.dart` (providers, `LoanActions`), `loans_screen.dart`, `loan_screen.dart`, `loan_form.dart`,
`payment_form.dart`; card on Wallets; History guards; start-up reminders; "Remind" via share sheet.

### Task 9: Finish
Whole suites, screenshots, fresh review, fixes, privacy text, version 1.0.0+3, deploy, release bundle.
