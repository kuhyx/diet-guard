/// Renders a meal plan's Markdown for a phone screen.
///
/// Plans are written as a Markdown table, one row per day and one column per
/// meal; as a table that is far wider than a phone. So a table row becomes a
/// card titled by its first cell, each other cell under its column header.
/// `# ` / `## ` lines become headings and every other line a paragraph. All
/// text is selectable, for copying a dish name into the log.
library;

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// One rendered piece of a plan.
sealed class PlanBlock {
  const PlanBlock();
}

/// A `#` heading.
final class PlanHeading extends PlanBlock {
  /// Creates a [PlanHeading].
  const PlanHeading(this.text);

  /// Heading text, without the hashes.
  final String text;
}

/// A plain paragraph line.
final class PlanParagraph extends PlanBlock {
  /// Creates a [PlanParagraph].
  const PlanParagraph(this.text);

  /// Paragraph text.
  final String text;
}

/// One table row: [title] is its first cell, [cells] the others by header.
final class PlanRow extends PlanBlock {
  /// Creates a [PlanRow].
  const PlanRow(this.title, this.cells);

  /// First cell (the day).
  final String title;

  /// `(header, value)` for every other non-empty cell.
  final List<(String, String)> cells;
}

List<String> _cells(String line) {
  var inner = line.trim();
  if (inner.startsWith('|')) inner = inner.substring(1);
  if (inner.endsWith('|')) inner = inner.substring(0, inner.length - 1);
  return [for (final cell in inner.split('|')) cell.trim()];
}

final _separator = RegExp(r'^\|?[\s:|-]+\|?$');

/// Splits [text] into blocks; see the library comment.
List<PlanBlock> parsePlan(String text) {
  final blocks = <PlanBlock>[];
  List<String>? header;
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    if (!line.startsWith('|')) {
      header = null;
      if (line.isEmpty) continue;
      final heading = RegExp(r'^#+\s+').firstMatch(line);
      blocks.add(
        heading != null
            ? PlanHeading(line.substring(heading.end))
            : PlanParagraph(line),
      );
      continue;
    }
    if (_separator.hasMatch(line) && line.contains('-')) continue;
    final cells = _cells(line);
    if (header == null) {
      header = cells;
      continue;
    }
    blocks.add(
      PlanRow(cells.first, [
        for (var i = 1; i < cells.length; i++)
          if (cells[i].isNotEmpty)
            (i < header.length ? header[i] : '', cells[i]),
      ]),
    );
  }
  return blocks;
}

/// The rendered plan.
class MealPlanText extends StatelessWidget {
  /// Creates a [MealPlanText] for the Markdown [text].
  const MealPlanText(this.text, {super.key});

  /// The plan, Markdown.
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SelectionArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final block in parsePlan(text))
            switch (block) {
              PlanHeading(:final text) => Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: Text(text, style: theme.textTheme.titleMedium),
              ),
              PlanParagraph(:final text) => Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: Text(text),
              ),
              PlanRow(:final title, :final cells) => Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.textTheme.titleSmall),
                      for (final (label, value) in cells)
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.xs),
                          child: Text.rich(
                            TextSpan(
                              children: [
                                if (label.isNotEmpty)
                                  TextSpan(
                                    text: '$label: ',
                                    style: theme.textTheme.labelLarge,
                                  ),
                                TextSpan(text: value),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            },
        ],
      ),
    );
  }
}
