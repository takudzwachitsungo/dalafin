# 💎 Dalafin — Financial Discipline Companion & Wealth Trainer

Dalafin is a modern, offline-first mobile personal finance application and behavioral discipline trainer. Built specifically to help users in developing markets (such as Zimbabwe and across Africa) build healthy money habits, curb impulse spending, track multi-pocket funds (USD Cash, EcoCash, Bank Accounts), and automatically account for transaction fees and tariffs.

---

## ✨ Key Features

- 🏛️ **Multi-Pocket Wallets & Multi-Currency**: Track USD Cash, Mobile Money (EcoCash USD/ZiG), and Bank accounts with instant 100% offline logging.
- 💳 **Transaction Fee & Tariff Engine**: Automatically calculates and debits EcoCash tariffs, 2% IMTT bank transfer taxes, and transaction fees.
- ⚡ **Adaptive Daily Budget & Rollover**: Dynamic daily caps that adapt to spend velocity, carrying forward unspent funds as a rollover bonus (max 3 days).
- 🛡️ **Behavioral Impulse Shield**:
  - **Before-You-Buy Calculator**: Converts prices into hours of labor and 5-year investment opportunity cost.
  - **Emergency Pause ($50+)**: Wait 24 hours (the item goes to the Wishlist) or write a justification of at least 20 characters.
  - **Wishlist Cooldown Queue**: Scaled 14 to 45-day icebox for non-essentials.
- 🔁 **Wallet Transfers & Income**: Move money between wallets with the sending wallet's fee applied; log income into any wallet.
- 🔄 **Recurring Bills & Subscription Reminders** *(v2)*: Track rent, ZESA electricity tokens, data bundles, and subscriptions with due date notifications.
- ✨ **Insights**: Chat-style cards computed on the phone from your own spending (week-on-week changes, streaks, rollover, Icebox). The v2 AI coach will plug in here.
- 🌙 **Nightly Reflections**: 10-second evening check-in saved on the phone (Minimax AI analysis planned for v2).
- 💾 **Backup & Export**: JSON backup/restore and CSV export of all transactions.
- 📊 **30-Day Spending Heat Map & Milestone Celebrations**: Calendar heat maps, streak tracking, and celebratory confetti animations.

---

## 🛠️ Technology Stack

### Mobile App (`mobile/`)
- **Framework**: Flutter (iOS & Android)
- **Design System**: Dark UI (`mobile/lib/core/ui/`): near-black surfaces, one lime accent `#C8F04B`, Inter, floating pill navigation and custom-painted charts. Tokens are in `tokens.dart`.
- **State Management**: Riverpod (`flutter_riverpod`)
- **Local Database**: SQLite (`sqflite`); all money stored as integer cents, wallet balances computed from transactions
- **v1 is fully offline**: no account or network needed. Backend sync and the AI coach arrive in v2.

### Backend (`backend/`)
- **Framework**: FastAPI (Python)
- **Database**: PostgreSQL with SQLAlchemy ORM
- **AI Integration**: Minimax LLM API (`abab5.5-chat`)
- **Authentication**: JWT Auth with Bcrypt Hashing
- **Scheduler**: Background Cron Tasks (midnight rollover & recurring checks)

---

## 🚀 Getting Started

### 1. Backend Server Setup

```bash
cd backend
# Create python virtual environment
python -m venv venv
source venv/bin/activate  # On Windows: venv\Scripts\activate

# Install dependencies
pip install -r requirements.txt

# Run FastAPI server
uvicorn main:app --reload --port 8000
```

API documentation available at `http://localhost:8000/docs` (Swagger UI).

### 2. Flutter Mobile Setup

```bash
cd mobile
flutter pub get
flutter test      # unit + widget tests
flutter run
```

On Windows, Flutter needs **Developer Mode** enabled (symlink support) to build plugins.

---

## 📜 License

MIT License
