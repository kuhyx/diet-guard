/// One bordered, tappable mark of the goal row (split out of
/// `goal_card.dart` for the 250-line cap).
library;

import 'package:diet_guard_app/ui/theme.dart';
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
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: spoken,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.sm),
            border: Border.all(color: scheme.outline),
          ),
          child: ExcludeSemantics(
            child: DefaultTextStyle.merge(
              style: TextStyle(
                color: scheme.primary,
                fontWeight: FontWeight.w600,
              ),
              child: IconTheme.merge(
                data: IconThemeData(color: scheme.primary),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
