import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/auth/auth.dart';
import '../../core/ui/kit.dart';
import '../../core/money/money.dart';
import '../../core/providers.dart';
import '../../data/backup_service.dart';
import '../../domain/budget_engine.dart';
import '../../domain/models.dart';
import '../auth/auth_screens.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late final TextEditingController _income;
  late final TextEditingController _fixed;
  late final TextEditingController _savings;
  late final TextEditingController _name;
  bool _busy = false;

  static String _input(int cents) => '${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';

  @override
  void initState() {
    super.initState();
    final s = ref.read(settingsProvider);
    _income = TextEditingController(text: _input(s.monthlyIncomeCents));
    _fixed = TextEditingController(text: _input(s.fixedExpensesCents));
    _savings = TextEditingController(text: _input(s.savingsTargetCents));
    _name = TextEditingController(text: ref.read(userNameProvider));
  }

  @override
  void dispose() {
    _income.dispose();
    _fixed.dispose();
    _savings.dispose();
    _name.dispose();
    super.dispose();
  }

  int? _cents(TextEditingController c) => c.text.trim().isEmpty ? 0 : parseToCents(c.text.trim());

  BudgetSettings? _draft() {
    final income = _cents(_income), fixed = _cents(_fixed), savings = _cents(_savings);
    if (income == null || fixed == null || savings == null || income == 0) return null;
    return ref.read(settingsProvider).copyWith(
          monthlyIncomeCents: income,
          fixedExpensesCents: fixed,
          savingsTargetCents: savings,
        );
  }

  @override
  Widget build(BuildContext context) {
    final draft = _draft();
    final now = ref.watch(clockProvider)();
    return Scaffold(
      backgroundColor: DT.bg,
      body: SafeArea(
        child: ListView(
          padding: pagePadding(),
          children: [
            const PageHeader(title: 'Profile'),
            const SizedBox(height: 16),
            _profileCard(),
            const SizedBox(height: 28),
            const SectionHeader('Monthly budget'),
            DCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _moneyField('settings_income', _income, 'Monthly income'),
                _moneyField('settings_fixed', _fixed, 'Fixed bills each month'),
                _moneyField('settings_savings', _savings, 'Savings target each month'),
                const SizedBox(height: 6),
                Row(children: [
                  Expanded(child: Text('Safe daily spend', style: DT.body.copyWith(color: DT.text2))),
                  Text(
                    draft == null ? 'Enter a monthly income.' : formatCents(dailyLimitCents(draft, now)),
                    style: DT.cardNumber.copyWith(color: DT.limeInk, fontSize: 20),
                  ),
                ]),
                const SizedBox(height: 18),
                PrimaryButton(
                  buttonKey: const Key('settings_save'),
                  label: 'Save budget',
                  onPressed: draft == null || _busy ? null : () => _saveBudget(draft),
                ),
              ]),
            ),
            const SizedBox(height: 28),
            const SectionHeader('Appearance'),
            SegmentedPills(
              keyPrefix: 'appearance',
              options: const ['Light', 'Dark'],
              selected: ref.watch(darkThemeProvider) ? 1 : 0,
              onChanged: (i) => ref.read(darkThemeProvider.notifier).setDark(i == 1),
            ),
            const SizedBox(height: 28),
            const SectionHeader('Your data'),
            Opacity(
              opacity: _busy ? 0.5 : 1,
              child: GroupCard(children: [
                GroupRow(
                  key: const Key('backup_export'),
                  icon: Iconsax.document_upload_copy,
                  color: DT.limeInk,
                  title: 'Back up',
                  subtitle: 'Save a backup file and share it',
                  onTap: _busy ? null : () => _guard(_backup),
                ),
                GroupRow(
                  key: const Key('backup_restore'),
                  icon: Iconsax.refresh_circle_copy,
                  color: DT.amber,
                  title: 'Restore',
                  subtitle: 'Replace this phone\'s data from a backup',
                  onTap: _busy ? null : () => _guard(_restore),
                ),
                GroupRow(
                  key: const Key('csv_export'),
                  icon: Iconsax.document_text_copy,
                  color: DT.sky,
                  title: 'Export CSV',
                  subtitle: 'All transactions, for Excel or Sheets',
                  onTap: _busy ? null : () => _guard(_exportCsv),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
              child: Text(
                'Your wallets and spending are kept on this phone. Back up to a file you keep somewhere safe.',
                style: DT.caption.copyWith(height: 1.45),
              ),
            ),
            const SizedBox(height: 28),
            const SectionHeader('Account'),
            GroupCard(children: [
              GroupRow(
                key: const Key('server_row'),
                icon: Iconsax.global_copy,
                color: DT.purple,
                title: 'Server',
                subtitle: ref.watch(serverUrlProvider).replaceFirst(RegExp(r'^https?://'), ''),
                onTap: () => showServerSheet(context),
              ),
              GroupRow(
                key: const Key('sign_out'),
                icon: Iconsax.logout_copy,
                color: DT.danger,
                title: 'Sign out',
                titleColor: DT.danger,
                onTap: _signOut,
                trailing: const SizedBox.shrink(),
              ),
            ]),
          ],
        ),
      ),
    );
  }

  Future<void> _signOut() async {
    final yes = await confirmDialog(
      context,
      icon: Iconsax.logout_copy,
      title: 'Sign out?',
      message: 'Your wallets and spending stay on this phone. Sign in again to keep using Dalafin.',
      confirmLabel: 'Sign out',
      danger: true,
    );
    if (yes) await ref.read(authProvider.notifier).signOut();
  }

  /// Avatar with the name's initial, and the name used in the Home greeting.
  Widget _profileCard() {
    final saved = ref.watch(userNameProvider);
    final email = ref.watch(authProvider.select((a) => a.email));
    final initial = saved.isEmpty ? null : saved.characters.first.toUpperCase();
    final changed = _name.text.trim() != saved;
    return DCard(
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: DT.lime, shape: BoxShape.circle),
            child: initial == null
                ? Icon(Iconsax.user_copy, color: DT.onLime, size: 24)
                : Text(initial, style: TextStyle(color: DT.onLime, fontSize: 22, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(saved.isEmpty ? 'Add your name' : saved,
                  style: DT.label.copyWith(fontSize: 17, letterSpacing: -0.2), maxLines: 1, overflow: TextOverflow.ellipsis),
              if (email.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(email, style: DT.caption, maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ]),
          ),
        ]),
        const SizedBox(height: 18),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: DTextField(
              key: const Key('profile_name'),
              controller: _name,
              label: 'Name in your greeting',
              hint: 'e.g. Takudzwa',
              onChanged: (_) => setState(() {}),
            ),
          ),
          const SizedBox(width: 10),
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: RoundIconButton(
              key: const Key('profile_name_save'),
              icon: Iconsax.tick_circle_copy,
              tooltip: 'Save name',
              onPressed: changed
                  ? () async {
                      await ref.read(userNameProvider.notifier).set(_name.text);
                      _name.text = ref.read(userNameProvider);
                      if (mounted) FocusScope.of(context).unfocus();
                      setState(() {});
                    }
                  : null,
            ),
          ),
        ]),
      ]),
    );
  }

  Widget _moneyField(String key, TextEditingController c, String label) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: DTextField(
          key: Key(key),
          controller: c,
          label: label,
          prefix: r'$ ',
          onChanged: (_) => setState(() {}),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
      );

  Future<void> _guard(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } on BackupFormatException catch (e) {
      _toast(e.message, error: true);
    } catch (e) {
      _toast('Something went wrong: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: error ? DT.danger : null,
    ));
  }

  Future<void> _saveBudget(BudgetSettings draft) async {
    await ref.read(settingsProvider.notifier).save(draft);
    ref.read(dataVersionProvider.notifier).state++;
    _toast('Budget saved');
  }

  Future<File> _tempFile(String name, String contents) async {
    final dir = await getTemporaryDirectory();
    return File(p.join(dir.path, name)).writeAsString(contents);
  }

  String get _stamp => dayKey(ref.read(clockProvider)());

  Future<void> _backup() async {
    final json = await ref.read(backupServiceProvider).exportJson();
    final file = await _tempFile('dalafin-backup-$_stamp.json', json);
    await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], subject: 'Dalafin backup $_stamp'));
  }

  Future<void> _exportCsv() async {
    final csv = await ref.read(backupServiceProvider).exportTransactionsCsv();
    final file = await _tempFile('dalafin-transactions-$_stamp.csv', csv);
    await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], subject: 'Dalafin transactions $_stamp'));
  }

  Future<void> _restore() async {
    final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['json']);
    if (picked.isEmpty || !mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Restore backup?'),
        content: const Text('This replaces all data on this phone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Replace', style: TextStyle(color: DT.danger)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(backupServiceProvider).restoreJson(await picked.single.xFile.readAsString());
    ref.read(settingsProvider.notifier).reload();
    ref.read(dataVersionProvider.notifier).state++;
    final s = ref.read(settingsProvider);
    setState(() {
      _income.text = _input(s.monthlyIncomeCents);
      _fixed.text = _input(s.fixedExpensesCents);
      _savings.text = _input(s.savingsTargetCents);
    });
    _toast('Backup restored');
  }
}
