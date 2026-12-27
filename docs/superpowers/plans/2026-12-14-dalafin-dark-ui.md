# Dalafin Dark UI Redesign Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Restyle every Dalafin screen into one dark design system modelled on the reference shot, with a floating pill nav, a central "+" button and a new on-device Insights tab.

**Architecture:**
- `core/ui/` holds the tokens, reusable widgets and CustomPainter charts.
- `AppColors` is re-pointed at the tokens, so any screen not yet rebuilt still turns dark.
- Screens are rebuilt one at a time on the kit, keeping every existing widget `Key` so the behaviour tests stay valid.
- Insights are a pure domain function fed by the existing repositories.

**Tech Stack:** Flutter 3.47.5, flutter_riverpod 2, google_fonts (Inter), CustomPainter. No new dependencies.

**Spec:** `docs/superpowers/specs/2026-12-14-dalafin-dark-ui-design.md`

## Global Constraints

- **Dark only.** Token values are exactly as listed in the spec's Tokens table: bg `#0A0A0D`, surface `#15151A`, surfaceHigh `#1E1E25`, stroke `#26262E`, lime `#C8F04B`, onLime `#0A0A0D`, purple `#8B7CF6`, coral `#FF7A59`, sky `#4CC2F1`, amber `#FFB547`, danger `#FF5A5F`, text `#F4F4F6`, text2 `#8E8E99`, text3 `#5E5E68`.
- **Category colours:** Food & Dining coral; Transport sky; Bills & Utilities purple; Shopping amber; Entertainment `#F472B6`; Health `#2DD4BF`; anything else text2.
- **Radii:** card 24, hero 28, pill 999, small 14.
- **Shadows and borders:** no shadows. Surface cards get a 1px stroke border.
- **Type:**
  - Hero number: 40 / w700 / −1.2.
  - Screen title: 24 / w700.
  - Card number: 26 / w700 / −0.6.
  - Body: 14 / w500.
  - Caption: 12 / w500 text2.
  - Money uses tabular figures.
- **Lime** marks only the hero element and the primary or active action on each screen.
- **No behaviour changes.** Every existing widget `Key` keeps working. Only tab-label selectors in tests change.
- **No reference content:** no "Nova", no avatars or photos, no invented figures.
- **Widget tests** keep the `appThemeProvider` override. Screens read colours from `DT` tokens, not `Theme.of`.

## Review Focus

1. **A brand-new user with no transactions.** Home, Budget and Insights render empty states, with no NaN, divide-by-zero or crash in `SpendLine` / `BudgetRing`.
2. **Very large amounts** (e.g. $1,234,567.89 available or a balance). Hero and card numbers shrink to fit rather than overflow.
3. **Long wallet or category names.** Rows ellipsize instead of overflowing.
4. **Negative wallet balance or an over-budget day.** Shown in danger colour, and the hero shows "Over by $X".
5. **Back button on Log Spend** (now a pushed route). It returns to the tab you were on without saving.

---

### Task 1: Tokens and dark theme

**Files:**
- Create: `mobile/lib/core/ui/tokens.dart`
- Modify: `mobile/lib/core/constants/app_colors.dart`, `mobile/lib/core/constants/app_theme.dart`, `mobile/lib/main.dart` (`appThemeProvider` → `AppTheme.darkTheme`)
- Test: `mobile/test/core/tokens_test.dart`

**Interfaces:**
- **Produces `DT`** (abstract final class) with:
  - colour constants: `bg`, `surface`, `surfaceHigh`, `stroke`, `lime`, `onLime`, `purple`, `coral`, `sky`, `amber`, `danger`, `text`, `text2`, `text3`, `pink`, `teal`
  - `Color categoryColor(String category)`
  - radii: `rCard`, `rHero`, `rSmall`
  - `TextStyle` getters: `hero`, `title`, `cardNumber`, `body`, `caption`, `label`, all using `FontFeature.tabularFigures()` and the Inter family via google_fonts (`GoogleFonts.inter(...)`)
- **`AppColors` re-pointed:** every existing name maps to the dark token closest in role:
  - background → bg; surface → surface; surfaceLight → surfaceHigh; glassBorder → stroke
  - safeGreen → lime; warningOrange → amber; dangerRed → danger
  - textPrimary → text; textSecondary → text2; textMuted → text3
  - the `*Bg` tints → the token at 12% alpha

- [ ] **Step 1: Write the failing tests**
  - `tokens_match_spec`: `DT.bg == Color(0xFF0A0A0D)`, `DT.lime == Color(0xFFC8F04B)`, `DT.categoryColor('Food & Dining') == DT.coral`, `DT.categoryColor('Weird') == DT.text2`.
  - `text_contrast_readable`: WCAG contrast ratio (computed with `Color.computeLuminance`) of `DT.text2` on `DT.surface` ≥ 4.5, and of `DT.onLime` on `DT.lime` ≥ 7.
  - `app_colors_are_dark`: `AppColors.background.computeLuminance() < 0.02`.
- [ ] **Step 2:** `flutter test test/core/tokens_test.dart`. Expected: FAIL (no `DT`).
- [ ] **Step 3: Implement.** `AppTheme.darkTheme`: `ThemeData.dark()` base, scaffold bg `DT.bg`, `ColorScheme.dark(primary: DT.lime, onPrimary: DT.onLime, surface: DT.surface, error: DT.danger)`, Inter text theme in `DT.text`, transparent `AppBar`, dialog/sheet/snackbar themes on `surfaceHigh`.
- [ ] **Step 4:** Run `flutter test`. Expected: all pass, including the 99 existing tests.
- [ ] **Step 5:** Commit `feat(ui): dark design tokens and theme`.

### Task 2: UI kit and charts

**Files:**
- Create: `mobile/lib/core/ui/kit.dart` (exports), `widgets.dart`, `charts.dart`
- Test: `mobile/test/core/ui_kit_test.dart`

**Interfaces (produces):**
- **Cards:**
  - `DCard({required Widget child, EdgeInsets padding = const EdgeInsets.all(20), VoidCallback? onTap, Color? color})`
  - `HeroCard({required Widget child})`, which is lime with radius `rHero`
- **Text:**
  - `MoneyText(int cents, {String currency = 'USD', TextStyle? style, bool signed = false})`. Uses `formatMoney`, wrapped in `FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft)`.
  - `SectionHeader(String title, {String? action, VoidCallback? onAction, Key? actionKey})`
- **Navigation:**
  - `PillNav({required int index, required List<PillNavItem> items, required ValueChanged<int> onTap, required VoidCallback onAdd})`
  - `PillNavItem(IconData icon, String label)`
  - The active item shows its label; the others are icon only, each with `Key('nav_<label lowercase>')`. The "+" has `Key('nav_add')`.
- **Actions and controls:**
  - `ActionButton({required IconData icon, required String label, required Color color, required VoidCallback onTap, Key? key})`
  - `SegmentedPills({required List<String> options, required int selected, required ValueChanged<int> onChanged})`
  - `PrimaryButton({required String label, VoidCallback? onPressed, Key? key})`. Disabled when `onPressed == null`: surfaceHigh with text3.
  - `GhostButton({required String label, IconData? icon, VoidCallback? onPressed, Key? key})`
  - `DTextField({required TextEditingController controller, required String label, Key? key, String? prefix, TextInputType? keyboardType, ValueChanged<String>? onChanged, int maxLines = 1})`
  - `Future<T?> showDSheet<T>(BuildContext, Widget child)`
- **Rows:**
  - `CategoryBar({required String category, required int spentCents, int? limitCents, int? maxCents, VoidCallback? onTap})`. The bar fills `spent / (limit ?? maxCents ?? spent)`, clamped to 0..1. Danger when over the limit.
  - `TxnRow({required String title, required String caption, required int cents, required String currency, required bool isIncome, Color? color, IconData? icon})`. Title ellipsized.
- **Charts:**
  - `SpendLine({required List<int> values, double height = 120})`. Smooth Catmull-Rom area line, lime stroke 2.5, lime→transparent fill, dot on the last point. Draws a flat baseline when values are empty or all zero.
  - `BudgetRing({required List<(Color, int)> segments, required Widget center, double size = 200})`. 18px stroke, 4° gaps, rounded caps. Draws a single stroke-coloured ring when the total is 0.
  - `HeatGrid({required List<(String, HeatStatus)> days})`, using `Key('heat_<date>')` per tile (the existing key).

- [ ] **Step 1: Write the failing widget tests** (each pumps the widget in `MaterialApp(theme: ThemeData.dark())`):
  - `pill_nav_taps`: tapping `nav_budget` calls `onTap(1)`; tapping `nav_add` calls `onAdd`; only the active label text is found.
  - `charts_handle_empty`: `SpendLine(values: [])`, `SpendLine(values: [0,0,0])` and `BudgetRing(segments: [], center: Text('x'))` pump with no exceptions (`tester.takeException()` is null).
  - `money_text_scales_down`: `SizedBox(width: 120, child: MoneyText(123456789, style: DT.hero))` gives no overflow exception.
  - `category_bar_over_limit_is_danger`: with spent 900 and limit 500, the bar's fill colour is `DT.danger` (find the `FractionallySizedBox`'s `ColoredBox`/`DecoratedBox` colour). A 60-character category name gives no overflow at 300 width.
- [ ] **Step 2:** Run the test. Expected: FAIL (imports missing).
- [ ] **Step 3: Implement** the widgets and painters (`shouldRepaint` compares inputs).
- [ ] **Step 4:** Run `flutter test test/core/ui_kit_test.dart`. Expected: PASS. Then `flutter analyze`: clean.
- [ ] **Step 5:** Commit `feat(ui): component kit and charts`.

### Task 3: Navigation shell

**Files:**
- Modify: `mobile/lib/main.dart` (`MainNavigationWrapper`)
- Create: `mobile/lib/features/insights/insights_screen.dart` (a temporary empty `Scaffold` titled "Insights" until Task 5)
- Test: `mobile/test/widget_test.dart`, `test/features/dashboard_test.dart`, `test/features/onboarding_test.dart` (update selectors)

**Interfaces:**
- Tabs, in order: Home (`TodayDashboardScreen`), Budget (`TrendsReportsScreen`), Insights (`InsightsScreen`), Wallets (`WalletsScreen`), shown in an `IndexedStack`.
- The `PillNav` floats at the bottom (`Scaffold.extendBody: true`, 16px margins, `SafeArea`).
- `nav_add` pushes `LogSpendScreen()` as a full-screen route (`fullscreenDialog: true`).
- The Wishlist tab is gone. It is reached from Home and Insights in later tasks.

- [ ] **Step 1: Update the tests.**
  - `widget_test` `onboarded_user_sees_main_tabs`: expect the keys `nav_home`, `nav_budget`, `nav_insights`, `nav_wallets` and `nav_add`.
  - New test `add_opens_log_spend_and_back_returns`: tap `nav_add`, expect `Key('save_expense')`; tap the close (`Key('close_log_spend')`) and expect `nav_home` again, with no transaction saved (Review Focus 5).
  - dashboard/onboarding selectors: `find.text('Today')` → `find.byKey(Key('nav_home'))`; "Log Spend" tab taps → `nav_add`.
- [ ] **Step 2:** Run the tests. Expected: FAIL.
- [ ] **Step 3: Implement.** `LogSpendScreen` gets a leading `IconButton(key: Key('close_log_spend'), icon: Icons.close)` that pops when it can.
- [ ] **Step 4:** Run `flutter test`. Expected: all pass.
- [ ] **Step 5:** Commit `feat(ui): floating pill navigation with add button`.

### Task 4: Insights engine

**Files:**
- Create: `mobile/lib/domain/insights_engine.dart`
- Test: `mobile/test/domain/insights_engine_test.dart`

**Interfaces (produces):**
- `enum InsightKind { categoryUp, categoryDown, streak, rollover, iceboxReady, iceboxSaved, overDays }`
- `class InsightAction { final String label; final String route; }`, where route is one of `'budget'`, `'icebox'`
- `class Insight`, with fields:
  - `final InsightKind kind`
  - `final String title`
  - `final List<(String text, bool highlight)> message`
  - `final (String, int, String, int)? compare` (labelA, centsA, labelB, centsB)
  - `final List<InsightAction> actions`
- `List<Insight> buildInsights({...})`, with named arguments:
  - `required Map<String,int> thisWeekByCategory`
  - `required Map<String,int> lastWeekByCategory`
  - `required List<DayClose> recentClosesNewestFirst`
  - `required int streak`
  - `required int rolloverCents`
  - `required int dailyLimitCents`
  - `required List<WishlistItem> wishlist`
  - `required DateTime now`
- **Rules, thresholds and order are exactly the spec's "Insights rules":**
  - up/down: ≥ 20% and ≥ 500 cents change, and the category had spend last week
  - streak: ≥ 3
  - rollover: ≥ the daily limit, when the limit > 0
  - icebox ready: `effectiveStatus == 'ready'`. Otherwise icebox saved: the let_go sum > 0.
  - over days: ≥ 2 of the 7 newest closes not safe; name the category with the most spend this week
  - Max 5 results.

- [ ] **Step 1: Write the failing tests:**
  - `empty_data_no_insights`: all empty, zero → `[]`.
  - `category_up_detected`: this week {Food 4100, Transport 1000}, last week {Food 3100, Transport 1000} → the first insight is categoryUp. Its message joined contains `'32% more'` (highlighted) and `'Food & Dining'`; compare = ('Last week', 3100, 'This week', 4100); actions = [label 'Set a limit', route 'budget'].
  - `small_change_ignored`: Food 3100 → 3400 (+9%) gives no category insight.
  - `new_category_not_up`: last week has no Food, this week Food 5000 → no categoryUp.
  - `streak_and_rollover`: streak 5, rollover 3000, limit 1500 → streak "5 days" and a rollover insight, in that order.
  - `icebox_ready_beats_saved`: one ready item plus let-go items → an iceboxReady with the action route 'icebox', and no iceboxSaved.
  - `capped_at_five`: data triggering every rule → length 5.
- [ ] **Step 2:** Run. Expected: FAIL.
- [ ] **Step 3:** Implement. Percent = `((this - last) * 100 / last).round()`.
- [ ] **Step 4:** Run. Expected: PASS.
- [ ] **Step 5:** Commit `feat: on-device insights engine`.

### Task 5: Insights screen

**Files:**
- Modify: `mobile/lib/features/insights/insights_screen.dart`
- Test: `mobile/test/features/insights_test.dart`

**Interfaces:**
- `final insightsProvider = FutureProvider<List<Insight>>`. It watches `dataVersionProvider` and builds the inputs from:
  - `TransactionRepository.expenseByCategory` for [now−7d, now) and [now−14d, now−7d)
  - `DayCloseService.recentCloses(7)`
  - `todayBudgetProvider`
  - `wishlistProvider`
- Header: a sparkle in a lime gradient ring, "Dalafin Insights", and the caption "Based on your spending · on this phone".
- Each card is a `DCard`: "✦ title", a `Text.rich` message with highlighted spans in lime (or coral for the danger kinds `categoryUp`/`overDays`), optional compare bars, and action chips keyed `insight_action_<route>`.
- Route 'icebox' pushes `WishlistScreen`. Route 'budget' asks the shell to switch tab, via a `ValueChanged<int>? onSwitchTab` passed down from `MainNavigationWrapper` (Budget = 1).
- The empty state reads "Log a few days of spending and your insights show up here."

- [ ] **Step 1: Write the failing tests:**
  - `empty_state_for_new_user`: harness with no transactions → the empty text is shown and there is no exception.
  - `shows_category_up_card`: seed expenses for last week (Food $31) and this week (Food $41) → `find.textContaining('32% more')` is found once.
  - `icebox_action_opens_wishlist`: seed a ready wishlist item, tap `insight_action_icebox` → `WishlistScreen` is found.
- [ ] **Step 2:** Run. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run `flutter test`. Expected: all pass.
- [ ] **Step 5:** Commit `feat(ui): insights tab`.

### Task 6: Home

**Files:**
- Modify: `mobile/lib/features/dashboard/presentation/screens/today_dashboard_screen.dart`
- Test: `mobile/test/features/dashboard_test.dart`

**Interfaces:**
- `final weekSpendProvider = FutureProvider<List<int>>`: spend for each of the last 7 days, oldest first, with today last.
  - Closed days come from `recentCloses(7)` (`spentCents`). Today comes from `todayBudgetProvider.spentCents`. Missing days count as 0.
- Layout per the spec's Home section:
  - Hero: "Safe to spend today", `MoneyText(available, style: DT.hero)`, then a dark chip, keyed `rollover_badge` when rollover > 0 (text "+$X rollover") or `over_badge` when available < spent (text "Over by $X"), then "🔥 N days".
  - Quick actions, keyed `qa_transfer`, `qa_income`, `qa_log`, `qa_icebox`.
  - `SectionHeader('Spending · this week')` with `SpendLine`.
  - `SectionHeader('Recent', action: 'See all', actionKey: Key('see_all_history'))` with the last 5 `TxnRow`s.
- Keep these keys: `spent_today`, `see_all_history`, `open_settings`.

- [ ] **Step 1: Write the failing tests:**
  - `over_budget_shows_over_badge`: limit $15, spend $20 today → `over_badge` contains "Over by $5.00".
  - `quick_action_icebox_opens_wishlist`: tap `qa_icebox` → `WishlistScreen` is found.
  - `large_available_fits`: settings income $90,000,000 → `tester.takeException()` is null.
  - Existing dashboard tests stay green.
- [ ] **Step 2:** Run. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run `flutter test`. Expected: all pass.
- [ ] **Step 5:** Commit `feat(ui): home screen`.

### Task 7: Log Spend

**Files:**
- Modify: `mobile/lib/features/log_spend/presentation/screens/log_spend_screen.dart`
- Test: `mobile/test/features/log_spend_test.dart` (existing tests must stay green)

**Interfaces:**
- Layout and keys:
  - Huge amount display, with the currency in text2 (keep the `ZiG` text).
  - A fee/total caption.
  - Wallet and category pill chips.
  - Before-You-Buy as a `DCard`.
  - Keypad tiles keyed `key_<k>`.
  - `PrimaryButton(key: Key('save_expense'))`.
- Emergency Pause:
  - A dark dialog with an amber icon and title "Emergency Pause".
  - `DTextField(key: Key('pause_reason'))`.
  - `GhostButton(key: Key('pause_wait'), label: 'Wait 24h')` and `PrimaryButton(key: Key('pause_override'))`.
- No logic changes.

- [ ] **Step 1:** Add the test `log_spend_dark_layout_keeps_keys`: pump, type 12.50, find `save_expense` enabled and the text "12.50".
- [ ] **Step 2:** Run. Expected: PASS before the change. This is a guard test; record it as a guard in the ledger.
- [ ] **Step 3:** Restyle.
- [ ] **Step 4:** Run `flutter test test/features/log_spend_test.dart`. Expected: all pass.
- [ ] **Step 5:** Commit `feat(ui): log spend screen`.

### Task 8: Budget

**Files:**
- Modify: `mobile/lib/features/reports/presentation/screens/trends_reports_screen.dart`
- Test: `mobile/test/features/reports_test.dart`

**Interfaces:**
- `reportProvider` gains a `ReportPeriod { week, month }` family parameter (default month), driven by `SegmentedPills` keyed `period_week` / `period_month`.
  - Category spend covers [monthStart, now+1d) for month and [now−6d at 00:00, now+1d) for week.
  - The budget limit for the ring centre is the daily limit × days in the period so far (month: days elapsed in the month; week: 7).
- Ring:
  - `BudgetRing` segments use `DT.categoryColor(category)`.
  - Centre: "Spent of $limit", `MoneyText(total)`, and a chip "N% · on track" (lime) or "N% · over" (danger). Shows "No spending yet" when the total is 0.
- Below the ring:
  - `CategoryBar`s, tap to set a limit (existing `_LimitDialog`, `limit_field`).
  - Wins card, then the heat map `HeatGrid`.

- [ ] **Step 1: Write the failing tests:**
  - `week_toggle_changes_totals`: Food $10 today and Food $40 twenty days ago (same month) → month shows $50.00 and, after tapping `period_week`, $10.00.
  - `empty_month_ring`: no data → "No spending yet" and no exception.
  - Existing reports tests stay green.
- [ ] **Step 2:** Run. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run `flutter test`. Expected: all pass.
- [ ] **Step 5:** Commit `feat(ui): budget screen with ring`.

### Task 9: Wallets, money sheet and Settings

**Files:**
- Modify: `mobile/lib/features/wallets/wallets_screen.dart`, `money_movement_sheet.dart`, `mobile/lib/features/settings/settings_screen.dart`
- Test: `test/features/wallets_test.dart`, `test/features/settings_test.dart`

**Interfaces:**
- **Wallets:**
  - Title "Wallets", with a gear `Key('open_settings_wallets')` that pushes `SettingsScreen`.
  - `MoneyText` USD total as the hero.
  - Wallet `DCard`s: type icon, name (ellipsized), balance (danger if negative), currency badge.
  - `GhostButton`s keyed `transfer` and `add_income`; a dashed "Add wallet" card keyed `add_wallet`.
- **Money sheet:** `showDSheet` with `DTextField`s keyed as now and `PrimaryButton(key: Key('mm_save'))`.
- **Settings:** `DTextField`s keyed as now, `PrimaryButton(settings_save)`, and `DCard` action rows keyed as now.

- [ ] **Step 1:** Add the test `settings_reachable_from_wallets`: tap `open_settings_wallets` → find `settings_income`. Also `long_wallet_name_no_overflow`: a 50-character wallet name → no exception.
- [ ] **Step 2:** Run. Expected: FAIL.
- [ ] **Step 3:** Restyle.
- [ ] **Step 4:** Run `flutter test`. Expected: all pass.
- [ ] **Step 5:** Commit `feat(ui): wallets, money sheet and settings`.

### Task 10: History, Icebox, Onboarding, Reflection

**Files:**
- Modify: `mobile/lib/features/history/history_screen.dart`, `wishlist/presentation/screens/wishlist_screen.dart`, `onboarding/onboarding_screen.dart`, `reflections/presentation/screens/nightly_reflection_dialog.dart`
- Test: the existing suites, plus `test/features/wishlist_test.dart`

**Interfaces:**
- **History:** day-grouped `TxnRow`s with a date header ("Today", "Yesterday", "Mon 8 Dec"). Keep `txn_<id>` on the Dismissible.
- **Icebox:**
  - Title "Icebox".
  - Each item is a `DCard` with a small ring showing cooldown progress (elapsed / cooldownDays), and "N days left" or "Ready".
  - Keep the keys `add_wishlist`, `wl_name`, `wl_price`, `letgo_<id>`, `buy_<id>`.
  - "Saved by letting go" sits in a `HeroCard`.
- **Onboarding:** dark pages, `DTextField`s keyed as now, `PrimaryButton`s `onboarding_next` / `onboarding_finish`. The last page shows the daily limit as `DT.hero` in a `HeroCard`.
- **Reflection dialog:** dark dialog, mood pills, and `DTextField`s keyed `reflection_regret` / `reflection_notes`.

- [ ] **Step 1:** Add the test `history_groups_by_day`: expenses today and yesterday → the texts "Today" and "Yesterday" are both found.
- [ ] **Step 2:** Run. Expected: FAIL.
- [ ] **Step 3:** Restyle all four.
- [ ] **Step 4:** Run `flutter analyze && flutter test`. Expected: clean and all pass.
- [ ] **Step 5:** Commit `feat(ui): history, icebox, onboarding and reflection`.

### Task 11: Docs, build and install

**Files:**
- Modify: `README.md` (Design System line → the dark tokens and pill nav; Insights listed), `docs/NEW_FEATURES.md` (add "10. Insights")

- [ ] **Step 1:** Update the docs.
- [ ] **Step 2:** Run `flutter build apk --debug`. Expected: "Built build\app\outputs\flutter-apk\app-debug.apk".
- [ ] **Step 3:** Run `flutter install -d RFCR30GC5MV --debug`. Expected: "Installing … app-debug.apk".
  - This replaces the app and clears its data; tell the user.
- [ ] **Step 4:** Commit `docs: dark UI and insights`.
