import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/money/money.dart';
import '../../../../core/providers.dart';
import '../../../../core/utils/tariff_calculator.dart';
import '../../../../domain/models.dart';
import '../../../../domain/wishlist_rules.dart';

const List<String> expenseCategories = [
  'Food & Dining',
  'Entertainment',
  'Shopping',
  'Transport',
  'Bills & Utilities',
  'Health & Fitness',
  'Other',
];

/// Expenses at or above this (outside Bills) trigger the Emergency Pause.
const int emergencyPauseThresholdCents = 5000;
const int minJustificationChars = 20;

class LogSpendScreen extends ConsumerStatefulWidget {
  const LogSpendScreen({super.key, this.editing, this.prefillName, this.prefillCents, this.fromWishlistId});

  /// When set, the screen edits this expense instead of creating one.
  final Txn? editing;
  final String? prefillName;
  final int? prefillCents;

  /// Wishlist item to mark `purchased` once the expense is saved.
  final String? fromWishlistId;

  @override
  ConsumerState<LogSpendScreen> createState() => _LogSpendScreenState();
}

class _LogSpendScreenState extends ConsumerState<LogSpendScreen> {
  String _amountStr = '';
  final _noteController = TextEditingController();
  String _selectedCategory = expenseCategories.first;
  String? _selectedAccountId;
  bool _showBeforeYouBuy = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    if (e != null) {
      _amountStr = _centsToInput(e.amountCents);
      _noteController.text = e.note ?? '';
      _selectedCategory = e.category ?? expenseCategories.last;
      _selectedAccountId = e.accountId;
    } else {
      if (widget.prefillCents != null) _amountStr = _centsToInput(widget.prefillCents!);
      if (widget.prefillName != null) _noteController.text = widget.prefillName!;
    }
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  static String _centsToInput(int cents) => '${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';

  int get _amountCents => parseToCents(_amountStr) ?? 0;

  void _handleKeyPress(String key) {
    var next = _amountStr;
    if (key == '.') {
      if (next.contains('.')) return;
      if (next.isEmpty) next = '0';
    }
    next += key;
    if (next.length > 9 || parseToCents(next) == null) return; // max 2 decimals
    setState(() => _amountStr = next);
  }

  void _handleDelete() {
    if (_amountStr.isEmpty) return;
    setState(() => _amountStr = _amountStr.substring(0, _amountStr.length - 1));
  }

  AccountWithBalance? _selectedAccount(List<AccountWithBalance> accounts) {
    if (accounts.isEmpty) return null;
    return accounts.firstWhere((a) => a.account.id == _selectedAccountId, orElse: () => accounts.first);
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsProvider).valueOrNull ?? const <AccountWithBalance>[];
    final account = _selectedAccount(accounts);
    final income = ref.watch(settingsProvider).monthlyIncomeCents;

    final amountCents = _amountCents;
    final tariff = TariffCalculator.calculate(amountCents, account?.account.tariff ?? TariffType.none);
    final hourlyRateCents = income / 160.0;
    final hoursWorked = hourlyRateCents > 0 ? amountCents / hourlyRateCents : 0.0;
    final futureValue5YrCents = (amountCents * 1.4025).round(); // 7% p.a. for 5 years
    final canSave = amountCents > 0 && account != null && !_saving;
    // The budget, pause and purchase analysis are in USD; ZiG wallets only track balances in v1.
    final isUsd = (account?.account.currency ?? 'USD') == 'USD';

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: Navigator.of(context).canPop()
            ? IconButton(
                key: const Key('close_log_spend'),
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.of(context).maybePop(),
              )
            : null,
        title: Text(widget.editing == null ? 'Log Expense' : 'Edit Expense',
            style: const TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold)),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(isUsd ? '\$' : 'ZiG',
                    style: const TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
                if (!isUsd) const SizedBox(width: 8),
                Text(
                  _amountStr.isEmpty ? '0' : _amountStr,
                  style: TextStyle(
                    fontSize: 56,
                    fontWeight: FontWeight.bold,
                    letterSpacing: -1.5,
                    color: _amountStr.isEmpty ? AppColors.textMuted : AppColors.textPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (amountCents > 0 && !_showBeforeYouBuy && income > 0 && isUsd)
              TextButton.icon(
                onPressed: () => setState(() => _showBeforeYouBuy = true),
                icon: const Icon(Icons.calculate_outlined, color: AppColors.infoIndigo, size: 18),
                label: const Text('Show Purchase Analysis',
                    style: TextStyle(color: AppColors.infoIndigo, fontWeight: FontWeight.bold, fontSize: 13)),
                style: TextButton.styleFrom(
                  backgroundColor: AppColors.infoIndigo.withValues(alpha: 0.1),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                ),
              ),
            if (_showBeforeYouBuy && amountCents > 0 && isUsd) ...[
              const SizedBox(height: 8),
              _beforeYouBuyCard(hoursWorked, futureValue5YrCents),
            ],
            const SizedBox(height: 16),
            if (tariff.feeCents > 0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.warningBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.warningOrange.withValues(alpha: 0.3)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Tariff Fee: +${formatCents(tariff.feeCents)}',
                        style: const TextStyle(color: AppColors.warningOrange, fontWeight: FontWeight.bold, fontSize: 13)),
                    Text('Total: ${formatCents(tariff.totalCents)}',
                        style: const TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold, fontSize: 13)),
                  ],
                ),
              ),
            const SizedBox(height: 20),
            TextField(
              controller: _noteController,
              decoration: InputDecoration(
                labelText: "What's this for? (optional)",
                hintText: 'e.g., Coffee, Lunch, Groceries',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
                filled: true,
                fillColor: AppColors.surface,
              ),
            ),
            const SizedBox(height: 20),
            _sectionLabel('Pay From Account'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final a in accounts)
                  ChoiceChip(
                    label: Text(a.account.name),
                    selected: a.account.id == account?.account.id,
                    selectedColor: AppColors.textPrimary,
                    backgroundColor: AppColors.surface,
                    labelStyle: TextStyle(
                        color: a.account.id == account?.account.id ? Colors.white : AppColors.textPrimary,
                        fontWeight: FontWeight.bold),
                    onSelected: (s) {
                      if (s) setState(() => _selectedAccountId = a.account.id);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 20),
            _sectionLabel('Category'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final cat in expenseCategories)
                  ChoiceChip(
                    label: Text(cat),
                    selected: _selectedCategory == cat,
                    selectedColor: AppColors.primaryEmerald,
                    backgroundColor: AppColors.surface,
                    labelStyle: TextStyle(
                        color: _selectedCategory == cat ? Colors.white : AppColors.textPrimary,
                        fontWeight: FontWeight.w600),
                    onSelected: (s) {
                      if (s) setState(() => _selectedCategory = cat);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 24),
            _keypad(),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                key: const Key('save_expense'),
                onPressed: canSave ? () => _onSavePressed(account, tariff) : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.textPrimary,
                  disabledBackgroundColor: AppColors.glassBorder,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                child: Text(widget.editing == null ? 'Save Expense' : 'Save Changes',
                    style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionLabel(String text) => Align(
        alignment: Alignment.centerLeft,
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.textSecondary, fontSize: 13)),
      );

  Widget _beforeYouBuyCard(double hoursWorked, int futureValue5YrCents) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.glassBorder),
        ),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Costs in Labor Hours:', style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                Text('${hoursWorked.toStringAsFixed(1)} hrs',
                    style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.warningOrange)),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('5-Yr Opportunity Cost:', style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                Text(formatCents(futureValue5YrCents),
                    style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.safeGreen)),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => setState(() => _showBeforeYouBuy = false),
                child: const Text('Hide Analysis', style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
              ),
            ),
          ],
        ),
      );

  Widget _keypad() {
    const keys = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '.', '0', 'DEL'];
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        childAspectRatio: 2.2,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
      ),
      itemCount: keys.length,
      itemBuilder: (ctx, idx) {
        final k = keys[idx];
        return InkWell(
          key: Key('key_$k'),
          onTap: () => k == 'DEL' ? _handleDelete() : _handleKeyPress(k),
          borderRadius: BorderRadius.circular(12),
          child: Container(
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.glassBorder),
            ),
            child: Center(
              child: k == 'DEL'
                  ? const Icon(Icons.backspace_outlined, size: 20, color: AppColors.textPrimary)
                  : Text(k, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
            ),
          ),
        );
      },
    );
  }

  void _onSavePressed(AccountWithBalance account, TariffResult tariff) {
    // Edits and icebox purchases have already been thought through.
    final needsPause = widget.editing == null &&
        widget.fromWishlistId == null &&
        account.account.currency == 'USD' &&
        _amountCents >= emergencyPauseThresholdCents &&
        _selectedCategory != 'Bills & Utilities';
    if (needsPause) {
      _showEmergencyPauseDialog(account, tariff);
    } else {
      _save(account, tariff, null);
    }
  }

  Future<void> _showEmergencyPauseDialog(AccountWithBalance account, TariffResult tariff) async {
    final choice = await showDialog<_PauseChoice>(
      context: context,
      builder: (ctx) => _EmergencyPauseDialog(amountCents: _amountCents),
    );
    if (choice == null || !mounted) return;
    if (choice.wait) {
      await _waitInstead();
    } else {
      await _save(account, tariff, choice.reason);
    }
  }

  Future<void> _waitInstead() async {
    final now = ref.read(clockProvider)();
    final note = _noteController.text.trim();
    await ref.read(wishlistRepositoryProvider).add(WishlistItem(
          id: const Uuid().v4(),
          name: note.isNotEmpty ? note : _selectedCategory,
          priceCents: _amountCents,
          cooldownDays: pauseCooldownDays,
          addedAt: now,
        ));
    ref.read(dataVersionProvider.notifier).state++;
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text('Paused for 24 hours. Find it in your Wishlist.'),
      backgroundColor: AppColors.infoIndigo,
    ));
    _finish();
  }

  Future<void> _save(AccountWithBalance account, TariffResult tariff, String? emergencyReason) async {
    setState(() => _saving = true);
    final actions = ref.read(transactionActionsProvider);
    final note = _noteController.text.trim().isEmpty ? null : _noteController.text.trim();
    final editing = widget.editing;
    if (editing != null) {
      await actions.update(Txn(
        id: editing.id,
        type: TxnType.expense,
        accountId: account.account.id,
        amountCents: _amountCents,
        feeCents: tariff.feeCents,
        category: _selectedCategory,
        occurredAt: editing.occurredAt,
        isImpulse: editing.isImpulse,
        note: note,
        emergencyReason: editing.emergencyReason,
      ));
    } else {
      await actions.add(Txn(
        id: const Uuid().v4(),
        type: TxnType.expense,
        accountId: account.account.id,
        amountCents: _amountCents,
        feeCents: tariff.feeCents,
        category: _selectedCategory,
        occurredAt: ref.read(clockProvider)(),
        isImpulse: emergencyReason != null,
        note: note,
        emergencyReason: emergencyReason,
      ));
    }
    final wishlistId = widget.fromWishlistId;
    if (wishlistId != null) {
      await ref.read(wishlistRepositoryProvider).setStatus(wishlistId, 'purchased', ref.read(clockProvider)());
      ref.read(dataVersionProvider.notifier).state++;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('Logged ${formatMoney(tariff.totalCents, account.account.currency)} from ${account.account.name}'),
      backgroundColor: AppColors.safeGreen,
    ));
    _finish();
  }

  /// Pop when pushed; on the Log tab, reset the form instead.
  void _finish() {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _amountStr = '';
      _noteController.clear();
      _selectedCategory = expenseCategories.first;
      _showBeforeYouBuy = false;
      _saving = false;
    });
  }
}

class _PauseChoice {
  const _PauseChoice.wait()
      : wait = true,
        reason = null;
  const _PauseChoice.override(this.reason) : wait = false;
  final bool wait;
  final String? reason;
}

/// Owns its text controller so it outlives the dialog's exit animation.
class _EmergencyPauseDialog extends StatefulWidget {
  const _EmergencyPauseDialog({required this.amountCents});
  final int amountCents;

  @override
  State<_EmergencyPauseDialog> createState() => _EmergencyPauseDialogState();
}

class _EmergencyPauseDialogState extends State<_EmergencyPauseDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final length = _reason.text.trim().length;
    return AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Row(
        children: [
          Icon(Icons.pause_circle_filled, color: AppColors.dangerRed),
          SizedBox(width: 8),
          Text('Emergency Pause', style: TextStyle(color: AppColors.dangerRed, fontWeight: FontWeight.bold)),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'This purchase is ${formatCents(widget.amountCents)}. Wait 24 hours, or write why you need it now '
            '(at least $minJustificationChars characters).',
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 14),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('pause_reason'),
            controller: _reason,
            maxLines: 3,
            onChanged: (_) => setState(() {}),
            style: const TextStyle(color: AppColors.textPrimary),
            decoration: InputDecoration(
              hintText: 'Why do you really need this right now?',
              hintStyle: const TextStyle(color: AppColors.textMuted),
              border: const OutlineInputBorder(),
              counterText: '$length/$minJustificationChars',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel', style: TextStyle(color: AppColors.textMuted)),
        ),
        OutlinedButton(
          key: const Key('pause_wait'),
          onPressed: () => Navigator.pop(context, const _PauseChoice.wait()),
          child: const Text('Wait 24h', style: TextStyle(color: AppColors.safeGreen, fontWeight: FontWeight.bold)),
        ),
        ElevatedButton(
          key: const Key('pause_override'),
          onPressed: length >= minJustificationChars
              ? () => Navigator.pop(context, _PauseChoice.override(_reason.text.trim()))
              : null,
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.dangerRed),
          child: const Text('Override & Save', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }
}
