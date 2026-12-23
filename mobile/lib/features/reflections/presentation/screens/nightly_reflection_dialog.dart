import 'package:flutter/material.dart';
import '../../../../core/ui/kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/providers.dart';
import '../../../../domain/models.dart';

class NightlyReflectionDialog extends ConsumerStatefulWidget {
  const NightlyReflectionDialog({super.key});

  @override
  ConsumerState<NightlyReflectionDialog> createState() => _NightlyReflectionDialogState();
}

class _NightlyReflectionDialogState extends ConsumerState<NightlyReflectionDialog> {
  String _selectedMood = 'good';
  final _notesController = TextEditingController();
  final _regretController = TextEditingController();
  bool _saving = false;

  static const _moods = [
    ('good', 'Good', Icons.sentiment_satisfied_alt_rounded, DT.lime),
    ('okay', 'Okay', Icons.sentiment_neutral_rounded, DT.amber),
    ('rough', 'Rough', Icons.sentiment_dissatisfied_rounded, DT.coral),
  ];

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: DT.surfaceHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(DT.rCard)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const IconTile(icon: Icons.nightlight_round, color: DT.purple, size: 48),
            const SizedBox(height: 14),
            const Text('Nightly Reflection', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: DT.text)),
            const SizedBox(height: 6),
            const Text('How do you feel about your spending today?', style: TextStyle(color: DT.text2, fontSize: 14)),
            const SizedBox(height: 18),
            Row(children: [
              for (final (value, label, icon, color) in _moods)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Semantics(
                      button: true,
                      selected: _selectedMood == value,
                      label: label,
                      child: GestureDetector(
                        key: Key('mood_$value'),
                        onTap: () => setState(() => _selectedMood = value),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          decoration: BoxDecoration(
                            color: _selectedMood == value ? color.withValues(alpha: 0.16) : DT.surface,
                            borderRadius: BorderRadius.circular(DT.rSmall),
                            border: Border.all(
                                color: _selectedMood == value ? color : DT.stroke, width: _selectedMood == value ? 1.6 : 1),
                          ),
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            Icon(icon, size: 28, color: _selectedMood == value ? color : DT.text2),
                            const SizedBox(height: 6),
                            Text(label,
                                style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: _selectedMood == value ? DT.text : DT.text2)),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
            const SizedBox(height: 18),
            DTextField(
              key: const Key('reflection_regret'),
              controller: _regretController,
              label: 'A purchase you regret, or are proud of?',
              hint: r'e.g. $12 on fast food when stressed',
            ),
            const SizedBox(height: 12),
            DTextField(
              key: const Key('reflection_notes'),
              controller: _notesController,
              label: 'Anything you learned today?',
              maxLines: 2,
            ),
            const SizedBox(height: 18),
            PrimaryButton(label: 'Complete Reflection', onPressed: _saving ? null : _submitReflection),
            const SizedBox(height: 6),
            Center(
              child: TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Skip', style: TextStyle(color: DT.text3)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _notesController.dispose();
    _regretController.dispose();
    super.dispose();
  }

  Future<void> _submitReflection() async {
    setState(() => _saving = true);
    final regret = _regretController.text.trim();
    final notes = _notesController.text.trim();
    final note = [
      if (regret.isNotEmpty) 'Regret: $regret',
      if (notes.isNotEmpty) 'Notes: $notes',
    ].join('\n');
    final now = ref.read(clockProvider)();
    await ref.read(reflectionRepositoryProvider).upsertForDate(Reflection(
          id: const Uuid().v4(),
          date: dayKey(now),
          mood: _selectedMood,
          note: note.isEmpty ? null : note,
          createdAt: now,
        ));
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.pop(context);
    messenger.showSnackBar(
      const SnackBar(content: Text('Reflection saved'), backgroundColor: DT.surfaceHigh),
    );
  }
}
