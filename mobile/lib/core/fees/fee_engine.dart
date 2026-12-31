import '../../domain/broker_fees.dart';
import '../utils/tariff_calculator.dart' show TariffType;

/// Fee engine v2: provider fee + IMTT by payment kind, from a versioned rule
/// table the server serves (backend/app/fees). Both sides run the same golden
/// cases, so a fee is the same on the phone and the server.
class FeeRules {
  const FeeRules({required this.version, required this.asOf, required this.source, required this.rules, this.shares = const ShareFees()});
  final int version;
  final String asOf;
  final String source;
  final List<Map<String, dynamic>> rules;

  /// Broker charges on share trades.
  final ShareFees shares;

  /// Throws [FormatException] when the table isn't shaped right.
  factory FeeRules.fromJson(Map<String, dynamic> json) {
    final version = json['version'];
    final rules = json['rules'];
    if (version is! int || rules is! List || rules.any((r) => r is! Map<String, dynamic>)) {
      throw const FormatException('Bad fee table');
    }
    for (final r in rules.cast<Map<String, dynamic>>()) {
      if (r['provider'] is! String || r['kind'] is! String || r['currency'] is! String) {
        throw const FormatException('Bad fee rule');
      }
      for (final part in ['fee', 'tax']) {
        if (r[part] != null && r[part] is! Map) throw const FormatException('Bad fee rule');
      }
    }
    return FeeRules(
      version: version,
      asOf: json['as_of'] as String? ?? '',
      source: json['source'] as String? ?? '',
      rules: rules.cast<Map<String, dynamic>>(),
      shares: ShareFees.fromJson(json['shares']),
    );
  }
}

class FeeQuote {
  const FeeQuote({
    required this.feeCents,
    required this.taxCents,
    required this.totalCents,
    required this.overLimit,
    required this.ruleFound,
    this.percentBp = 0,
    this.limitCents,
  });
  final int feeCents;
  final int taxCents;
  final int totalCents;
  final bool overLimit;
  final bool ruleFound;

  /// The provider's percentage, for the breakdown text.
  final int percentBp;
  final int? limitCents;

  /// Fee and tax together: what is stored on the transaction.
  int get chargeCents => feeCents + taxCents;
}

int _pct(int amount, int bp) => (amount * bp + 5000) ~/ 10000;

int _int(Object? v, [int fallback = 0]) => v is int ? v : fallback;

Map<String, dynamic>? _find(FeeRules rules, String provider, String kind, String currency) {
  Map<String, dynamic>? exact, wild;
  for (final r in rules.rules) {
    if (r['provider'] != provider || r['kind'] != kind) continue;
    if (r['currency'] == currency) {
      exact ??= r;
    } else if (r['currency'] == '*') {
      wild ??= r;
    }
  }
  return exact ?? wild;
}

/// The rate of the first band whose upper bound covers [amount]; above the
/// last band, the last rate. Bands are [[upper_cents, bp], ...].
int _bandBp(int amount, Object? bands, int fallback) {
  if (bands is! List || bands.isEmpty) return fallback;
  int? last;
  for (final b in bands) {
    if (b is! List || b.length != 2) continue;
    last = _int(b[1]);
    if (amount <= _int(b[0])) return last;
  }
  return last ?? fallback;
}

int _feeBp(int amount, Map<String, dynamic> fee) => _bandBp(amount, fee['bands'], _int(fee['percent_bp']));

int _fee(int amount, Map<String, dynamic> fee) {
  final tiers = fee['tiers'];
  if (tiers is List) {
    for (final t in tiers) {
      if (t is List && t.length == 2 && amount <= _int(t[0])) return _int(t[1]);
    }
  }
  var value = _pct(amount, _feeBp(amount, fee)) + _int(fee['flat_cents']);
  if (fee['min_cents'] is int && value < (fee['min_cents'] as int)) value = fee['min_cents'] as int;
  if (fee['max_cents'] is int && value > (fee['max_cents'] as int)) value = fee['max_cents'] as int;
  return value;
}

int _tax(int amount, Map<String, dynamic> tax) {
  final bp = _bandBp(amount, tax['bands'], _int(tax['imtt_bp']));
  if (bp == 0 || amount < _int(tax['exempt_below_cents'])) return 0;
  final value = _pct(amount, bp);
  final cap = tax['cap_cents'];
  return cap is int && value > cap ? cap : value;
}

FeeQuote quoteFee(FeeRules rules, int amountCents, String provider, String kind, String currency) {
  if (amountCents <= 0) {
    return const FeeQuote(feeCents: 0, taxCents: 0, totalCents: 0, overLimit: false, ruleFound: true);
  }
  final rule = _find(rules, provider, kind, currency);
  if (rule == null) {
    return FeeQuote(feeCents: 0, taxCents: 0, totalCents: amountCents, overLimit: false, ruleFound: false);
  }
  final feeSpec = (rule['fee'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
  final fee = _fee(amountCents, feeSpec);
  final tax = _tax(amountCents, (rule['tax'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{});
  final limit = rule['limit_cents'] is int ? rule['limit_cents'] as int : null;
  return FeeQuote(
    feeCents: fee,
    taxCents: tax,
    totalCents: amountCents + fee + tax,
    overLimit: limit != null && amountCents > limit,
    ruleFound: true,
    percentBp: _feeBp(amountCents, feeSpec),
    limitCents: limit,
  );
}

/// Which fee schedule a wallet's tariff follows.
String providerFor(TariffType t) => switch (t) {
      TariffType.ecocashUsd || TariffType.ecocashZig => 'ecocash',
      TariffType.imtt2Percent => 'bank',
      TariffType.none => 'cash',
    };

/// Fee and tax on paying [amountCents] the wallet's usual way.
int usualFeeCents(FeeRules rules, int amountCents, TariffType tariff, String currency) {
  final provider = providerFor(tariff);
  return quoteFee(rules, amountCents, provider, kindsFor(provider).first, currency).chargeCents;
}

/// Ways to pay from a provider; the first is the default.
List<String> kindsFor(String provider) => switch (provider) {
      'ecocash' => const ['merchant', 'send', 'bill', 'cash_out', 'to_bank'],
      'bank' => const ['swipe', 'transfer'],
      _ => const ['cash'],
    };

String kindLabel(String kind) => switch (kind) {
      'merchant' => 'Pay merchant',
      'send' => 'Send money',
      'bill' => 'Pay bill',
      'cash_out' => 'Cash out',
      'to_bank' => 'To bank',
      'swipe' => 'Card swipe',
      'transfer' => 'Bank transfer',
      'cash' => 'Cash',
      _ => kind,
    };

String providerLabel(String provider) => switch (provider) {
      'ecocash' => 'EcoCash',
      'bank' => 'Bank',
      'cash' => 'Cash',
      _ => provider,
    };

/// Kind for moving money between wallets.
String transferKindFor(String provider) => switch (provider) {
      'ecocash' => 'send',
      'bank' => 'transfer',
      _ => 'cash',
    };
