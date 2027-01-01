/// The "not syncing" warning for the log screen.
library;

import 'package:design_system/design_system.dart';
import 'package:diet_guard_app/services/sync_health.dart';
import 'package:material_ui/material_ui.dart';

/// Warns, in place, that meals logged here are not reaching other devices.
///
/// Renders nothing at all unless [SyncHealthStatus.isStalled], so a healthy
/// device never pays for it. This is deliberately on the log screen rather
/// than buried in Settings: the whole failure mode being guarded against is
/// one that stayed invisible while the user kept logging meals that went
/// nowhere.
class SyncHealthWarning extends StatelessWidget {
  /// Creates a [SyncHealthWarning] for [status].
  const SyncHealthWarning({required this.status, super.key});

  /// The health to render, or null before the first read.
  final SyncHealthStatus? status;

  @override
  Widget build(BuildContext context) {
    final message = status?.message;
    if (message == null) return const SizedBox.shrink();
    // A glyph and, once an hour or more has passed, the elapsed time as a
    // numeral (`2d`). The sentence survives only as the spoken label.
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        container: true,
        label: message,
        child: AppCard(
          padding: EdgeInsets.zero,
          child: ListTile(
            leading: Icon(Icons.cloud_off, color: context.statusColors.warning),
            title: Text(status?.agoShort ?? ''),
          ),
        ),
      ),
    );
  }
}
