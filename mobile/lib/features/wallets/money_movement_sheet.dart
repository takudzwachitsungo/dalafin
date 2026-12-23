import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../core/ui/kit.dart';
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
        backgroundColor: DT.surface,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(DT.rHero))),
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
            Center(
              child: Container(
                  width: 40, height: 4, decoration: BoxDecoration(color: DT.stroke, borderRadius: BorderRadius.circular(2))),
            ),
            const SizedBox(height: 16),
            Row(children: [
              IconTile(
                icon: _isTransfer ? Iconsax.arrow_swap_horizontal_copy : Iconsax.money_recive_copy,
                color: _isTransfer ? DT.sky : DT.limeInk,
                size: 40,
              ),
              const SizedBox(width: 12),
              Text(
                _isTransfer ? (widget.editing == null ? 'Transfer' : 'Edit transfer') : (widget.editing == null ? 'Add income' : 'Edit income'),
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: DT.text),
              ),
            ]),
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
              Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text('Choose two different wallets.', style: TextStyle(color: DT.danger, fontSize: 13)),
              ),
            if (crossCurrency)
              Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text('Transfers need two wallets in the same currency (USD↔ZiG arrives with exchange rates in v2).',
                    style: TextStyle(color: DT.danger, fontSize: 13)),
              ),
            _field('mm_note', _note, 'Note (optional)', money: false),
            const SizedBox(height: 4),
            PrimaryButton(
              buttonKey: const Key('mm_save'),
              label: 'Save',
              onPressed: valid && !_saving ? () => _save(amount, fee) : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text.toUpperCase(), style: DT.caption.copyWith(letterSpacing: 1.1, fontSize: 11, fontWeight: FontWeight.w700)),
      );

  Widget _field(String key, TextEditingController c, String label, {bool money = true, ValueChanged<String>? onChanged}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: DTextField(
          key: Key(key),
          controller: c,
          label: label,
          prefix: money ? r'$ ' : null,
          onChanged: onChanged,
          keyboardType: money ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
        ),
      );

  Widget _walletChips(String prefix, List<AccountWithBalance> accounts, String? selected, ValueChanged<String> onPick) =>
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final a in accounts)
            SelectPill(
              key: Key('${prefix}_${a.account.id}'),
              label: a.account.name,
              icon: Iconsax.wallet_2_copy,
              selected: a.account.id == selected,
              color: _isTransfer && prefix == 'from' ? DT.coral : DT.limeInk,
              onTap: () => onPick(a.account.id),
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
