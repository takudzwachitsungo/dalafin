/// Wallet tariff schedules (see docs/TARIFF_FEE_ENGINE.md).
enum TariffType {
  none('none'),
  ecocashUsd('ecocash_usd'),
  ecocashZig('ecocash_zig'),
  imtt2Percent('imtt_2percent');

  const TariffType(this.key);
  final String key;

  static TariffType fromKey(String key) {
    for (final t in TariffType.values) {
      if (t.key == key) return t;
    }
    return TariffType.none;
  }
}

class TariffResult {
  final int feeCents;
  final int totalCents;
  const TariffResult(this.feeCents, this.totalCents);
}

class TariffCalculator {
  // EcoCash USD tiers: (upper bound inclusive in cents, fee in cents).
  static const List<(int, int)> _ecocashUsdTiers = [
    (200, 5),
    (500, 12),
    (1000, 25),
    (2000, 45),
    (5000, 95),
    (10000, 185),
  ];

  /// Percentage fee in basis points, rounded half-up to the cent.
  static int _percent(int amountCents, int basisPoints) =>
      (amountCents * basisPoints + 5000) ~/ 10000;

  static TariffResult calculate(int amountCents, TariffType type) {
    if (amountCents <= 0) return const TariffResult(0, 0);
    final fee = switch (type) {
      TariffType.ecocashUsd => _ecocashUsdFee(amountCents),
      TariffType.imtt2Percent => _percent(amountCents, 200),
      TariffType.ecocashZig => _percent(amountCents, 250),
      TariffType.none => 0,
    };
    return TariffResult(fee, amountCents + fee);
  }

  static int _ecocashUsdFee(int amountCents) {
    for (final (bound, fee) in _ecocashUsdTiers) {
      if (amountCents <= bound) return fee;
    }
    return _percent(amountCents, 200);
  }
}
