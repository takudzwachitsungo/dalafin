import 'package:flutter/material.dart';
import '../../core/constants/app_colors.dart';

/// Budget settings, backup/restore and export. Filled in by Task 13.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: const Text('Settings', style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.bold)),
        ),
      );
}
