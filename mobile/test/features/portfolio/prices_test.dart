import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dalafin/domain/portfolio.dart';
import 'package:dalafin/features/portfolio/prices.dart';

Map<String, dynamic> board({int dlta = 326995}) => {
      'fetched_at': '2026-12-27T09:00:00+00:00',
      'source': 'EFE Securities price sheet',
      'boards': {'ZSE': '2026-12-24', 'VFEX': '2026-12-24'},
      'prices': [
        {'exchange': 'ZSE', 'symbol': 'DLTA', 'name': 'Delta Corporation Limited', 'close_cents': dlta,
         'change_cents': -58, 'change_bp': -2, 'board_date': '2026-12-24'},
        {'exchange': 'VFEX', 'symbol': 'CMC', 'name': 'Caledonia', 'close_cents': 2419,
         'change_cents': -38, 'change_bp': -153, 'board_date': '2026-12-24'},
      ],
    };

void main() {
  late SharedPreferences prefs;
  var now = DateTime(2026, 12, 27, 10);
  var calls = 0;
  Map<String, dynamic>? Function() serve = () => board();

  Future<Map<String, dynamic>?> fetch() async {
    calls++;
    return serve();
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    now = DateTime(2026, 12, 27, 10);
    calls = 0;
    serve = () => board();
  });

  test('caches_board_offline', () async {
    final n = PricesNotifier(prefs, fetch, () => now);
    expect(n.state.quotes, isEmpty);
    await n.refreshIfStale();
    expect(n.state.quotes['ZSE:DLTA']!.closeCents, 326995);
    expect(n.state.boards['VFEX'], DateTime(2026, 12, 24));
    final offline = PricesNotifier(prefs, () async => throw Exception('offline'), () => now);
    expect(offline.state.quotes['VFEX:CMC']!.changeBp, -153, reason: 'loaded from the cache');
  });

  test('refresh_at_most_every_six_hours', () async {
    final n = PricesNotifier(prefs, fetch, () => now);
    await n.refreshIfStale();
    now = now.add(const Duration(hours: 2));
    await n.refreshIfStale();
    expect(calls, 1);
    await n.refreshIfStale(force: true);
    expect(calls, 2);
    now = now.add(const Duration(hours: 7));
    serve = () => board(dlta: 330000);
    await n.refreshIfStale();
    expect(n.state.quotes['ZSE:DLTA']!.closeCents, 330000);
  });

  test('signed_out_or_failure_keeps_cache', () async {
    final n = PricesNotifier(prefs, fetch, () => now);
    await n.refreshIfStale();
    serve = () => null; // signed out
    await n.refreshIfStale(force: true);
    expect(n.state.quotes, hasLength(2));
    final broken = PricesNotifier(prefs, () async => {'prices': 'nope'}, () => now);
    await broken.refreshIfStale(force: true);
    expect(broken.state.quotes, hasLength(2), reason: 'a bad answer never wipes good prices');
  });

  test('typed_price_overrides', () async {
    final n = PricesNotifier(prefs, fetch, () => now);
    await n.refreshIfStale();
    final merged = quotesWithTyped(n.state, {
      'ZSE:DLTA': TypedPrice(exchange: 'ZSE', symbol: 'DLTA', date: DateTime(2026, 12, 27), priceCents: 340000),
      'ZSE:OLD': TypedPrice(exchange: 'ZSE', symbol: 'OLD', date: DateTime(2026, 1, 1), priceCents: 100),
    });
    expect(merged['ZSE:DLTA']!.closeCents, 340000);
    expect(merged['ZSE:DLTA']!.name, 'Delta Corporation Limited');
    expect(merged['ZSE:OLD']!.typed, isTrue);
    expect(merged['VFEX:CMC']!.closeCents, 2419);
  });
}
