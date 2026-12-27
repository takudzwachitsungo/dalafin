# Dura polish round Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make every Home number meaningful, match the inspiration, and add photos, currencies, toasts, avatars, a getting-started path and fuller settings.

**Architecture:** Flutter + Riverpod, local SQLite (schema bump to v3), prefs for settings and cached rates. New pure helpers live in `lib/domain` (tested without widgets); screens consume them through providers. Platform features (camera, biometrics, network rates) sit behind small interfaces with fakes in `test/helpers`.

**Tech Stack:** Flutter 3.47, flutter_riverpod 2, sqflite, dio, iconsax_flutter; new: image_picker, local_auth (approved).

**Spec:** docs/superpowers/specs/2026-12-26-dura-polish-round-design.md

## Global Constraints
- Money is integer cents; budget currency is USD.
- Product name in copy: "Dura". Internal ids stay `dalafin`.
- Test commands: per folder with `-j 1`; `test/features` in two halves (`head -8` / `tail -n +9`).
- Commit trailer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`; push to `feat/v1-local-first` only.
- Only currency codes may be sent to the rates service.

## Review Focus
1. No spending last month (new user) → trend chip hidden, never "∞%" or "-100%".
2. Rates never fetched (offline first run) → non-USD spending excluded, not counted as 1:1.
3. Wishlist photo file deleted from disk → item shows the placeholder, no crash.
4. Biometrics unavailable on device → lock switch disabled with a reason, app never locks out.
5. Investment wallet → never offered in Log spend, never counted in spending.

---

### Task 1: Home card shows spending

**Files:** Create `lib/domain/month_spend.dart`; Modify `lib/data/transaction_repository.dart`, `lib/core/providers.dart`, `lib/features/dashboard/presentation/screens/today_dashboard_screen.dart`; Test `test/domain/month_spend_test.dart`, `test/features/dashboard_test.dart`.

**Interfaces:** Produces `int? trendPercent(int thisMonthToDate, int lastMonthToSameDay)` (null when last ≤ 0; rounded); `class MonthSpend {spentCents, lastMonthToDateCents, budgetCents, int? trend}`; `TransactionRepository.expenseBetween(DateTime from, DateTime to) → Future<int>`; `monthSpendProvider` (FutureProvider<MonthSpend>). Budget = income − fixed − savings (≥0). Last-month window = 1st of last month → same day-of-month (clamped to month length) +1 day.

- [ ] Test `trendPercent(1120,1000)==12`, `(800,1000)==-20`, `(500,0)==null`.
- [ ] Widget tests: `hero_spent` shows month total; `trend_chip` text `12% vs last month` with `Iconsax.arrow_up_3_copy` (down icon `arrow_down_copy` when less); no `trend_chip` without last-month data; `month_budget` text `of $450.00 budget`; `left_today` text `$X left today` / `Over by $X today`.
- [ ] Run → FAIL; implement; run → PASS.
- [ ] Re-check video frames (Home, Recent rows, spending graph) and adjust Recent rows and graph card to match.
- [ ] Commit.

### Task 2: Budget plan on the Budget tab
**Files:** Modify `trends_reports_screen.dart`, `settings_screen.dart`; Tests `test/features/budget_plan_test.dart`, update tests using `settings_income`.
- [ ] Test: Budget tab has `edit_plan`; tapping opens FormSheet with `settings_income`, `settings_fixed`, `settings_savings`; saving updates `settingsProvider`. Profile has no `settings_income`.
- [ ] FAIL → move the form → PASS → commit.

### Task 3: Equal hero card sizes
**Files:** `lib/core/ui/widgets.dart` (HeroCard gets `static const minHeight`), wallets/wishlist screens; Test `test/features/consistency_test.dart`.
- [ ] Test `hero_cards_same_height`: at 412×900, HeroCard height on Home == Wallets == Wishlist.
- [ ] FAIL → implement → PASS → commit.

### Task 4: Gooey toasts and blob avatars
**Files:** Create `lib/core/ui/toast.dart`, `lib/core/ui/blob_avatar.dart`; replace every `SnackBar`; avatar on Profile card and Home header. Tests `test/core/ui_kit_test.dart`.
**Interfaces:** `showToast(BuildContext, String, {ToastKind kind = ToastKind.info})`, `enum ToastKind {info, success, error}`; `BlobAvatar({required String seed, double size = 56})` with `static List<Color> paletteFor(String seed)` (deterministic, 3 colours).
- [ ] Tests: toast text appears (key `toast`), auto-hides after 3 s; `paletteFor('a@b.c')` equal on repeat and differs for another seed; no `SnackBar` widgets remain in `lib` (grep test optional, assert by widget in a flow).
- [ ] FAIL → implement (overlay entry, metaball blob morph via CustomPainter + AnimationController) → PASS → commit.

### Task 5: Wishlist photos
**Files:** pubspec (`image_picker`), Android/iOS permissions strings, `app_database.dart` (v3: `ALTER TABLE wishlist_items ADD COLUMN photo_path TEXT`), `models.dart`, `wishlist_repository.dart`, wishlist screen; Create `lib/core/media/photo_picker.dart`. Tests `test/data/app_database_test.dart`, `test/features/wishlist_test.dart`.
**Interfaces:** `abstract class PhotoPicker { Future<String?> pick(PhotoSource s); }`, `photoPickerProvider`; `WishlistItem.photoPath` (String?); `WishlistRepository.setPhoto(id, String? path)`.
- [ ] Tests: v2→v3 upgrade keeps rows and adds column; add item with photo (fake picker) shows `wish_photo_<id>`; missing file shows placeholder.
- [ ] FAIL → implement (copy into app documents `wishlist/<id>.jpg`) → PASS → commit.

### Task 6: Currencies, live rates, investment wallets
**Files:** Create `lib/core/money/rates.dart`; modify `transaction_repository.dart` (sum per currency), providers, wallets screen and add-wallet form, log spend wallet list, settings. Tests `test/core/rates_test.dart`, `test/features/wallets_test.dart`.
**Interfaces:** `abstract class RatesApi { Future<Map<String,double>> latestPerUsd(); }`, `HttpRatesApi` (`https://open.er-api.com/v6/latest/USD`); `class Rates { Map<String,double> perUsd; DateTime? fetchedAt; int? toUsdCents(int cents, String cur) }` (null when unknown); `RatesNotifier` with `refreshIfStale()` (24 h), `setOverride(cur, perUsd)`; prefs `rates_json`, `rates_at`, `rate_override_<CUR>`. Currencies: USD, ZWG, ZAR, BWP, GBP, EUR, ZMW, MZN, KES, NGN. Account type `investment`.
- [ ] Tests: conversion with override beating fetched; unknown currency → null (excluded); ZAR expense counts in Home month spend after rates load; investment wallet absent from Log spend and from spending; Wallets shows "Total worth" including investments.
- [ ] FAIL → implement → PASS → commit.

### Task 7: Getting started
**Files:** Home screen, Create `lib/features/dashboard/presentation/get_started.dart`; Test `test/features/get_started_test.dart`.
- [ ] Tests: new user sees `get_started` with rows `gs_spend` (Log your first spend), `gs_wish` (Add something to your wishlist), `gs_limit` (Set a category limit), `gs_reminder` (Turn on a daily reminder); rows tick when done; card hides when all done or `gs_dismiss` tapped (prefs `get_started_dismissed`).
- [ ] Empty states on Wishlist, Wallets, History have one action button.
- [ ] FAIL → implement → PASS → commit.

### Task 8: Profile settings
**Files:** settings screen, notification service, Create `lib/core/security/app_lock.dart`, `main.dart` lock gate; backend `auth.py` (`POST /auth/change-password`, `DELETE /auth/me`) + tests; `auth.dart` API methods.
**Interfaces:** `abstract class Biometrics { Future<bool> available(); Future<bool> authenticate(String reason); }`, `appLockProvider` (prefs `app_lock`); prefs `reminder_time` ("HH:mm" or absent), `reflection_on` (default true), `payday` (1–28, default 1); `AuthApi.changePassword(token, current, next)`, `AuthApi.deleteAccount(token, password)`.
- [ ] Backend tests: change-password needs correct current (400 otherwise), new one logs in; delete removes user + snapshot, then login 401.
- [ ] Widget tests: rows `set_reminder`, `set_reflection`, `set_payday`, `set_rates`, `set_lock` (disabled when unavailable), `change_password`, `delete_account` (confirm dialog then signed out); app locked on start when `app_lock` on and unlocks after fake auth.
- [ ] Payday shifts the month window used by Task 1's `MonthSpend` and the Budget tab.
- [ ] FAIL → implement → PASS → commit, then full suite, build, install.
