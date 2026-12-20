/// Meal plans tab: the synced plans, newest first, each opening its text.
///
/// Read-only on the phone: plans are added on the PC
/// (`python -m diet_guard meal-plan add FILE`) and arrive by sync.
library;

import 'package:diet_guard_app/services/meal_plan_service.dart';
import 'package:diet_guard_app/ui/theme.dart';
import 'package:diet_guard_app/widgets/meal_plan_text.dart';
import 'package:material_ui/material_ui.dart';

String _days(MealPlan plan) {
  String short(String day) => day.length == 10
      ? '${day.substring(8, 10)}.${day.substring(5, 7)}.${day.substring(0, 4)}'
      : day;
  if (plan.from.isEmpty) return '';
  return plan.to.isEmpty || plan.to == plan.from
      ? short(plan.from)
      : '${short(plan.from)} – ${short(plan.to)}';
}

/// Lists the stored meal plans.
class MealPlansScreen extends StatelessWidget {
  /// Creates a [MealPlansScreen].
  const MealPlansScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final plans = MealPlanService.isInitialized
        ? MealPlanService.instance.visible()
        : const <MealPlan>[];
    return Scaffold(
      appBar: AppBar(
        title: const Icon(Icons.event_note, semanticLabel: 'Plans'),
      ),
      body: plans.isEmpty
          ? const Center(
              // Nothing synced yet; plans are added on the PC.
              child: Icon(Icons.event_note, size: 64, semanticLabel: 'Plans'),
            )
          : ListView(
              children: [
                for (final plan in plans)
                  ListTile(
                    title: Text(plan.title),
                    subtitle: Text(_days(plan)),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => MealPlanDetailScreen(plan: plan),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

/// One plan's text.
class MealPlanDetailScreen extends StatelessWidget {
  /// Creates a [MealPlanDetailScreen] for [plan].
  const MealPlanDetailScreen({required this.plan, super.key});

  /// The plan shown.
  final MealPlan plan;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(_days(plan))),
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: MealPlanText(plan.text),
      ),
    ),
  );
}
