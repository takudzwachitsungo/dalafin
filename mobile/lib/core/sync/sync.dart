import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../auth/auth.dart';
import '../providers.dart';

/// The account's copy of this phone's data (`/api/v1/sync/snapshot`), as the app's backup JSON.
abstract class SnapshotApi {
  /// The saved backup, or null when the account has none yet.
  Future<String?> get(String accessToken);
  Future<void> put(String accessToken, String data);
}

class HttpSnapshotApi implements SnapshotApi {
  HttpSnapshotApi(String baseUrl, {HttpClientAdapter? adapter})
      : _base = trimBase(baseUrl),
        _dio = apiDio(adapter: adapter);
  final String _base;
  final Dio _dio;

  String get _url => '$_base/api/v1/sync/snapshot';
  Options _auth(String token) => Options(headers: {'Authorization': 'Bearer $token'}, contentType: Headers.jsonContentType);

  @override
  Future<String?> get(String accessToken) async {
    try {
      final res = await _dio.get(_url, options: _auth(accessToken));
      return (res.data as Map)['data'] as String?;
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return null;
      throw apiError(e, _base);
    }
  }

  @override
  Future<void> put(String accessToken, String data) async {
    try {
      await _dio.put(_url, data: {'data': data}, options: _auth(accessToken));
    } on DioException catch (e) {
      throw apiError(e, _base);
    }
  }
}

final snapshotApiProvider = Provider<SnapshotApi>((ref) => HttpSnapshotApi(ref.watch(serverUrlProvider)));

/// Push automatically after changes. Off in widget tests, which drive sync directly.
final autoSyncProvider = Provider<bool>((ref) => true);
const syncDebounce = Duration(seconds: 3);

enum SyncPhase { idle, syncing, done, failed, needsSignIn, otherAccount }

class SyncStatus {
  const SyncStatus(this.phase, {this.at, this.message});
  final SyncPhase phase;
  final DateTime? at;
  final String? message;
}

/// Keeps the account's copy up to date: pulls it onto a phone that has no data yet,
/// otherwise pushes this phone's data after each change. Last write wins.
class SyncService extends StateNotifier<SyncStatus> {
  SyncService(this._ref) : super(_initial(_ref)) {
    _ref.listen<int>(dataVersionProvider, (_, __) => _schedule());
  }

  final Ref _ref;
  Timer? _timer;
  String? _lastPushed;
  bool _busy = false;

  static const _lastKey = 'sync_last_at', _ownerKey = 'sync_owner';

  /// Set when the account's copy couldn't be fetched at sign in. Until a fetch
  /// works, nothing is sent, so a fresh setup can't overwrite saved data.
  static const _pullPendingKey = 'sync_pull_pending';

  static SyncStatus _initial(Ref ref) {
    final last = ref.read(sharedPrefsProvider).getString(_lastKey);
    final at = last == null ? null : DateTime.tryParse(last);
    return SyncStatus(at == null ? SyncPhase.idle : SyncPhase.done, at: at);
  }

  AuthController get _auth => _ref.read(authProvider.notifier);
  String get _email => _ref.read(authProvider).email;
  String? get _owner => _ref.read(sharedPrefsProvider).getString(_ownerKey);

  void _schedule() {
    if (!_ref.read(autoSyncProvider) || !_ref.read(authProvider).signedIn) return;
    _timer?.cancel();
    _timer = Timer(syncDebounce, () => push());
  }

  /// After signing in: a phone with no budget yet takes the account's data; a phone
  /// already in use sends its data up, unless it belongs to a different account.
  Future<void> afterSignIn() async {
    final onboarded = _ref.read(settingsProvider).onboarded;
    if (!onboarded) {
      state = SyncStatus(SyncPhase.syncing, at: state.at);
      try {
        final remote = await _auth.authorized((t) => _ref.read(snapshotApiProvider).get(t));
        if (remote != null) {
          await _ref.read(backupServiceProvider).restoreJson(remote);
          await _ref.read(sharedPrefsProvider).remove(_pullPendingKey);
          _ref.read(settingsProvider.notifier).reload();
          _lastPushed = _fingerprint(remote);
          await _claim();
          await _markDone();
          _ref.read(dataVersionProvider.notifier).state++;
          return;
        }
      } on AuthException catch (e) {
        await _ref.read(sharedPrefsProvider).setBool(_pullPendingKey, true);
        _fail(e);
        return;
      } catch (e) {
        await _ref.read(sharedPrefsProvider).setBool(_pullPendingKey, true);
        state = SyncStatus(SyncPhase.failed, at: state.at, message: 'Couldn\'t restore your data: $e');
        return;
      }
      await _ref.read(sharedPrefsProvider).remove(_pullPendingKey);
      await _claim();
      state = SyncStatus(SyncPhase.idle, at: state.at);
      return;
    }
    await push(force: true);
  }

  /// Sends this phone's data to the account. Skips when nothing changed unless [force].
  Future<void> push({bool force = false}) async {
    _timer?.cancel();
    if (_busy || !_ref.read(authProvider).signedIn) return;
    final owner = _owner;
    if (owner != null && owner.isNotEmpty && owner != _email) {
      state = SyncStatus(SyncPhase.otherAccount,
          at: state.at, message: 'This phone\'s data belongs to $owner, so it isn\'t synced to this account.');
      return;
    }
    _busy = true;
    try {
      if (_ref.read(sharedPrefsProvider).getBool(_pullPendingKey) ?? false) {
        // The sign-in fetch failed earlier: look again before sending anything.
        state = SyncStatus(SyncPhase.syncing, at: state.at);
        final remote = await _auth.authorized((t) => _ref.read(snapshotApiProvider).get(t));
        if (remote != null) {
          state = SyncStatus(SyncPhase.failed,
              at: state.at,
              message: 'Your account already has data saved from before, so this phone isn\'t sent over it. '
                  'To get it back here, sign out and sign in again before setting up.');
          return;
        }
        await _ref.read(sharedPrefsProvider).remove(_pullPendingKey);
      }
      final json = await _ref.read(backupServiceProvider).exportJson();
      final fp = _fingerprint(json);
      if (!force && fp == _lastPushed) return;
      state = SyncStatus(SyncPhase.syncing, at: state.at);
      await _auth.authorized((t) => _ref.read(snapshotApiProvider).put(t, json));
      _lastPushed = fp;
      await _claim();
      await _markDone();
    } on AuthException catch (e) {
      _fail(e);
    } catch (e) {
      state = SyncStatus(SyncPhase.failed, at: state.at, message: 'Sync failed: $e');
    } finally {
      _busy = false;
    }
  }

  /// Forget sync state when the user signs out (the data on the phone stays).
  void reset() {
    _timer?.cancel();
    _lastPushed = null;
    state = _initial(_ref);
  }

  Future<void> _claim() => _ref.read(sharedPrefsProvider).setString(_ownerKey, _email);

  Future<void> _markDone() async {
    final now = _ref.read(clockProvider)();
    await _ref.read(sharedPrefsProvider).setString(_lastKey, now.toIso8601String());
    state = SyncStatus(SyncPhase.done, at: now);
  }

  void _fail(AuthException e) => state = e is SessionExpired
      ? SyncStatus(SyncPhase.needsSignIn, at: state.at, message: e.message)
      : SyncStatus(SyncPhase.failed, at: state.at, message: e.message);

  /// The backup minus its export time, so an unchanged phone isn't re-sent.
  static String _fingerprint(String json) {
    try {
      final m = jsonDecode(json) as Map<String, dynamic>..remove('exported_at');
      return jsonEncode(m);
    } catch (_) {
      return json;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

final syncProvider = StateNotifierProvider<SyncService, SyncStatus>((ref) => SyncService(ref));
