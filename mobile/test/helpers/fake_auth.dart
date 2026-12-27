import 'package:dalafin/core/auth/auth.dart';
import 'package:dalafin/core/sync/sync.dart';

/// Backend stand-in for widget tests: succeeds unless [error] is set.
class FakeAuthApi implements AuthApi {
  final calls = <String>[];
  String? error;
  AuthException? refreshError;
  String name = 'Tk';

  @override
  Future<void> register(String name, String email, String password) async {
    calls.add('register:$email');
    if (error != null) throw AuthException(error!);
    this.name = name;
  }

  @override
  Future<AuthTokens> login(String email, String password) async {
    calls.add('login:$email');
    if (error != null) throw AuthException(error!);
    return const AuthTokens('access', 'refresh');
  }

  @override
  Future<AuthUser> me(String token) async => AuthUser(name: name, email: 'tk@example.com');

  @override
  Future<AuthTokens> refresh(String refreshToken) async {
    calls.add('refresh');
    if (refreshError != null) throw refreshError!;
    return const AuthTokens('access2', 'refresh2');
  }

  @override
  Future<void> forgotPassword(String email) async {
    calls.add('forgot:$email');
    if (error != null) throw AuthException(error!);
  }

  @override
  Future<void> resetPassword(String email, String code, String newPassword) async {
    calls.add('reset:$email:$code');
    if (error != null) throw AuthException(error!, statusCode: 400);
  }

  @override
  Future<AuthTokens> changePassword(String token, String currentPassword, String newPassword) async {
    calls.add('change');
    if (error != null) throw AuthException(error!, statusCode: 400);
    return const AuthTokens('changed-access', 'changed-refresh');
  }

  @override
  Future<void> deleteAccount(String token, String password) async {
    calls.add('delete');
    if (error != null) throw AuthException(error!, statusCode: 400);
  }
}

/// The account's copy of the phone's data, in memory.
class FakeSnapshotApi implements SnapshotApi {
  String? data;
  int puts = 0;
  bool unauthorized = false;
  AuthException? error;

  @override
  Future<String?> get(String accessToken) async {
    _check();
    return data;
  }

  @override
  Future<void> put(String accessToken, String data) async {
    _check();
    puts++;
    this.data = data;
  }

  void _check() {
    if (unauthorized) throw const AuthException('Invalid token', statusCode: 401);
    if (error != null) throw error!;
  }
}
