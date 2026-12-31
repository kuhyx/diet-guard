/// Meal plans tab: one row per planned day, the day nearest today on top.
///
/// Read-only on the phone: plans are added on the PC
/// (`python -m diet_guard meal-plan add FILE.json`) and arrive by sync. Days
/// before today are hidden until the history icon is toggled. A row opens
/// that day: each meal at its slot time from the meal schedule in force that
/// day, with exact macros, and the day's totals. A plan stored as free text
/// (no structured days) still lists as one row and opens its text.
library;

import 'package:design_system/design_system.dart';
import 'package:diet_guard_app/services/meal_plan_service.dart';
import 'package:diet_guard_app/services/meal_schedule_service.dart';
import 'package:diet_guard_app/ui/macro_kind.dart';
import 'package:diet_guard_app/widgets/meal_plan_text.dart';
import 'package:diet_guard_app/widgets/sync_button.dart';
import 'package:material_ui/material_ui.dart';

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String _key(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';

/// `Sun 20.12` for `2026-12-20`; anything unparsable verbatim.
String dayLabel(String day) {
  final date = DateTime.tryParse(day);
  if (date == null) return day;
  return '${_weekdays[date.weekday - 1]} '
      '${day.substring(8, 10)}.${day.substring(5, 7)}';
}

/// `08:00` for minute 480.
String clockLabel(int minute) =>
    '${(minute ~/ 60).toString().padLeft(2, '0')}:'
    '${(minute % 60).toString().padLeft(2, '0')}';

/// Orders [days] for the list: today first, then the coming days, then
/// (only when [showPast]) the past days, most recent first.
List<PlannedDay> orderDays(
  List<PlannedDay> days, {
  required String today,
  required bool showPast,
}) {
  final coming = [
    for (final day in days)
      if (day.day.compareTo(today) >= 0) day,
  ]..sort((a, b) => a.day.compareTo(b.day));
  final past = [
    for (final day in days)
      if (day.day.compareTo(today) < 0) day,
  ]..sort((a, b) => b.day.compareTo(a.day));
  return [...coming, if (showPast) ...past];
}

/// Protein, fat, carbs and kcal glyphs with their numbers, on one row.
class _Macros extends StatelessWidget {
  const _Macros({
    required this.kcal,
    required this.protein,
    required this.fat,
    required this.carbs,
  });

  final int kcal;
  final int protein;
  final int fat;
  final int carbs;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: AppSpacing.md,
    children: [
      MacroFigure(kind: MacroKind.protein, value: '$protein'),
      MacroFigure(kind: MacroKind.fat, value: '$fat'),
      MacroFigure(kind: MacroKind.carbs, value: '$carbs'),
      MacroFigure(kind: MacroKind.kcal, value: '$kcal'),
    ],
  );
}

/// Lists the planned days.
class MealPlansScreen extends StatefulWidget {
  /// Creates a [MealPlansScreen]; [today] overrides the clock for tests.
  const MealPlansScreen({super.key, this.today, this.onSync});

  /// The day treated as today, or null for the clock's.
  final DateTime? today;

  /// Syncs now; null (the site) shows no sync button.
  final Future<void> Function()? onSync;

  @override
  State<MealPlansScreen> createState() => _MealPlansScreenState();
}

class _MealPlansScreenState extends State<MealPlansScreen> {
  bool _showPast = false;

  @override
  Widget build(BuildContext context) {
    final service = MealPlanService.isInitialized
        ? MealPlanService.instance
        : null;
    final today = _key(widget.today ?? DateTime.now());
    final days = orderDays(
      service?.plannedDays() ?? const [],
      today: today,
      showPast: _showPast,
    );
    final textPlans = [
      for (final plan in service?.visible() ?? const <MealPlan>[])
        if (plan.days.isEmpty) plan,
    ];
    return AppPage(
      name: 'Plans',
      actions: [
        if (widget.onSync case final onSync?)
          SyncButton(onSync: onSync, onDone: () => setState(() {})),
        IconButton(
          tooltip: 'Past',
          isSelected: _showPast,
          icon: const Icon(Icons.history, semanticLabel: 'Past days'),
          onPressed: () => setState(() => _showPast = !_showPast),
        ),
      ],
      body: days.isEmpty && textPlans.isEmpty
          ? const Center(
              // Nothing planned from today on; plans are added on the PC.
              child: Icon(Icons.event_note, size: 64, semanticLabel: 'Plans'),
            )
          : ListView(
              padding: AppPage.room,
              children: [
                for (final day in days)
                  ListTile(
                    selected: day.day == today,
                    title: Text(dayLabel(day.day)),
                    subtitle: _Macros(
                      kcal: day.kcal,
                      protein: day.proteinG,
                      fat: day.fatG,
                      carbs: day.carbsG,
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => MealPlanDayScreen(day: day),
                      ),
                    ),
                  ),
                for (final plan in textPlans)
                  ListTile(
                    title: Text(plan.title),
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

/// One planned day: each meal at its slot time, then the day's totals.
class MealPlanDayScreen extends StatelessWidget {
  /// Creates a [MealPlanDayScreen] for [day].
  const MealPlanDayScreen({required this.day, super.key});

  /// The day shown.
  final PlannedDay day;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final slots = MealScheduleService.history.forDay(day.day).slots();
    return AppPage(
      name: dayLabel(day.day),
      body: SafeArea(
        child: SelectionArea(
          child: ListView(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            children: [
              Padding(
                padding: const EdgeInsets.all(AppSpacing.xs),
                child: Text(
                  dayLabel(day.day),
                  style: theme.textTheme.titleMedium,
                ),
              ),
              for (var i = 0; i < day.meals.length; i++)
                AppCard(
                  margin: const EdgeInsets.all(AppSpacing.xs),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Time and meal on one line, macros under them:
                      // five meals fit one screen with no scrolling.
                      Row(
                        spacing: AppSpacing.sm,
                        children: [
                          if (i < slots.length)
                            Text(
                              clockLabel(slots[i]),
                              style: theme.textTheme.titleSmall,
                            ),
                          Expanded(child: Text(day.meals[i].name)),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      _Macros(
                        kcal: day.meals[i].kcal,
                        protein: day.meals[i].proteinG,
                        fat: day.meals[i].fatG,
                        carbs: day.meals[i].carbsG,
                      ),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: _Macros(
                  kcal: day.kcal,
                  protein: day.proteinG,
                  fat: day.fatG,
                  carbs: day.carbsG,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A free-text plan (no structured days), as written.
class MealPlanDetailScreen extends StatelessWidget {
  /// Creates a [MealPlanDetailScreen] for [plan].
  const MealPlanDetailScreen({required this.plan, super.key});

  /// The plan shown.
  final MealPlan plan;

  @override
  Widget build(BuildContext context) => AppPage(
    name: plan.title,
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpacing.sm,
          children: [
            Text(plan.title, style: Theme.of(context).textTheme.titleMedium),
            MealPlanText(plan.text),
          ],
        ),
      ),
    ),
  );
}
