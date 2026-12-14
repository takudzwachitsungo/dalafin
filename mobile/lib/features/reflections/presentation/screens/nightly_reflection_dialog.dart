import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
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
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.infoIndigo.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.nightlight_round, color: AppColors.infoIndigo, size: 24),
                ),
                const SizedBox(width: 12),
                const Text(
                  "Nightly Reflection",
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Text(
              "How do you feel about your spending decisions today?",
              style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
            ),
            const SizedBox(height: 16),

            // MOOD SELECTOR
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: _moods.map((mood) {
                final isSelected = _selectedMood == mood;
                return GestureDetector(
                  onTap: () => setState(() => _selectedMood = mood),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    decoration: BoxDecoration(
                      color: isSelected ? AppColors.infoIndigo.withValues(alpha: 0.2) : AppColors.surfaceLight,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isSelected ? AppColors.infoIndigo : AppColors.glassBorder,
                        width: isSelected ? 2 : 1,
                      ),
                    ),
                    child: Text(mood, style: const TextStyle(fontSize: 28)),
                  ),
                );
              }).toList(),
            ),

            const SizedBox(height: 20),

            // REGRET OR PROUD NOTE
            TextField(
              key: const Key('reflection_regret'),
              controller: _regretController,
              style: const TextStyle(color: AppColors.textPrimary),
              decoration: const InputDecoration(
                labelText: "Any regretful or proud purchase today?",
                labelStyle: TextStyle(color: AppColors.textSecondary),
                hintText: "e.g. Spent \$12 on fast food when stressed",
                hintStyle: TextStyle(color: AppColors.textMuted),
                border: OutlineInputBorder(),
              ),
            ),

            const SizedBox(height: 16),

            // GENERAL REFLECTION NOTES
            TextField(
              key: const Key('reflection_notes'),
              controller: _notesController,
              maxLines: 2,
              style: const TextStyle(color: AppColors.textPrimary),
              decoration: const InputDecoration(
                labelText: "General learnings or thoughts",
                labelStyle: TextStyle(color: AppColors.textSecondary),
                hintText: "What did you learn today?",
                hintStyle: TextStyle(color: AppColors.textMuted),
                border: OutlineInputBorder(),
              ),
            ),

            const SizedBox(height: 20),

            // ACTION BUTTONS
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text("Skip", style: TextStyle(color: AppColors.textMuted)),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: _saving ? null : _submitReflection,
                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryEmerald),
                  child: const Text("Complete Reflection", style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
                ),
              ],
            )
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
      const SnackBar(content: Text('Reflection saved 🌙'), backgroundColor: AppColors.primaryEmerald),
    );
  }
}
