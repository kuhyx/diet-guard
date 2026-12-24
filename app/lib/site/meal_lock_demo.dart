/// What the desktop lock asks for, inside [showLockDemo]: one meal for each
/// slot left empty. Meals typed here are kept in memory only.
library;

import 'dart:async';

import 'package:diet_guard_app/models/food_suggestion.dart';
import 'package:diet_guard_app/models/local_time.dart';
import 'package:diet_guard_app/screens/log_meal_actions.dart';
import 'package:diet_guard_app/services/app_settings_service.dart';
import 'package:diet_guard_app/services/foodbank_service.dart';
import 'package:diet_guard_app/services/log_storage_service.dart';
import 'package:diet_guard_app/site/lock_demo_shell.dart';
import 'package:diet_guard_app/site/staples.dart';
import 'package:diet_guard_app/ui/icon_field.dart';
import 'package:diet_guard_app/widgets/autocomplete_suggestion_list.dart';
import 'package:diet_guard_app/widgets/macro_input_row.dart';
import 'package:material_ui/material_ui.dart';

/// The invented empty slots the demo asks about.
const List<String> demoSlots = ['12:00', '16:00'];

/// Opens the meal lock demo.
Future<void> showMealLockDemo(BuildContext context) => showLockDemo(
  context,
  builder: (_, unlock) => MealLockDemo(onUnlock: unlock),
);

/// The demo's form; calls [onUnlock] after the last slot is filled.
class MealLockDemo extends StatefulWidget {
  /// Creates the form.
  const MealLockDemo({required this.onUnlock, super.key});

  /// Opens the lock.
  final VoidCallback onUnlock;

  @override
  State<MealLockDemo> createState() => _MealLockDemoState();
}

class _MealLockDemoState extends State<MealLockDemo> {
  final _desc = TextEditingController();
  final _macros = MacroControllers();
  final List<(String, double)> _meals = [];
  List<FoodSuggestion> _suggestions = const [];
  int _filled = 0;
  bool _rejected = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadToday());
  }

  /// Today's logged meals, read only: they count toward the budget.
  Future<void> _loadToday() async {
    final log = await LogStorageService.instance.readLog();
    final today = log[localDateKey(DateTime.now())] ?? const [];
    if (!mounted) return;
    setState(
      () => _meals.insertAll(0, [
        for (final entry in today)
          if (!entry.deleted) (entry.desc, entry.kcal),
      ]),
    );
  }

  @override
  void dispose() {
    _desc.dispose();
    _macros.dispose();
    super.dispose();
  }

  Future<void> _search(String query) async {
    if (query.trim().isEmpty) {
      setState(() => _suggestions = const []);
      return;
    }
    final banked = await FoodBankService.instance.search(query, closest: false);
    if (!mounted || query != _desc.text) return;
    final names = {for (final s in banked) s.name.toLowerCase()};
    setState(
      () => _suggestions = [
        ...banked,
        ...searchStaples(query).where((s) => !names.contains(s.name)),
      ].take(5).toList(),
    );
  }

  void _select(FoodSuggestion suggestion) {
    fillControllersFromSuggestion(suggestion, _desc, _macros);
    setState(() => _suggestions = const []);
  }

  void _log() {
    if (_filled == demoSlots.length) return;
    final desc = _desc.text.trim();
    final kcal = nutritionFromControllers(_macros, 'manual').kcal;
    if (desc.isEmpty || kcal <= 0) {
      setState(() => _rejected = true);
      return;
    }
    setState(() {
      _meals.add((desc, kcal));
      _filled++;
      _rejected = false;
      _suggestions = const [];
      _desc.clear();
      _macros.clear();
    });
    if (_filled == demoSlots.length) widget.onUnlock();
  }

  @override
  Widget build(BuildContext context) {
    final eaten = _meals.fold<double>(0, (sum, meal) => sum + meal.$2);
    final budget = AppSettingsService.dailyKcalGoal;
    final slot = _filled.clamp(0, demoSlots.length - 1);
    final title = Theme.of(context).textTheme.titleLarge;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text(
            '◷ ${demoSlots[slot]}   ${slot + 1}/${demoSlots.length}',
            textAlign: TextAlign.center,
            style: title,
          ),
          IconField(
            icon: Icons.fastfood,
            semanticLabel: 'Food',
            controller: _desc,
            onChanged: _search,
            onSubmitted: (_) => _log(),
          ),
          if (_suggestions.isNotEmpty)
            AutocompleteSuggestionList(
              suggestions: _suggestions,
              onSelected: _select,
            ),
          MacroInputRow(controllers: _macros, compact: true),
          FilledButton(
            onPressed: _log,
            style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
            child: const Icon(Icons.check, semanticLabel: 'Log meal'),
          ),
          if (_rejected)
            const Icon(Icons.error_outline, semanticLabel: 'Food and kcal'),
          Text(
            '⚡ ${eaten.round()} / $budget   ⚑ ${budget - eaten.round()}',
            textAlign: TextAlign.center,
            style: title,
          ),
          for (final (desc, kcal) in _meals.reversed.take(5))
            Text('$desc  ⚡ ${kcal.round()}', textAlign: TextAlign.center),
        ],
      ),
    );
  }
}
