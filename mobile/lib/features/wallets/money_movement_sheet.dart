import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../core/constants/app_colors.dart';
import '../../core/money/money.dart';
import '../../core/providers.dart';
import '../../core/utils/tariff_calculator.dart';
import '../../domain/models.dart';

/// Form for logging income or moving money between wallets.
class MoneyMovementSheet extends ConsumerStatefulWidget {
  const MoneyMovementSheet.income({super.key, this.editing}) : type = TxnType.income;
  const MoneyMovementSheet.transfer({super.key, this.editing}) : type = TxnType.transfer;

  final TxnType type;
  final Txn? editing;

  /// Shows the sheet as a modal bottom sheet.
  static Future<void> show(BuildContext context, MoneyMovementSheet sheet) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: AppColors.background,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        builder: (_) => sheet,
      );

  @override
  ConsumerState<MoneyMovementSheet> createState() => _MoneyMovementSheetState();
}

class _MoneyMovementSheetState extends ConsumerState<MoneyMovementSheet> {
  final _amount = TextEditingController();
  final _fee = TextEditingController();
  final _note = TextEditingController();
  String? _fromId;
  String? _toId;
  bool _feeEdited = false;
  bool _saving = false;

  bool get _isTransfer => widget.type == TxnType.transfer;

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    if (e != null) {
      _amount.text = _toInput(e.amountCents);
      _note.text = e.note ?? '';
      if (_isTransfer) {
        _fromId = e.accountId;
        _toId = e.toAccountId;
        _fee.text = _toInput(e.feeCents);
        _feeEdited = true;
      } else {
        _toId = e.accountId;
      }
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _fee.dispose();
    _note.dispose();
    super.dispose();
  }

  static String _toInput(int cents) => '${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';

  void _ensureDefaults(List<AccountWithBalance> accounts) {
    if (accounts.isEmpty) return;
    _fromId ??= accounts.first.account.id;
    _toId ??= _isTransfer && accounts.length > 1 ? accounts[1].account.id : accounts.first.account.id;
  }

  void _refreshFee(List<AccountWithBalance> accounts) {
    if (!_isTransfer || _feeEdited) return;
    final from = accounts.where((a) => a.account.id == _fromId).firstOrNull;
    final amount = parseToCents(_amount.text.trim()) ?? 0;
    final fee = TariffCalculator.calculate(amount, from?.account.tariff ?? TariffType.none).feeCents;
    _fee.text = amount == 0 ? '' : _toInput(fee);
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsProvider).valueOrNull ?? const <AccountWithBalance>[];
    _ensureDefaults(accounts);

    final amount = parseToCents(_amount.text.trim()) ?? 0;
    final fee = _isTransfer ? parseToCents(_fee.text.trim().isEmpty ? '0' : _fee.text.trim()) : 0;
    String? currencyOf(String? id) => accounts.where((a) => a.account.id == id).firstOrNull?.account.currency;
    // No exchange rate until v2, so transfers stay within one currency.
    final crossCurrency = _isTransfer && _fromId != _toId && currencyOf(_fromId) != currencyOf(_toId);
    final valid = amount > 0 &&
        fee != null &&
        !crossCurrency &&
        (!_isTransfer || (_fromId != null && _toId != null && _fromId != _toId));

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _isTransfer ? (widget.editing == null ? 'Transfer' : 'Edit Transfer') : (widget.editing == null ? 'Add Income' : 'Edit Income'),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
            ),
            const SizedBox(height: 16),
            _field('mm_amount', _amount, 'Amount', onChanged: (_) => setState(() => _refreshFee(accounts))),
            if (_isTransfer) ...[
              _label('From'),
              _walletChips('from', accounts, _fromId, (id) => setState(() {
                    _fromId = id;
                    _refreshFee(accounts);
                  })),
              const SizedBox(height: 12),
            ],
            _label(_isTransfer ? 'To' : 'Into wallet'),
            _walletChips('to', accounts, _toId, (id) => setState(() => _toId = id)),
            const SizedBox(height: 12),
            if (_isTransfer)
              _field('mm_fee', _fee, 'Fee (from the sending wallet)',
                  onChanged: (_) => setState(() => _feeEdited = true)),
            if (_isTransfer && _fromId != null && _fromId == _toId)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text('Choose two different wallets.', style: TextStyle(color: AppColors.dangerRed)),
              ),
            if (crossCurrency)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text('Transfers need two wallets in the same currency (USD↔ZiG arrives with exchange rates in v2).',
                    style: TextStyle(color: AppColors.dangerRed)),
              ),
            _field('mm_note', _note, 'Note (optional)', money: false),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                key: const Key('mm_save'),
                onPressed: valid && !_saving ? () => _save(amount, fee) : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.textPrimary,
                  disabledBackgroundColor: AppColors.glassBorder,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                child: const Text('Save', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.textSecondary, fontSize: 13)),
      );

  Widget _field(String key, TextEditingController c, String label, {bool money = true, ValueChanged<String>? onChanged}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          key: Key(key),
          controller: c,
          onChanged: onChanged,
          keyboardType: money ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
          decoration: InputDecoration(
            labelText: label,
            filled: true,
            fillColor: AppColors.surface,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
          ),
        ),
      );

  Widget _walletChips(String prefix, List<AccountWithBalance> accounts, String? selected, ValueChanged<String> onPick) =>
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final a in accounts)
            ChoiceChip(
              key: Key('${prefix}_${a.account.id}'),
              label: Text(a.account.name),
              selected: a.account.id == selected,
              selectedColor: AppColors.textPrimary,
              backgroundColor: AppColors.surface,
              labelStyle: TextStyle(
                  color: a.account.id == selected ? Colors.white : AppColors.textPrimary, fontWeight: FontWeight.bold),
              onSelected: (s) {
                if (s) onPick(a.account.id);
              },
            ),
        ],
      );

  Future<void> _save(int amount, int fee) async {
    setState(() => _saving = true);
    final note = _note.text.trim().isEmpty ? null : _note.text.trim();
    final editing = widget.editing;
    final txn = Txn(
      id: editing?.id ?? const Uuid().v4(),
      type: widget.type,
      accountId: _isTransfer ? _fromId! : _toId!,
      toAccountId: _isTransfer ? _toId : null,
      amountCents: amount,
      feeCents: fee,
      occurredAt: editing?.occurredAt ?? ref.read(clockProvider)(),
      note: note,
    );
    final actions = ref.read(transactionActionsProvider);
    await (editing == null ? actions.add(txn) : actions.update(txn));
    if (mounted) Navigator.of(context).pop();
  }
}
