import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/ui/kit.dart';
import '../../core/money/money.dart';
import '../../core/providers.dart';
import '../../data/backup_service.dart';
import '../../domain/budget_engine.dart';
import '../../domain/models.dart';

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
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            Row(children: [
              if (Navigator.of(context).canPop())
                RoundIconButton(icon: Iconsax.arrow_left_copy, tooltip: 'Back', onPressed: () => Navigator.of(context).maybePop()),
              if (Navigator.of(context).canPop()) const SizedBox(width: 12),
              Text('Profile', style: DT.title),
            ]),
            const SizedBox(height: 20),
            _profileCard(),
            const SizedBox(height: 28),
            _heading('Monthly budget'),
            DCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _moneyField('settings_income', _income, 'Monthly income'),
                _moneyField('settings_fixed', _fixed, 'Fixed bills each month'),
                _moneyField('settings_savings', _savings, 'Savings target each month'),
                const SizedBox(height: 4),
                Row(children: [
                  Expanded(child: Text('Safe daily spend', style: DT.caption)),
                  Text(
                    draft == null ? 'Enter a monthly income.' : formatCents(dailyLimitCents(draft, now)),
                    style: DT.bodyStrong.copyWith(color: DT.limeInk, fontSize: 18),
                  ),
                ]),
                const SizedBox(height: 16),
                PrimaryButton(
                  buttonKey: const Key('settings_save'),
                  label: 'Save budget',
                  onPressed: draft == null || _busy ? null : () => _saveBudget(draft),
                ),
              ]),
            ),
            const SizedBox(height: 28),
            _heading('Appearance'),
            SegmentedPills(
              keyPrefix: 'appearance',
              options: const ['Light', 'Dark'],
              selected: ref.watch(darkThemeProvider) ? 1 : 0,
              onChanged: (i) => ref.read(darkThemeProvider.notifier).setDark(i == 1),
            ),
            const SizedBox(height: 28),
            _heading('Your data'),
            Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text(
                'Everything stays on this phone. Back up to a file you keep somewhere safe (Drive, email, WhatsApp to yourself).',
                style: TextStyle(color: DT.text2, fontSize: 13, height: 1.4),
              ),
            ),
            _actionTile(const Key('backup_export'), Iconsax.document_upload_copy, DT.limeInk, 'Back up',
                'Save a backup file and share it', _backup),
            _actionTile(const Key('backup_restore'), Iconsax.refresh_circle_copy, DT.amber, 'Restore',
                'Replace this phone\'s data from a backup', _restore),
            _actionTile(const Key('csv_export'), Iconsax.document_text_copy, DT.sky, 'Export CSV',
                'All transactions, for Excel or Sheets', _exportCsv),
          ],
        ),
      ),
    );
  }

  Widget _heading(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 12, left: 4),
        child: Text(text.toUpperCase(), style: DT.caption.copyWith(letterSpacing: 1.1, fontSize: 11, fontWeight: FontWeight.w700)),
      );

  /// Avatar with the name's initial, and the name used in the Home greeting.
  Widget _profileCard() {
    final saved = ref.watch(userNameProvider);
    final initial = saved.isEmpty ? null : saved.characters.first.toUpperCase();
    final changed = _name.text.trim() != saved;
    return DCard(
      padding: const EdgeInsets.all(16),
      child: Row(children: [
        Container(
          width: 52,
          height: 52,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: DT.lime, shape: BoxShape.circle),
          child: initial == null
              ? Icon(Iconsax.user_copy, color: DT.onLime, size: 22)
              : Text(initial, style: TextStyle(color: DT.onLime, fontSize: 20, fontWeight: FontWeight.w700)),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: DTextField(
            key: const Key('profile_name'),
            controller: _name,
            label: 'Your name',
            hint: 'Shown in the Home greeting',
            onChanged: (_) => setState(() {}),
          ),
        ),
        const SizedBox(width: 8),
        RoundIconButton(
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

  Widget _actionTile(Key key, IconData icon, Color color, String title, String subtitle, Future<void> Function() onTap) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Opacity(
          opacity: _busy ? 0.5 : 1,
          child: DCard(
            key: key,
            padding: const EdgeInsets.all(14),
            onTap: _busy ? null : () => _guard(onTap),
            child: Row(children: [
              IconTile(icon: icon, color: color, size: 42),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: DT.label.copyWith(fontSize: 15)),
                  const SizedBox(height: 2),
                  Text(subtitle, style: DT.caption),
                ]),
              ),
              Icon(Iconsax.arrow_right_3_copy, color: DT.text3),
            ]),
          ),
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
