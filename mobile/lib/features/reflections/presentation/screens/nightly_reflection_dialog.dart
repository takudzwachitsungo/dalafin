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
  String _selectedMood = '😄';
  final _notesController = TextEditingController();
  final _regretController = TextEditingController();
  bool _saving = false;

  final List<String> _moods = ['😄', '😐', '😔'];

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
              for (final mood in _moods)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: GestureDetector(
                      onTap: () => setState(() => _selectedMood = mood),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _selectedMood == mood ? DT.purple.withValues(alpha: 0.18) : DT.surface,
                          borderRadius: BorderRadius.circular(DT.rSmall),
                          border: Border.all(color: _selectedMood == mood ? DT.purple : DT.stroke, width: _selectedMood == mood ? 1.6 : 1),
                        ),
                        child: Text(mood, style: const TextStyle(fontSize: 28)),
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
      const SnackBar(content: Text('Reflection saved 🌙'), backgroundColor: DT.surfaceHigh),
    );
  }
}
