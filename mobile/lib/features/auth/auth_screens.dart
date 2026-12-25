import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../core/auth/auth.dart';
import '../../core/sync/sync.dart';
import '../../core/ui/kit.dart';

final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
const minPasswordLength = 8;

/// First screen when nobody is signed in: what the app does, then sign up or sign in.
class WelcomeScreen extends ConsumerWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      key: const Key('welcome'),
      backgroundColor: DT.bg,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(DT.gutter, 12, DT.gutter, 16),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight - 28),
              child: IntrinsicHeight(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const _Mark(),
                    const SizedBox(width: 10),
                    Text('Dalafin', style: DT.label.copyWith(fontSize: 17, letterSpacing: -0.2)),
                  ]),
                  const SizedBox(height: 28),
                  const _PreviewCard(),
                  const SizedBox(height: 32),
                  Text('Know what you can\nspend today.', style: DT.hero.copyWith(fontSize: 34, height: 1.12)),
                  const SizedBox(height: 12),
                  Text(
                    'One safe number a day, worked out from your income, bills and savings. '
                    'Fees and wallets included.',
                    style: DT.body.copyWith(color: DT.text2, fontSize: 15, height: 1.45),
                  ),
                  const Spacer(),
                  const SizedBox(height: 28),
                  PrimaryButton(
                    buttonKey: const Key('welcome_sign_up'),
                    label: 'Create account',
                    onPressed: () => Navigator.push(context, _route(const SignUpScreen())),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: GhostButton(
                      buttonKey: const Key('welcome_sign_in'),
                      label: 'I already have an account',
                      onPressed: () => Navigator.push(context, _route(const SignInScreen())),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Center(child: ServerLink()),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Route<void> _route(Widget screen) => MaterialPageRoute(builder: (_) => screen);

/// The app icon's shape: lime rounded square with a wallet.
class _Mark extends StatelessWidget {
  const _Mark();

  @override
  Widget build(BuildContext context) => Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(color: DT.lime, borderRadius: BorderRadius.circular(11)),
        child: Icon(Iconsax.wallet_2, size: 19, color: DT.onLime),
      );
}

/// A small copy of the Home card, so the first screen shows what the app gives you.
class _PreviewCard extends StatelessWidget {
  const _PreviewCard();

  @override
  Widget build(BuildContext context) => HeroCard(
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 22),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Safe to spend today', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: DT.onLime)),
          const SizedBox(height: 6),
          Text(r'$24.50', style: DT.hero.copyWith(fontSize: 44, letterSpacing: -1.3, color: DT.onLime)),
          const SizedBox(height: 22),
          Row(children: [
            _GlassChip(icon: Iconsax.trend_down_copy, text: r'$5.50 spent'),
            const Spacer(),
            Text('6 day streak', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: DT.onLime)),
          ]),
        ]),
      );
}

class _GlassChip extends StatelessWidget {
  const _GlassChip({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(color: const Color(0x1F000000), borderRadius: BorderRadius.circular(999)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 14, color: DT.onLime),
          const SizedBox(width: 6),
          Text(text, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: DT.onLime)),
        ]),
      );
}

/// "Server: host" under the auth buttons; opens a sheet to change it.
class ServerLink extends ConsumerWidget {
  const ServerLink({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final host = ref.watch(serverUrlProvider).replaceFirst(RegExp(r'^https?://'), '');
    return TextButton.icon(
      key: const Key('server_settings'),
      onPressed: () => showServerSheet(context),
      style: TextButton.styleFrom(foregroundColor: DT.text3),
      icon: const Icon(Iconsax.global_copy, size: 15),
      label: Text('Server: $host', style: DT.caption.copyWith(color: DT.text3)),
    );
  }
}

/// Lets the user point the app at their own server.
Future<void> showServerSheet(BuildContext context) => showFormSheet<void>(context, const _ServerSheet());

class _ServerSheet extends ConsumerStatefulWidget {
  const _ServerSheet();

  @override
  ConsumerState<_ServerSheet> createState() => _ServerSheetState();
}

class _ServerSheetState extends ConsumerState<_ServerSheet> {
  late final _url = TextEditingController(text: ref.read(serverUrlProvider));

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormSheet(
        title: 'Server address',
        icon: Iconsax.global_copy,
        iconColor: DT.sky,
        submitLabel: 'Save',
        submitKey: const Key('server_save'),
        onSubmit: () async {
          await ref.read(serverUrlProvider.notifier).set(_url.text);
          if (context.mounted) Navigator.pop(context);
        },
        children: [
          DTextField(
            key: const Key('server_url'),
            controller: _url,
            label: 'Address of your Dalafin server',
            hint: 'http://192.168.1.20:8000',
            keyboardType: TextInputType.url,
          ),
          const SizedBox(height: 10),
          Text(
            'On a phone, use your computer\'s Wi-Fi address (not localhost). '
            '10.0.2.2 only works in the Android emulator.',
            style: DT.caption.copyWith(height: 1.45),
          ),
        ],
      );
}

/// Shared layout for Sign in and Sign up: header, title block, fields, error, button, footer.
class _AuthScaffold extends StatelessWidget {
  const _AuthScaffold({
    required this.title,
    required this.subtitle,
    required this.fields,
    required this.error,
    required this.button,
    required this.footer,
  });
  final String title;
  final String subtitle;
  final List<Widget> fields;
  final String? error;
  final Widget button;
  final Widget footer;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: DT.bg,
        body: SafeArea(
          child: AutofillGroup(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(DT.gutter, 12, DT.gutter, 24),
              children: [
                const PageHeader(title: ''),
                const SizedBox(height: 20),
                Text(title, style: DT.hero.copyWith(fontSize: 30, letterSpacing: -0.8)),
                const SizedBox(height: 8),
                Text(subtitle, style: DT.body.copyWith(color: DT.text2, fontSize: 15, height: 1.45)),
                const SizedBox(height: 28),
                ...fields,
                if (error != null) ...[
                  Container(
                    key: const Key('auth_error'),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: DT.danger.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(DT.rSmall),
                    ),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(Iconsax.info_circle_copy, size: 18, color: DT.danger),
                      const SizedBox(width: 10),
                      Expanded(child: Text(error!, style: DT.body.copyWith(color: DT.danger, height: 1.4))),
                    ]),
                  ),
                  const SizedBox(height: 16),
                ],
                const SizedBox(height: 8),
                button,
                const SizedBox(height: 18),
                Center(child: footer),
                const SizedBox(height: 4),
                const Center(child: ServerLink()),
              ],
            ),
          ),
        ),
      );
}

/// "Question? Action" line under the button.
class _SwitchLink extends StatelessWidget {
  const _SwitchLink({super.key, required this.question, required this.action, required this.onTap});
  final String question;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text.rich(TextSpan(children: [
            TextSpan(text: '$question ', style: DT.body.copyWith(color: DT.text2)),
            TextSpan(text: action, style: DT.bodyStrong.copyWith(color: DT.limeInk)),
          ])),
        ),
      );
}

mixin _Submitting<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  bool busy = false;
  String? error;

  /// Runs [action]. When it signs in, sync runs (it may restore this account's data)
  /// and the auth screens close so the app's home shows.
  Future<void> submit(Future<void> Function() action, {bool signsIn = true}) async {
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
      if (!signsIn) return;
      await ref.read(syncProvider.notifier).afterSignIn();
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    } on AuthException catch (e) {
      if (mounted) setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> with _Submitting {
  final _email = TextEditingController();
  final _password = TextEditingController();
  String? _emailError, _passwordError;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _go() {
    final email = _email.text.trim();
    setState(() {
      _emailError = email.isEmpty ? 'Enter your email' : (_emailPattern.hasMatch(email) ? null : 'Enter a valid email');
      _passwordError = _password.text.isEmpty ? 'Enter your password' : null;
    });
    if (_emailError != null || _passwordError != null) return;
    submit(() => ref.read(authProvider.notifier).signIn(email, _password.text));
  }

  @override
  Widget build(BuildContext context) => _AuthScaffold(
        title: 'Welcome back',
        subtitle: 'Sign in to pick up where you left off.',
        error: error,
        fields: [
          DTextField(
            key: const Key('auth_email'),
            controller: _email,
            label: 'Email',
            hint: 'you@example.com',
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            textInputAction: TextInputAction.next,
            errorText: _emailError,
          ),
          const SizedBox(height: 14),
          DTextField(
            key: const Key('auth_password'),
            controller: _password,
            label: 'Password',
            password: true,
            autofillHints: const [AutofillHints.password],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _go(),
            errorText: _passwordError,
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              key: const Key('forgot_password'),
              style: TextButton.styleFrom(foregroundColor: DT.limeInk),
              onPressed: () => Navigator.push(context, _route(ResetPasswordScreen(email: _email.text.trim()))),
              child: Text('Forgot password?', style: DT.bodyStrong.copyWith(color: DT.limeInk)),
            ),
          ),
        ],
        button: PrimaryButton(
          buttonKey: const Key('sign_in_submit'),
          label: busy ? 'Signing in…' : 'Sign in',
          onPressed: busy ? null : _go,
        ),
        footer: _SwitchLink(
          key: const Key('go_sign_up'),
          question: 'New to Dalafin?',
          action: 'Create account',
          onTap: () => Navigator.pushReplacement(context, _route(const SignUpScreen())),
        ),
      );
}

class SignUpScreen extends ConsumerStatefulWidget {
  const SignUpScreen({super.key});

  @override
  ConsumerState<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends ConsumerState<SignUpScreen> with _Submitting {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  String? _nameError, _emailError, _passwordError;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _go() {
    final name = _name.text.trim(), email = _email.text.trim();
    setState(() {
      _nameError = name.isEmpty ? 'Enter your name' : null;
      _emailError = email.isEmpty ? 'Enter your email' : (_emailPattern.hasMatch(email) ? null : 'Enter a valid email');
      _passwordError = _password.text.length < minPasswordLength ? 'Use at least $minPasswordLength characters' : null;
    });
    if (_nameError != null || _emailError != null || _passwordError != null) return;
    submit(() => ref.read(authProvider.notifier).signUp(name, email, _password.text));
  }

  @override
  Widget build(BuildContext context) => _AuthScaffold(
        title: 'Create your account',
        subtitle: 'It takes a minute. Then we\'ll set up your budget.',
        error: error,
        fields: [
          DTextField(
            key: const Key('auth_name'),
            controller: _name,
            label: 'Your name',
            hint: 'Shown in your Home greeting',
            autofillHints: const [AutofillHints.givenName],
            textInputAction: TextInputAction.next,
            errorText: _nameError,
          ),
          const SizedBox(height: 14),
          DTextField(
            key: const Key('auth_email'),
            controller: _email,
            label: 'Email',
            hint: 'you@example.com',
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            textInputAction: TextInputAction.next,
            errorText: _emailError,
          ),
          const SizedBox(height: 14),
          DTextField(
            key: const Key('auth_password'),
            controller: _password,
            label: 'Password',
            hint: 'At least $minPasswordLength characters',
            password: true,
            autofillHints: const [AutofillHints.newPassword],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _go(),
            errorText: _passwordError,
          ),
          const SizedBox(height: 16),
        ],
        button: PrimaryButton(
          buttonKey: const Key('sign_up_submit'),
          label: busy ? 'Creating account…' : 'Create account',
          onPressed: busy ? null : _go,
        ),
        footer: _SwitchLink(
          key: const Key('go_sign_in'),
          question: 'Already have an account?',
          action: 'Sign in',
          onTap: () => Navigator.pushReplacement(context, _route(const SignInScreen())),
        ),
      );
}

/// Forgot password: send a 6-digit code to the email, then set a new password with it.
class ResetPasswordScreen extends ConsumerStatefulWidget {
  const ResetPasswordScreen({super.key, this.email = ''});
  final String email;

  @override
  ConsumerState<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen> with _Submitting {
  late final _email = TextEditingController(text: widget.email);
  final _code = TextEditingController();
  final _password = TextEditingController();
  bool _sent = false;
  String? _emailError, _codeError, _passwordError;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final email = _email.text.trim();
    setState(() => _emailError =
        email.isEmpty ? 'Enter your email' : (_emailPattern.hasMatch(email) ? null : 'Enter a valid email'));
    if (_emailError != null) return;
    await submit(() async {
      await ref.read(authProvider.notifier).requestReset(email);
      if (mounted) setState(() => _sent = true);
    }, signsIn: false);
  }

  void _reset() {
    setState(() {
      _codeError = RegExp(r'^\d{6}$').hasMatch(_code.text.trim()) ? null : 'Enter the 6-digit code';
      _passwordError = _password.text.length < minPasswordLength ? 'Use at least $minPasswordLength characters' : null;
    });
    if (_codeError != null || _passwordError != null) return;
    submit(() => ref.read(authProvider.notifier).resetPassword(_email.text, _code.text, _password.text));
  }

  @override
  Widget build(BuildContext context) {
    if (!_sent) {
      return _AuthScaffold(
        title: 'Reset your password',
        subtitle: 'Enter your account email and we\'ll send you a 6-digit code.',
        error: error,
        fields: [
          DTextField(
            key: const Key('reset_email'),
            controller: _email,
            label: 'Email',
            hint: 'you@example.com',
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _send(),
            errorText: _emailError,
          ),
          const SizedBox(height: 16),
        ],
        button: PrimaryButton(
          buttonKey: const Key('reset_send'),
          label: busy ? 'Sending…' : 'Send code',
          onPressed: busy ? null : _send,
        ),
        footer: _SwitchLink(question: 'Remembered it?', action: 'Sign in', onTap: () => Navigator.pop(context)),
      );
    }
    return _AuthScaffold(
      title: 'Check your email',
      subtitle: 'If ${_email.text.trim()} has an account, a 6-digit code is on its way. It works for 15 minutes.',
      error: error,
      fields: [
        DTextField(
          key: const Key('reset_code'),
          controller: _code,
          label: 'Code',
          hint: '123456',
          keyboardType: TextInputType.number,
          autofillHints: const [AutofillHints.oneTimeCode],
          textInputAction: TextInputAction.next,
          errorText: _codeError,
        ),
        const SizedBox(height: 14),
        DTextField(
          key: const Key('auth_password'),
          controller: _password,
          label: 'New password',
          hint: 'At least $minPasswordLength characters',
          password: true,
          autofillHints: const [AutofillHints.newPassword],
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _reset(),
          errorText: _passwordError,
        ),
        const SizedBox(height: 16),
      ],
      button: PrimaryButton(
        buttonKey: const Key('reset_submit'),
        label: busy ? 'Saving…' : 'Set new password',
        onPressed: busy ? null : _reset,
      ),
      footer: _SwitchLink(
        key: const Key('reset_resend'),
        question: 'No code?',
        action: 'Send a new one',
        onTap: () => setState(() {
          _sent = false;
          error = null;
        }),
      ),
    );
  }
}
