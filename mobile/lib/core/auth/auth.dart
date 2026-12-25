import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../providers.dart';

/// Server used until the user enters another one. Override at build time with
/// `--dart-define=DALAFIN_API=http://192.168.1.20:8000`.
const defaultServerUrl = String.fromEnvironment('DALAFIN_API', defaultValue: 'http://10.0.2.2:8000');

class AuthException implements Exception {
  const AuthException(this.message);
  final String message;
  @override
  String toString() => message;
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

/// The backend's account endpoints (FastAPI `/api/v1/auth/*`).
abstract class AuthApi {
  Future<void> register(String name, String email, String password);
  Future<AuthTokens> login(String email, String password);
  Future<AuthUser> me(String token);
}

class HttpAuthApi implements AuthApi {
  HttpAuthApi(String baseUrl, {HttpClientAdapter? adapter})
      : _base = baseUrl.replaceAll(RegExp(r'/+$'), ''),
        _dio = Dio(BaseOptions(
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 15),
          responseType: ResponseType.json,
        )) {
    if (adapter != null) _dio.httpClientAdapter = adapter;
  }

  final String _base;
  final Dio _dio;

  String _url(String path) => '$_base/api/v1/auth$path';

  @override
  Future<void> register(String name, String email, String password) => _guard(() => _dio.post(_url('/register'),
      data: {'name': name, 'email': email, 'password': password}, options: Options(contentType: Headers.jsonContentType)));

  @override
  Future<AuthTokens> login(String email, String password) async {
    final res = await _guard(() => _dio.post(_url('/login'),
        data: {'username': email, 'password': password},
        options: Options(contentType: Headers.formUrlEncodedContentType)));
    final data = res.data as Map;
    return AuthTokens(data['access_token'] as String, (data['refresh_token'] as String?) ?? '');
  }

  @override
  Future<AuthUser> me(String token) async {
    final res = await _guard(() => _dio.get(_url('/me'), options: Options(headers: {'Authorization': 'Bearer $token'})));
    final data = res.data as Map;
    return AuthUser(name: (data['name'] as String?) ?? '', email: (data['email'] as String?) ?? '');
  }

  Future<Response<dynamic>> _guard(Future<Response<dynamic>> Function() call) async {
    try {
      return await call();
    } on DioException catch (e) {
      throw AuthException(_message(e));
    }
  }

  String _message(DioException e) {
    final res = e.response;
    if (res == null) {
      return "Can't reach the server at ${_base.replaceFirst(RegExp(r'^https?://'), '')}. "
          'Check your connection or the server address.';
    }
    final data = res.data;
    final detail = data is Map ? data['detail'] : null;
    if (detail is String && detail.isNotEmpty) return detail;
    if (detail is List && detail.isNotEmpty) {
      final first = detail.first;
      if (first is Map && first['msg'] is String) {
        final field = (first['loc'] is List && (first['loc'] as List).isNotEmpty) ? '${(first['loc'] as List).last}' : '';
        final msg = (first['msg'] as String);
        return field.isEmpty ? _capital(msg) : '${_capital(field)}: $msg';
      }
    }
    return 'Something went wrong (${res.statusCode}). Try again.';
  }

  static String _capital(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

/// Server address, saved on the phone so a real device can reach a server on the network.
class ServerUrlNotifier extends StateNotifier<String> {
  ServerUrlNotifier(this._prefs) : super(_prefs.getString(_key) ?? defaultServerUrl);
  final SharedPreferences _prefs;
  static const _key = 'api_base_url';

  static String normalise(String raw) {
    var v = raw.trim().replaceAll(RegExp(r'/+$'), '');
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
  const AuthState({this.token, this.email = '', this.name = ''});
  final String? token;
  final String email;
  final String name;
  bool get signedIn => token != null && token!.isNotEmpty;
}

/// Who is signed in. The token lives in shared preferences, like the rest of the app's settings.
class AuthController extends StateNotifier<AuthState> {
  AuthController(this._ref, this._prefs)
      : super(AuthState(
          token: _prefs.getString(_token),
          email: _prefs.getString(_email) ?? '',
          name: _prefs.getString(_name) ?? '',
        ));

  final Ref _ref;
  final SharedPreferences _prefs;
  static const _token = 'auth_token', _refresh = 'auth_refresh', _email = 'auth_email', _name = 'auth_name';

  AuthApi get _api => _ref.read(authApiProvider);

  static String cleanEmail(String email) => email.trim().toLowerCase();

  Future<void> signIn(String email, String password) async {
    final e = cleanEmail(email);
    final tokens = await _api.login(e, password);
    final user = await _api.me(tokens.access);
    await _prefs.setString(_token, tokens.access);
    await _prefs.setString(_refresh, tokens.refresh);
    await _prefs.setString(_email, user.email.isEmpty ? e : user.email);
    await _prefs.setString(_name, user.name);
    if (user.name.trim().isNotEmpty) await _ref.read(userNameProvider.notifier).set(user.name);
    state = AuthState(token: tokens.access, email: user.email.isEmpty ? e : user.email, name: user.name);
  }

  Future<void> signUp(String name, String email, String password) async {
    await _api.register(name.trim(), cleanEmail(email), password);
    await signIn(email, password);
  }

  /// Forgets the account on this phone. Local data (wallets, spending) stays.
  Future<void> signOut() async {
    for (final k in [_token, _refresh, _email, _name]) {
      await _prefs.remove(k);
    }
    state = const AuthState();
  }
}

final authProvider = StateNotifierProvider<AuthController, AuthState>(
    (ref) => AuthController(ref, ref.watch(sharedPrefsProvider)));
