import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../core/money/money.dart';
import '../../core/providers.dart';
import '../../core/ui/kit.dart';
import '../../domain/rounds.dart';
import 'rounds.dart';

/// Set up a round: amount, how often, the payout order (you included) and
/// whether it starts again after everyone has received.
class RoundForm extends ConsumerStatefulWidget {
  const RoundForm({super.key, this.round});
  final Round? round;

  @override
  ConsumerState<RoundForm> createState() => _RoundFormState();
}

class _RoundFormState extends ConsumerState<RoundForm> {
  late final _name = TextEditingController(text: widget.round?.name ?? '');
  late final _amount = TextEditingController(
      text: widget.round == null ? '' : (widget.round!.contributionCents / 100).toStringAsFixed(2));
  final _member = TextEditingController();
  late String _currency = widget.round?.currency ?? 'USD';
  late RoundFrequency _frequency = widget.round?.frequency ?? RoundFrequency.monthly;
  late bool _keepGoing = widget.round?.keepGoing ?? false;
  late DateTime _start = widget.round?.startDate ?? ref.read(clockProvider)();

  /// Payout order. The user is the entry at [_me].
  late final List<String> _members = [...?widget.round?.members];
  late int _me = widget.round?.myIndex ?? 0;

  @override
  void initState() {
    super.initState();
    if (_members.isEmpty) _members.add('Me');
  }

  @override
  void dispose() {
    for (final c in [_name, _amount, _member]) {
      c.dispose();
    }
    super.dispose();
  }

  void _addMember() {
    final name = _member.text.trim();
    if (name.isEmpty) return;
    setState(() {
      _members.add(name);
      _member.clear();
    });
  }

  void _move(int i, int by) {
    final j = i + by;
    if (j < 0 || j >= _members.length) return;
    setState(() {
      final m = _members.removeAt(i);
      _members.insert(j, m);
      if (_me == i) {
        _me = j;
      } else if (_me == j) {
        _me = i;
      }
    });
  }

  void _remove(int i) {
    if (i == _me) return;
    setState(() {
      _members.removeAt(i);
      if (i < _me) _me--;
    });
  }

  Future<void> _pickStart() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _start,
      firstDate: DateTime(_start.year - 3),
      lastDate: DateTime(_start.year + 3),
    );
    if (picked != null) setState(() => _start = picked);
  }

  @override
  Widget build(BuildContext context) {
    final amount = parseToCents(_amount.text.trim());
    final valid = _name.text.trim().isNotEmpty && amount != null && amount > 0 && _members.length >= 2;
    final pot = amount == null ? null : amount * _members.length;
    return FormSheet(
      title: widget.round == null ? 'Add a round' : 'Edit round',
      icon: Iconsax.people_copy,
      iconColor: DT.purple,
      submitLabel: 'Save round',
      submitKey: const Key('round_save'),
      onSubmit: valid
          ? () async {
              await ref.read(roundActionsProvider).save(Round(
                    id: widget.round?.id ?? const Uuid().v4(),
                    name: _name.text.trim(),
                    members: List.of(_members),
                    myIndex: _me,
                    contributionCents: amount,
                    currency: _currency,
                    frequency: _frequency,
                    startDate: DateTime(_start.year, _start.month, _start.day),
                    keepGoing: _keepGoing,
                  ));
              if (context.mounted) Navigator.pop(context);
            }
          : null,
      children: [
        DTextField(
          key: const Key('round_name'),
          controller: _name,
          label: 'Name',
          hint: 'Family round, work round…',
          onChanged: (_) => setState(() {}),
        ),
        ChoiceChips<String>(
          label: 'Currency',
          keyPrefix: 'round_cur',
          options: const [('USD', 'USD', 'usd'), ('ZWG', 'ZiG', 'zwg')],
          selected: _currency,
          onChanged: (v) => setState(() => _currency = v),
        ),
        DTextField(
          key: const Key('round_amount'),
          controller: _amount,
          label: 'Each person pays',
          hint: '0.00',
          prefix: _currency == 'USD' ? '\$ ' : 'ZiG ',
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
        ),
        ChoiceChips<RoundFrequency>(
          label: 'How often',
          keyPrefix: 'round_freq',
          options: const [
            (RoundFrequency.weekly, 'Weekly', 'weekly'),
            (RoundFrequency.fortnightly, 'Every 2 weeks', 'fortnightly'),
            (RoundFrequency.monthly, 'Monthly', 'monthly'),
          ],
          selected: _frequency,
          onChanged: (v) => setState(() => _frequency = v),
        ),
        GroupCard(children: [
          GroupRow(
            key: const Key('round_start'),
            icon: Iconsax.calendar_1_copy,
            color: DT.sky,
            title: 'First payment',
            subtitle: longDay(_start),
            onTap: _pickStart,
          ),
        ]),
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const FieldLabel('Payout order'),
          Text('Top receives first. Move "Me" to your place.', style: DT.caption),
          const SizedBox(height: 8),
          for (var i = 0; i < _members.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(children: [
                SizedBox(width: 34, child: Text(ordinalTurn(i + 1), style: DT.caption)),
                Expanded(
                  child: Text(i == _me ? 'Me' : _members[i],
                      style: DT.label.copyWith(color: i == _me ? DT.limeInk : DT.text)),
                ),
                IconButton(
                  key: Key('round_member_up_$i'),
                  tooltip: 'Move up',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Iconsax.arrow_up_2_copy, size: 18, color: DT.text2),
                  onPressed: i == 0 ? null : () => _move(i, -1),
                ),
                IconButton(
                  key: Key('round_member_down_$i'),
                  tooltip: 'Move down',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Iconsax.arrow_down_1_copy, size: 18, color: DT.text2),
                  onPressed: i == _members.length - 1 ? null : () => _move(i, 1),
                ),
                IconButton(
                  key: Key('round_member_remove_$i'),
                  tooltip: 'Remove',
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Iconsax.close_circle_copy, size: 18, color: i == _me ? DT.stroke : DT.text3),
                  onPressed: i == _me ? null : () => _remove(i),
                ),
              ]),
            ),
          Row(children: [
            Expanded(
              child: DTextField(
                key: const Key('round_member_field'),
                controller: _member,
                label: 'Add a member',
                hint: 'Name',
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _addMember(),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 8),
            Padding(
              padding: const EdgeInsets.only(top: 22),
              child: RoundIconButton(
                  key: const Key('round_member_add'), icon: Iconsax.add_copy, tooltip: 'Add member', onPressed: _addMember),
            ),
          ]),
          if (pot != null && _members.length >= 2) ...[
            const SizedBox(height: 8),
            Text('Each turn, one person receives ${formatMoney(pot, _currency)}.', style: DT.caption),
          ],
        ]),
        SwitchListTile(
          key: const Key('round_keep_going'),
          contentPadding: EdgeInsets.zero,
          activeTrackColor: DT.lime,
          title: Text('Keep going', style: DT.label),
          subtitle: Text('Start again from the top after everyone has received', style: DT.caption),
          value: _keepGoing,
          onChanged: (v) => setState(() => _keepGoing = v),
        ),
      ],
    );
  }
}

String ordinalTurn(int n) {
  if (n % 100 >= 11 && n % 100 <= 13) return '${n}th';
  return switch (n % 10) { 1 => '${n}st', 2 => '${n}nd', 3 => '${n}rd', _ => '${n}th' };
}
