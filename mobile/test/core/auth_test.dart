import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dalafin/core/auth/auth.dart';
import 'package:dalafin/core/providers.dart';

/// Answers Dio requests from a handler and records what was sent.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.handler);
  final ResponseBody Function(RequestOptions o, String body) handler;
  final sent = <(RequestOptions, String)>[];

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final bytes = <int>[];
    if (requestStream != null) {
      await for (final c in requestStream) {
        bytes.addAll(c);
      }
    }
    final body = utf8.decode(bytes);
    sent.add((o, body));
    return handler(o, body);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int status, Object body) => ResponseBody.fromString(jsonEncode(body), status,
    headers: {Headers.contentTypeHeader: [Headers.jsonContentType]});

const _user = {'id': 'u1', 'email': 'tk@example.com', 'name': 'Tk', 'monthly_income': '0', 'fixed_expenses': '0'};

void main() {
  group('HttpAuthApi', () {
    test('login posts a form to /api/v1/auth/login and returns tokens', () async {
      final adapter = _Adapter((o, _) => _json(200, {'access_token': 'a', 'refresh_token': 'r', 'token_type': 'bearer'}));
      final api = HttpAuthApi('http://host:8000', adapter: adapter);
      final tokens = await api.login('tk@example.com', 'secret123');
      expect(tokens.access, 'a');
      final (o, body) = adapter.sent.single;
      expect(o.uri.toString(), 'http://host:8000/api/v1/auth/login');
      expect(o.contentType, contains('x-www-form-urlencoded'));
      expect(body, contains('username=tk%40example.com'));
      expect(body, contains('password=secret123'));
    });

    test('register posts JSON with name, email and password', () async {
      final adapter = _Adapter((o, _) => _json(201, _user));
      await HttpAuthApi('http://host:8000/', adapter: adapter).register('Tk', 'tk@example.com', 'secret123');
      final (o, body) = adapter.sent.single;
      expect(o.uri.toString(), 'http://host:8000/api/v1/auth/register');
      expect(jsonDecode(body), {'name': 'Tk', 'email': 'tk@example.com', 'password': 'secret123'});
    });

    test('me sends the bearer token', () async {
      final adapter = _Adapter((o, _) => _json(200, _user));
      final user = await HttpAuthApi('http://h', adapter: adapter).me('tok');
      expect(user.name, 'Tk');
      expect(user.email, 'tk@example.com');
      expect(adapter.sent.single.$1.headers['Authorization'], 'Bearer tok');
    });

    test('wrong password shows the server message', () async {
      final api = HttpAuthApi('http://h',
          adapter: _Adapter((o, _) => _json(401, {'detail': 'Incorrect email or password'})));
      expect(() => api.login('a@b.co', 'x'),
          throwsA(isA<AuthException>().having((e) => e.message, 'message', 'Incorrect email or password')));
    });

    test('a validation error list becomes a readable message', () async {
      final api = HttpAuthApi('http://h',
          adapter: _Adapter((o, _) => _json(422, {
                'detail': [
                  {'loc': ['body', 'email'], 'msg': 'value is not a valid email address'}
                ]
              })));
      expect(() => api.register('n', 'bad', 'secret123'),
          throwsA(isA<AuthException>().having((e) => e.message, 'message', contains('valid email'))));
    });

    test('refresh posts the refresh token and returns both new tokens', () async {
      final adapter = _Adapter((o, _) => _json(200, {'access_token': 'a2', 'refresh_token': 'r2'}));
      final t = await HttpAuthApi('http://h', adapter: adapter).refresh('r1');
      expect(adapter.sent.single.$1.uri.path, '/api/v1/auth/refresh');
      expect(jsonDecode(adapter.sent.single.$2), {'refresh_token': 'r1'});
      expect((t.access, t.refresh), ('a2', 'r2'));
    });

    test('forgot and reset password post to their endpoints', () async {
      final adapter = _Adapter((o, _) => _json(o.uri.path.endsWith('forgot-password') ? 202 : 200, {'detail': 'ok'}));
      final api = HttpAuthApi('http://h', adapter: adapter);
      await api.forgotPassword('tk@example.com');
      await api.resetPassword('tk@example.com', '123456', 'new-password');
      expect(adapter.sent[0].$1.uri.path, '/api/v1/auth/forgot-password');
      expect(jsonDecode(adapter.sent[0].$2), {'email': 'tk@example.com'});
      expect(adapter.sent[1].$1.uri.path, '/api/v1/auth/reset-password');
      expect(jsonDecode(adapter.sent[1].$2), {'email': 'tk@example.com', 'code': '123456', 'new_password': 'new-password'});
    });

    test('errors keep their status code', () async {
      final api = HttpAuthApi('http://h', adapter: _Adapter((o, _) => _json(401, {'detail': 'Invalid token'})));
      expect(() => api.me('x'), throwsA(isA<AuthException>().having((e) => e.unauthorized, 'unauthorized', isTrue)));
    });

    test('an unreachable server says which address it tried', () async {
      final api = HttpAuthApi('http://10.0.0.9:8000',
          adapter: _Adapter((o, _) => throw DioException.connectionError(requestOptions: o, reason: 'refused')));
      expect(() => api.login('a@b.co', 'x'),
          throwsA(isA<AuthException>().having((e) => e.message, 'message', contains('10.0.0.9:8000'))));
    });
  });

  group('AuthController', () {
    late SharedPreferences prefs;
    late _FakeApi api;
    late MemoryTokenStore store;
    ProviderContainer make({AuthTokens? initial}) => ProviderContainer(overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          authApiProvider.overrideWithValue(api),
          tokenStoreProvider.overrideWithValue(store),
          initialTokensProvider.overrideWithValue(initial ?? store.tokens),
        ]);

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      api = _FakeApi();
      store = MemoryTokenStore();
    });

    test('starts signed out with no saved session', () {
      expect(make().read(authProvider).signedIn, isFalse);
    });

    test('sign in keeps tokens in the secure store, not preferences', () async {
      final c = make();
      await c.read(authProvider.notifier).signIn('tk@example.com', 'secret123');
      final s = c.read(authProvider);
      expect(s.signedIn, isTrue);
      expect(s.email, 'tk@example.com');
      expect(store.tokens!.access, 'access');
      expect(prefs.getKeys().where((k) => k.contains('token')), isEmpty);
      expect(c.read(userNameProvider), 'Tk');
      expect(make().read(authProvider).signedIn, isTrue, reason: 'survives a restart');
    });

    test('tokens an older build left in preferences move to the secure store', () async {
      SharedPreferences.setMockInitialValues({'auth_token': 'old-access', 'auth_refresh': 'old-refresh'});
      prefs = await SharedPreferences.getInstance();
      final t = await loadTokens(store, prefs);
      expect(t!.access, 'old-access');
      expect(store.tokens!.refresh, 'old-refresh');
      expect(prefs.getString('auth_token'), isNull);
      expect(prefs.getString('auth_refresh'), isNull);
    });

    test('sign up registers then signs in', () async {
      final c = make();
      await c.read(authProvider.notifier).signUp('Tk', 'tk@example.com', 'secret123');
      expect(api.calls, ['register', 'login', 'me']);
      expect(c.read(authProvider).signedIn, isTrue);
    });

    test('email is trimmed and lower-cased before sending', () async {
      await make().read(authProvider.notifier).signIn('  TK@Example.com ', 'secret123');
      expect(api.lastEmail, 'tk@example.com');
    });

    test('a failed sign in stays signed out and rethrows', () async {
      api.fail = true;
      final c = make();
      await expectLater(c.read(authProvider.notifier).signIn('a@b.co', 'x'), throwsA(isA<AuthException>()));
      expect(c.read(authProvider).signedIn, isFalse);
      expect(store.tokens, isNull);
    });

    test('reset password sets the new one and signs in with it', () async {
      final c = make();
      await c.read(authProvider.notifier).resetPassword(' TK@example.com', ' 123456 ', 'new-password');
      expect(api.calls, ['reset:tk@example.com:123456:new-password', 'login', 'me']);
      expect(c.read(authProvider).signedIn, isTrue);
    });

    test('changing the password keeps this phone signed in with the new session', () async {
      store.tokens = const AuthTokens('before', 'r-before');
      final c = make();
      await c.read(authProvider.notifier).changePassword('secret123', 'newsecret123');
      expect(api.calls, ['change:before']);
      expect(store.tokens!.access, 'after-change');
      expect(c.read(authProvider).tokens!.refresh, 'r-after-change');
      expect(c.read(authProvider).signedIn, isTrue);
    });

    test('an expired access token is renewed once and the call retried', () async {
      store.tokens = const AuthTokens('stale', 'r1');
      final c = make();
      final seen = <String>[];
      final result = await c.read(authProvider.notifier).authorized((t) async {
        seen.add(t);
        if (t == 'stale') throw const AuthException('Invalid token', statusCode: 401);
        return 'ok';
      });
      expect(result, 'ok');
      expect(seen, ['stale', 'fresh']);
      expect(store.tokens!.access, 'fresh');
      expect(c.read(authProvider).tokens!.refresh, 'r-next');
    });

    test('a refresh the server refuses means signing in again', () async {
      store.tokens = const AuthTokens('stale', 'dead');
      api.refreshFails = true;
      final c = make();
      await expectLater(
          c.read(authProvider.notifier).authorized<void>((t) async => throw const AuthException('x', statusCode: 401)),
          throwsA(isA<SessionExpired>()));
      expect(c.read(authProvider).signedIn, isTrue, reason: 'the app stays usable; Profile asks to sign in');
    });

    test('other errors are not retried', () async {
      store.tokens = const AuthTokens('a', 'r');
      final c = make();
      var n = 0;
      await expectLater(
          c.read(authProvider.notifier).authorized<void>((t) async {
            n++;
            throw const AuthException('down');
          }),
          throwsA(isA<AuthException>()));
      expect(n, 1);
      expect(api.calls, isNot(contains('refresh')));
    });

    test('sign out clears the secure store but keeps the name', () async {
      final c = make();
      await c.read(authProvider.notifier).signIn('tk@example.com', 'secret123');
      await c.read(authProvider.notifier).signOut();
      expect(c.read(authProvider).signedIn, isFalse);
      expect(store.tokens, isNull);
      expect(c.read(userNameProvider), 'Tk');
    });

    test('server address is saved and normalised', () async {
      final c = make();
      expect(c.read(serverUrlProvider), defaultServerUrl);
      await c.read(serverUrlProvider.notifier).set(' 192.168.1.20:8000/ ');
      expect(c.read(serverUrlProvider), 'http://192.168.1.20:8000');
    });
  });
}

class _FakeApi implements AuthApi {
  final calls = <String>[];
  bool fail = false;
  bool refreshFails = false;

  @override
  Future<AuthTokens> refresh(String refreshToken) async {
    calls.add('refresh');
    if (refreshFails) throw const AuthException('Session expired. Sign in again.', statusCode: 401);
    return const AuthTokens('fresh', 'r-next');
  }

  @override
  Future<void> forgotPassword(String email) async => calls.add('forgot:$email');

  @override
  Future<void> resetPassword(String email, String code, String newPassword) async =>
      calls.add('reset:$email:$code:$newPassword');
  String? lastEmail;

  @override
  Future<AuthTokens> changePassword(String token, String currentPassword, String newPassword) async {
    calls.add('change:$token');
    return const AuthTokens('after-change', 'r-after-change');
  }

  @override
  Future<void> deleteAccount(String token, String password) async => calls.add('delete:$token');

  @override
  Future<void> register(String name, String email, String password) async => calls.add('register');

  @override
  Future<AuthTokens> login(String email, String password) async {
    calls.add('login');
    lastEmail = email;
    if (fail) throw const AuthException('Incorrect email or password');
    return const AuthTokens('access', 'refresh');
  }

  @override
  Future<AuthUser> me(String token) async {
    calls.add('me');
    return AuthUser(name: 'Tk', email: lastEmail ?? '');
  }
}
