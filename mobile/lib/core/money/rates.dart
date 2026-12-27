import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../providers.dart';

/// Currencies a wallet can hold. The budget is in USD; the rest convert at
/// today's rate (or a rate the person sets).
const supportedCurrencies = ['USD', 'ZWG', 'ZAR', 'BWP', 'GBP', 'EUR', 'ZMW', 'MZN', 'KES', 'NGN'];

/// Latest rates as units of each currency per 1 USD.
abstract class RatesApi {
  Future<Map<String, double>> latestPerUsd();
}

/// Free, keyless public rates. Only the base currency code is sent.
class HttpRatesApi implements RatesApi {
  HttpRatesApi([Dio? dio]) : _dio = dio ?? Dio(BaseOptions(connectTimeout: const Duration(seconds: 8)));
  final Dio _dio;

  @override
  Future<Map<String, double>> latestPerUsd() async {
    final res = await _dio.get<Map<String, dynamic>>('https://open.er-api.com/v6/latest/USD');
    final rates = res.data?['rates'] as Map<String, dynamic>? ?? const {};
    return {for (final e in rates.entries) e.key: (e.value as num).toDouble()};
  }
}

class Rates {
  const Rates({this.perUsd = const {}, this.overrides = const {}, this.fetchedAt});
  final Map<String, double> perUsd;

  /// Rates the person typed in; they win over fetched ones.
  final Map<String, double> overrides;
  final DateTime? fetchedAt;

  /// Units of [currency] per 1 USD, or null when unknown.
  double? rateFor(String currency) {
    if (currency == 'USD') return 1;
    final r = overrides[currency] ?? perUsd[currency];
    return r == null || r <= 0 ? null : r;
  }

  /// [cents] of [currency] in USD cents, or null when there is no rate
  /// (such money is left out of totals rather than counted 1:1).
  int? toUsdCents(int cents, String currency) {
    final r = rateFor(currency);
    return r == null ? null : (cents / r).round();
  }
}

const _ratesKey = 'rates_json';
const _ratesAtKey = 'rates_at';
const _overridePrefix = 'rate_override_';

class RatesNotifier extends StateNotifier<Rates> {
  RatesNotifier(this._prefs, this._api, this._clock) : super(_load(_prefs));
  final SharedPreferences _prefs;
  final RatesApi _api;
  final DateTime Function() _clock;

  static Rates _load(SharedPreferences prefs) {
    Map<String, double> fetched = const {};
    final raw = prefs.getString(_ratesKey);
    if (raw != null) {
      try {
        fetched = {for (final e in (jsonDecode(raw) as Map<String, dynamic>).entries) e.key: (e.value as num).toDouble()};
      } catch (_) {}
    }
    final overrides = <String, double>{
      for (final k in prefs.getKeys().where((k) => k.startsWith(_overridePrefix)))
        if (prefs.getDouble(k) != null) k.substring(_overridePrefix.length): prefs.getDouble(k)!,
    };
    final at = DateTime.tryParse(prefs.getString(_ratesAtKey) ?? '');
    return Rates(perUsd: fetched, overrides: overrides, fetchedAt: at);
  }

  /// Fetches new rates when the saved ones are missing or a day old. Offline,
  /// the last good rates stay. Returns true when new rates arrived.
  Future<bool> refreshIfStale({bool force = false}) async {
    final at = state.fetchedAt;
    if (!force && at != null && _clock().difference(at) < const Duration(hours: 24)) return false;
    try {
      final fresh = await _api.latestPerUsd();
      if (fresh.isEmpty) return false;
      final now = _clock();
      await _prefs.setString(_ratesKey, jsonEncode(fresh));
      await _prefs.setString(_ratesAtKey, now.toIso8601String());
      state = Rates(perUsd: fresh, overrides: state.overrides, fetchedAt: now);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Sets (or with null, clears) the person's own rate for [currency].
  Future<void> setOverride(String currency, double? perUsd) async {
    final overrides = Map<String, double>.of(state.overrides);
    if (perUsd == null || perUsd <= 0) {
      overrides.remove(currency);
      await _prefs.remove('$_overridePrefix$currency');
    } else {
      overrides[currency] = perUsd;
      await _prefs.setDouble('$_overridePrefix$currency', perUsd);
    }
    state = Rates(perUsd: state.perUsd, overrides: overrides, fetchedAt: state.fetchedAt);
  }
}

final ratesApiProvider = Provider<RatesApi>((ref) => HttpRatesApi());

final ratesProvider = StateNotifierProvider<RatesNotifier, Rates>(
    (ref) => RatesNotifier(ref.watch(sharedPrefsProvider), ref.watch(ratesApiProvider), ref.watch(clockProvider)));
