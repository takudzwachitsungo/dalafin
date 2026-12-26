# Dura: polish round (Home metric, photos, currencies, toasts, avatars, settings)

Date: 2026-12-26 · Branch: feat/v1-local-first

## Why
The user wants Dura to feel like a finished product: every number and icon means
something, screens match the inspiration video (`Downloads/dalafin-inspo.mp4`),
and a new person can get started without wondering where things are.

## Decisions (from the user)
- Home card headline shows **what you've spent**, not what's left. ("I can't be seeing I still have 20 to spend today.")
- Downloads approved: `image_picker` (wishlist photos), `local_auth` (fingerprint lock).
- Foreign currencies count toward the budget using **live rates from the internet**.
- Monthly plan (income, bills, savings) is edited on the **Budget tab**, not Profile.
- Gooey toasts and per-user blob avatars: wanted.
- Wallet and Wishlist hero cards are the **same size** as the Home card.
- Recent list on Home matches the inspiration exactly.
- More relevant settings on Profile.

## Approaches considered
- Home headline: *spent this month* (chosen, my call) vs *spent today*. Month gives
  the arrow a real meaning (vs same point last month, like the inspiration's "↑12.4% this
  month") and a bigger, steadier number; today's limit stays as a chip.
- Toasts/avatars: build ourselves (chosen) vs packages. Own code matches the look
  exactly and adds no dependency; both are small.
- Rates: free no-key public rates endpoint, cached daily, with a manual override
  (chosen) vs a keyed provider (needs an account and a secret in the app).

## Design
### 1. Home card
- Label "Spent this month"; big number = this month's USD-equivalent spending.
- Trend chip: arrow up (more) / down (less) + "N% vs last month", comparing with
  spending up to the same day last month. Hidden when there is no last-month data.
- Line "of $X budget" + progress bar (monthly spendable).
- Chip "$Y left today" (or "Over by $Z today"); carry-over folds into it.
- Below the card: a 7-day spending graph and the Recent list, both copied from
  the video frames (re-checked frame by frame before building).

### 2. Budget tab
- "Edit plan" button opens income / fixed bills / savings (moved from Profile).
- Ring chart and category limits checked against the video and adjusted.

### 3. Wishlist photos
- Add/replace/remove a photo per item (camera or gallery via `image_picker`).
- File copied into app documents; path stored on the item (DB migration).
- Photos stay on the phone; not in sync snapshots or backups for now.
- Wishlist hero card resized to the Home card's size.

### 4. Currencies and investments
- Wallet currency picker: USD, ZWG, ZAR, BWP, GBP, EUR, plus others by code.
- Rates fetched from a public no-key endpoint once a day, cached in prefs; last
  good rates used offline; manual override per currency in Profile. Only currency
  codes are sent.
- Budget and Home totals convert non-USD spending to USD with these rates.
- New wallet kind **Investment**: value updated by hand, counts toward total
  worth, never toward spending or Safe-to-spend.
- Wallets hero card resized to the Home card's size.

### 5. Getting started
- Home shows a "Get started" checklist until done: add a wallet, set your plan,
  log your first spend. Each row jumps to the right screen.
- Every empty state has one action button saying what to do.

### 6. Gooey toasts
- One `showToast(context, message, {kind})` used for every confirmation/error
  (replacing SnackBars). Dark pill that grows out of a blob at the top, with a
  soft liquid morph, auto-dismisses, swipe to dismiss.

### 7. Blob avatars
- Deterministic gradient-blob avatar from the account email (same email, same
  blob), used on Profile and the Home header.

### 8. Profile settings
- Main currency and exchange rates (live + override), daily reminder time,
  nightly reflection on/off, payday (day the month starts), fingerprint lock
  (`local_auth`), change password, delete account (asks first; server endpoint added).

## Non-goals
- Syncing photos; trading or live prices for investments; multi-currency budgets.

## Left to the builder
Exact rates endpoint (must be free, no key, include ZAR; ZWG may need manual
rate), animation timings, which screens get which empty-state copy.

## Order of work
1 Home card + graph + Recent · 2 Budget plan move · 3 card sizes · 4 toasts +
avatars · 5 wishlist photos · 6 currencies + investment · 7 getting started ·
8 Profile settings. Each step tested, committed, and pushed; install at the end.
