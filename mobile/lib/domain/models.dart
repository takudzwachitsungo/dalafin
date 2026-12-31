import '../core/utils/tariff_calculator.dart';

// Domain models. Money is integer cents. Dates are stored as local ISO-8601
// strings (no timezone suffix) so string comparison orders them correctly.

String _iso(DateTime d) => d.toIso8601String();
DateTime _parse(Object? v) => DateTime.parse(v as String);
bool _bool(Object? v) => (v as int? ?? 0) == 1;

/// `yyyy-MM-dd` for a local date.
String dayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class Account {
  final String id;
  final String name;
  final String accountType; // cash | mobile_money | bank
  final String currency;
  final int openingBalanceCents;
  final TariffType tariff;
  final bool isActive;
  final DateTime createdAt;

  /// Rows sharing this id are one wallet (one row per currency); null: the row is its own wallet.
  final String? walletId;

  const Account({
    required this.id,
    required this.name,
    required this.accountType,
    this.currency = 'USD',
    required this.openingBalanceCents,
    this.tariff = TariffType.none,
    this.isActive = true,
    required this.createdAt,
    this.walletId,
  });

  Account copyWith(
          {String? name, int? openingBalanceCents, TariffType? tariff, bool? isActive, String? currency, String? walletId}) =>
      Account(
        id: id,
        name: name ?? this.name,
        accountType: accountType,
        currency: currency ?? this.currency,
        openingBalanceCents: openingBalanceCents ?? this.openingBalanceCents,
        tariff: tariff ?? this.tariff,
        isActive: isActive ?? this.isActive,
        createdAt: createdAt,
        walletId: walletId ?? this.walletId,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'account_type': accountType,
        'currency': currency,
        'opening_balance_cents': openingBalanceCents,
        'tariff': tariff.key,
        'is_active': isActive ? 1 : 0,
        'created_at': _iso(createdAt),
        'wallet_id': walletId,
      };

  factory Account.fromMap(Map<String, Object?> m) => Account(
        id: m['id'] as String,
        name: m['name'] as String,
        accountType: m['account_type'] as String,
        currency: m['currency'] as String,
        openingBalanceCents: m['opening_balance_cents'] as int,
        tariff: TariffType.fromKey(m['tariff'] as String),
        isActive: _bool(m['is_active']),
        createdAt: _parse(m['created_at']),
        walletId: m['wallet_id'] as String?,
      );
}

class AccountWithBalance {
  final Account account;
  final int balanceCents;
  const AccountWithBalance(this.account, this.balanceCents);
}

enum TxnType { expense, income, transfer }

class Txn {
  final String id;
  final TxnType type;
  final String accountId;
  final String? toAccountId;
  final int amountCents;
  final int feeCents;
  final String? category;
  final DateTime occurredAt;
  final bool isImpulse;
  final String? note;
  final String? emergencyReason;

  /// How it was paid (fee engine kind: merchant, send, swipe, …); null for old spends.
  final String? kind;

  /// Logged by a fixed-bill rule: the plan already took it off, so it isn't daily spending.
  final bool fixed;

  /// Round contributions and loans only move money, and the plan already took fixed bills
  /// off: none of them is daily spending.
  bool get countsAsSpending => type == TxnType.expense && kind != 'round' && kind != 'loan' && !fixed;

  const Txn({
    required this.id,
    required this.type,
    required this.accountId,
    this.toAccountId,
    required this.amountCents,
    this.feeCents = 0,
    this.category,
    required this.occurredAt,
    this.isImpulse = false,
    this.note,
    this.emergencyReason,
    this.kind,
    this.fixed = false,
  });

  int get totalCents => amountCents + feeCents;

  Txn copyWith({
    String? accountId,
    String? toAccountId,
    int? amountCents,
    int? feeCents,
    String? category,
    DateTime? occurredAt,
    bool? isImpulse,
    String? note,
    String? emergencyReason,
    String? kind,
    bool? fixed,
  }) =>
      Txn(
        id: id,
        type: type,
        accountId: accountId ?? this.accountId,
        toAccountId: toAccountId ?? this.toAccountId,
        amountCents: amountCents ?? this.amountCents,
        feeCents: feeCents ?? this.feeCents,
        category: category ?? this.category,
        occurredAt: occurredAt ?? this.occurredAt,
        isImpulse: isImpulse ?? this.isImpulse,
        note: note ?? this.note,
        emergencyReason: emergencyReason ?? this.emergencyReason,
        kind: kind ?? this.kind,
        fixed: fixed ?? this.fixed,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'type': type.name,
        'account_id': accountId,
        'to_account_id': toAccountId,
        'amount_cents': amountCents,
        'fee_cents': feeCents,
        'category': category,
        'occurred_at': _iso(occurredAt),
        'is_impulse': isImpulse ? 1 : 0,
        'note': note,
        'emergency_reason': emergencyReason,
        'kind': kind,
        'fixed': fixed ? 1 : 0,
      };

  factory Txn.fromMap(Map<String, Object?> m) => Txn(
        id: m['id'] as String,
        type: TxnType.values.byName(m['type'] as String),
        accountId: m['account_id'] as String,
        toAccountId: m['to_account_id'] as String?,
        amountCents: m['amount_cents'] as int,
        feeCents: m['fee_cents'] as int,
        category: m['category'] as String?,
        occurredAt: _parse(m['occurred_at']),
        isImpulse: _bool(m['is_impulse']),
        note: m['note'] as String?,
        emergencyReason: m['emergency_reason'] as String?,
        kind: m['kind'] as String?,
        fixed: _bool(m['fixed']),
      );
}

class WishlistItem {
  final String id;
  final String name;
  final int priceCents;
  final int cooldownDays;
  final DateTime addedAt;
  final String status; // waiting | purchased | let_go  (ready is computed)
  final DateTime? resolvedAt;

  /// A photo of the item, saved in the app's folder. May point at a file that is gone.
  final String? photoPath;

  const WishlistItem({
    required this.id,
    required this.name,
    required this.priceCents,
    required this.cooldownDays,
    required this.addedAt,
    this.status = 'waiting',
    this.resolvedAt,
    this.photoPath,
  });

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'price_cents': priceCents,
        'cooldown_days': cooldownDays,
        'added_at': _iso(addedAt),
        'status': status,
        'resolved_at': resolvedAt == null ? null : _iso(resolvedAt!),
        'photo_path': photoPath,
      };

  factory WishlistItem.fromMap(Map<String, Object?> m) => WishlistItem(
        id: m['id'] as String,
        name: m['name'] as String,
        priceCents: m['price_cents'] as int,
        cooldownDays: m['cooldown_days'] as int,
        addedAt: _parse(m['added_at']),
        status: m['status'] as String,
        resolvedAt: m['resolved_at'] == null ? null : _parse(m['resolved_at']),
        photoPath: m['photo_path'] as String?,
      );
}

class DayClose {
  final String date;
  final int limitCents;
  final int spentCents;
  final int rolloverInCents;
  final int rolloverOutCents;
  final bool wasSafe;

  const DayClose({
    required this.date,
    required this.limitCents,
    required this.spentCents,
    required this.rolloverInCents,
    required this.rolloverOutCents,
    required this.wasSafe,
  });

  int get availableCents => limitCents + rolloverInCents;

  Map<String, Object?> toMap() => {
        'date': date,
        'limit_cents': limitCents,
        'spent_cents': spentCents,
        'rollover_in_cents': rolloverInCents,
        'rollover_out_cents': rolloverOutCents,
        'was_safe': wasSafe ? 1 : 0,
      };

  factory DayClose.fromMap(Map<String, Object?> m) => DayClose(
        date: m['date'] as String,
        limitCents: m['limit_cents'] as int,
        spentCents: m['spent_cents'] as int,
        rolloverInCents: m['rollover_in_cents'] as int,
        rolloverOutCents: m['rollover_out_cents'] as int,
        wasSafe: _bool(m['was_safe']),
      );
}

class BudgetSettings {
  final int monthlyIncomeCents;
  final int fixedExpensesCents;
  final int savingsTargetCents;
  final bool onboarded;
  final DateTime? startDate;

  const BudgetSettings({
    this.monthlyIncomeCents = 0,
    this.fixedExpensesCents = 0,
    this.savingsTargetCents = 0,
    this.onboarded = false,
    this.startDate,
  });

  BudgetSettings copyWith({
    int? monthlyIncomeCents,
    int? fixedExpensesCents,
    int? savingsTargetCents,
    bool? onboarded,
    DateTime? startDate,
  }) =>
      BudgetSettings(
        monthlyIncomeCents: monthlyIncomeCents ?? this.monthlyIncomeCents,
        fixedExpensesCents: fixedExpensesCents ?? this.fixedExpensesCents,
        savingsTargetCents: savingsTargetCents ?? this.savingsTargetCents,
        onboarded: onboarded ?? this.onboarded,
        startDate: startDate ?? this.startDate,
      );

  Map<String, Object?> toMap() => {
        'monthly_income_cents': monthlyIncomeCents,
        'fixed_expenses_cents': fixedExpensesCents,
        'savings_target_cents': savingsTargetCents,
        'onboarded': onboarded,
        'start_date': startDate == null ? null : dayKey(startDate!),
      };

  factory BudgetSettings.fromMap(Map<String, Object?> m) => BudgetSettings(
        monthlyIncomeCents: m['monthly_income_cents'] as int? ?? 0,
        fixedExpensesCents: m['fixed_expenses_cents'] as int? ?? 0,
        savingsTargetCents: m['savings_target_cents'] as int? ?? 0,
        onboarded: m['onboarded'] as bool? ?? false,
        startDate: m['start_date'] == null ? null : DateTime.parse(m['start_date'] as String),
      );
}

class Reflection {
  final String id;
  final String date; // yyyy-MM-dd
  final String mood;
  final String? note;
  final DateTime createdAt;

  const Reflection({required this.id, required this.date, required this.mood, this.note, required this.createdAt});

  Map<String, Object?> toMap() =>
      {'id': id, 'date': date, 'mood': mood, 'note': note, 'created_at': _iso(createdAt)};

  factory Reflection.fromMap(Map<String, Object?> m) => Reflection(
        id: m['id'] as String,
        date: m['date'] as String,
        mood: m['mood'] as String,
        note: m['note'] as String?,
        createdAt: _parse(m['created_at']),
      );
}
