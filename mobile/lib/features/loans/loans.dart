import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';
import '../../core/fees/fee_engine.dart';
import '../../core/fees/fee_rules_provider.dart';
import '../../core/money/money.dart';
import '../../core/notifications/reminders.dart';
import '../../core/providers.dart';
import '../../data/loans_repository.dart';
import '../../domain/loans.dart';
import '../../domain/models.dart';
import '../rounds/rounds.dart' show longDay;

final loansRepositoryProvider = Provider((ref) => LoansRepository(ref.watch(databaseProvider)));

/// A loan with its payments and where it stands today.
class LoanView {
  const LoanView(this.loan, this.payments, this.status);
  final Loan loan;
  final List<LoanPayment> payments;
  final LoanStatus status;
}

/// Every loan, newest first.
final loansProvider = FutureProvider<List<LoanView>>((ref) async {
  ref.watch(dataVersionProvider);
  final today = ref.watch(clockProvider)();
  return _views(ref.watch(loansRepositoryProvider), today);
});

Future<List<LoanView>> _views(LoansRepository repo, DateTime today) async {
  final loans = await repo.list();
  final payments = await repo.payments();
  return [
    for (final l in loans)
      () {
        final mine = [for (final p in payments) if (p.loanId == l.id) p];
        return LoanView(l, mine, loanStatus(l, mine, today));
      }(),
  ];
}

/// The loan each wallet entry belongs to, by transaction id.
final loanOfTxnProvider = Provider<Map<String, String>>((ref) => {
      for (final v in ref.watch(loansProvider).valueOrNull ?? const <LoanView>[]) ...{
        if (v.loan.txnId != null) v.loan.txnId!: v.loan.id,
        for (final p in v.payments)
          if (p.txnId != null) p.txnId!: v.loan.id,
      },
    });

/// Opens the phone's share sheet; Dalafin never sends anything itself.
final shareTextProvider = Provider<Future<void> Function(String)>(
    (ref) => (text) async => SharePlus.instance.share(ShareParams(text: text)));

/// What is still owed on open loans in one direction, by currency: USD, ZiG, then the rest.
List<(String, int)> owedTotals(List<LoanView> loans, LoanDirection direction) {
  final totals = <String, int>{};
  for (final v in loans) {
    if (v.loan.direction != direction || v.status.closed) continue;
    totals[v.loan.currency] = (totals[v.loan.currency] ?? 0) + v.status.leftCents;
  }
  int rank(String c) => c == 'USD' ? 0 : (c == 'ZWG' ? 1 : 2);
  return [for (final e in totals.entries) (e.key, e.value)]
    ..sort((a, b) => rank(a.$1) != rank(b.$1) ? rank(a.$1).compareTo(rank(b.$1)) : a.$1.compareTo(b.$1));
}

String totalsText(List<(String, int)> totals) => [for (final (c, cents) in totals) formatMoney(cents, c)].join(' · ');

/// 1250 as "12.5%".
String rateText(int bp) {
  final whole = bp ~/ 100;
  final frac = (bp % 100).toString().padLeft(2, '0').replaceFirst(RegExp(r'0+$'), '');
  return frac.isEmpty ? '$whole%' : '$whole.$frac%';
}

/// "Due 20 Jan 2027", "Overdue since…", "Paid back on…".
String loanCaption(LoanView v) {
  final s = v.status;
  final l = v.loan;
  final closed = s.closedOn;
  if (closed != null) {
    if (!s.writtenOff) return 'Paid back on ${longDay(closed)}';
    return '${l.lent ? 'Written off' : 'Forgiven'} on ${longDay(closed)}';
  }
  final late = s.overdueSince;
  if (late != null) return 'Overdue since ${longDay(late)}';
  final next = s.nextDue;
  if (next == null) return 'No date set';
  return l.plan == LoanPlan.monthly
      ? '${formatMoney(next.leftCents, l.currency)} due ${longDay(next.date)}'
      : 'Due ${longDay(next.date)}';
}

/// "$100.00 on 1 Dec 2026 · 5% a month · 3 monthly instalments".
String loanTerms(Loan l) {
  final interest = switch (l.interest) {
    LoanInterest.none => 'no interest',
    LoanInterest.once => '${rateText(l.rateBp)} interest',
    LoanInterest.month => '${rateText(l.rateBp)} a month',
    LoanInterest.year => '${rateText(l.rateBp)} a year',
  };
  return [
    '${formatMoney(l.principalCents, l.currency)} on ${longDay(l.startDate)}',
    interest,
    if (l.plan == LoanPlan.monthly) '${l.instalments} monthly instalment${l.instalments == 1 ? '' : 's'}',
  ].join(' · ');
}

/// The usual cost of sending [amountCents] from [from]; money coming in is free.
int loanSendingFee(FeeRules rules, int amountCents, Account from) {
  final provider = providerFor(from.tariff);
  return quoteFee(rules, amountCents, provider, transferKindFor(provider), from.currency).chargeCents;
}

const _slots = 6;

/// Six reminder ids per loan: 3 days before, on the day, then 4 weekly. Clear of rounds' ids.
int _baseId(String loanId) {
  var h = 0;
  for (final c in loanId.codeUnits) {
    h = (h * 31 + c) & 0x3fffffff;
  }
  return 400000 + (h % 100000) * _slots;
}

class LoanActions {
  LoanActions(this._ref);
  final Ref _ref;

  LoansRepository get _repo => _ref.read(loansRepositoryProvider);
  DateTime get _now => _ref.read(clockProvider)();

  /// Loans never change day totals, so a refresh is all that is needed.
  Future<void> _done() async {
    _ref.read(dataVersionProvider.notifier).state++;
    try {
      await syncReminders();
    } catch (_) {
      // The loan is saved; reminders are set again the next time the app opens.
    }
  }

  /// Money out of [account] (with the sending fee) or into it, marked `loan` so it is never spending.
  Txn _entry(String id, Account account, {required bool out, required int cents, required DateTime date, required String note}) {
    final now = _now;
    final today = date.year == now.year && date.month == now.month && date.day == now.day;
    return Txn(
      id: id,
      type: out ? TxnType.expense : TxnType.income,
      accountId: account.id,
      amountCents: cents,
      feeCents: out ? loanSendingFee(_ref.read(feeRulesProvider), cents, account) : 0,
      category: 'Loans',
      note: note,
      kind: 'loan',
      occurredAt: today ? now : DateTime(date.year, date.month, date.day, 12),
    );
  }

  static String _handedOver(Loan l) => l.lent ? 'Lent to ${l.person}' : 'Borrowed from ${l.person}';

  /// Saves a new loan. With a [wallet], the money leaves it (lent) or lands in it (borrowed).
  Future<void> create(Loan l, {Account? wallet}) async {
    if (wallet == null) {
      await _repo.saveWith(l, null);
    } else {
      final id = const Uuid().v4();
      await _repo.saveWith(l.copyWith(txnId: id),
          _entry(id, wallet, out: l.lent, cents: l.principalCents, date: l.startDate, note: _handedOver(l)));
    }
    await _done();
  }

  /// Saves changes; the wallet entry made when the money was handed over follows the loan.
  Future<void> update(Loan l) async {
    final old = l.txnId == null ? null : await _ref.read(transactionRepositoryProvider).byId(l.txnId!);
    Txn? entry;
    if (old != null) {
      final accounts = await _ref.read(accountRepositoryProvider).listWithBalances();
      final wallet = accounts.where((a) => a.account.id == old.accountId).firstOrNull?.account;
      final sameDay = dayKey(old.occurredAt) == dayKey(l.startDate);
      entry = old.copyWith(
        amountCents: l.principalCents,
        feeCents: l.principalCents == old.amountCents || wallet == null || old.type != TxnType.expense
            ? old.feeCents
            : loanSendingFee(_ref.read(feeRulesProvider), l.principalCents, wallet),
        note: _handedOver(l),
        occurredAt: sameDay ? old.occurredAt : DateTime(l.startDate.year, l.startDate.month, l.startDate.day, 12),
      );
    }
    await _repo.saveWith(l, entry);
    await _done();
  }

  Future<void> pay(Loan l, int cents, DateTime date, {Account? wallet}) async {
    final id = wallet == null ? null : const Uuid().v4();
    await _repo.addPayment(
      LoanPayment(id: const Uuid().v4(), loanId: l.id, amountCents: cents, date: date, txnId: id),
      wallet == null
          ? null
          : _entry(id!, wallet,
              out: !l.lent, cents: cents, date: date, note: l.lent ? '${l.person} paid back' : 'Paid back ${l.person}'),
    );
    await _done();
  }

  Future<void> undoPayment(LoanPayment p) async {
    await _repo.deletePayment(p.id);
    await _done();
  }

  /// Written off (lent) or forgiven (borrowed): it stops counting and its reminders stop.
  Future<void> writeOff(Loan l) async {
    final now = _now;
    await _repo.save(l.copyWith(closedOn: DateTime(now.year, now.month, now.day)));
    await _done();
  }

  Future<void> reopen(Loan l) async {
    await _repo.save(l.copyWith(reopen: true));
    await _done();
  }

  /// Removes the loan as if it never happened, wallet entries included.
  Future<void> delete(Loan l) async {
    await _repo.delete(l.id);
    try {
      await _cancel(l.id);
    } catch (_) {
      // Nothing to cancel with; the loan is gone either way.
    }
    await _done();
  }

  Future<void> _cancel(String loanId) async {
    final scheduler = _ref.read(reminderSchedulerProvider);
    for (var i = 0; i < _slots; i++) {
      await scheduler.cancel(_baseId(loanId) + i);
    }
  }

  /// At 09:00: 3 days before the next date and on it, then weekly from the oldest unpaid one.
  Future<void> syncReminders() async {
    final scheduler = _ref.read(reminderSchedulerProvider);
    final now = _now;
    final today = DateTime(now.year, now.month, now.day);
    for (final v in await _views(_repo, now)) {
      final l = v.loan;
      await _cancel(l.id);
      final oldest = v.status.nextDue;
      if (oldest == null) continue;
      final base = _baseId(l.id);
      Future<void> once(int slot, DateTime day, int cents, String body) async {
        final at = DateTime(day.year, day.month, day.day, 9);
        if (!at.isAfter(now)) return;
        final amount = formatMoney(cents, l.currency);
        await scheduler.scheduleOnce(base + slot, at,
            title: l.lent ? '${l.person} owes you $amount' : 'You owe ${l.person} $amount', body: body);
      }

      final next = v.status.schedule.where((i) => i.leftCents > 0 && !i.date.isBefore(today)).firstOrNull;
      if (next != null) {
        final d = next.date;
        await once(0, DateTime(d.year, d.month, d.day - 3), next.leftCents, 'Due in 3 days, on ${longDay(d)}.');
        await once(1, d, next.leftCents, 'Due today.');
      }
      var day = DateTime(oldest.date.year, oldest.date.month, oldest.date.day + 7);
      while (!DateTime(day.year, day.month, day.day, 9).isAfter(now)) {
        day = DateTime(day.year, day.month, day.day + 7);
      }
      final late = v.status.overdueCents > 0;
      for (var i = 0; i < 4; i++) {
        await once(2 + i, DateTime(day.year, day.month, day.day + 7 * i), late ? v.status.overdueCents : oldest.leftCents,
            late ? 'Overdue since ${longDay(oldest.date)}.' : 'It was due on ${longDay(oldest.date)}.');
      }
    }
  }
}

final loanActionsProvider = Provider((ref) => LoanActions(ref));
