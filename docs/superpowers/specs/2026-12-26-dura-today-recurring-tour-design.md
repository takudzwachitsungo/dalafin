# Dura: today card, recurring spends, guided tour, Blobatar (design)

Approved in chat on 2026-12-26.

## Why
The person wants Home to answer "how am I doing today", money that goes out
every day (transport, lunch) or every month (rent) to log itself, and a first
run that walks a new person through the real setup instead of a checklist.

## Decisions (the person's)
- Home card shows **spent today** and flips to **this month** on tap (both views).
- Recurring spends are **logged automatically** when due, with an Undo toast.
- Repeats: every day, weekdays, every week (a weekday), every month (a date).
- Getting started is a **guided tour after sign-up**; the Home checklist goes.
- Avatars use the **blobatar** package (MIT, draws on the phone).

## Design
1. Home card, Today view (default): "Spent today", big number, "↑/↓ N% vs your
   usual day" (average of the last 7 closed days; hidden with no history),
   "of $L today" bar (amber at 80%, red over), chip "$X this month". Month view:
   the current card. A "Today · Month" toggle on the card; tap anywhere flips.
   Choice kept in prefs `hero_view`.
2. Recurring: table `recurring` (id, amount_cents, category, note, account_id,
   repeat: daily|weekdays|weekly|monthly, weekday, month_day, start_day,
   last_run_day, paused). On app open every rule logs each due day from the day
   after `last_run_day` (or `start_day`) to today, as normal expenses with the
   wallet's fee. Month day past the month's end lands on the last day. Created
   from a "Repeat" row in Log spend; managed on a Recurring screen (Profile →
   Recurring) with pause / delete. Investment wallets excluded.
3. Tour after sign-up (replaces onboarding + Home checklist): wallet → plan
   (with live daily limit) → first spend (skip) → reminder (skip) → "You're set".
4. Avatar: `AnimatedBlobatar` with a circle backdrop, seeded by email.

## Rulings (mine)
- "Usual day" = mean of the previous 7 days' spending, including zero days.
- Catch-up logs at most 62 days back, so a long-unused phone doesn't flood.
- Existing users who already onboarded never see the tour.
