/// Text-free status cues: tinted icon + shake + haptic instead of sentences.
///
/// Every cue carries its meaning twice (icon shape AND colour) and exposes
/// the old sentence only as a screen-reader label, never as visible text.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

export 'package:diet_guard_app/ui/icon_field.dart';

/// What a [StatusCue] reports.
enum CueKind {
  /// Something worked.
  ok(Icons.check_circle),

  /// Neutral information.
  info(Icons.info),

  /// Caution, e.g. nothing to do or only partly done.
  warn(Icons.warning_amber_rounded),

  /// Something failed or the input was rejected.
  error(Icons.error);

  const CueKind(this.icon);

  /// Default glyph for this kind.
  final IconData icon;

  /// The shared pill's tone for this kind.
  AppPillTone get tone => switch (this) {
    CueKind.ok => AppPillTone.success,
    CueKind.info => AppPillTone.neutral,
    CueKind.warn => AppPillTone.warning,
    CueKind.error => AppPillTone.danger,
  };

  /// Tint for this kind from the active theme.
  Color tint(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final status = context.statusColors;
    return switch (this) {
      CueKind.ok => status.success,
      CueKind.info => scheme.onSurfaceVariant,
      CueKind.warn => status.warning,
      CueKind.error => scheme.error,
    };
  }
}

/// A tinted icon chip that replaces a status sentence.
///
/// [CueKind.error] shakes (~3 swings, skipped when the platform asks for
/// reduced motion) and fires a heavy haptic; [CueKind.ok] fires a light one.
/// [semanticLabel] is announced as a live region and is never painted.
class StatusCue extends StatefulWidget {
  /// Creates a cue of [kind]; [icon] overrides the kind's default glyph.
  const StatusCue({
    required this.kind,
    required this.semanticLabel,
    this.icon,
    this.count,
    super.key,
  });

  /// Meaning of the cue.
  final CueKind kind;

  /// Spoken description (screen readers, tests); never painted.
  final String semanticLabel;

  /// Optional glyph replacing [CueKind.icon].
  final IconData? icon;

  /// Optional numeral painted beside the glyph (e.g. dishes logged).
  final int? count;

  @override
  State<StatusCue> createState() => _StatusCueState();
}

class _StatusCueState extends State<StatusCue>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shake = AnimationController(
    vsync: this,
    duration: AppDuration.slow * 2,
  );

  @override
  void initState() {
    super.initState();
    unawaited(_announce());
  }

  Future<void> _announce() async {
    switch (widget.kind) {
      case CueKind.error:
        await HapticFeedback.heavyImpact();
        if (mounted && !MediaQuery.disableAnimationsOf(context)) {
          await _shake.forward();
        }
      case CueKind.ok:
        await HapticFeedback.lightImpact();
      case CueKind.info || CueKind.warn:
        break;
    }
  }

  @override
  void dispose() {
    _shake.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      label: widget.semanticLabel,
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: _shake,
          builder: (context, child) => Transform.translate(
            offset: Offset(math.sin(_shake.value * 6 * math.pi) * 8, 0),
            child: child,
          ),
          child: AppPill(
            widget.count == null ? '' : '${widget.count}',
            icon: widget.icon ?? widget.kind.icon,
            tone: widget.kind.tone,
          ),
        ),
      ),
    );
  }
}

/// Shows an icon-only snackbar; [onUndo] adds an undo arrow inside it.
///
/// `SnackBarAction` can only carry text, so the undo is an [IconButton].
void showCueSnack(
  BuildContext context, {
  required CueKind kind,
  required String semanticLabel,
  IconData? icon,
  int? count,
  VoidCallback? onUndo,
}) {
  final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
  // The snack bar's surface is the inverse of the page's, where the kind's own
  // tint is unreadable: draw as the shared set's `showMark` does.
  final error = kind == CueKind.error;
  final status = context.statusColors;
  final foreground = error
      ? status.onStatus
      : Theme.of(context).colorScheme.onInverseSurface;
  messenger.showSnackBar(
    SnackBar(
      backgroundColor: error ? status.danger : null,
      content: Semantics(
        liveRegion: true,
        label: semanticLabel,
        child: Row(
          children: [
            ExcludeSemantics(
              child: _GlyphCount(icon ?? kind.icon, foreground, count),
            ),
            const Spacer(),
            if (onUndo != null)
              TextButton(
                child: Icon(
                  Icons.undo,
                  color: foreground,
                  semanticLabel: 'Undo',
                ),
                onPressed: () {
                  messenger.hideCurrentSnackBar();
                  onUndo();
                },
              ),
          ],
        ),
      ),
    ),
  );
}

/// A status to show: `label` is only spoken; the `kind` glyph and the
/// `count` numeral (null = glyph only) are what is painted.
typedef CountCue = ({String label, CueKind kind, int? count});

/// One screen's current status cue; [seq] re-keys the widget so an identical
/// consecutive status still shakes/pulses again.
@immutable
class CueState {
  /// Creates the successor of [previous] carrying [kind] and [label].
  CueState.next(CueState? previous, this.kind, this.label, [this.count])
    : seq = (previous?.seq ?? 0) + 1;

  /// Meaning.
  final CueKind kind;

  /// Spoken description; never painted.
  final String label;

  /// Optional numeral painted beside the glyph.
  final int? count;

  /// Monotonic counter used as the widget key.
  final int seq;

  /// The left-aligned cue widget for this state.
  Widget get widget => Align(
    alignment: Alignment.centerLeft,
    child: StatusCue(
      key: ValueKey(seq),
      kind: kind,
      semanticLabel: label,
      count: count,
    ),
  );
}

/// A tinted glyph, followed by [count] when there is one.
class _GlyphCount extends StatelessWidget {
  const _GlyphCount(this.icon, this.tint, this.count);

  final IconData icon;
  final Color tint;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final n = count;
    if (n == null) return Icon(icon, color: tint);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: tint),
        const SizedBox(width: AppSpacing.xs),
        Text(
          '$n',
          style: TextStyle(color: tint, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}
