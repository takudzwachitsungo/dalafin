# Loans, brokers, easier share entry, and "What I have now"

Approved by the user on 2026-12-31 ("yes go ahead, deploy the price fix and build all four").

## Why
Dalafin should be a tool for every day. Four things get in the way today: money lent or borrowed has no
place; adding shares is one long form per counter with a fee nobody knows by heart; ZSE/VFEX prices under
a dollar lose their detail; and "how much do you have right now?" is only asked at sign-up.

## Approaches considered
- **Broker fees:** (a) one rate table per exchange, served with the fee table — picked: the charges are set
  by regulation, so brokers differ in name only; (b) a separate table per broker — no published differences
  to put in it; (c) keep typing the total — what the user asked to be rid of.
- **Share entry:** (a) paste the broker's holdings list and check it — picked; (b) reading a screenshot —
  needs a new package; (c) linking to the broker — no public way in.
- **Loans:** (a) their own tables with wallet entries marked `loan` — picked, the same shape as Rounds;
  (b) a "Money owed to me" wallet — cannot hold due dates, interest or who owes it.

## 1. What I have now
- Wallets → "Your wallets" has an **Update balances** action, opening a page like the first Get started step.
- Every wallet is listed with one field per currency, filled with its balance. Saving sets the balance now;
  what is already logged stays. An untouched field changes nothing.
- "Add currency" on a wallet adds any supported currency it doesn't hold (rand in Cash). "Add a wallet"
  opens the existing form.

## 2. Exact share prices
- Prices are kept to 1/10,000 of a dollar or ZiG (`price_e4`). Cent columns stay, rounded, for old versions.
- ZSE: the sheet lists cents with two decimals, so nothing is lost. VFEX: the sheet shows two decimals of a
  dollar; when traded value ÷ volume rounds to the listed price, that finer figure is used. With no trades
  that day, the last finer figure is kept while it still rounds to the listed price.
- Prices show two decimals, or up to four when they need them ($0.0221).
- For prices under 1.00 the day's change in money comes from the percentage.

## 3. Broker and fees
- `tariffs.json` gains `shares`: brokers and, per exchange and side, each charge in parts per million.
  Rates read from EFE Securities' calculator on 31 Dec 2026 (VAT 15.5%):
  ZSE buy 1.6976%, sell 2.4476% (with 1% capital gains tax); VFEX buy 1.283%, sell 1.033%.
- The buy and sell forms ask for the broker once and remember it. The fee fills in as you type and shows its
  rate; typing over it wins, clearing it goes back to the worked-out figure. "No broker" means no fee.

## 4. Paste a holdings list
- Shares → Add → **Paste a list**. It reads a broker's table: name, optional date, symbol, price, quantity,
  value. `.VX` is VFEX, `.ZW` is ZSE; without either, `$` means VFEX and ZWG/ZiG means ZSE. The price is
  value ÷ quantity when that agrees with the price shown. Unknown symbols are matched by company name.
- The check page lists each counter with its shares and price, and a tick. Counters already held start
  unticked and say so. Lines it couldn't read are counted.
- One question: **"I paid these prices on these dates"** (fees added for the broker) or **"Start from today's
  value"** (today's price, no fees, so no profit or loss yet). A counter with no price is saved at 0 and says
  "No price yet".
- Everything is saved together or not at all.
- The counter field in the one-by-one form shows matches with company names, not just symbols.

## 5. Loans
- **Loans** card on the Wallets tab, always there: owed to you and what you owe, per currency. Not part of
  Total worth.
- A loan: lent or borrowed, who, amount, currency, date, note; pay back **on one date**, **in monthly
  instalments**, or **no date**. Interest: **none**, **a percentage once**, **per month**, or **per year**
  (on the original amount, months counted 30/360), or for instalments **bank style** (reducing balance).
  For instalments the person can type the lender's own instalment instead, and that wins.
- Dated loans and instalments owe their interest up to the last date and stop there. With no date, interest
  grows by the day until it is closed.
- **Wallet:** the money can come from or go into a wallet, or "Don't change a wallet" for loans that already
  happened. Those entries have kind `loan` and never count as spending or income in the plan. Sending from
  EcoCash or a bank adds the usual sending fee.
- **Payments:** any amount. They cover the oldest instalment first. Paying more than is owed closes the loan
  and shows the extra. A payment can be undone, which also removes its wallet entry.
- **Close early:** "Written off" (lent) or "Forgiven" (borrowed) keeps history and stops reminders.
- **Reminders** at 09:00: 3 days before, on the day, then weekly while overdue. For money lent, "Remind
  Tendai" opens the phone's share sheet with a polite message; Dalafin never sends it.
- In History, a loan's entries are changed from the loan, not on their own.
- Loans and payments join the backup.

## 6. Bills list
Add Chess.com (Gold $6.99, Platinum $10.99, Diamond $16.99 a month) and Starlink Priority through resellers
(40 GB: TelOne $115, Aura $120; 1 TB from Starlink $101). YouTube Premium in Zimbabwe has no published price
we could confirm, so its price stays typed.

## Not doing
Linking to brokers, reading screenshots, sending messages, advice on buying or selling, credit scoring.

## Rules that hold everywhere
UI says "ZiG", code says `ZWG`. Money is whole numbers, never doubles, in storage. No new packages. Text uses
the named styles only. Work offline. No personal figures from the user in code, tests or docs.
