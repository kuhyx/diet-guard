/// One bordered, tappable mark of the goal row (split out of
/// `goal_card.dart` for the 250-line cap).
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// A bordered mark spoken as [spoken]; [child] is its look.
class GoalMark extends StatelessWidget {
  /// Creates a mark.
  const GoalMark({
    required this.spoken,
    required this.onTap,
    required this.child,
    super.key,
  });

  /// An [icon] mark with an optional numeric [caption].
  factory GoalMark.icon({
    required String spoken,
    required VoidCallback onTap,
    required IconData icon,
    String? caption,
    Key? key,
  }) => GoalMark(
    spoken: spoken,
    onTap: onTap,
    key: key,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpacing.sm,
      children: [Icon(icon), if (caption != null) Text(caption)],
    ),
  );

  /// Spoken name (screen readers, tests); never painted.
  final String spoken;

  /// Opens the mark's picker.
  final VoidCallback onTap;

  /// What is painted.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Semantics(
        button: true,
        label: spoken,
        child: OutlinedButton(
          onPressed: onTap,
          child: ExcludeSemantics(child: child),
        ),
      ),
    );
  }
}
