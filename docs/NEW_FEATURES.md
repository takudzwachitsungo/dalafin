# New Features & Behavioral Mechanics (Dalafin)

## ✅ Mobile Implementation Complete

All core behavioral mechanics have been ported and expanded into the Flutter Mobile application:

---

## 1. Weekly Wins Summary 🎉
- Beautiful gradient card (emerald to blue)
- Key statistics: Saved vs Last Week, Impulses Resisted, Safe Days, Current Streak.

## 2. Spending Heat Map 📊
- 30-day calendar view in a 7-column grid
- Color-coded spending:
  - 🟢 Green: Under daily limit
  - 🟡 Amber: Close to limit (80-100%)
  - 🔴 Red: Over limit

## 3. Celebration Moments 🎊
- Automatic milestone detection: 7-day streak, 30-day streak, $100 saved, 5 impulses avoided.

## 4. Budget Rollover System 💎
- Carries forward unused daily budget, capped at 3 × the daily limit.
- Overspending a day resets rollover to 0 and breaks the streak.
- Computed on the phone when the app opens (missed days are closed automatically, and recomputed if you edit a past entry).
- Gift icon badge on Today Screen with bonus amount.

## 5. Before-You-Buy Calculator 💭
- **Hours of Work:** Converts purchase to work hours based on income.
- **Investment Opportunity:** 5-year value at 7% return.
- Prompt: "Still worth X hours of your life?"

## 6. Emergency Pause ⏸️
- For new expenses of $50 or more outside Bills & Utilities: either **Wait 24h** (nothing is logged; the item goes to the Wishlist with a 1-day cooldown) or write a justification of at least 20 characters.

## 7. Transaction Fee & Tariff Engine 💳
- Auto-calculates EcoCash tariffs, 2% IMTT bank transfer taxes, and debits total (`Base Amount + Fee`) from wallet balance.
- Calculated in integer cents; percentage fees round half-up to the cent.

## 8. Wallets, Transfers & Income 👛
- Wallets tab with balances (computed from transactions; negative balances shown in red).
- Transfers charge the sending wallet's tariff (editable); income credits any wallet. Neither counts as daily spending.
- ZiG wallets track their own balance only: the daily budget, Emergency Pause and reports are in USD, and USD↔ZiG transfers wait for exchange rates in v2.

## 9. Backup & Export 💾
- Settings → Back up shares a JSON file; Restore replaces all data after confirmation (invalid files are rejected and nothing changes).
- Export CSV of every transaction.

## 10. Insights ✨
- A dedicated tab of chat-style cards built on the phone from your own data, with no network:
  - spending up or down by category week on week (changes of at least 20% and $5)
  - under-budget streaks of 3+ days
  - banked rollover
  - Icebox items ready to decide on, or money saved by letting go
  - repeated over-budget days
- Cards link to the Budget tab or the Icebox. The v2 AI coach will add to this feed.

