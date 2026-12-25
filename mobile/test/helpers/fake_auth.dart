import 'package:dalafin/core/auth/auth.dart';

/// Backend stand-in for widget tests: succeeds unless [error] is set.
class FakeAuthApi implements AuthApi {
  final calls = <String>[];
  String? error;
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
}
