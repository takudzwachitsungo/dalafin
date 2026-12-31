// Money helpers. All amounts in the app are integer cents.

/// Up to 12 whole digits (< $1 trillion) so cents never overflow.
final RegExp _amountPattern = RegExp(r'^\d{1,12}(\.\d{0,2})?$');

/// Parses user input like "12", "12.5", "0.05" into cents.
/// Returns null for anything that is not a non-negative amount with at most
/// two decimals. Uses integer math only.
int? parseToCents(String input) {
  if (!_amountPattern.hasMatch(input)) return null;
  final parts = input.split('.');
  final whole = int.parse(parts[0]);
  var frac = parts.length > 1 ? parts[1] : '';
  frac = frac.padRight(2, '0');
  return whole * 100 + int.parse(frac);
}

/// Formats cents as "$1,234.56" (negative: "-$0.50").
String formatCents(int cents) {
  final negative = cents < 0;
  final abs = cents.abs();
  final whole = (abs ~/ 100).toString();
  final frac = (abs % 100).toString().padLeft(2, '0');
  final buf = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) buf.write(',');
    buf.write(whole[i]);
  }
  return '${negative ? '-' : ''}\$$buf.$frac';
}

/// Converts cents to a double for display-only maths (e.g. charts, ratios).
double centsToDouble(int cents) => cents / 100.0;

const _symbols = {'ZWG': 'ZiG ', 'ZAR': 'R ', 'BWP': 'P ', 'GBP': '£', 'EUR': '€', 'ZMW': 'K ', 'MZN': 'MT '};

/// Formats cents in a wallet's currency: USD "$10.25", ZWG "ZiG 10.25",
/// ZAR "R 10.25", EUR "€10.25"; others as "KES 10.25".
String formatMoney(int cents, String currency) {
  if (currency == 'USD') return formatCents(cents);
  final symbol = _symbols[currency] ?? '$currency ';
  return '$symbol${formatCents(cents).replaceFirst(r'$', '')}';
}

final RegExp _pricePattern = RegExp(r'^\d{1,9}(\.\d{0,4})?$');

/// Parses a share price like "0.0221" into 1/10,000ths; null when it isn't one.
int? parsePriceE4(String input) {
  if (!_pricePattern.hasMatch(input)) return null;
  final parts = input.split('.');
  return int.parse(parts[0]) * 10000 + int.parse((parts.length > 1 ? parts[1] : '').padRight(4, '0'));
}

/// The whole price as typed: "0.0221", "1.40", "32.6995".
String priceText(int e4) {
  var frac = (e4 % 10000).toString().padLeft(4, '0');
  while (frac.length > 2 && frac.endsWith('0')) {
    frac = frac.substring(0, frac.length - 1);
  }
  return '${e4 ~/ 10000}.$frac';
}

/// A share price for reading: cents from 1.00 up ("ZiG 32.70"), up to four decimals below ("$0.0221").
String formatPrice(int e4, String currency) {
  if (e4 >= 10000 || e4 % 100 == 0) return formatMoney((e4 + 50) ~/ 100, currency);
  return formatMoney(0, currency).replaceFirst('0.00', priceText(e4));
}
