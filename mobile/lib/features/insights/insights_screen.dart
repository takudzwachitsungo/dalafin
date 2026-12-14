import 'package:flutter/material.dart';
import '../../core/ui/kit.dart';

/// On-device insights (Task 5 fills this in).
class InsightsScreen extends StatelessWidget {
  const InsightsScreen({super.key, this.onSwitchTab});

  /// Lets an insight jump to another tab (e.g. Budget = 1).
  final ValueChanged<int>? onSwitchTab;

  @override
  Widget build(BuildContext context) => const Scaffold(
        backgroundColor: DT.bg,
        body: SafeArea(child: Padding(padding: EdgeInsets.all(20), child: Text('Insights', style: DT.title))),
      );
}
