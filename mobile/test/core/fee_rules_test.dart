import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dalafin/core/fees/fee_engine.dart';
import 'package:dalafin/core/fees/fee_rules_provider.dart';

class FakeApi implements TariffsApi {
  int status = 200;
  Map<String, dynamic>? body;
  bool offline = false;
  int calls = 0;
  String? sentEtag;

  @override
  Future<TariffsResponse> fetch(String? etag) async {
    calls++;
    sentEtag = etag;
    if (offline) throw Exception('offline');
    return TariffsResponse(status, body == null ? null : '"${body!['version']}"', body);
  }
}

void main() {
  final bundled = FeeRules.fromJson(jsonDecode(File('assets/fees/tariffs.json').readAsStringSync()) as Map<String, dynamic>);
  Map<String, dynamic> newer(int version) =>
      {...jsonDecode(File('assets/fees/tariffs.json').readAsStringSync()) as Map<String, dynamic>, 'version': version};
  var now = DateTime(2026, 12, 27, 9);
  late SharedPreferences prefs;
  late FakeApi api;
  FeeRulesNotifier make() => FeeRulesNotifier(prefs, api, () => now, bundled);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    api = FakeApi();
    now = DateTime(2026, 12, 27, 9);
  });

  test('uses_bundled_table_offline', () async {
    api.offline = true;
    final n = make();
    expect(await n.refreshIfStale(), isFalse);
    expect(n.state.version, 2026123101);
  });

  test('takes_newer_server_table', () async {
    api.body = newer(2027010101);
    final n = make();
    expect(await n.refreshIfStale(), isTrue);
    expect(n.state.version, 2027010101);
    expect(prefs.getString('fee_rules_etag'), '"2027010101"');
    expect(make().state.version, 2027010101, reason: 'cached copy wins over the bundled one next launch');
  });

  test('ignores_bad_or_older_tables', () async {
    api.body = {'version': 2026122901, 'rules': 3};
    final n = make();
    expect(await n.refreshIfStale(force: true), isFalse);
    api.body = newer(2026010101);
    expect(await n.refreshIfStale(force: true), isFalse);
    expect(n.state.version, 2026123101);
    expect(prefs.getString('fee_rules_json'), isNull);
  });

  test('not_modified_keeps_cached', () async {
    api.body = newer(2027010101);
    final n = make();
    await n.refreshIfStale();
    api.status = 304;
    api.body = null;
    now = now.add(const Duration(days: 2));
    expect(await n.refreshIfStale(), isFalse);
    expect(api.sentEtag, '"2027010101"');
    expect(n.state.version, 2027010101);
    expect(prefs.getString('fee_rules_at'), now.toIso8601String());
  });

  test('refreshes_once_a_day', () async {
    api.body = newer(2027010101);
    final n = make();
    await n.refreshIfStale();
    await n.refreshIfStale();
    expect(api.calls, 1);
  });

  test('older_cached_copy_loses_to_newer_bundle', () async {
    SharedPreferences.setMockInitialValues({'fee_rules_json': jsonEncode(newer(2025010101))});
    prefs = await SharedPreferences.getInstance();
    expect(make().state.version, 2026123101);
  });
}
