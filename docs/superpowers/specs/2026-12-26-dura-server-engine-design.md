# Dura server engine: fees, analysis, insights and notifications (design)

Status: draft for approval, 2026-12-26.

## Why
The person wants Dura to be the strongest money tool there is for people in
Zimbabwe. Today the server only signs people in and stores a copy of the
phone's data; every rule and insight lives on the phone. The fee rules are
also out of date: EcoCash now charges by *kind* of payment (send, merchant,
cash out), plus the 2% IMTT tax, and published figures change and conflict.

What "exceptional" means here, from benchmarking (Copilot, Monarch, YNAB,
Rocket Money): automatic recurring detection, an upcoming-bills view, a
month-end forecast, and timely nudges. None of them understand mobile-money
fees, IMTT, ZiG or cash-first lives. Dura should do both.

## Goals
1. Exact fees for every way people pay (EcoCash send / pay merchant / cash out /
   bill, bank transfer, card swipe, ATM, cash), with a breakdown, kept up to date
   from the server without an app release.
2. Server analysis of each person's synced data: recurring detection, month-end
   forecast, unusual spends, category pace, fee savings, low-wallet warnings.
3. Insights delivered in the app (gooey toast + an inbox behind the bell) and by
   push notification, without spamming.
4. One server codebase, tested end to end, that starts by itself.

## Non-goals
- Server becoming the source of truth. The phone keeps working fully offline.
- Bank or EcoCash account linking / SMS reading.
- An AI chat (the person said no to chat earlier).
- Investment advice.

## Anti-goals (failure even if it "works")
- Notifications that nag: more than one non-urgent push a day, or any at night.
- A fee shown that the person can't see the reason for.
- Old transactions whose fees change when the rules change.
- Amounts visible on the lock screen when the person has the fingerprint lock on.

## Approach (chosen)
Shared rules and analysis. The server owns the fee tables and the analysis; the
phone caches the fee tables and computes fees itself, so logging works offline.
Rejected: server in charge of everything (a rewrite, breaks offline);
analysis only (fees would still need app releases).

## Design

### 1. Fee engine v2 (rules on the server, computed on both)
- **Rule table**, versioned and effective-dated, as JSON:
  `{version, effective_from, rules: [{provider, kind, currency, fee: {...}, tax: {...}, limit_cents}]}`.
  - provider: `ecocash`, `onemoney`, `innbucks`, `bank`, `card`, `cash`.
  - kind: `send`, `merchant`, `cash_out`, `bill`, `transfer`, `swipe`, `atm`, `cash`.
  - fee: `tiers` (upper bound, flat fee), `percent` (basis points, optional min/max),
    or `flat`; combinations allowed.
  - tax: IMTT in basis points with `exempt_below_cents` and optional `cap_cents`.
- **Algorithm** (identical in Python and Dart): provider fee from the matching
  rule, then IMTT on the amount, each rounded half-up to the cent; total = amount
  + fee + tax. Unknown provider/kind → no fee, flagged "fee unknown".
- **Parity:** one shared `fee_cases.json` of golden cases run by both the Python
  and the Dart tests, so the phone and server can't drift.
- **Seed values** from the 2026 majority figures (EcoCash USD send 1.3% + IMTT,
  cash out 1.7% no IMTT, merchant 2% + IMTT, IMTT exempt under $5, ZiG
  equivalents); shown in the app as "Fees as of <date>" with the source.
- **Delivery:** `GET /api/v1/tariffs` with ETag; phone ships a bundled copy and
  refreshes daily like exchange rates.
- **Logging:** each wallet gets a provider; each spend gets a kind ("How did you
  pay?" chips, defaulting to the wallet's last-used kind). The amount screen
  shows the breakdown ("EcoCash 1.3% $0.13 + IMTT $0.20"). Over a provider
  limit shows a warning, never a block.
- **History is frozen:** the fee is stored on the transaction when logged; rule
  changes never rewrite it. The person can edit a fee by hand.
- **Migration:** existing tariffs map to provider/kind
  (`ecocash_usd` → ecocash/merchant USD, `imtt_2percent` → bank/transfer, etc.).
  Database v5 adds `transactions.kind` and `accounts.provider`.

### 2. Analysis engine (server)
Runs per person after each sync and nightly; input is the synced snapshot.
- **Recurring detection:** group spends by normalised note (else category) and
  an amount band of ±15%; at least 3 occurrences; median gap near 1, 7, 14 or
  30 days, with a low spread in gaps. Output: what it is, how often, the next
  expected date and amount. Suggests "Make this a recurring spend" when no rule
  exists; flags a price rise above 5%.
- **Month-end forecast:** spent so far + recurring still due before the period
  ends (payday-aware) + typical discretionary day (median of daily spend over 60
  days, outlier days removed) × days left. Says "on track" or "heading $X over by
  the 28th".
- **Unusual spend:** per category, robust z-score using median and MAD over 90
  days; flag above 3.5 and above a $10 floor; needs at least 8 past spends in the
  category.
- **Category pace:** a category running more than 40% ahead of its usual pace
  at this point in the month, or past its limit.
- **Fee savings:** fees paid this month by wallet and kind, plus the cheapest
  alternative for the same spends via the fee engine ("Paying merchants by card
  would have saved $4.20").
- **Low wallet:** a wallet forecast to run out before payday given its
  recurring spends.
- **Wins:** best streak, under-budget week, a goal reached.

### 3. Insights and notifications
- **Insight record:** `dedupe_key` (unique per person), type, priority
  (urgent/normal/low), title, body, data, created, expires, read, pushed. The
  dedupe key (e.g. `unusual:<txn id>`, `forecast:2026-12`) stops repeats.
- **In app:** `GET /api/v1/insights?unread=true`, `POST .../{id}/read`. On open,
  the newest unread urgent/normal insight shows as a gooey toast; the bell opens
  an inbox. The phone keeps its own offline insights and merges by dedupe key.
- **Push:** Firebase Cloud Messaging (HTTP v1, service account). Device tokens
  table; dead tokens are removed on send failure. Rules: at most one normal push
  a day; urgent (low wallet, way over budget) may add one more; none between
  21:00 and 07:00 phone time (the phone sends its time offset); per-type
  switches in Profile; amounts left out of the push text when the app lock is on.
- **Without Firebase configured** the server still makes insights; the phone
  pulls them when it opens and can show a local notification.

### 4. Server structure and running
- One codebase: the live `app/` package. The old root server (`main.py`,
  `routes/`, `services/`, root `models/`) is ported where useful and deleted.
- A `worker` container runs the nightly analysis and push queue, with a
  `job_runs` lock row so two workers never double-send. Missed nights catch up
  on the next run; everything is idempotent through dedupe keys.
- Docker services restart unless stopped, so the server comes back after a
  reboot. Health endpoint.
- **End-to-end tests:** sign up → sync a snapshot → analysis → insights listed
  → marked read → push sent once to a fake FCM, not repeated, not at night.

## Edge cases to handle
Empty or brand-new accounts (no insights, no errors); snapshots from older app
versions; ZiG and other currencies (converted with stored rates, else skipped);
deleted wallets; huge snapshots (size cap, 413); clock and time-zone
differences; duplicate syncs; fee rule missing or malformed (fallback to the
bundled table); amounts at tier edges and the IMTT threshold; refunds or
negative amounts rejected; push token rotation; account deletion removes
insights, tokens and jobs.

## Left to the builder
Library choices inside the server (APScheduler vs a plain loop), exact copy of
insight texts, inbox layout within the existing design system.

## Rulings (mine)
- The IMTT threshold conflict is settled as "exempt under $5" and kept editable
  on the server.
- Analysis reads the synced snapshot rather than per-row sync, which keeps the
  phone unchanged and offline.
- Recurring rules and wishlist photos join the backup/sync data so the server
  can see them (photos stay on the phone).
