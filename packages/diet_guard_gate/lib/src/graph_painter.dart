/// Draws the weight graph; where everything goes is decided in `WeightGraph`.
library;

import 'package:design_system/design_system.dart';
import 'package:diet_guard_gate/src/bits.dart';
import 'package:diet_guard_pc/gate_window.dart';
import 'package:flutter/rendering.dart';
import 'package:gatelock_window/gatelock_window.dart';
import 'package:material_ui/material_ui.dart' show ColorScheme;

const double _dash = 6;
const double _gap = 4;

/// Paints one graph, scaled to the room that it gets.
class GraphPainter extends CustomPainter {
  /// Paints [graph], or the sign for nothing.
  const new(
    this.graph,
    this.theme, {
    required this.scheme,
    required this.status,
  });

  /// The colours of the app's theme.
  final ColorScheme scheme;

  /// The status colours of the app's theme.
  final AppStatusColors status;

  /// The graph; null: nothing to draw.
  final WeightGraph? graph;

  /// The sizes.
  final GateTheme theme;

  static Paint _line(Color color, double width) => Paint()
    ..color = color
    ..strokeWidth = width
    ..style = PaintingStyle.stroke;

  static Path _path(List<Spot> spots, {bool isClosed = false}) =>
      Path()..addPolygon([for (final (x, y) in spots) Offset(x, y)], isClosed);

  static void _dashed(Canvas canvas, Path path, Paint paint) {
    for (final part in path.computeMetrics()) {
      for (var at = 0.0; at < part.length; at += _dash + _gap) {
        canvas.drawPath(part.extractPath(at, at + _dash), paint);
      }
    }
  }

  /// Writes [text]; [pull] is the part of its size that goes left and up.
  static void _write(
    Canvas canvas,
    String text,
    TextStyle style,
    Offset at, [
    Offset pull = Offset.zero,
  ]) {
    final said = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    said
      ..paint(canvas, at - Offset(said.width * pull.dx, said.height * pull.dy))
      ..dispose();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final graph = this.graph;
    if (graph == null) {
      _write(
        canvas,
        Sign.empty,
        theme.display(kMuted),
        size.center(Offset.zero),
        const Offset(0.5, 0.5),
      );
      return;
    }
    final box = graph.box;
    canvas
      ..save()
      ..scale(size.width / box.width, size.height / box.height);
    _paintGrid(canvas, graph);
    _paintValues(canvas, graph);
    _paintOutlook(canvas, graph);
    canvas.restore();
  }

  void _paintGrid(Canvas canvas, WeightGraph graph) {
    final box = graph.box;
    final (left, right) = (box.x(0), box.x(1));
    final small = theme.caption(kMuted);
    if (graph.band case (final top, final bottom)) {
      canvas.drawRect(
        Rect.fromLTRB(left, top, right, bottom),
        Paint()..color = status.success.withValues(alpha: 0.25),
      );
      _write(
        canvas,
        Sign.ok,
        small,
        Offset(right - 4, top + 2),
        const Offset(1, 0),
      );
    }
    for (final (y, text) in graph.ticks) {
      canvas.drawLine(
        Offset(left, y),
        Offset(right, y),
        _line(scheme.outlineVariant, 1),
      );
      _write(canvas, text, small, Offset(left - 6, y), const Offset(1, 0.5));
    }
    final days = theme.caption(kText);
    final base = box.height - GraphBox.bottom + 14;
    _write(
      canvas,
      graph.firstDay,
      days,
      Offset(left, base),
      const Offset(0, 0.5),
    );
    _write(
      canvas,
      graph.lastDay,
      days,
      Offset(right, base),
      const Offset(1, 0.5),
    );
  }

  void _paintValues(Canvas canvas, WeightGraph graph) {
    canvas.drawPath(
      _path(graph.points),
      _line(graph.hasOutlook ? kMuted : scheme.primary, 1),
    );
    for (final (x, y) in graph.points) {
      canvas.drawCircle(Offset(x, y), 3, Paint()..color = scheme.primary);
    }
  }

  void _paintOutlook(Canvas canvas, WeightGraph graph) {
    final box = graph.box;
    final target = _line(status.success, 1);
    final words = theme.label(status.success, bold: true);
    canvas.drawPath(
      _path(graph.fan, isClosed: true),
      Paint()..color = scheme.primary.withValues(alpha: 0.3),
    );
    if (graph.targetY case final y?) {
      _dashed(canvas, _path([(box.x(0), y), (box.x(1), y)]), target);
    }
    canvas.drawPath(_path(graph.trend), _line(scheme.primary, 3));
    _dashed(canvas, _path(graph.central), _line(scheme.primary, 2));
    if (graph.marker case (at: (final x, final y), :final label)) {
      _dashed(canvas, _path([(x, y), (x, box.y(0))]), target);
      canvas.drawCircle(Offset(x, y), 4, Paint()..color = status.success);
      _write(canvas, label, words, Offset(x - 6, y - 6), const Offset(1, 1));
    }
    if (graph.cue case final cue?) {
      _write(canvas, cue, words, Offset(box.x(0) + 6, GraphBox.top + 4));
    }
  }

  @override
  bool shouldRepaint(GraphPainter old) =>
      old.graph != graph || old.scheme != scheme || old.status != status;
}
