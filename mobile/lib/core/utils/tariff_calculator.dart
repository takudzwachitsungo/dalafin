/// Which fee schedule a wallet follows. Fees themselves come from the fee
/// engine (lib/core/fees/fee_engine.dart); `providerFor` maps these to providers.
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
