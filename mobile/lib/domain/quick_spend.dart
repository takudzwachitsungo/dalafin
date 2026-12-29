/// A one-tap spend ("Kombi \$1.00") logged from one balance.
class QuickSpend {
  const QuickSpend({
    required this.id,
    required this.label,
    required this.amountCents,
    required this.category,
    required this.accountId,
    this.position = 0,
  });

  final String id;
  final String label;
  final int amountCents;
  final String category;
  final String accountId;
  final int position;

  QuickSpend copyWith({String? label, int? amountCents, String? category, String? accountId, int? position}) => QuickSpend(
        id: id,
        label: label ?? this.label,
        amountCents: amountCents ?? this.amountCents,
        category: category ?? this.category,
        accountId: accountId ?? this.accountId,
        position: position ?? this.position,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'label': label,
        'amount_cents': amountCents,
        'category': category,
        'account_id': accountId,
        'position': position,
      };

  factory QuickSpend.fromMap(Map<String, Object?> m) => QuickSpend(
        id: m['id'] as String,
        label: m['label'] as String,
        amountCents: m['amount_cents'] as int,
        category: m['category'] as String,
        accountId: m['account_id'] as String,
        position: m['position'] as int? ?? 0,
      );
}
