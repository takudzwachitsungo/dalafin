import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dalafin/core/bills/bill_catalog.dart';
import 'package:dalafin/core/ui/tokens.dart';
import 'package:dalafin/features/log_spend/presentation/screens/log_spend_screen.dart' show expenseCategories;

class FakeApi implements BillsApi {
  int status = 200;
  Map<String, dynamic>? body;
  bool offline = false;
  int calls = 0;
  String? sentEtag;

  @override
  Future<BillsResponse> fetch(String? etag) async {
    calls++;
    sentEtag = etag;
    if (offline) throw Exception('offline');
    return BillsResponse(status, body == null ? null : '"${body!['version']}"', body);
  }
}

String readBundled() => File('assets/bills/catalog.json').readAsStringSync();
Map<String, dynamic> bundledJson() => jsonDecode(readBundled()) as Map<String, dynamic>;

void main() {
  late SharedPreferences prefs;
  late FakeApi api;
  late DateTime now;
  BillCatalogNotifier make() => BillCatalogNotifier(prefs, api, () => now, BillCatalog.fromJson(bundledJson()));

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    api = FakeApi();
    now = DateTime(2026, 12, 30, 9);
  });

  test('bundled_catalog_matches_server_copy', () {
    final server = File('../backend/app/bills/catalog.json').readAsStringSync();
    expect(readBundled().replaceAll('\r\n', '\n'), server.replaceAll('\r\n', '\n'));
  });

  test('reads_services_plans_and_prices', () {
    final c = BillCatalog.fromJson(bundledJson());
    expect((c.version, c.checkedOn), (2, '2026-12-31'));
    final spotify = c.services.firstWhere((s) => s.id == 'spotify');
    expect((spotify.name, spotify.group, spotify.category, spotify.currency), ('Spotify', 'Music', 'Entertainment', 'USD'));
    expect(spotify.plans.map((p) => (p.name, p.priceCents)),
        [('Student', 169), ('Individual', 329), ('Duo', 449), ('Family', 579)]);
    final chatgpt = c.services.firstWhere((s) => s.id == 'chatgpt');
    expect(chatgpt.source, isNull);
    expect(chatgpt.plans.every((p) => p.priceCents == null), isTrue);
  });

  test('every_service_uses_a_category_the_app_has', () {
    for (final s in BillCatalog.fromJson(bundledJson()).services) {
      expect(expenseCategories, contains(s.category), reason: s.id);
      expect(DT.categoryIcon(s.category), isNot(DT.categoryIcon('Other')), reason: s.id);
    }
  });

  test('keeps_newer_server_catalog', () async {
    api.body = {...bundledJson(), 'version': 3, 'checked_on': '2027-02-01'};
    final n = make();
    expect(await n.refreshIfStale(), isTrue);
    expect((n.state.version, n.state.checkedOn), (3, '2027-02-01'));
    expect(make().state.version, 3, reason: 'the saved copy beats the bundled one next launch');
    expect(prefs.getString('bills_etag'), '"3"');
  });

  test('ignores_older_server_catalog', () async {
    api.body = {...bundledJson(), 'version': 0};
    final n = make();
    expect(await n.refreshIfStale(), isFalse);
    api.body = {'version': 9, 'services': 'nonsense'};
    expect(await n.refreshIfStale(force: true), isFalse);
    expect(n.state.version, 2);
    expect(prefs.getString('bills_json'), isNull);
  });

  test('offline_keeps_cached_catalog', () async {
    api.body = {...bundledJson(), 'version': 3};
    await make().refreshIfStale();
    api.offline = true;
    final n = make();
    expect(await n.refreshIfStale(force: true), isFalse);
    expect(n.state.version, 3);
  });

  test('asks_once_a_day', () async {
    api.body = {...bundledJson(), 'version': 3};
    final n = make();
    await n.refreshIfStale();
    await n.refreshIfStale();
    expect(api.calls, 1);
    now = now.add(const Duration(days: 1));
    await n.refreshIfStale();
    expect(api.calls, 2);
    expect(api.sentEtag, '"3"');
  });
}
