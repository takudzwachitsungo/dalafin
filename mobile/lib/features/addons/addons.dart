import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/providers.dart';

/// Optional features most people don't need. Off until switched on in Profile;
/// switching one off hides it and keeps its data.
class Addons {
  const Addons({this.investments = false, this.rounds = false});
  final bool investments;
  final bool rounds;
}

class AddonsNotifier extends StateNotifier<Addons> {
  AddonsNotifier(this._prefs)
      : super(Addons(
          investments: _prefs.getBool(investmentsKey) ?? false,
          rounds: _prefs.getBool(roundsKey) ?? false,
        ));
  final SharedPreferences _prefs;

  static const investmentsKey = 'addon_investments';
  static const roundsKey = 'addon_rounds';

  Future<void> setInvestments(bool on) async {
    state = Addons(investments: on, rounds: state.rounds);
    await _prefs.setBool(investmentsKey, on);
  }

  Future<void> setRounds(bool on) async {
    state = Addons(investments: state.investments, rounds: on);
    await _prefs.setBool(roundsKey, on);
  }
}

final addonsProvider =
    StateNotifierProvider<AddonsNotifier, Addons>((ref) => AddonsNotifier(ref.watch(sharedPrefsProvider)));
