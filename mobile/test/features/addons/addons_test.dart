import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dalafin/features/addons/addons.dart';

void main() {
  test('addons_off_by_default_and_remembered', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final n = AddonsNotifier(prefs);
    expect(n.state.investments, isFalse);
    expect(n.state.rounds, isFalse);
    await n.setInvestments(true);
    await n.setRounds(true);
    final again = AddonsNotifier(prefs);
    expect(again.state.investments, isTrue);
    expect(again.state.rounds, isTrue);
    await again.setRounds(false);
    expect(prefs.getBool('addon_rounds'), isFalse);
  });
}
