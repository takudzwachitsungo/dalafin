import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/auth/auth.dart';
import '../../core/providers.dart';
import '../../domain/portfolio.dart';

/// The latest ZSE and VFEX closing board, as the server last gave it.
class PricesBoard {
  const PricesBoard({this.fetchedAt, this.boards = const {}, this.quotes = const {}});
  final DateTime? fetchedAt;

  /// Each exchange's newest board date.
  final Map<String, DateTime> boards;

  /// Keyed by [holdingKey].
  final Map<String, SharePriceQuote> quotes;

  /// Throws on a malformed answer, so a bad reply never replaces good prices.
  factory PricesBoard.fromJson(Map<String, dynamic> j) {
    final quotes = <String, SharePriceQuote>{};
    for (final p in (j['prices'] as List).cast<Map<String, dynamic>>()) {
      final q = SharePriceQuote(
        exchange: p['exchange'] as String,
        symbol: p['symbol'] as String,
        name: p['name'] as String,
        closeCents: p['close_cents'] as int,
        closeE4: p['close_e4'] as int?, // older boards only have cents
        changeCents: p['change_cents'] as int,
        changeBp: p['change_bp'] as int,
        boardDate: DateTime.parse(p['board_date'] as String),
      );
      quotes[holdingKey(q.exchange, q.symbol)] = q;
    }
    final at = j['fetched_at'] as String?;
    return PricesBoard(
      fetchedAt: at == null ? null : DateTime.parse(at),
      boards: {
        for (final e in (j['boards'] as Map<String, dynamic>).entries) e.key: DateTime.parse(e.value as String)
      },
      quotes: quotes,
    );
  }
}

/// Board quotes with your typed prices on top (a typed price wins when it is as new or newer).
Map<String, SharePriceQuote> quotesWithTyped(PricesBoard board, Map<String, TypedPrice> typed) {
  final out = {...board.quotes};
  typed.forEach((key, t) {
    final q = mergeQuote(out[key], t);
    if (q != null) out[key] = q;
  });
  return out;
}

abstract class PricesApi {
  Future<Map<String, dynamic>> latest(String accessToken);

  /// Closing prices by date, in 1/10,000.
  Future<List<(DateTime, int)>> history(String accessToken, String exchange, String symbol, {int days = 365});
}

class HttpPricesApi implements PricesApi {
  HttpPricesApi(String baseUrl, {HttpClientAdapter? adapter})
      : _base = trimBase(baseUrl),
        _dio = apiDio(adapter: adapter);
  final String _base;
  final Dio _dio;

  Options _auth(String token) => Options(headers: {'Authorization': 'Bearer $token'});

  @override
  Future<Map<String, dynamic>> latest(String accessToken) async {
    try {
      final res = await _dio.get('$_base/api/v1/prices/latest', options: _auth(accessToken));
      return (res.data as Map).cast<String, dynamic>();
    } on DioException catch (e) {
      throw apiError(e, _base);
    }
  }

  @override
  Future<List<(DateTime, int)>> history(String accessToken, String exchange, String symbol, {int days = 365}) async {
    try {
      final res = await _dio.get('$_base/api/v1/prices/history',
          queryParameters: {'exchange': exchange, 'symbol': symbol, 'days': days}, options: _auth(accessToken));
      return [
        for (final r in (res.data as List).cast<Map>())
          (DateTime.parse(r['board_date'] as String), r['close_e4'] as int? ?? (r['close_cents'] as int) * 100)
      ];
    } on DioException catch (e) {
      throw apiError(e, _base);
    }
  }
}

const _jsonKey = 'share_prices_json';
const _atKey = 'share_prices_at';

/// Cached prices, refreshed from the server at most every 6 hours.
/// [_fetch] returns null when signed out.
class PricesNotifier extends StateNotifier<PricesBoard> {
  PricesNotifier(this._prefs, this._fetch, this._clock) : super(_load(_prefs));
  final SharedPreferences _prefs;
  final Future<Map<String, dynamic>?> Function() _fetch;
  final DateTime Function() _clock;

  static const maxAge = Duration(hours: 6);

  static PricesBoard _load(SharedPreferences prefs) {
    final raw = prefs.getString(_jsonKey);
    if (raw == null) return const PricesBoard();
    try {
      return PricesBoard.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const PricesBoard();
    }
  }

  Future<void> refreshIfStale({bool force = false}) async {
    final last = DateTime.tryParse(_prefs.getString(_atKey) ?? '');
    if (!force && last != null && _clock().difference(last) < maxAge) return;
    try {
      final json = await _fetch();
      if (json == null) return; // signed out: keep what we have
      final board = PricesBoard.fromJson(json);
      await _prefs.setString(_jsonKey, jsonEncode(json));
      await _prefs.setString(_atKey, _clock().toIso8601String());
      state = board;
    } catch (_) {
      // Offline, server down or a bad answer: keep the last good board.
    }
  }
}

final pricesApiProvider = Provider<PricesApi>((ref) => HttpPricesApi(ref.watch(serverUrlProvider)));

final pricesProvider = StateNotifierProvider<PricesNotifier, PricesBoard>((ref) {
  Future<Map<String, dynamic>?> fetch() async {
    if (!ref.read(authProvider).signedIn) return null;
    return ref.read(authProvider.notifier).authorized((t) => ref.read(pricesApiProvider).latest(t));
  }

  return PricesNotifier(ref.watch(sharedPrefsProvider), fetch, ref.watch(clockProvider));
});
