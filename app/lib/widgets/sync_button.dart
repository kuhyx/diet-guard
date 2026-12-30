/// App bar button that syncs now and shows how it went.
library;

import 'package:diet_guard_app/services/sync_health.dart';
import 'package:material_ui/material_ui.dart';

/// Runs [onSync] on tap: a spinner while it runs, a crossed-out cloud when
/// it did not get through (tap again to retry).
class SyncButton extends StatefulWidget {
  /// Creates a [SyncButton].
  const SyncButton({required this.onSync, required this.onDone, super.key});

  /// One full sync; it records its outcome in [SyncHealth] and never throws.
  final Future<void> Function() onSync;

  /// Called after the sync, so the screen can show what arrived.
  final VoidCallback onDone;

  @override
  State<SyncButton> createState() => _SyncButtonState();
}

class _SyncButtonState extends State<SyncButton> {
  bool _busy = false;
  bool _failed = false;

  Future<void> _sync() async {
    setState(() => _busy = true);
    await widget.onSync();
    final health = await SyncHealth.read();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _failed = health.failureKind != null;
    });
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Sync',
    onPressed: _busy ? null : _sync,
    icon: _busy
        ? const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Icon(
            _failed ? Icons.cloud_off : Icons.sync,
            semanticLabel: _failed ? 'Not synced, try again' : 'Sync now',
          ),
  );
}
