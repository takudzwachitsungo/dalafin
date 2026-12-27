import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../providers.dart';
import '../ui/kit.dart';

/// Fingerprint / face unlock.
abstract class Biometrics {
  Future<bool> available();
  Future<bool> authenticate(String reason);
}

class LocalBiometrics implements Biometrics {
  final _auth = LocalAuthentication();

  @override
  Future<bool> available() async {
    try {
      return await _auth.isDeviceSupported() && await _auth.canCheckBiometrics;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> authenticate(String reason) async {
    try {
      return await _auth.authenticate(localizedReason: reason);
    } catch (_) {
      return false;
    }
  }
}

final biometricsProvider = Provider<Biometrics>((ref) => LocalBiometrics());

/// Whether the device can lock the app at all.
final biometricsAvailableProvider = FutureProvider<bool>((ref) => ref.watch(biometricsProvider).available());

/// The person's choice to lock Dalafin with their fingerprint. Prefs `app_lock`.
class AppLockNotifier extends StateNotifier<bool> {
  AppLockNotifier(this._prefs) : super(_prefs.getBool('app_lock') ?? false);
  final SharedPreferences _prefs;

  Future<void> set(bool on) async {
    state = on;
    await _prefs.setBool('app_lock', on);
  }
}

final appLockProvider = StateNotifierProvider<AppLockNotifier, bool>((ref) => AppLockNotifier(ref.watch(sharedPrefsProvider)));

/// Covers [child] with a lock screen when the app lock is on: when the app opens,
/// and again when it comes back after being in the background.
class AppLockGate extends ConsumerStatefulWidget {
  const AppLockGate({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends ConsumerState<AppLockGate> with WidgetsBindingObserver {
  late bool _locked = ref.read(appLockProvider);
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The fingerprint prompt itself pauses the app; don't lock again because of it.
    if (state == AppLifecycleState.paused && !_asking && ref.read(appLockProvider)) {
      setState(() => _locked = true);
    }
  }

  Future<void> _unlock() async {
    _asking = true;
    final ok = await ref.read(biometricsProvider).authenticate('Unlock Dalafin');
    _asking = false;
    if (ok && mounted) setState(() => _locked = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!_locked) return widget.child;
    return Scaffold(
      key: const Key('lock_screen'),
      backgroundColor: DT.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(DT.gutter * 1.5),
          child: Column(children: [
            const Spacer(),
            IconTile(icon: Iconsax.finger_scan_copy, color: DT.limeInk, size: 72),
            const SizedBox(height: 20),
            Text('Dalafin is locked', style: DT.title),
            const SizedBox(height: 8),
            Text('Use your fingerprint to open it.', style: DT.body.copyWith(color: DT.text2)),
            const Spacer(),
            PrimaryButton(buttonKey: const Key('unlock'), label: 'Unlock', onPressed: _unlock),
          ]),
        ),
      ),
    );
  }
}
