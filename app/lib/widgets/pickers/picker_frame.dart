/// The shared dialog around every picker: a centred, width-capped [Dialog]
/// with a close icon (cancel) and a check icon (confirm), no words.
library;

import 'package:design_system/design_system.dart';
import 'package:diet_guard_app/ui/layout.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Picker chrome. Outside tap and Esc cancel (the dialog route's own
/// dismiss); Enter confirms when [canConfirm].
///
/// The icons carry spoken-only `semanticLabel`s and no `tooltip:`, which
/// would paint the word on long-press.
class PickerFrame extends StatelessWidget {
  /// Creates a [PickerFrame].
  const PickerFrame({
    required this.child,
    required this.canConfirm,
    required this.onConfirm,
    super.key,
  });

  /// The picker body.
  final Widget child;

  /// Whether the check is enabled (a half-chosen range is not).
  final bool canConfirm;

  /// Pops the dialog with the chosen value.
  final VoidCallback onConfirm;

  void _enter() {
    if (canConfirm) onConfirm();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    // Narrow sides: seven days and the year wheel need the width for 44 px.
    insetPadding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.xs,
      vertical: AppSpacing.md,
    ),
    contentPadding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.xs,
      vertical: AppSpacing.md,
    ),
    // A fixed width, so the dialog never asks a wheel or pager for its own.
    content: SizedBox(
      width: AppWidth.picker,
      child: SingleChildScrollView(
        // Around the body only: Enter on a focused close icon must reach
        // that button (cancel), not bubble up into a confirm.
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.enter): _enter,
            const SingleActivator(LogicalKeyboardKey.numpadEnter): _enter,
          },
          child: child,
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Icon(Icons.close, semanticLabel: 'Cancel'),
      ),
      FilledButton(
        onPressed: canConfirm ? onConfirm : null,
        child: const Icon(Icons.check, semanticLabel: 'Confirm'),
      ),
    ],
  );
}
