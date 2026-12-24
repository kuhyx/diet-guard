/// A small dialog asking for one weight in kg -- the target weight (Ideal
/// weight card) and the goal row's "@ n kg" both use it. An empty field
/// means "back to the default".
library;

import 'package:diet_guard_app/services/body_energy.dart' show formatG;
import 'package:diet_guard_app/ui/cues.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The dialog's answer: a weight, or null kg for "cleared to the default".
typedef KgPick = ({double? kg});

/// The accepted range, kg (as the weight log).
const double minPickKg = 20;

/// The accepted range's top, kg.
const double maxPickKg = 400;

/// Asks for a kg value starting at [initial]; null when cancelled.
Future<KgPick?> pickKg(
  BuildContext context, {
  required double? initial,
  required String semanticLabel,
  IconData icon = Icons.monitor_weight,
}) => showDialog<KgPick>(
  context: context,
  builder: (_) =>
      KgDialog(initial: initial, semanticLabel: semanticLabel, icon: icon),
);

/// Owns its controller so it outlives the dialog's exit animation.
class KgDialog extends StatefulWidget {
  /// Creates the dialog.
  const KgDialog({
    required this.initial,
    required this.semanticLabel,
    required this.icon,
    super.key,
  });

  /// Prefilled value, or null for an empty field.
  final double? initial;

  /// Spoken caption of the field; never painted.
  final String semanticLabel;

  /// Painted caption of the field.
  final IconData icon;

  @override
  State<KgDialog> createState() => _KgDialogState();
}

class _KgDialogState extends State<KgDialog> {
  late final _controller = TextEditingController(
    text: widget.initial == null ? '' : formatG(widget.initial!),
  );
  bool _rejected = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      Navigator.of(context).pop((kg: null));
      return;
    }
    final typed = double.tryParse(text.replaceAll(',', '.'));
    if (typed != null && typed >= minPickKg && typed <= maxPickKg) {
      Navigator.of(context).pop((kg: typed));
      return;
    }
    setState(() => _rejected = true);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: IconField(
                icon: widget.icon,
                semanticLabel: widget.semanticLabel,
                controller: _controller,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
                ],
                onSubmitted: (_) => _submit(),
              ),
            ),
            const Text(' kg'),
            IconButton(
              tooltip: 'Reset',
              onPressed: _controller.clear,
              icon: const Icon(
                Icons.backspace,
                semanticLabel: 'Clear to default',
              ),
            ),
          ],
        ),
        if (_rejected)
          StatusCue(
            kind: CueKind.error,
            semanticLabel:
                'must be ${formatG(minPickKg)}-${formatG(maxPickKg)} kg',
          ),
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
