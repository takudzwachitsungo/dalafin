# 🗺️ Dalafin Implementation & Engineering Roadmap

**Goal:** Build and ship Dalafin as a production-grade, offline-first mobile financial companion for emerging markets.

---

## 🎯 Phase 1: Local Storage & Offline Database Engine
- **Target**: Ensure 100% offline data persistence on mobile devices.
- **Tasks**:
  - [x] Integrate `sqflite` local database in Flutter (`mobile/lib/core/storage/`), schema v2 in integer cents.
  - [x] Create local schemas for Accounts, Transactions, Wishlist Items, Day Closes, Category Limits and Reflections.
  - [ ] Recurring Bills schema and UI (moved to v2).
  - [x] Write local repositories + Riverpod providers for CRUD without network dependency.
  - [x] Onboarding, wallet transfers/income, editable history, on-device rollover and streaks, real reports.
  - [x] JSON backup/restore and CSV export.

---

## ⚡ Phase 2: Full API Integration & Auth Sync (v2)
- **Target**: Seamless sync between mobile app and FastAPI backend.
- **Tasks**:
  - [ ] Implement JWT Authentication screens (Login/Signup/Profile setup).
  - [ ] Connect `http` / `dio` HTTP client to FastAPI REST endpoints (`/auth`, `/accounts`, `/api/transactions`, `/wishlist`).
  - [ ] Build offline delta sync queue (`/api/v1/sync`) to push pending offline transactions when back online.

---

## 🧠 Phase 3: Adaptive Velocity Engine & Anomaly Flags
- **Target**: Real-time spending velocity monitoring and pacing alerts.
- **Tasks**:
  - [x] Implement spend velocity calculation in Flutter (FastAPI side pending).
  - [x] Add pacing warning banners (*"⚠️ Pacing Alert: 75% cap used before noon"*).
  - [ ] Implement day-of-week adaptive limit shift while maintaining monthly budget caps.

---

## 🔔 Phase 4: Local Notifications & Reminders
- **Target**: Proactive interventions and bill alerts.
- **Tasks**:
  - [ ] Integrate `flutter_local_notifications` package in mobile.
  - [ ] Schedule 1-2 day advance alerts for recurring bills (ZESA, Data, Rent).
  - [ ] Schedule 8:00 PM nightly reflection prompt notification.
  - [ ] Trigger notification when Wishlist Icebox cooldown timers expire.

---

## 🤖 Phase 5: Minimax AI Coach Integration (v2)
- **Target**: AI-driven emotional trigger detection and reflection feedback.
- **Tasks**:
  - [x] Save Nightly Reflections locally (v1).
  - [ ] Connect Nightly Reflection Dialog in Flutter to backend `/insights/analyze-reflection` endpoint.
  - [ ] Display extracted emotional triggers (*"Stress after work"*, *"Social pressure"*) and actionable advice.
  - [ ] Generate dynamic pre-purchase reflection questions for impulse purchases.

---

## 📦 Phase 6: Build & Production Release
- **Target**: Deliver production app packages.
- **Tasks**:
  - [ ] Configure Android release signing & generate `app-release.apk` / `app-release.aab`.
  - [ ] Configure iOS Xcode release bundle (`.ipa`).
  - [ ] Dockerize backend FastAPI server for deployment.
