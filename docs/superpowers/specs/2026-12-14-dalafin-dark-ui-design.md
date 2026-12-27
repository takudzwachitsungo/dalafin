# Dalafin dark UI redesign — design

**Date:** 2026-12-14 · **Branch:** `feat/v1-local-first` (on top of the v1 local-first work)
**Reference:** Dribbble shot 27812394, "AI-Powered Personal Finance Management App" (Alamgir Hossain): Home, Nova AI chat and Budget screens.

## Why

The v1 UI is functionally complete but looks generic, with stock web colours, flat white cards and a default Material bottom bar. The user wants it to look like a real, designed product. The reference shot is the bar.

## Goals

- Restyle every screen into one coherent dark design system that matches the reference.
  - The foundation: near-black background, lifted dark cards, very rounded corners, and a single lime accent.
  - The type: big tight numbers as the hero, quiet grey secondary text.
  - Charts are the main visuals.
- Replace the 5-tab Material bar with a floating pill nav plus a central lime "+" for Log Spend.
- Add an **Insights** tab: chat-style cards computed on the phone from the user's own data. This is the slot the v2 AI coach drops into.

## Non-goals

- Any change to behaviour, data, money maths or the day-close engine. All 99 existing tests keep passing (only selectors that point at old UI change).
- A light theme. Dark only (user approved).
- A real AI or network use. Insights are deterministic rules.
- New chart dependencies. Charts are drawn with `CustomPainter`.

## Anti-goals (a failure even if it "works")

- Looking like a Material template: default `AppBar`s, `ListTile` grey dividers, `BottomNavigationBar`, `ElevatedButton` defaults.
- Copying the reference's content or branding: no "Nova", no fake avatar photos, no invented balances. The style is borrowed, the content is Dalafin's.
- Lime used everywhere. It marks the one hero element and the active or primary action per screen. Other colours appear only in data (categories, status).
- Text that's hard to read: secondary text must stay readable on the dark surfaces.

## Approaches considered

1. **Token remap only:** recolour `AppColors` to dark values. Fast, but layouts stay generic. Rejected: it doesn't fix "looks like a template".
2. **Design system + rebuild every screen on it (chosen):** a `core/ui/` kit (tokens, cards, pill nav, buttons, stat text, charts), with each screen re-laid-out using the kit. More work, but it's the only option that yields the reference's look consistently.
3. **Adopt a UI package** (e.g. a ready-made dark finance kit or fl_chart): faster charts, but a heavier dependency and less control over the exact look. Rejected in favour of small custom painters.

## Design

### Tokens (`core/ui/tokens.dart`; `AppColors` re-pointed to them so untouched code turns dark too)

**Colours:**

| Role | Value |
|---|---|
| bg | `#0A0A0D` |
| surface | `#15151A` |
| surfaceHigh | `#1E1E25` |
| stroke | `#26262E` |
| lime (accent) | `#C8F04B` |
| onLime | `#0A0A0D` |
| purple | `#8B7CF6` |
| coral | `#FF7A59` |
| sky | `#4CC2F1` |
| amber | `#FFB547` |
| danger | `#FF5A5F` |
| text | `#F4F4F6` |
| text2 | `#8E8E99` |
| text3 | `#5E5E68` |

- Category colours are fixed per category: Food → coral, Transport → sky, Bills → purple, Shopping → amber, Entertainment → pink `#F472B6`, Health → teal `#2DD4BF`, Other → text2.
- Status: safe = lime, close = amber, over = danger.

**Shape and spacing:**
- Radii: card 24, hero 28, chip/pill 999, small 14.
- Spacing scale: 4/8/12/16/20/24/32.
- Cards have no shadows; a 1px `stroke` border on surface cards. The hero card is lime with no border.

**Type:** Inter (google_fonts, already a dependency).
- Hero number: 40 / w700 / letterSpacing −1.2.
- Screen title: 24 / w700.
- Card number: 26 / w700 / −0.6.
- Body: 14 / w500.
- Caption: 12 / w500 text2.
- Money uses tabular figures (`FontFeature.tabularFigures()`).

### Components (`core/ui/`)

- `DCard`: surface card, optional padding and tap.
- `HeroCard`: the lime card with its content.
- `PillNav`: the floating bottom pill.
  - 4 destinations: Home, Budget, Insights, Wallets.
  - The active one is a lime pill showing icon + label; the others are icon only.
  - A separate lime circular "+" sits beside the pill and opens Log Spend as a full-screen route.
- `ActionButton`: a round dark tile with a coloured icon and a caption below. Used for the quick actions row.
- `SegmentedPills`: Week/Month/Year-style segmented control.
- `CategoryBar`: icon tile, name, amount, thin coloured progress bar.
- `TxnRow`: icon or initial tile, title, caption, and a signed amount (income in lime, expenses in text).
- `PrimaryButton`: lime with dark text, full width, radius 999. `GhostButton`: surfaceHigh fill.
- `DSheet`: dark rounded bottom sheet with a grab handle.
- `DTextField`: filled surfaceHigh, no outline, radius 14.
- **Charts** (CustomPainter):
  - `SpendLine`: smooth area line with a lime stroke and gradient fill, a dot on today.
  - `BudgetRing`: thick segmented donut by category, with gaps between segments and the centre text supplied by the caller.
  - `HeatGrid`: rounded tiles in status colours.

### Navigation

- **Home:** the Today dashboard.
- **Budget:** the Reports screen restyled; the heat map and wins move under the ring.
- **"+":** Log Spend.
- **Insights:** new.
- **Wallets:** wallets, with Settings reached from its top-right gear.
- The Wishlist ("Icebox") is reached from a Home quick action and from an Insights card. History is reached from Home ("See all") and from a wallet card.

### Screens

- **Home:**
  - Header: a greeting ("Good morning") with a muted date, and a round button on the right for Settings.
  - **Hero lime card:** "Safe to spend today", then a hero number (available today), then a dark chip ("▲ +$X rollover" or "Over by $X"), and the streak "🔥 N days" on the right.
  - **Quick actions row:** Transfer, Income, Log spend, Icebox.
  - **Spending card:** "Spending · this week", the total, a `SegmentedPills` Week/Month toggle (the chip in the reference), and a `SpendLine` of daily spend.
  - **Recent:** the last 5 transactions (`TxnRow`), with a "See all" link to History.
  - Pace warnings show as a slim amber card under the hero.
- **Log Spend:**
  - Dark full screen with a close (×) button.
  - The amount is a huge number with the currency symbol in text2, and the fee and total line sits under it.
  - Wallet chips and category chips use pills; the selected one is lime-outlined or filled.
  - A custom dark keypad (round tiles), with a lime Save button at the bottom.
  - The Emergency Pause becomes a `DSheet` styled as a warning: an amber icon and a big countdown option.
- **Budget:**
  - Title "Budget", with a `SegmentedPills` Week/Month (Month by default).
  - A `BudgetRing` of spend by category, centre "Spent of $limit", the hero number, and an "N% · on track" chip.
  - `CategoryBar` per category; tap to set a limit (dark dialog).
  - Then a "This week" wins card and the heat map card.
- **Insights:**
  - A header with a lime-ringed sparkle avatar, "Dalafin Insights", and a muted caption "Based on your spending · on this phone".
  - A list of chat-style cards: a ✦ title, a sentence with highlighted numbers, and an optional before/after bar pair or action chips.
  - The action chips route to existing screens (e.g. "Set a food limit" → Budget, "Open Icebox" → Wishlist).
  - Empty state when there's too little data.
- **Wallets:**
  - Title, with a gear button that opens Settings.
  - Total (USD) as the hero number.
  - Each wallet is a dark card with its type icon, name, balance (danger if negative) and currency badge.
  - Transfer and Income as two ghost buttons; "Add wallet" as a dashed card.
- **History, Wishlist (Icebox), Settings, Onboarding, money sheet, reflection dialog:** restyled with the kit, with the same content and flows.
  - Onboarding gets a large hero number for the computed daily limit on its last page.
  - The Icebox shows a countdown ring per item.

### Insights rules (`domain/insights_engine.dart`, pure, unit-tested)

Input: this week's and last week's spend per category, the recent day closes, the streak, today's budget, and the wishlist.

Output: an ordered `List<Insight>` (kind, title, message spans with highlights, optional comparison bars, optional actions). Each rule fires only when its data exists:

1. **Category up week on week:** the biggest increase ≥ 20% and ≥ $5. "You spent **32% more** on Food & Dining than last week ($41 vs $31)." Comparison bars; action "Set a limit".
2. **Category down:** the biggest decrease ≥ 20%, praising it.
3. **Streak:** at ≥ 3 safe days in a row. "**5 days** under budget in a row."
4. **Rollover banked:** at ≥ the daily limit. "You've banked **$X** of rollover — tomorrow can be bigger."
5. **Icebox:** if there are items ready to decide on, "**N items** finished cooling off" with the action "Open Icebox". Otherwise, if saved > 0, "Letting go saved you **$X**".
6. **Over days:** if ≥ 2 of the last 7 days were over: "**N of the last 7 days** went over. Most went on Category."

At most 5 cards, ordered as above.

## Constraints

- Flutter 3.47.5, Riverpod 2, and the existing providers. No new runtime dependencies.
- Widget tests keep the `ThemeData.light()` override (no font fetch). Screens must read colours from tokens, not `Theme.of`, so tests still exercise the real styling.
- Existing widget `Key`s stay, so behaviour tests keep working. Tab-label selectors in tests are updated to the new nav.

## Left to the builder

- Exact icon choices (Material Symbols rounded where available).
- Small spacing and size tweaks to match the reference on a real 360–412dp phone.
- Animation polish (tab pill slide, hero number count-up) is optional and comes last.

## Known limitation

- google_fonts downloads Inter on first launch and falls back to the system font while offline. Bundling the font files means downloading them into `assets/`, which needs the user's go-ahead. Flagged, not done.
