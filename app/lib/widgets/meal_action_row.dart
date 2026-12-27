/// The log form's action row (variant 1A): photo, send to Claude, log here.
///
/// Three solid icon buttons and no words. The photo button is blue (tap =
/// camera, long press = gallery); an attached photo turns it into a tinted
/// button with a check badge and a small remove badge, and never shows the
/// picture. The gold sparkle sends the text and/or photo to Claude; the green
/// check logs what is typed. Both are greyed until there is something to
/// send or log.
library;

import 'package:crdt_sync_flutter/crdt_sync_flutter.dart' show WaitWatch;
import 'package:design_system/design_system.dart';
import 'package:diet_guard_app/site_app.dart';
import 'package:material_ui/material_ui.dart';

/// What the sparkle button shows.
enum ClaudeButtonState {
  /// Ready (sparkle), or greyed when [MealActionRow.canSend] is false.
  idle,

  /// The request is being sealed and stored (spinner, well under a second).
  sending,

  /// Stored; Claude is estimating on the PC (no spinner: the phone is not
  /// waiting on itself, and the form stays usable).
  working,

  /// The PC is offline; the request waits (hourglass).
  queued,

  /// Sync is locked, nothing can be sent (lock).
  locked,

  /// The last send failed (error glyph); a tap retries.
  error,
}

/// Photo, Claude and log buttons side by side.
class MealActionRow extends StatelessWidget {
  /// Creates the row.
  const MealActionRow({
    required this.claude,
    required this.photoAttached,
    required this.canSend,
    required this.canLog,
    required this.onPhoto,
    required this.onGallery,
    required this.onRemovePhoto,
    required this.onSend,
    required this.onLog,
    this.hint,
    super.key,
  });

  /// State of the sparkle button.
  final ClaudeButtonState claude;

  /// Whether a photo is attached.
  final bool photoAttached;

  /// Whether there is text or a photo to send.
  final bool canSend;

  /// Whether there is a description to log.
  final bool canLog;

  /// Tap on the photo button: the camera.
  final VoidCallback onPhoto;

  /// Long press on the photo button: the gallery.
  final VoidCallback onGallery;

  /// The remove badge.
  final VoidCallback onRemovePhoto;

  /// The sparkle button.
  final VoidCallback onSend;

  /// The check button.
  final VoidCallback onLog;

  /// What the user can do now: about a wait, a failure or an estimate.
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final status = context.statusColors;
    final sendable =
        canSend &&
        claude != ClaudeButtonState.sending &&
        claude != ClaudeButtonState.working &&
        // A wait the user can act on: send again once that is done.
        (claude != ClaudeButtonState.queued || hint != null);
    final busy =
        claude == ClaudeButtonState.sending ||
        claude == ClaudeButtonState.working;
    final row = Row(
      children: [
        // The public build has no Claude to send a photo or a text to.
        if (!siteApp) ...[
          Expanded(child: _photo(status.success)),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: OutlinedButton(
              onPressed: sendable ? onSend : null,
              child: _claudeFace(),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
        ],
        Expanded(
          child: FilledButton(
            style: AppButton.filled(AppButtonTone.success),
            onPressed: canLog ? onLog : null,
            child: const Icon(Icons.check_circle, semanticLabel: 'Log meal'),
          ),
        ),
      ],
    );
    final line = busy ? null : hint;
    if (line == null) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        row,
        const SizedBox(height: AppSpacing.xs),
        Text(line, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }

  Widget _claudeFace() => switch (claude) {
    ClaudeButtonState.sending => const WaitWatch(
      operation: 'claude.estimate',
      child: SizedBox(
        width: 24,
        height: 24,
        child: CircularProgressIndicator(),
      ),
    ),
    ClaudeButtonState.working => const Icon(
      Icons.hourglass_bottom,
      semanticLabel: 'Claude is estimating',
    ),
    ClaudeButtonState.queued => const Icon(
      Icons.hourglass_top,
      semanticLabel: 'Waiting for the PC',
    ),
    ClaudeButtonState.locked => const Icon(
      Icons.lock,
      semanticLabel: 'Sync is locked',
    ),
    ClaudeButtonState.error => const Icon(
      Icons.error_outline,
      semanticLabel: 'Claude failed',
    ),
    ClaudeButtonState.idle => const Icon(
      Icons.auto_awesome,
      semanticLabel: 'Ask Claude',
    ),
  };

  Widget _photo(Color success) {
    final button = SizedBox(
      width: double.infinity,
      child: OutlinedButton(
        onPressed: onPhoto,
        onLongPress: onGallery,
        child: const Icon(Icons.add_a_photo, semanticLabel: 'Photo'),
      ),
    );
    if (!photoAttached) return button;
    return Stack(
      alignment: Alignment.center,
      children: [
        button,
        Positioned(
          left: AppSpacing.sm,
          child: Icon(
            Icons.check_circle,
            size: 18,
            color: success,
            semanticLabel: 'Photo attached',
          ),
        ),
        Positioned(
          right: 0,
          child: IconButton(
            tooltip: 'Remove',
            onPressed: onRemovePhoto,
            icon: const Icon(Icons.close, semanticLabel: 'Remove photo'),
          ),
        ),
      ],
    );
  }
}
