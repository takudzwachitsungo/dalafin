import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/constants/app_colors.dart';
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
  bool _busy = false;

  static String _input(int cents) => '${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';

  @override
  void initState() {
    super.initState();
    final s = ref.read(settingsProvider);
    _income = TextEditingController(text: _input(s.monthlyIncomeCents));
    _fixed = TextEditingController(text: _input(s.fixedExpensesCents));
    _savings = TextEditingController(text: _input(s.savingsTargetCents));
  }

  @override
  void dispose() {
    _income.dispose();
    _fixed.dispose();
    _savings.dispose();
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
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Settings', style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _heading('Budget'),
          _moneyField('settings_income', _income, 'Monthly income'),
          _moneyField('settings_fixed', _fixed, 'Fixed bills each month'),
          _moneyField('settings_savings', _savings, 'Savings target each month'),
          Text(
            draft == null ? 'Enter a monthly income.' : 'Safe daily spend: ${formatCents(dailyLimitCents(draft, now))}',
            style: const TextStyle(color: AppColors.safeGreen, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          ElevatedButton(
            key: const Key('settings_save'),
            onPressed: draft == null || _busy ? null : () => _saveBudget(draft),
            style: _primary(),
            child: const Text('Save budget', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
          const SizedBox(height: 32),
          _heading('Your data'),
          const Text(
            'Everything stays on this phone. Back up to a file you keep somewhere safe (Drive, email, WhatsApp to yourself).',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 12),
          _actionTile(const Key('backup_export'), Icons.backup_outlined, 'Back up', 'Save a backup file and share it', _backup),
          _actionTile(const Key('backup_restore'), Icons.restore, 'Restore', 'Replace this phone\'s data from a backup', _restore),
          _actionTile(const Key('csv_export'), Icons.table_chart_outlined, 'Export CSV', 'All transactions, for Excel or Sheets', _exportCsv),
        ],
      ),
    );
  }

  ButtonStyle _primary() => ElevatedButton.styleFrom(
        backgroundColor: AppColors.textPrimary,
        disabledBackgroundColor: AppColors.glassBorder,
        padding: const EdgeInsets.symmetric(vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      );

  Widget _heading(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(text, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
      );

  Widget _moneyField(String key, TextEditingController c, String label) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          key: Key(key),
          controller: c,
          onChanged: (_) => setState(() {}),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: label,
            prefixText: r'$ ',
            filled: true,
            fillColor: AppColors.surface,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
      );

  Widget _actionTile(Key key, IconData icon, String title, String subtitle, Future<void> Function() onTap) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: AppColors.glassBorder),
          ),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            key: key,
            enabled: !_busy,
            leading: Icon(icon, color: AppColors.textPrimary),
            title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(subtitle, style: const TextStyle(fontSize: 12)),
            onTap: () => _guard(onTap),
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
      backgroundColor: error ? AppColors.dangerRed : AppColors.safeGreen,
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
            child: const Text('Replace', style: TextStyle(color: AppColors.dangerRed)),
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
