import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dalafin/core/money/money.dart';
import 'package:dalafin/core/money/rates.dart';

class _Api implements RatesApi {
  _Api(this.answer);
  Map<String, double>? answer;
  int calls = 0;
  @override
  Future<Map<String, double>> latestPerUsd() async {
    calls++;
    final a = answer;
    if (a == null) throw Exception('offline');
    return a;
  }
}

void main() {
  test('converts_with_fetched_rate', () {
    const r = Rates(perUsd: {'ZAR': 18.5});
    expect(r.toUsdCents(1850, 'ZAR'), 100);
    expect(r.toUsdCents(1234, 'USD'), 1234);
  });

  test('override_beats_fetched_rate', () {
    const r = Rates(perUsd: {'ZAR': 18.5}, overrides: {'ZAR': 20});
    expect(r.toUsdCents(2000, 'ZAR'), 100);
  });

  test('unknown_currency_is_left_out', () {
    expect(const Rates().toUsdCents(500, 'ZAR'), isNull);
  });

  test('refresh_fetches_once_a_day_and_keeps_old_rates_offline', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    var now = DateTime(2026, 12, 1, 9);
    final api = _Api({'ZAR': 18.5});
    final n = RatesNotifier(prefs, api, () => now);
    await n.refreshIfStale();
    expect(n.state.rateFor('ZAR'), 18.5);
    expect(api.calls, 1);

    now = now.add(const Duration(hours: 5));
    await n.refreshIfStale();
    expect(api.calls, 1, reason: 'still fresh');

    now = now.add(const Duration(days: 1));
    api.answer = null;
    await n.refreshIfStale();
    expect(n.state.rateFor('ZAR'), 18.5, reason: 'offline keeps the last good rates');

    final reloaded = RatesNotifier(prefs, api, () => now);
    expect(reloaded.state.rateFor('ZAR'), 18.5, reason: 'saved in prefs');
  });

  test('override_is_saved_and_cleared', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final n = RatesNotifier(prefs, _Api({}), DateTime.now);
    await n.setOverride('ZWG', 26.8);
    expect(RatesNotifier(prefs, _Api({}), DateTime.now).state.rateFor('ZWG'), 26.8);
    await n.setOverride('ZWG', null);
    expect(n.state.rateFor('ZWG'), isNull);
  });

  test('formats_other_currencies', () {
    expect(formatMoney(1850, 'ZAR'), 'R 18.50');
    expect(formatMoney(1000, 'ZWG'), 'ZiG 10.00');
    expect(formatMoney(1000, 'EUR'), '€10.00');
    expect(formatMoney(1000, 'KES'), 'KES 10.00');
  });
}
