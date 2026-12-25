import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../core/auth/auth.dart';
import '../../core/sync/sync.dart';
import '../../core/ui/kit.dart';

final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
const minPasswordLength = 8;

/// First screen when nobody is signed in: a lime panel with the app's look, then the pitch and two ways in.
class WelcomeScreen extends ConsumerWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      key: const Key('welcome'),
      backgroundColor: DT.bg,
      body: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: IntrinsicHeight(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _LimePanel(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(DT.gutter + 4, top + 14, DT.gutter, 28),
                    child: Column(children: [
                      const Row(children: [_Mark(), SizedBox(width: 10), _Wordmark(), Spacer(), _ServerButton()]),
                      const SizedBox(height: 28),
                      SizedBox(height: (box.maxHeight * 0.38).clamp(220.0, 340.0), child: const _Illustration()),
                    ]),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(DT.gutter + 4, 28, DT.gutter + 4, 0),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Know what you can\nspend today.', style: DT.hero.copyWith(fontSize: 32, height: 1.12, letterSpacing: -1)),
                      const SizedBox(height: 12),
                      Text('One safe number a day, worked out from your income, bills and savings.',
                          style: DT.body.copyWith(color: DT.text2, fontSize: 15, height: 1.5)),
                      const Spacer(),
                      const SizedBox(height: 24),
                    ]),
                  ),
                ),
                SafeArea(
                  top: false,
                  minimum: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: DT.gutter),
                    child: Column(children: [
                      PrimaryButton(
                        buttonKey: const Key('welcome_sign_up'),
                        label: 'Get started',
                        onPressed: () => Navigator.push(context, _route(const SignUpScreen())),
                      ),
                      const SizedBox(height: 6),
                      _SwitchLink(
                        key: const Key('welcome_sign_in'),
                        question: 'Already have an account?',
                        action: 'Sign in',
                        onTap: () => Navigator.push(context, _route(const SignInScreen())),
                      ),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

Route<void> _route(Widget screen) => MaterialPageRoute(builder: (_) => screen);

/// Lime block with rounded bottom corners and two soft light circles, like the Home card.
class _LimePanel extends StatelessWidget {
  const _LimePanel({required this.child, this.rounded = true});
  final Widget child;

  /// The welcome panel; the account screens use a square one with a single glow.
  final bool rounded;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(rounded ? 36 : 0)),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color.lerp(DT.lime, Colors.white, 0.18)!, DT.lime],
            ),
          ),
          child: Stack(children: [
            Positioned(right: -70, top: -50, child: _Glow(220)),
            if (rounded) Positioned(left: -60, bottom: -90, child: _Glow(200)),
            child,
          ]),
        ),
      );
}

class _Glow extends StatelessWidget {
  const _Glow(this.size);
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.22)),
      );
}

/// The app icon's shape: dark rounded square with a lime wallet.
class _Mark extends StatelessWidget {
  const _Mark({this.size = 38});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: DT.onLime, borderRadius: BorderRadius.circular(size * 0.3)),
        child: Icon(Iconsax.wallet_2, size: size * 0.52, color: DT.lime),
      );
}

class _Wordmark extends StatelessWidget {
  const _Wordmark();
  @override
  Widget build(BuildContext context) =>
      Text('Dalafin', style: DT.label.copyWith(fontSize: 18, letterSpacing: -0.3, color: DT.onLime));
}

/// A drawing of the app (not real figures): the budget ring card with two floating chips.
class _Illustration extends StatelessWidget {
  const _Illustration();

  @override
  Widget build(BuildContext context) {
    final card = Colors.white;
    const ink = Color(0xFF0D0E0B);
    return LayoutBuilder(builder: (context, box) {
      final h = box.maxHeight;
      return Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
        Transform.rotate(
          angle: -0.06,
          child: Container(
            width: h * 0.95,
            height: h * 0.86,
            padding: EdgeInsets.all(h * 0.07),
            decoration: BoxDecoration(
              color: card,
              borderRadius: BorderRadius.circular(28),
              boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 30, offset: Offset(0, 14))],
            ),
            child: Column(children: [
              Expanded(
                child: FittedBox(
                  child: BudgetRing(
                    size: 160,
                    stroke: 16,
                    budgetCents: 100,
                    segments: [(DT.lime, 34), (const Color(0xFF8B7CF6), 18), (const Color(0xFFFF8A65), 12)],
                    center: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Iconsax.wallet_money_copy, color: ink.withValues(alpha: 0.75), size: 30),
                      const SizedBox(height: 6),
                      Container(width: 54, height: 8, decoration: _bar(ink.withValues(alpha: 0.85))),
                      const SizedBox(height: 6),
                      Container(width: 34, height: 6, decoration: _bar(ink.withValues(alpha: 0.18))),
                    ]),
                  ),
                ),
              ),
              SizedBox(height: h * 0.05),
              for (final (color, w) in [(DT.lime, 0.62), (const Color(0xFF8B7CF6), 0.4)]) ...[
                Row(children: [
                  Container(width: 14, height: 14, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(5))),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: w,
                      child: Container(height: 7, decoration: _bar(ink.withValues(alpha: 0.12))),
                    ),
                  ),
                ]),
                SizedBox(height: h * 0.03),
              ],
            ]),
          ),
        ),
        Positioned(
          left: 0,
          top: h * 0.12,
          child: const _FloatChip(icon: Iconsax.shield_tick_copy, text: 'Fees included', dark: true),
        ),
        Positioned(
          right: 0,
          bottom: h * 0.1,
          child: const _FloatChip(icon: Iconsax.flash_1_copy, text: 'Daily limit'),
        ),
      ]);
    });
  }

  static BoxDecoration _bar(Color c) => BoxDecoration(color: c, borderRadius: BorderRadius.circular(4));
}

class _FloatChip extends StatelessWidget {
  const _FloatChip({required this.icon, required this.text, this.dark = false});
  final IconData icon;
  final String text;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final bg = dark ? const Color(0xFF0D0E0B) : Colors.white;
    final fg = dark ? DT.lime : const Color(0xFF0D0E0B);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        boxShadow: const [BoxShadow(color: Color(0x26000000), blurRadius: 16, offset: Offset(0, 6))],
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 15, color: fg),
        const SizedBox(width: 6),
        Text(text, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: dark ? Colors.white : fg)),
      ]),
    );
  }
}

/// Small round button that opens the server address sheet.
class _ServerButton extends StatelessWidget {
  const _ServerButton();

  @override
  Widget build(BuildContext context) => Tooltip(
        message: 'Server address',
        child: Material(
          color: Colors.white.withValues(alpha: 0.45),
          shape: const CircleBorder(),
          child: InkWell(
            key: const Key('server_settings'),
            customBorder: const CircleBorder(),
            onTap: () => showServerSheet(context),
            child: SizedBox(width: 40, height: 40, child: Icon(Iconsax.setting_2_copy, size: 19, color: DT.onLime)),
          ),
        ),
      );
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

/// Shared layout for the account screens: lime header with back, logo and title;
/// a white sheet with the fields; the main button pinned at the bottom.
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
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final canPop = Navigator.of(context).canPop();
    return Scaffold(
      backgroundColor: DT.surface,
      body: AutofillGroup(
        child: CustomScrollView(slivers: [
          SliverToBoxAdapter(
            child: _LimePanel(
              rounded: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(DT.gutter, top + 10, DT.gutter, 30),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    if (canPop)
                      Material(
                        color: Colors.white.withValues(alpha: 0.45),
                        shape: const CircleBorder(),
                        child: InkWell(
                          key: const Key('page_back'),
                          customBorder: const CircleBorder(),
                          onTap: () => Navigator.of(context).maybePop(),
                          child: SizedBox(width: 40, height: 40, child: Icon(Iconsax.arrow_left_copy, size: 20, color: DT.onLime)),
                        ),
                      ),
                    const Spacer(),
                    const _ServerButton(),
                  ]),
                  const SizedBox(height: 22),
                  const _Mark(size: 46),
                  const SizedBox(height: 18),
                  Text(title, style: DT.hero.copyWith(fontSize: 30, letterSpacing: -0.9, color: DT.onLime)),
                  const SizedBox(height: 6),
                  Text(subtitle,
                      style: DT.body.copyWith(color: DT.onLime.withValues(alpha: 0.72), fontSize: 15, height: 1.45)),
                ]),
              ),
            ),
          ),
          SliverFillRemaining(
            hasScrollBody: false,
            child: ColoredBox(
              color: DT.lime,
              child: Container(
                decoration: BoxDecoration(
                  color: DT.surface,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
                ),
                padding: const EdgeInsets.fromLTRB(DT.gutter + 4, 28, DT.gutter + 4, 0),
                child: SafeArea(
                  top: false,
                  minimum: const EdgeInsets.only(bottom: 12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    ...fields,
                    if (error != null) ...[
                      const SizedBox(height: 4),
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
                    ],
                    const Spacer(),
                    const SizedBox(height: 28),
                    button,
                    const SizedBox(height: 6),
                    Center(child: footer),
                  ]),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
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
            icon: Iconsax.sms_copy,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            textInputAction: TextInputAction.next,
            errorText: _emailError,
          ),
          const SizedBox(height: 16),
          DTextField(
            key: const Key('auth_password'),
            controller: _password,
            label: 'Password',
            icon: Iconsax.lock_1_copy,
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
            icon: Iconsax.user_copy,
            autofillHints: const [AutofillHints.givenName],
            textInputAction: TextInputAction.next,
            errorText: _nameError,
          ),
          const SizedBox(height: 16),
          DTextField(
            key: const Key('auth_email'),
            controller: _email,
            label: 'Email',
            hint: 'you@example.com',
            icon: Iconsax.sms_copy,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            textInputAction: TextInputAction.next,
            errorText: _emailError,
          ),
          const SizedBox(height: 16),
          DTextField(
            key: const Key('auth_password'),
            controller: _password,
            label: 'Password',
            hint: 'At least $minPasswordLength characters',
            icon: Iconsax.lock_1_copy,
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
            icon: Iconsax.sms_copy,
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
          icon: Iconsax.password_check_copy,
          keyboardType: TextInputType.number,
          autofillHints: const [AutofillHints.oneTimeCode],
          textInputAction: TextInputAction.next,
          errorText: _codeError,
        ),
        const SizedBox(height: 16),
        DTextField(
          key: const Key('auth_password'),
          controller: _password,
          label: 'New password',
          hint: 'At least $minPasswordLength characters',
          icon: Iconsax.lock_1_copy,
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
