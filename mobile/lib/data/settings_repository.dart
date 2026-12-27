import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../domain/models.dart';

class SettingsRepository {
  SettingsRepository(this._prefs);
  final SharedPreferences _prefs;

  static const _key = 'budget_settings_v2';

  BudgetSettings load() {
    final raw = _prefs.getString(_key);
    if (raw == null) return const BudgetSettings();
    return BudgetSettings.fromMap(jsonDecode(raw) as Map<String, Object?>);
  }

  Future<void> save(BudgetSettings settings) => _prefs.setString(_key, jsonEncode(settings.toMap()));
}
