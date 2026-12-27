import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../auth/auth.dart';
import '../providers.dart';
import 'fee_engine.dart';

class TariffsResponse {
  const TariffsResponse(this.status, this.etag, this.body);
  final int status;
  final String? etag;
  final Map<String, dynamic>? body;
}

/// GET /api/v1/tariffs with If-None-Match.
abstract class TariffsApi {
  Future<TariffsResponse> fetch(String? etag);
}

class HttpTariffsApi implements TariffsApi {
  HttpTariffsApi(String baseUrl)
      : _dio = Dio(BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
          validateStatus: (s) => s != null && (s == 200 || s == 304),
        ));
  final Dio _dio;

  @override
  Future<TariffsResponse> fetch(String? etag) async {
    final res = await _dio.get<Map<String, dynamic>>('/api/v1/tariffs',
        options: Options(headers: {if (etag != null) 'If-None-Match': etag}));
    return TariffsResponse(res.statusCode ?? 0, res.headers.value('etag'), res.data);
  }
}

const _jsonKey = 'fee_rules_json';
const _etagKey = 'fee_rules_etag';
const _atKey = 'fee_rules_at';

/// The fee table in use: the newer of the bundled copy and the last server copy.
class FeeRulesNotifier extends StateNotifier<FeeRules> {
  FeeRulesNotifier(this._prefs, this._api, this._clock, FeeRules bundled) : super(_load(_prefs, bundled));
  final SharedPreferences _prefs;
  final TariffsApi _api;
  final DateTime Function() _clock;

  static FeeRules _load(SharedPreferences prefs, FeeRules bundled) {
    final raw = prefs.getString(_jsonKey);
    if (raw == null) return bundled;
    try {
      final cached = FeeRules.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      return cached.version > bundled.version ? cached : bundled;
    } catch (_) {
      return bundled;
    }
  }

  /// Asks the server at most once a day. A bad, older or unchanged table never
  /// replaces the one in use. Returns true when a newer table arrived.
  Future<bool> refreshIfStale({bool force = false}) async {
    final at = DateTime.tryParse(_prefs.getString(_atKey) ?? '');
    if (!force && at != null && _clock().difference(at) < const Duration(hours: 24)) return false;
    try {
      final res = await _api.fetch(_prefs.getString(_etagKey));
      await _prefs.setString(_atKey, _clock().toIso8601String());
      if (res.status != 200 || res.body == null) return false;
      final fresh = FeeRules.fromJson(res.body!);
      if (fresh.version <= state.version) return false;
      await _prefs.setString(_jsonKey, jsonEncode(res.body));
      if (res.etag != null) await _prefs.setString(_etagKey, res.etag!);
      state = fresh;
      return true;
    } catch (_) {
      return false;
    }
  }
}

/// Loads the table shipped with the app (before runApp).
Future<FeeRules> loadBundledFeeRules() async =>
    FeeRules.fromJson(jsonDecode(await rootBundle.loadString('assets/fees/tariffs.json')) as Map<String, dynamic>);

/// Overridden in main() with the bundled table.
final bundledFeeRulesProvider = Provider<FeeRules>((ref) => throw UnimplementedError('override with the bundled table'));

final tariffsApiProvider = Provider<TariffsApi>((ref) => HttpTariffsApi(ref.watch(serverUrlProvider)));

final feeRulesProvider = StateNotifierProvider<FeeRulesNotifier, FeeRules>((ref) => FeeRulesNotifier(
    ref.watch(sharedPrefsProvider), ref.watch(tariffsApiProvider), ref.watch(clockProvider), ref.watch(bundledFeeRulesProvider)));
