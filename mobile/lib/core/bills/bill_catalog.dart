import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../auth/auth.dart';
import '../providers.dart';

/// One package of a service: Spotify Family, DStv Select.
class BillPlan {
  const BillPlan({required this.id, required this.name, this.priceCents});
  final String id;
  final String name;

  /// A month's price, or null when none could be confirmed (the person types it).
  final int? priceCents;

  factory BillPlan.fromJson(Map<String, dynamic> j) =>
      BillPlan(id: j['id'] as String, name: j['name'] as String, priceCents: j['price_cents'] as int?);
}

/// Something people pay every month, and the plans it comes in.
class BillService {
  const BillService({
    required this.id,
    required this.name,
    required this.group,
    required this.category,
    required this.currency,
    required this.plans,
    this.source,
  });
  final String id;
  final String name;
  final String group;
  final String category;
  final String currency;

  /// Where the prices came from; null when it has none.
  final String? source;
  final List<BillPlan> plans;

  factory BillService.fromJson(Map<String, dynamic> j) => BillService(
        id: j['id'] as String,
        name: j['name'] as String,
        group: j['group'] as String,
        category: j['category'] as String,
        currency: j['currency'] as String,
        source: j['source'] as String?,
        plans: [for (final p in j['plans'] as List) BillPlan.fromJson(p as Map<String, dynamic>)],
      );
}

class BillCatalog {
  const BillCatalog({required this.version, required this.checkedOn, required this.services});
  final int version;

  /// The day the prices were looked up, YYYY-MM-DD.
  final String checkedOn;
  final List<BillService> services;

  factory BillCatalog.fromJson(Map<String, dynamic> j) => BillCatalog(
        version: j['version'] as int,
        checkedOn: j['checked_on'] as String,
        services: [for (final s in j['services'] as List) BillService.fromJson(s as Map<String, dynamic>)],
      );
}

class BillsResponse {
  const BillsResponse(this.status, this.etag, this.body);
  final int status;
  final String? etag;
  final Map<String, dynamic>? body;
}

/// GET /api/v1/bills with If-None-Match.
abstract class BillsApi {
  Future<BillsResponse> fetch(String? etag);
}

class HttpBillsApi implements BillsApi {
  HttpBillsApi(String baseUrl)
      : _dio = Dio(BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
          validateStatus: (s) => s != null && (s == 200 || s == 304),
        ));
  final Dio _dio;

  @override
  Future<BillsResponse> fetch(String? etag) async {
    final res = await _dio.get<Map<String, dynamic>>('/api/v1/bills',
        options: Options(headers: {if (etag != null) 'If-None-Match': etag}));
    return BillsResponse(res.statusCode ?? 0, res.headers.value('etag'), res.data);
  }
}

const _jsonKey = 'bills_json';
const _etagKey = 'bills_etag';
const _atKey = 'bills_at';

/// The catalog in use: the newer of the bundled copy and the last server copy.
class BillCatalogNotifier extends StateNotifier<BillCatalog> {
  BillCatalogNotifier(this._prefs, this._api, this._clock, BillCatalog bundled) : super(_load(_prefs, bundled));
  final SharedPreferences _prefs;
  final BillsApi _api;
  final DateTime Function() _clock;

  static BillCatalog _load(SharedPreferences prefs, BillCatalog bundled) {
    final raw = prefs.getString(_jsonKey);
    if (raw == null) return bundled;
    try {
      final cached = BillCatalog.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      return cached.version > bundled.version ? cached : bundled;
    } catch (_) {
      return bundled;
    }
  }

  /// Asks the server at most once a day. A bad, older or unchanged catalog never
  /// replaces the one in use. Returns true when a newer one arrived.
  Future<bool> refreshIfStale({bool force = false}) async {
    final at = DateTime.tryParse(_prefs.getString(_atKey) ?? '');
    if (!force && at != null && _clock().difference(at) < const Duration(hours: 24)) return false;
    try {
      final res = await _api.fetch(_prefs.getString(_etagKey));
      await _prefs.setString(_atKey, _clock().toIso8601String());
      if (res.status != 200 || res.body == null) return false;
      final fresh = BillCatalog.fromJson(res.body!);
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

/// Loads the catalog shipped with the app (before runApp).
Future<BillCatalog> loadBundledBillCatalog() async =>
    BillCatalog.fromJson(jsonDecode(await rootBundle.loadString('assets/bills/catalog.json')) as Map<String, dynamic>);

/// Overridden in main() with the bundled catalog.
final bundledBillCatalogProvider =
    Provider<BillCatalog>((ref) => throw UnimplementedError('override with the bundled catalog'));

final billsApiProvider = Provider<BillsApi>((ref) => HttpBillsApi(ref.watch(serverUrlProvider)));

final billCatalogProvider = StateNotifierProvider<BillCatalogNotifier, BillCatalog>((ref) => BillCatalogNotifier(
    ref.watch(sharedPrefsProvider),
    ref.watch(billsApiProvider),
    ref.watch(clockProvider),
    ref.watch(bundledBillCatalogProvider)));
