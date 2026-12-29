import '../core/utils/tariff_calculator.dart';
import 'models.dart';

/// One wallet as the person sees it: EcoCash with a USD and a ZiG balance.
/// Each balance is its own account row; rows sharing `walletId` are one wallet.
class Wallet {
  Wallet(this.id, this.balances);

  /// The group id (`walletId`), else the only row's id.
  final String id;

  /// USD first, then ZiG, then the rest by code.
  final List<AccountWithBalance> balances;

  String get name => balances.first.account.name;
  String get accountType => balances.first.account.accountType;
  bool get isDual => balances.length > 1;
  List<String> get currencies => [for (final b in balances) b.account.currency];

  AccountWithBalance? balanceIn(String currency) {
    for (final b in balances) {
      if (b.account.currency == currency) return b;
    }
    return null;
  }

  bool holds(String accountId) => balances.any((b) => b.account.id == accountId);
}

int _currencyRank(String c) => switch (c) {
      'USD' => 0,
      'ZWG' => 1,
      _ => 2,
    };

int _compareCurrency(String a, String b) {
  final r = _currencyRank(a).compareTo(_currencyRank(b));
  return r != 0 ? r : a.compareTo(b);
}

/// Groups balance rows into wallets, in the order each wallet's first row appears.
List<Wallet> groupWallets(List<AccountWithBalance> rows) {
  final groups = <String, List<AccountWithBalance>>{};
  for (final r in rows) {
    groups.putIfAbsent(r.account.walletId ?? r.account.id, () => []).add(r);
  }
  return [
    for (final e in groups.entries)
      Wallet(e.key, [...e.value]..sort((a, b) => _compareCurrency(a.account.currency, b.account.currency))),
  ];
}

/// The wallet holding [accountId], if any.
Wallet? walletOf(List<Wallet> wallets, String? accountId) {
  for (final w in wallets) {
    if (accountId != null && w.holds(accountId)) return w;
  }
  return null;
}

/// Sum of the balances held in [currency].
int totalIn(List<AccountWithBalance> rows, String currency) =>
    rows.where((r) => r.account.currency == currency).fold(0, (s, r) => s + r.balanceCents);

/// Fees a new balance gets by default: EcoCash tariffs on mobile money, IMTT on bank, none on cash.
TariffType defaultTariff(String accountType, String currency) => switch (accountType) {
      'mobile_money' => currency == 'ZWG' ? TariffType.ecocashZig : TariffType.ecocashUsd,
      'bank' => TariffType.imtt2Percent,
      _ => TariffType.none,
    };
