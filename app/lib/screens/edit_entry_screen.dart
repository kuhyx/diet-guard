/// Screen for editing an existing meal-history entry in-place.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:diet_guard_app/models/food_entry.dart';
import 'package:diet_guard_app/models/food_suggestion.dart';
import 'package:diet_guard_app/models/nutrition.dart';
import 'package:diet_guard_app/services/foodbank_service.dart';
import 'package:diet_guard_app/services/log_storage_service.dart';
import 'package:diet_guard_app/ui/cues.dart';
import 'package:diet_guard_app/ui/spoken.dart';
import 'package:diet_guard_app/widgets/autocomplete_suggestion_list.dart';
import 'package:diet_guard_app/widgets/macro_input_row.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

/// Edit screen for an existing [FoodEntry].
///
/// Preserves [FoodEntry.id], [FoodEntry.time], [FoodEntry.slotMinute],
/// and [FoodEntry.deleted]. All nutritional fields and
/// the description are editable.
class EditEntryScreen extends StatefulWidget {
  /// Creates an [EditEntryScreen] pre-filled with [entry].
  const EditEntryScreen({required this.entry, super.key});

  /// The entry to edit.
  final FoodEntry entry;

  @override
  State<EditEntryScreen> createState() => _EditEntryScreenState();
}

class _EditEntryScreenState extends State<EditEntryScreen> {
  late final TextEditingController _descController;
  final MacroControllers _macros = MacroControllers();
  List<FoodSuggestion> _suggestions = const [];
  String _source = 'manual';
  String? _status;
  int _rejections = 0;

  @override
  void initState() {
    super.initState();
    final e = widget.entry;
    _descController = TextEditingController(text: e.desc);
    // Same clear-before-fill discipline as `fillControllersFromDish`: the
    // entry's macros describe the whole eaten portion, so any reference
    // weight left in `perGrams` would rescale them on save.
    _macros.clear();
    _macros.kcal.text = e.kcal.toStringAsFixed(0);
    _macros.protein.text = e.proteinG.toStringAsFixed(0);
    _macros.carbs.text = e.carbsG.toStringAsFixed(0);
    _macros.fat.text = e.fatG.toStringAsFixed(0);
    _macros.grams.text = e.grams > 0 ? e.grams.toStringAsFixed(0) : '';
    _source = e.source;

    _descController.addListener(_onDescChanged);
    for (final c in [
      _macros.kcal,
      _macros.protein,
      _macros.carbs,
      _macros.fat,
      _macros.perGrams,
      _macros.grams,
    ]) {
      c.addListener(_onMacroEdited);
    }
    unawaited(_onDescChanged());
  }

  @override
  void dispose() {
    _descController.dispose();
    _macros.dispose();
    super.dispose();
  }

  void _onMacroEdited() {
    if (_source == 'food bank') {
      setState(() => _source = 'manual');
    }
  }

  Future<void> _onDescChanged() async {
    final matches = await FoodBankService.instance.search(_descController.text);
    if (!mounted) return;
    setState(() => _suggestions = matches);
  }

  void _onSuggestionSelected(FoodSuggestion suggestion) {
    _descController.text = suggestion.name;
    // Routed through `fillFrom` rather than six hand-written assignments, so
    // this path and the log screen's cannot drift and neither can forget a
    // field. It clears first, so nothing survives from the previous pick.
    _macros.fillFrom(suggestion.nutrition);
    setState(() {
      _source = 'food bank';
      _suggestions = const [];
    });
  }

  double _parse(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0;

  Future<void> _onSave() async {
    final desc = _descController.text.trim();
    if (desc.isEmpty) {
      setState(() {
        _status = spokenText(spoken: 'Description cannot be empty.');
        _rejections++;
      });
      return;
    }
    final nutrition = nutritionForPortion(
      kcal: _parse(_macros.kcal),
      proteinG: _parse(_macros.protein),
      carbsG: _parse(_macros.carbs),
      fatG: _parse(_macros.fat),
      perGrams: _parse(_macros.perGrams),
      ateGrams: _parse(_macros.grams),
      source: _source,
    );
    final e = widget.entry;
    final updated = FoodEntry(
      // Assign a UUID when editing a legacy entry that never had one.
      // This upgrades it to a first-class sync entry without creating a
      // duplicate: the Python sync deduplicates null-id entries by time+desc.
      id: e.id ?? const Uuid().v4(),
      time: e.time,
      desc: desc,
      grams: nutrition.grams,
      kcal: nutrition.kcal,
      proteinG: nutrition.proteinG,
      carbsG: nutrition.carbsG,
      fatG: nutrition.fatG,
      source: _source,
      slotMinute: e.slotMinute,
    );
    await LogStorageService.instance.updateEntry(e, updated);
    final log = await LogStorageService.instance.readLog();
    await FoodBankService.instance.rebuildAndPersist(log);
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return AppPage(
      name: 'Edit entry',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconField(
              icon: Icons.restaurant,
              semanticLabel: 'What did you eat?',
              controller: _descController,
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240),
              child: AutocompleteSuggestionList(
                suggestions: _suggestions,
                onSelected: _onSuggestionSelected,
              ),
            ),
            const SizedBox(height: 12),
            MacroInputRow(controllers: _macros),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _onSave,
                child: const Icon(Icons.check, semanticLabel: 'Save'),
              ),
            ),
            if (_status != null) ...[
              const SizedBox(height: 12),
              // New key per rejection so a repeat error shakes again.
              Align(
                alignment: Alignment.centerLeft,
                child: StatusCue(
                  key: ValueKey(_rejections),
                  kind: CueKind.error,
                  semanticLabel: _status!,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
