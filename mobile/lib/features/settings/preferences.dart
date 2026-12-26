import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/auth/auth.dart';
import '../../core/money/rates.dart';
import '../../core/notifications/reminders.dart';
import '../../core/providers.dart';
import '../../core/security/app_lock.dart';
import '../../core/sync/sync.dart';
import '../../core/ui/kit.dart';
import '../dashboard/presentation/get_started.dart';
import '../recurring/recurring.dart';
import '../recurring/recurring_screen.dart';

const reflectionOnKey = 'reflection_on';
const _reflectionHour = 21;

/// The daily spend reminder, as "HH:mm", or null when off. Prefs `reminder_time`.
class ReminderNotifier extends StateNotifier<String?> {
  ReminderNotifier(this._prefs, this._scheduler) : super(_prefs.getString(reminderTimeKey));
  final SharedPreferences _prefs;
  final ReminderScheduler _scheduler;

  Future<void> set(TimeOfDay? time) async {
    if (time == null) {
      state = null;
      await _prefs.remove(reminderTimeKey);
      await _scheduler.cancel(dailyReminderId);
      return;
    }
    final hhmm = '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    state = hhmm;
    await _prefs.setString(reminderTimeKey, hhmm);
    await _scheduler.scheduleDaily(dailyReminderId, time.hour, time.minute,
        title: 'Log today\'s spending', body: 'A minute now keeps your daily number honest.');
  }
}

final reminderProvider = StateNotifierProvider<ReminderNotifier, String?>(
    (ref) => ReminderNotifier(ref.watch(sharedPrefsProvider), ref.watch(reminderSchedulerProvider)));

/// The nightly reflection prompt at 21:00, on unless turned off. Prefs `reflection_on`.
class ReflectionReminderNotifier extends StateNotifier<bool> {
  ReflectionReminderNotifier(this._prefs, this._scheduler) : super(_prefs.getBool(reflectionOnKey) ?? true);
  final SharedPreferences _prefs;
  final ReminderScheduler _scheduler;

  /// Makes sure the phone's schedule matches the setting (run when the app opens).
  Future<void> apply() => state
      ? _scheduler.scheduleDaily(reflectionReminderId, _reflectionHour, 0,
          title: 'Nightly reflection', body: 'How did today go? Thirty seconds to look back.')
      : _scheduler.cancel(reflectionReminderId);

  Future<void> set(bool on) async {
    state = on;
    await _prefs.setBool(reflectionOnKey, on);
    await apply();
  }
}

final reflectionReminderProvider = StateNotifierProvider<ReflectionReminderNotifier, bool>(
    (ref) => ReflectionReminderNotifier(ref.watch(sharedPrefsProvider), ref.watch(reminderSchedulerProvider)));

String _ordinal(int d) {
  if (d >= 11 && d <= 13) return '${d}th';
  return switch (d % 10) { 1 => '${d}st', 2 => '${d}nd', 3 => '${d}rd', _ => '${d}th' };
}

/// Reminders, reflection, payday, exchange rates and the fingerprint lock.
class PreferencesCard extends ConsumerWidget {
  const PreferencesCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reminder = ref.watch(reminderProvider);
    final reflection = ref.watch(reflectionReminderProvider);
    final payday = ref.watch(paydayProvider);
    final rates = ref.watch(ratesProvider);
    final lockOn = ref.watch(appLockProvider);
    final canLock = ref.watch(biometricsAvailableProvider).valueOrNull;

    Future<void> pickReminder() async {
      final parts = (reminder ?? '19:30').split(':');
      final picked = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1])),
      );
      if (picked != null) await ref.read(reminderProvider.notifier).set(picked);
    }

    Future<void> toggleLock() async {
      if (canLock != true) return;
      if (lockOn) {
        await ref.read(appLockProvider.notifier).set(false);
        return;
      }
      final ok = await ref.read(biometricsProvider).authenticate('Confirm it\'s you to turn on the lock');
      if (ok) await ref.read(appLockProvider.notifier).set(true);
    }

    final updated = rates.fetchedAt;
    final ratesNote = updated == null
        ? 'Not updated yet'
        : 'Updated ${DateTime.now().difference(updated).inHours < 1 ? 'just now' : '${DateTime.now().difference(updated).inHours} h ago'}';

    final active = (ref.watch(recurringRulesProvider).valueOrNull ?? const []).where((r) => !r.paused).length;
    return GroupCard(children: [
      GroupRow(
        key: const Key('set_recurring'),
        icon: Iconsax.repeat_copy,
        color: DT.sky,
        title: 'Recurring spends',
        subtitle: active == 0 ? 'None yet' : '$active active',
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RecurringScreen())),
      ),
      GroupRow(
        key: const Key('set_reminder'),
        icon: Iconsax.notification_bing_copy,
        color: DT.amber,
        title: 'Daily reminder',
        subtitle: reminder == null ? 'Off' : 'Every day at $reminder',
        onTap: pickReminder,
        trailing: reminder == null
            ? null
            : TextButton(
                key: const Key('set_reminder_off'),
                onPressed: () => ref.read(reminderProvider.notifier).set(null),
                child: Text('Turn off', style: TextStyle(color: DT.text2, fontFamily: DT.font)),
              ),
      ),
      GroupRow(
        key: const Key('set_reflection'),
        icon: Iconsax.moon_copy,
        color: DT.purple,
        title: 'Nightly reflection',
        subtitle: reflection ? 'Every night at 21:00' : 'Off',
        onTap: () => ref.read(reflectionReminderProvider.notifier).set(!reflection),
        trailing: Switch(
          value: reflection,
          activeTrackColor: DT.lime,
          onChanged: (v) => ref.read(reflectionReminderProvider.notifier).set(v),
        ),
      ),
      GroupRow(
        key: const Key('set_payday'),
        icon: Iconsax.calendar_1_copy,
        color: DT.sky,
        title: 'Budget month',
        subtitle: 'Starts on the ${_ordinal(payday)}',
        onTap: () => _choosePayday(context, ref, payday),
      ),
      GroupRow(
        key: const Key('set_rates'),
        icon: Iconsax.convert_copy,
        color: DT.limeInk,
        title: 'Exchange rates',
        subtitle: ratesNote,
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RatesScreen())),
      ),
      GroupRow(
        key: const Key('set_lock'),
        icon: Iconsax.finger_scan_copy,
        color: DT.coral,
        title: 'Fingerprint lock',
        subtitle: canLock == false
            ? 'Not available on this phone'
            : (lockOn ? 'Asks for your fingerprint when Dura opens' : 'Off'),
        onTap: canLock == true ? toggleLock : null,
        trailing: Switch(
          value: lockOn,
          activeTrackColor: DT.lime,
          onChanged: canLock == true ? (_) => toggleLock() : null,
        ),
      ),
    ]);
  }

  Future<void> _choosePayday(BuildContext context, WidgetRef ref, int current) async {
    final day = await showDSheet<int>(
      context,
      SizedBox(
        height: 420,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
            child: Text('Which day does your money come in?', style: DT.label.copyWith(fontSize: 16)),
          ),
          Expanded(
            child: ListView(
              key: const Key('payday_list'),
              children: [
                for (var d = 1; d <= 28; d++)
                  ListTile(
                    key: Key('payday_$d'),
                    title: Text('The ${_ordinal(d)}', style: DT.body),
                    trailing: d == current ? Icon(Iconsax.tick_circle, color: DT.limeInk) : null,
                    onTap: () => Navigator.pop(context, d),
                  ),
              ],
            ),
          ),
        ]),
      ),
    );
    if (day != null) {
      await ref.read(paydayProvider.notifier).set(day);
      ref.read(dataVersionProvider.notifier).state++;
    }
  }
}

/// Today's rates per currency, with a place to type your own (it wins).
class RatesScreen extends ConsumerStatefulWidget {
  const RatesScreen({super.key});

  @override
  ConsumerState<RatesScreen> createState() => _RatesScreenState();
}

class _RatesScreenState extends ConsumerState<RatesScreen> {
  final _fields = <String, TextEditingController>{};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final rates = ref.read(ratesProvider);
    for (final c in supportedCurrencies.where((c) => c != 'USD')) {
      final own = rates.overrides[c];
      _fields[c] = TextEditingController(text: own == null ? '' : own.toString());
    }
  }

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final n = ref.read(ratesProvider.notifier);
    for (final e in _fields.entries) {
      final text = e.value.text.trim();
      await n.setOverride(e.key, text.isEmpty ? null : double.tryParse(text));
    }
    if (!mounted) return;
    showToast(context, 'Rates saved', kind: ToastKind.success);
    Navigator.pop(context);
  }

  Future<void> _refresh() async {
    setState(() => _busy = true);
    final ok = await ref.read(ratesProvider.notifier).refreshIfStale(force: true);
    if (!mounted) return;
    setState(() => _busy = false);
    showToast(context, ok ? 'Rates updated' : 'Couldn\'t reach the rates service. Using the last rates.',
        kind: ok ? ToastKind.success : ToastKind.error);
  }

  @override
  Widget build(BuildContext context) {
    final rates = ref.watch(ratesProvider);
    return Scaffold(
      backgroundColor: DT.bg,
      body: SafeArea(
        child: ListView(padding: pagePadding(), children: [
          PageHeader(
            title: 'Exchange rates',
            subtitle: 'Used to count other currencies in your USD budget',
            trailing: RoundIconButton(
              key: const Key('rates_refresh'),
              icon: Iconsax.refresh_copy,
              tooltip: 'Update now',
              onPressed: _busy ? null : _refresh,
            ),
          ),
          const SizedBox(height: 16),
          for (final c in _fields.keys) ...[
            DCard(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(c == 'ZWG' ? 'ZiG (ZWG)' : c, style: DT.label),
                    const SizedBox(height: 2),
                    Text(
                      rates.perUsd[c] == null ? 'No rate fetched' : '1 USD = ${rates.perUsd[c]!.toStringAsFixed(2)} $c',
                      style: DT.caption,
                    ),
                  ]),
                ),
                SizedBox(
                  width: 130,
                  child: DTextField(
                    key: Key('rate_$c'),
                    controller: _fields[c]!,
                    label: 'Your rate',
                    hint: rates.perUsd[c]?.toStringAsFixed(2) ?? '0.00',
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 8),
          PrimaryButton(buttonKey: const Key('rates_save'), label: 'Save rates', onPressed: _save),
        ]),
      ),
    );
  }
}

String _authMessage(Object e) => e is AuthException ? e.message : 'Something went wrong. Try again.';

/// Current and new password; the server checks the current one.
class ChangePasswordSheet extends ConsumerStatefulWidget {
  const ChangePasswordSheet({super.key});

  @override
  ConsumerState<ChangePasswordSheet> createState() => _ChangePasswordSheetState();
}

class _ChangePasswordSheetState extends ConsumerState<ChangePasswordSheet> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authProvider.notifier).changePassword(_current.text, _next.text);
      if (!mounted) return;
      showToast(context, 'Password changed', kind: ToastKind.success);
      Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => _error = _authMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final valid = _current.text.isNotEmpty && _next.text.length >= 8;
    return FormSheet(
      title: 'Change password',
      icon: Iconsax.key_copy,
      submitKey: const Key('cp_save'),
      submitLabel: 'Change password',
      onSubmit: valid && !_busy ? _save : null,
      children: [
        DTextField(
            key: const Key('cp_current'),
            controller: _current,
            label: 'Current password',
            password: true,
            onChanged: (_) => setState(() {})),
        DTextField(
          key: const Key('cp_new'),
          controller: _next,
          label: 'New password',
          hint: 'At least 8 characters',
          password: true,
          errorText: _error,
          onChanged: (_) => setState(() {}),
        ),
      ],
    );
  }
}

/// Deletes the account on the server after asking for the password again.
class DeleteAccountSheet extends ConsumerStatefulWidget {
  const DeleteAccountSheet({super.key});

  @override
  ConsumerState<DeleteAccountSheet> createState() => _DeleteAccountSheetState();
}

class _DeleteAccountSheetState extends ConsumerState<DeleteAccountSheet> {
  final _password = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final nav = Navigator.of(context);
    try {
      ref.read(syncProvider.notifier).reset();
      await ref.read(authProvider.notifier).deleteAccount(_password.text);
      nav.pop();
    } catch (e) {
      if (mounted) setState(() => _error = _authMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FormSheet(
        title: 'Delete account',
        icon: Iconsax.trash_copy,
        iconColor: DT.danger,
        submitKey: const Key('del_confirm'),
        submitLabel: 'Delete my account',
        onSubmit: _password.text.isNotEmpty && !_busy ? _delete : null,
        children: [
          Text(
            'This deletes your account and its synced copy for good. Wallets and spending on this phone stay '
            'until you remove the app.',
            style: DT.body.copyWith(color: DT.text2, height: 1.45),
          ),
          DTextField(
            key: const Key('del_password'),
            controller: _password,
            label: 'Password',
            password: true,
            errorText: _error,
            onChanged: (_) => setState(() {}),
          ),
        ],
      );
}
