import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../providers.dart';

/// The Dalafin server, unless the user enters another one. For a local server,
/// build with `--dart-define=DALAFIN_API=http://192.168.1.20:8000`.
const defaultServerUrl = String.fromEnvironment('DALAFIN_API', defaultValue: 'https://dura-api-bdf591.azurewebsites.net');

class AuthException implements Exception {
  const AuthException(this.message, {this.statusCode});
  final String message;

  /// HTTP status, or null when the server couldn't be reached.
  final int? statusCode;

  bool get unauthorized => statusCode == 401;

  @override
  String toString() => message;
}

/// The session can't be renewed; the user has to sign in again.
class SessionExpired extends AuthException {
  const SessionExpired() : super('Your session ended. Sign in again to sync.', statusCode: 401);
}

class AuthTokens {
  const AuthTokens(this.access, this.refresh);
  final String access;
  final String refresh;
}

class AuthUser {
  const AuthUser({required this.name, required this.email});
  final String name;
  final String email;
}

/// Turns a Dio failure into a message a person can act on.
AuthException apiError(DioException e, String base) {
  final res = e.response;
  if (res == null) {
    return AuthException("Can't reach the server at ${base.replaceFirst(RegExp(r'^https?://'), '')}. "
        'Check your connection or the server address.');
  }
  final data = res.data;
  final detail = data is Map ? data['detail'] : null;
  String msg;
  if (detail is String && detail.isNotEmpty) {
    msg = detail;
  } else if (detail is List && detail.isNotEmpty && detail.first is Map && (detail.first as Map)['msg'] is String) {
    final first = detail.first as Map;
    final loc = first['loc'];
    final field = loc is List && loc.isNotEmpty ? '${loc.last}'.replaceAll('_', ' ') : '';
    final text = first['msg'] as String;
    msg = field.isEmpty ? _capital(text) : '${_capital(field)}: $text';
  } else {
    msg = 'Something went wrong (${res.statusCode}). Try again.';
  }
  return AuthException(msg, statusCode: res.statusCode);
}

String _capital(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// A Dio client for [base] with the app's timeouts.
Dio apiDio({HttpClientAdapter? adapter}) {
  final dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 20),
    responseType: ResponseType.json,
  ));
  if (adapter != null) dio.httpClientAdapter = adapter;
  return dio;
}

String trimBase(String url) => url.replaceAll(RegExp(r'/+$'), '');

/// The backend's account endpoints (FastAPI `/api/v1/auth/*`).
abstract class AuthApi {
  Future<void> register(String name, String email, String password);
  Future<AuthTokens> login(String email, String password);
  Future<AuthUser> me(String token);
  Future<AuthTokens> refresh(String refreshToken);
  Future<void> forgotPassword(String email);
  Future<void> resetPassword(String email, String code, String newPassword);
  /// Returns the new session: the server ends every other one.
  Future<AuthTokens> changePassword(String token, String currentPassword, String newPassword);
  Future<void> deleteAccount(String token, String password);
}

class HttpAuthApi implements AuthApi {
  HttpAuthApi(String baseUrl, {HttpClientAdapter? adapter})
      : _base = trimBase(baseUrl),
        _dio = apiDio(adapter: adapter);

  final String _base;
  final Dio _dio;

  String _url(String path) => '$_base/api/v1/auth$path';
  static final _json = Options(contentType: Headers.jsonContentType);

  @override
  Future<void> register(String name, String email, String password) =>
      _guard(() => _dio.post(_url('/register'), data: {'name': name, 'email': email, 'password': password}, options: _json));

  @override
  Future<AuthTokens> login(String email, String password) async {
    final res = await _guard(() => _dio.post(_url('/login'),
        data: {'username': email, 'password': password},
        options: Options(contentType: Headers.formUrlEncodedContentType)));
    return _tokens(res.data as Map);
  }

  @override
  Future<AuthUser> me(String token) async {
    final res = await _guard(() => _dio.get(_url('/me'), options: Options(headers: {'Authorization': 'Bearer $token'})));
    final data = res.data as Map;
    return AuthUser(name: (data['name'] as String?) ?? '', email: (data['email'] as String?) ?? '');
  }

  @override
  Future<AuthTokens> refresh(String refreshToken) async {
    final res = await _guard(() => _dio.post(_url('/refresh'), data: {'refresh_token': refreshToken}, options: _json));
    final data = res.data as Map;
    return AuthTokens(data['access_token'] as String, (data['refresh_token'] as String?) ?? refreshToken);
  }

  @override
  Future<void> forgotPassword(String email) =>
      _guard(() => _dio.post(_url('/forgot-password'), data: {'email': email}, options: _json));

  @override
  Future<void> resetPassword(String email, String code, String newPassword) => _guard(() => _dio.post(
      _url('/reset-password'),
      data: {'email': email, 'code': code, 'new_password': newPassword},
      options: _json));

  Options _bearer(String token) =>
      Options(contentType: Headers.jsonContentType, headers: {'Authorization': 'Bearer $token'});

  @override
  Future<AuthTokens> changePassword(String token, String currentPassword, String newPassword) async {
    final res = await _guard(() => _dio.post(_url('/change-password'),
        data: {'current_password': currentPassword, 'new_password': newPassword}, options: _bearer(token)));
    return _tokens(res.data as Map);
  }

  @override
  Future<void> deleteAccount(String token, String password) =>
      _guard(() => _dio.delete(_url('/me'), data: {'password': password}, options: _bearer(token)));

  static AuthTokens _tokens(Map data) =>
      AuthTokens(data['access_token'] as String, (data['refresh_token'] as String?) ?? '');

  Future<Response<dynamic>> _guard(Future<Response<dynamic>> Function() call) async {
    try {
      return await call();
    } on DioException catch (e) {
      throw apiError(e, _base);
    }
  }
}

/// Where the session tokens live: the platform keystore (Android Keystore / iOS Keychain).
abstract class TokenStore {
  Future<AuthTokens?> read();
  Future<void> write(AuthTokens tokens);
  Future<void> clear();
}

class SecureTokenStore implements TokenStore {
  SecureTokenStore([FlutterSecureStorage? storage]) : _s = storage ?? const FlutterSecureStorage();
  final FlutterSecureStorage _s;
  static const _access = 'dalafin_access', _refresh = 'dalafin_refresh';

  @override
  Future<AuthTokens?> read() async {
    final a = await _s.read(key: _access);
    if (a == null || a.isEmpty) return null;
    return AuthTokens(a, await _s.read(key: _refresh) ?? '');
  }

  @override
  Future<void> write(AuthTokens t) async {
    await _s.write(key: _access, value: t.access);
    await _s.write(key: _refresh, value: t.refresh);
  }

  @override
  Future<void> clear() async {
    await _s.delete(key: _access);
    await _s.delete(key: _refresh);
  }
}

class MemoryTokenStore implements TokenStore {
  MemoryTokenStore([this.tokens]);
  AuthTokens? tokens;

  @override
  Future<AuthTokens?> read() async => tokens;
  @override
  Future<void> write(AuthTokens t) async => tokens = t;
  @override
  Future<void> clear() async => tokens = null;
}

/// Reads the saved session at start-up, moving tokens an older build kept in
/// plain shared preferences into the secure store.
Future<AuthTokens?> loadTokens(TokenStore store, SharedPreferences prefs) async {
  final legacy = prefs.getString('auth_token');
  if (legacy != null && legacy.isNotEmpty) {
    final moved = AuthTokens(legacy, prefs.getString('auth_refresh') ?? '');
    await store.write(moved);
    await prefs.remove('auth_token');
    await prefs.remove('auth_refresh');
    return moved;
  }
  return store.read();
}

final tokenStoreProvider = Provider<TokenStore>((ref) => SecureTokenStore());

/// The session read by [loadTokens] before the app starts (main overrides it).
final initialTokensProvider = Provider<AuthTokens?>((ref) => null);

/// Server address, saved on the phone so a real device can reach a server on the network.
class ServerUrlNotifier extends StateNotifier<String> {
  ServerUrlNotifier(this._prefs) : super(_prefs.getString(_key) ?? defaultServerUrl);
  final SharedPreferences _prefs;
  static const _key = 'api_base_url';

  static String normalise(String raw) {
    var v = trimBase(raw.trim());
    if (v.isEmpty) return defaultServerUrl;
    if (!RegExp(r'^https?://').hasMatch(v)) v = 'http://$v';
    return v;
  }

  Future<void> set(String raw) async {
    state = normalise(raw);
    await _prefs.setString(_key, state);
  }
}

final serverUrlProvider =
    StateNotifierProvider<ServerUrlNotifier, String>((ref) => ServerUrlNotifier(ref.watch(sharedPrefsProvider)));

final authApiProvider = Provider<AuthApi>((ref) => HttpAuthApi(ref.watch(serverUrlProvider)));

class AuthState {
  const AuthState({this.tokens, this.email = '', this.name = ''});
  final AuthTokens? tokens;
  final String email;
  final String name;
  bool get signedIn => tokens != null && tokens!.access.isNotEmpty;
}

/// Who is signed in. Tokens go to the secure store; email and name to preferences.
class AuthController extends StateNotifier<AuthState> {
  AuthController(this._ref, this._prefs, AuthTokens? initial)
      : super(AuthState(tokens: initial, email: _prefs.getString(_email) ?? '', name: _prefs.getString(_name) ?? ''));

  final Ref _ref;
  final SharedPreferences _prefs;
  static const _email = 'auth_email', _name = 'auth_name';

  AuthApi get _api => _ref.read(authApiProvider);
  TokenStore get _store => _ref.read(tokenStoreProvider);

  static String cleanEmail(String email) => email.trim().toLowerCase();

  Future<void> signIn(String email, String password) async {
    final e = cleanEmail(email);
    final tokens = await _api.login(e, password);
    final user = await _api.me(tokens.access);
    final savedEmail = user.email.isEmpty ? e : user.email;
    await _store.write(tokens);
    await _prefs.setString(_email, savedEmail);
    await _prefs.setString(_name, user.name);
    if (user.name.trim().isNotEmpty) await _ref.read(userNameProvider.notifier).set(user.name);
    state = AuthState(tokens: tokens, email: savedEmail, name: user.name);
  }

  Future<void> signUp(String name, String email, String password) async {
    await _api.register(name.trim(), cleanEmail(email), password);
    await signIn(email, password);
  }

  Future<void> requestReset(String email) => _api.forgotPassword(cleanEmail(email));

  /// Sets the new password with the emailed code, then signs in with it.
  Future<void> resetPassword(String email, String code, String newPassword) async {
    await _api.resetPassword(cleanEmail(email), code.trim(), newPassword);
    await signIn(email, newPassword);
  }

  /// Changes the password; the current one must be right.
  /// Changes the password. The server signs out other phones; this one keeps going
  /// with the new session it hands back.
  Future<void> changePassword(String currentPassword, String newPassword) async {
    final fresh = await authorized((t) => _api.changePassword(t, currentPassword, newPassword));
    await _store.write(fresh);
    state = AuthState(tokens: fresh, email: state.email, name: state.name);
  }

  /// Deletes the account on the server, then signs out. Data on this phone stays.
  Future<void> deleteAccount(String password) async {
    await authorized((t) => _api.deleteAccount(t, password));
    await signOut();
  }

  /// Runs [call] with the access token, renewing the session once if it has expired.
  Future<T> authorized<T>(Future<T> Function(String accessToken) call) async {
    final tokens = state.tokens;
    if (tokens == null) throw const SessionExpired();
    try {
      return await call(tokens.access);
    } on AuthException catch (e) {
      if (!e.unauthorized) rethrow;
    }
    final AuthTokens renewed;
    try {
      renewed = await _api.refresh(tokens.refresh);
    } on AuthException catch (e) {
      if (e.unauthorized || e.statusCode == 422) throw const SessionExpired();
      rethrow;
    }
    await _store.write(renewed);
    state = AuthState(tokens: renewed, email: state.email, name: state.name);
    return call(renewed.access);
  }

  /// Forgets the account on this phone. Local data (wallets, spending) stays.
  Future<void> signOut() async {
    await _store.clear();
    await _prefs.remove(_email);
    await _prefs.remove(_name);
    state = const AuthState();
  }
}

final authProvider = StateNotifierProvider<AuthController, AuthState>(
    (ref) => AuthController(ref, ref.watch(sharedPrefsProvider), ref.watch(initialTokensProvider)));
