/// The amount picker: preset chips, an "auto" chip (the largest loss that
/// keeps the target at or above the kcal floor, in 0.05 steps), the floor
/// itself, and any typed amount. Returns the edited [Goal].
library;

import 'package:design_system/design_system.dart';
import 'package:diet_guard_app/services/body_energy.dart';
import 'package:diet_guard_app/ui/cues.dart';
import 'package:diet_guard_app/ui/spoken.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The highest floor accepted (as `body_prefs.dart` reads it back).
const int maxFloorKcal = 6000;

/// A preset, auto, or any typed non-negative number; [tdee] (maintenance at
/// the shown weight, null = unknown) previews the auto amount.
Future<Goal?> pickAmount(BuildContext context, Goal goal, {double? tdee}) =>
    showDialog<Goal>(
      context: context,
      builder: (context) => AmountDialog(goal: goal, tdee: tdee),
    );

/// Owns its text controllers, so they outlive the dialog's exit animation
/// instead of being disposed while the fields still paint.
class AmountDialog extends StatefulWidget {
  /// Creates the dialog.
  const AmountDialog({required this.goal, this.tdee, super.key});

  /// The goal being edited.
  final Goal goal;

  /// Maintenance kcal for the auto preview, or null.
  final double? tdee;

  @override
  State<AmountDialog> createState() => _AmountDialogState();
}

class _AmountDialogState extends State<AmountDialog> {
  late final _amount = TextEditingController(text: formatG(widget.goal.amount));
  late final _floor = TextEditingController(text: '${widget.goal.floor}');
  String? _rejected;

  @override
  void dispose() {
    _amount.dispose();
    _floor.dispose();
    super.dispose();
  }

  int? get _typedFloor {
    final floor = int.tryParse(_floor.text.trim());
    return floor != null && floor >= minTargetKcal && floor <= maxFloorKcal
        ? floor
        : null;
  }

  /// Closes with [goal] at the typed floor, or flags a bad floor.
  void _close(Goal goal) {
    final floor = _typedFloor;
    if (floor == null) {
      setState(
        () => _rejected = spokenText(
          spoken: 'floor must be $minTargetKcal-$maxFloorKcal kcal',
        ),
      );
      return;
    }
    Navigator.of(context).pop(goal.copyWith(floor: floor));
  }

  void _submit() {
    // An auto goal whose amount field was left alone stays auto: ✓ then
    // only saves the floor (the auto amount follows it).
    if (widget.goal.auto && _amount.text == formatG(widget.goal.amount)) {
      _close(widget.goal);
      return;
    }
    final typed = double.tryParse(_amount.text.replaceAll(',', '.'));
    if (typed != null && typed >= 0) {
      _close(widget.goal.copyWith(amount: typed, auto: false));
      return;
    }
    setState(() => _rejected = spokenText(spoken: 'not a number'));
  }

  @override
  Widget build(BuildContext context) {
    final goal = widget.goal;
    final tdee = widget.tdee;
    final floor = _typedFloor;
    final preview = tdee == null || floor == null
        ? null
        : autoAmount(tdee, goal.copyWith(floor: floor));
    final rejected = _rejected;
    return AlertDialog(
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final preset in presetAmounts)
                ChoiceChip(
                  label: Text(formatG(preset)),
                  selected: !goal.auto && preset == goal.amount,
                  onSelected: (_) =>
                      _close(goal.copyWith(amount: preset, auto: false)),
                ),
              SpokenLabel(
                semanticLabel: 'auto',
                child: ChoiceChip(
                  avatar: const Icon(Icons.auto_mode, size: 18),
                  label: ExcludeSemantics(
                    child: Text(preview == null ? '…' : formatG(preview)),
                  ),
                  selected: goal.auto,
                  onSelected: (_) => _close(goal.copyWith(auto: true)),
                ),
              ),
            ],
          ),
          IconField(
            icon: Icons.vertical_align_bottom,
            semanticLabel: 'kcal floor',
            controller: _floor,
            suffix: const Text('kcal'),
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) => setState(() {}),
          ),
          IconField(
            icon: Icons.edit,
            semanticLabel: 'Other amount',
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
            ],
            onSubmitted: (_) => _submit(),
          ),
          if (rejected != null)
            StatusCue(kind: CueKind.error, semanticLabel: rejected),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Icon(Icons.close, semanticLabel: 'Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Icon(Icons.check, semanticLabel: 'OK'),
        ),
      ],
    );
  }
}
