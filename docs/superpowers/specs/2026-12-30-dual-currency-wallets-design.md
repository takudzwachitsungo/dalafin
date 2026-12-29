# Dual-currency wallets, Get started balances, regular income — design

Date: 2026-12-30 · Branch: `feat/v1-local-first` · App: Dalafin (Flutter, local-first)

## Intent

People in Zimbabwe hold the same wallet in two currencies: one EcoCash number has a USD side and a
ZiG side, and banks do the same. Dalafin today treats each currency as a separate wallet, and
the ZiG one is off by default. The owner asked for three things:

1. **Dual currency on balances:** a wallet shows its USD and ZiG balances together.
2. **Get started asks what you have right now:** on first run, the person enters the money they
   hold today, in each wallet and currency, so balances start out true instead of $0.
3. **Regular income:** salary and other income that repeats can be set up at the start, and later,
   and is then logged into the right wallet by itself.

The approach was chosen in conversation: **one wallet with two balances** (A), not separate
per-currency wallets with dual totals (B). It matches how the money actually works.

## Goals

- A wallet such as "EcoCash" shows `$40.00` and `ZiG 350.00` in one row. The total on Wallets shows a
  USD total and a ZiG total.
- Spending, income and transfers pick a wallet, and then USD or ZiG when that wallet holds both. Fees
  follow the balance that was picked: the EcoCash USD tariff on the USD side, the EcoCash ZiG tariff
  on the ZiG side.
- Get started opens with "Your money now", where each wallet takes a USD and a ZiG amount, then
  "Your income", where the person adds regular income.
- Recurring rules can be income as well as spending. Income rules log an income transaction into the
  chosen balance on the day it falls due.
- People who already went through Get started (the owner and the closed-test testers) can do all of
  this afterwards: edit a wallet's balances, add a ZiG (or USD) balance to an existing wallet, and add
  regular income from the Recurring screen.

## Non-goals

- Moving money between USD and ZiG, including within one wallet. Transfers stay within one currency,
  as today, because an exchange needs a rate and a fee model that don't exist yet.
- Changing the budget currency. The daily number stays in USD, and ZiG spending counts towards it at
  today's rate, as it does now.
- Merging wallets that already exist as separate "EcoCash USD" and "EcoCash ZiG" rows. A person can
  instead add a second balance to one wallet and stop using the other.
- Deleting or archiving wallets from the UI.
- Any server change. The server keeps the phone's backup as one JSON blob.
- Dual balances for other currencies (ZAR, GBP and the rest). They can still be wallets of their own,
  in one currency, as today.

## Anti-goals (a failure even if it technically works)

- **Double counting at setup.** If salary is paid today and the person types their balance after
  receiving it, a salary rule must not add it again today.
- **Upgrade changes someone's money.** After the upgrade, every existing balance, transaction and
  backup must read exactly as before.
- **ZiG clutter for USD-only people.** A wallet with no ZiG balance shows no "ZiG 0.00" line.
- **Dalafin moving money.** Dalafin still never sends money or messages; logging income is only a
  record.

## Constraints

- Local-first SQLite. Schema goes from v6 to v7 with **additive** migrations only. Money stays in
  integer cents.
- A backup made before v7 must restore cleanly: new columns are nullable or have defaults.
- Server sync is the backup JSON: its format may gain columns, but nothing may be removed.
- No new packages. User-facing copy says "Dalafin" and "ZiG" (the code stays `ZWG`).
- Tests: `flutter test --no-pub -j 1` green. The next Play build is `1.0.0+2`.

## Approaches considered

- **A. One wallet with two balances (chosen).** One row on screen, two amounts. Built as balance
  rows grouped into a wallet, as below. It matches EcoCash and bank accounts that hold both
  currencies.
- **B. Separate wallets per currency, with dual totals.** Smallest change, but the number of wallets
  doubles and setup asks the same thing twice. Rejected by the owner.
- **A built as two balance columns on one account row.** Rejected: every transaction would need its
  own currency column, and fees, balances, history, recurring, rounds and backups would all change.
  Grouping existing rows leaves all of that untouched.

## Design

### Data

- `accounts` gains `wallet_id TEXT` (nullable). Rows with the same `wallet_id` are one wallet, and
  each row is one **balance** in one currency, with its own tariff and opening balance. A row whose
  `wallet_id` is null is its own wallet, so every existing row stays a one-balance wallet and nothing
  is rewritten.
- A wallet holds at most one balance per currency. The rows of a wallet share one `name`; renaming
  the wallet renames every row.
- `recurring` gains `type TEXT NOT NULL DEFAULT 'expense'` (`expense` | `income`). Income rules use
  `category = 'Income'`, and `note` holds the title (for example "Salary").
- Transactions are unchanged: a transaction points at a balance row, and that row fixes its currency.
- Domain helper (pure, tested): `List<Wallet> groupWallets(List<AccountWithBalance>)`, where `Wallet`
  has `id` (the group id, else the row id), `name`, `accountType`, `balances` (USD first, then ZiG,
  then others), and `balanceIn(String currency)`. The order follows the earliest `created_at` in each
  group. Screens render `Wallet`s; everything that stores data still uses balance rows.

### Wallets screen

```
 Total worth
 $420.00                      ← sum of USD balances
 ZiG 3,600.00                 ← sum of ZiG balances (hidden when none)
 About $560.00 in all at today's rate      ← existing caption logic
 [3 wallets]                        USD · ZiG

 Your wallets
 (o) EcoCash          $40.00
     USD · ZiG        ZiG 350.00
 (o) Cash             $25.00
     USD · No fees
```

- One row per wallet, with each balance on its own line on the right. Tapping a row opens History
  filtered to all of that wallet's balance rows.
- History for one wallet gets an **Edit** action, which opens the edit wallet sheet:
  - Name.
  - "Balance now" for each balance. Saving sets the opening balance so the computed balance equals
    what was typed. Transactions are never touched.
  - "Add ZiG balance" (or "Add USD balance"), which creates the missing row with this wallet's
    `wallet_id`, giving the first row that id when it was null.
- Add wallet sheet:
  - Name and type, as today.
  - "Holds": USD, ZiG, or USD and ZiG. Other currencies stay available as a single choice.
  - A "Balance now" field for each currency it holds.
  - Investment wallets keep a single currency, as today.
  - Fees are set by type and currency, and "Fees when sending" stays editable. Defaults: mobile money
    uses EcoCash USD for the USD side and EcoCash ZiG for the ZiG side; bank uses IMTT 2% on both;
    cash uses no fees.

### Picking a balance (Spend, Income, Transfer, Recurring, Rounds)

- Wallet pills show one pill per wallet. When the picked wallet holds two currencies, a `USD | ZiG`
  toggle appears under the pills. The picked balance row drives the amount prefix, the fee quote and
  the saved `account_id`.
- The phone remembers the last currency picked per wallet in shared prefs, under
  `cur_<wallet id>`. By default the USD balance is picked.
- Transfer: From and To each pick a wallet and a currency. Two different currencies are refused
  with "Transfers stay in one currency for now." Within one wallet, USD to USD is the same balance,
  so it is refused as today.
- Rounds' wallet list shows only the balances in the round's currency, labelled with the wallet
  name.

### Get started (onboarding)

The new page order:

1. Your money now
2. Your income
3. Your plan
4. A first spend (skippable)
5. A reminder (skippable)
6. Your daily number

**1. Your money now.** "How much do you have right now?" Cash, EcoCash and Bank are listed. Cash and
EcoCash are on by default, as today.

```
 EcoCash                                  [on]
   USD now  $ [ 40.00 ]   ZiG now  ZiG [ 350 ]
```

- An enabled wallet always gets a USD balance, using what was typed or 0.
- It gets a ZiG balance only when a ZiG amount was typed, including a typed 0. This keeps USD-only
  people free of ZiG lines.
- The two balances share a `wallet_id`, and the tariffs follow the defaults above. The old
  "EcoCash ZiG" item is removed, since its ZiG side now lives on EcoCash.

**2. Your income.** "Money that comes in regularly", with "Add income", which can be used more than
once. Each income has:
- A title (default "Salary").
- An amount.
- A currency (USD or ZiG).
- How often: monthly, with a day of the month, or weekly, with a weekday.
- Which wallet and balance it goes into, from step 1. Picking ZiG for a wallet with no ZiG balance
  creates one.

This step can be skipped.
- Each income becomes a recurring income rule with `startDay = tomorrow`. The balance typed in step
  1 already includes anything received today, which is the double-counting anti-goal.

**3. Your plan.** Monthly income is filled in from step 2:
- Each income's monthly amount in USD: weekly × 52 / 12, and ZiG at today's rate. When there's no
  ZiG rate, the ZiG amount is left out and a note says so.
- The person can change the figure. It still blocks Continue when empty, as today.
- Bills and savings work as today.

Steps 4–6 are unchanged.

### Regular income outside Get started

- The Recurring screen is grouped into "Income" and "Spending", and gets an **Add income** action
  that opens the same income form.
- Its empty state copy covers both: income can be added there, and spending gets Repeat when it is
  logged.
- `RecurringRunner` logs income rules as `TxnType.income` with no fee and no category. The note
  holds the title, and money goes into the rule's balance row. Expense rules behave as today. The
  toast or summary that reports what was logged says "income" for income.
- Budget: logged income does not change the daily number, as today. The plan's monthly income is
  still the budget input.

### Migration and backup

- v7 migration adds the two columns. The fresh-install path runs it too.
- `BackupService.version` stays 2. Old backups have no `wallet_id` and no `type`, so the defaults
  apply. New backups simply carry the extra columns.

## Left to the builder

- Widget names, file layout and keys. Follow the existing kit (`SelectPill`, `ChoiceChips`,
  `FormSheet`, `DTextField`).
- Copy wording beyond the lines quoted above. Keep it short and plain, as the app already is.
- Whether the "USD | ZiG" toggle is a `ChoiceChips` row or a small segmented control.
- Builder's calls, marked: the remembered currency key `cur_<wallet id>`; income rules use category
  `'Income'`.

---

# Part 2 — bills with plans, quick spends, categories

Added on 2026-12-29, after the owner approved part 1. They asked for these:
- Ready-made bills and subscriptions (Netflix, Spotify, packages, and so on) with prices looked up
  online.
- A choice of plan per service (for example Spotify Individual, Duo, Family or Student), with the
  price filled in.
- Kombi and other everyday spends set up once and recorded quickly, so Dalafin is a practical
  everyday tool.
- A birthday gifts category.

## Goals

- In Recurring, "Add a bill" opens a list of services. You pick one, then a plan, and the price is
  filled in. Then you set the wallet, the currency and the day of the month. You can change the
  amount, since prices and taxes vary.
- Bills logged by a bill rule are **fixed**. They don't count against the daily number, because the
  plan has already taken them off. Today that same money comes off twice.
- Quick spends are one-tap buttons such as "Kombi $1.00" on Home and on the Spend screen. A tap
  logs the spend now, from that button's balance, with Undo.
- New categories: Groceries, Airtime & Data, Rent, School fees, Family support, Gifts & Birthdays.

## Non-goals

- Scraping providers' websites live. Prices depend on the visitor's country, the server sits in
  South Africa and would see South African prices, and the pages change without warning. Instead
  the catalog is a list kept by hand, with a "checked on" date. The phone fetches it from the
  server, so prices can be updated without a new app release.
- Repeating each school term, or once a year.
- Paying any bill. Dalafin only records.

## The bill catalog

- The server file is `backend/app/bills/catalog.json`, served at `GET /api/v1/bills`. It is
  public, uses an ETag and `Cache-Control: public, max-age=3600`, and works exactly like
  `/api/v1/tariffs`.
- The phone ships a copy in `mobile/assets/bills/catalog.json` and keeps whichever has the higher
  `version`, the same way it does for fee rules.
- Shape:
  `{version:int, checked_on:"YYYY-MM-DD", services:[{id, name, group, category, currency, source, plans:[{id, name, price_cents|null}]}]}`.
  A `price_cents` of `null` means "type your price". It is used where no current Zimbabwe price
  could be confirmed.
- Groups and contents, version 1, checked on 2026-12-29. All prices are in USD.
  - **Streaming:**
    - Netflix: Mobile 2.99, Basic 3.99, Standard 7.99, Premium 9.99.
    - YouTube Premium: Individual, Family, Student, each with no price yet.
  - **Music:**
    - Spotify: Student 1.69, Individual 3.29, Duo 4.49, Family 5.79.
    - Apple Music: Individual and Family, with no price yet.
  - **TV:**
    - DStv, using the packages from 5 Nov 2026: Starter 9, Select 20, Sports 30,
      Movies & Series 32, Ultimate 60.
  - **Internet:**
    - Starlink: Residential Lite 30, Residential 50.
    - ZOL Fibre, TelOne, Econet data bundle and NetOne data bundle: one plan each, "My plan", with
      no price.
  - **Apps & storage:**
    - iCloud+: 50 GB 0.99, 200 GB 3.49, 2 TB 11.99.
    - Google One: no price.
    - ChatGPT: Go and Plus, with no price, since the Zimbabwe figures could not be confirmed from
      OpenAI.
  - **Home:**
    - Rent: "My rent", no price, category Rent.
    - ZESA tokens: no price, category Bills & Utilities.
    - Water and rates: no price, category Bills & Utilities.
- Categories:
  - TV, streaming, music and apps use Entertainment.
  - Internet and bundles use Airtime & Data.
  - Home items use the categories shown above.
- "Something else" sets up a custom bill: you type the name, the amount and the category.

## Fixed bills and the plan

- `recurring` gains `fixed INTEGER NOT NULL DEFAULT 0` and `plan_cents INTEGER NOT NULL DEFAULT 0`.
- `transactions` gains `fixed INTEGER NOT NULL DEFAULT 0`.
- Logging:
  - The runner copies `fixed` from the rule to each transaction it logs.
  - Spending totals (`_spendFilter`) leave out `fixed = 1`, so neither daily spending nor day closes
    count them.
  - Reports by category still include them, under "Bills".
- Adding a bill rule:
  - Its monthly equivalent in USD is added to `settings.fixedExpensesCents` and stored on the rule as
    `plan_cents`. The monthly equivalent is: monthly ×1, weekly ×52/12, at today's rate for ZiG.
  - A toast says "Added $5.79 a month to your fixed bills".
  - Deleting the rule takes `plan_cents` back off, never below 0. So do pausing it and editing its
    amount; resuming adds it back.
  - This keeps the budget engine and the Plan sheet unchanged.

## Quick spends

- New table `quick_spends(id TEXT PK, label TEXT, amount_cents INT, category TEXT, account_id TEXT,
  position INT)`, added to the backup's optional tables.
- Home shows a row of chips under the quick actions, for example `Kombi $1.00` and `Lunch $3.00`,
  ending with `+`.
- The Spend screen shows the same chips above the keypad.
- A tap logs an expense now:
  - Fee from the balance's tariff, using its default kind.
  - Toast "Logged Kombi $1.00 · Undo". Undo deletes the transaction.
  - At or above the Emergency Pause threshold, it opens the Spend screen filled in instead.
- A long press edits or deletes the chip. Editing covers the label, amount, category and balance.

## Get started (updated order)

1. Your money now
2. Your income
3. **Your bills and everyday spends**
4. Your plan
5. A reminder
6. Your daily number

- **The "first spend" step is removed.** Quick spends replace it, and the tour stays at six steps.
  This is a call I made.
- Step 3 has two parts:
  - **Bills:** "Add a bill" opens the same service and plan picker.
  - **Everyday spends:** suggested chips the person turns on and prices: Kombi 1.00 (Transport),
    Lunch 3.00 (Food & Dining), Airtime 1.00 (Airtime & Data), Bread 1.00 (Groceries). These
    amounts are my guesses and can be edited.
- Bills added here start the next time they fall due, using the same rule as income.
- Step 4: income is filled in from step 2. "Fixed bills" is filled in from step 3's bills, and the
  person can add to it.
