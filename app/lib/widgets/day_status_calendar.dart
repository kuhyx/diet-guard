/// Monthly calendar colored by daily budget-adherence status.
library;

import 'package:design_system/design_system.dart';
import 'package:diet_guard/models/day_status.dart';
import 'package:material_ui/material_ui.dart';

/// Monthly calendar widget that colors each day by its [DayStatus].
///
/// Mirrors the diet_guard gate's calendar tab (`_gatelock_calendar.py` /
/// `_calendar_view.py`): not-logged renders as a black cell with a visible
/// outline (so it doesn't vanish into the dark background); a day after
/// [today] -- nothing has happened yet to judge -- renders neutrally,
/// never as a false "not logged" black cell.
class DayStatusCalendar extends StatelessWidget {
  /// Creates a [DayStatusCalendar].
  const DayStatusCalendar({
    required this.statusByDate,
    required this.month,
    required this.today,
    required this.onPrevMonth,
    required this.onNextMonth,
    this.onDaySelected,
    super.key,
  });

  /// The side of a day: the smallest target WCAG 2.2 AAA allows.
  static const double _cell = 44;

  /// Per-day status, keyed `YYYY-MM-DD`. A past-or-today date absent from
  /// this map is treated as [DayStatus.notLogged].
  final Map<String, DayStatus> statusByDate;

  /// Only the year and month of this DateTime are used.
  final DateTime month;

  /// The reference "today"; days after this render neutrally.
  final DateTime today;

  /// Called when the user taps the previous-month chevron.
  final VoidCallback onPrevMonth;

  /// Called when the user taps the next-month chevron.
  final VoidCallback onNextMonth;

  /// Called with a day's date when the user taps that day's cell.
  ///
  /// Null disables tapping (cells render but do not respond). A cell
  /// outside the displayed month is never tappable regardless.
  final void Function(DateTime day)? onDaySelected;

  String _dateKey(int year, int m, int day) =>
      '$year-${m.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';

  /// Returns the status to render for [year]/[m]/[day], or null for a
  /// future day (nothing to judge yet).
  DayStatus? _statusFor(int year, int m, int day) {
    final date = DateTime(year, m, day);
    final todayOnly = DateTime(today.year, today.month, today.day);
    if (date.isAfter(todayOnly)) return null;
    return statusByDate[_dateKey(year, m, day)] ?? DayStatus.notLogged;
  }

  AppPillTone _tone(DayStatus? status) => switch (status) {
    null || DayStatus.notLogged => AppPillTone.neutral,
    DayStatus.red => AppPillTone.danger,
    DayStatus.yellow => AppPillTone.warning,
    DayStatus.green => AppPillTone.success,
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final year = month.year;
    final m = month.month;
    final daysInMonth = DateTime(year, m + 1, 0).day;
    // weekday: 1=Mon..7=Sun -> offset 0..6
    final firstWeekday = DateTime(year, m).weekday - 1;
    final totalCells = firstWeekday + daysInMonth;
    final rows = (totalCells / 7).ceil();

    return AppCard(
      // No side padding: seven 44 px days need 308 of a 320 px window.
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                tooltip: 'Previous',
                icon: Icon(
                  Icons.chevron_left,
                  color: scheme.onSurfaceVariant,
                  semanticLabel: 'Previous month',
                ),
                onPressed: onPrevMonth,
              ),
              // Numeric month/year: a month name would be written chrome.
              Text(
                '${m.toString().padLeft(2, '0')} · $year',
                style: TextStyle(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.bold,
                  fontSize: AppTextSize.body,
                ),
              ),
              IconButton(
                tooltip: 'Next',
                icon: Icon(
                  Icons.chevron_right,
                  color: scheme.onSurfaceVariant,
                  semanticLabel: 'Next month',
                ),
                onPressed: onNextMonth,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs + 2),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            // Weekday names are gone: seven dots mark the Monday-first
            // columns, the two weekend ones in the accent colour.
            children: [
              for (var col = 0; col < 7; col++)
                SizedBox(
                  width: _cell,
                  child: Center(
                    child: Icon(
                      Icons.circle,
                      size: col >= 5 ? 8 : 5,
                      color: col >= 5
                          ? scheme.primary
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          ...List.generate(rows, (row) {
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: List.generate(7, (col) {
                final cell = row * 7 + col;
                final day = cell - firstWeekday + 1;
                if (day < 1 || day > daysInMonth) {
                  return const SizedBox.square(dimension: _cell);
                }
                final status = _statusFor(year, m, day);
                final date = DateTime(year, m, day);
                final open = onDaySelected;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: SizedBox.square(
                    dimension: _cell,
                    child: AppDayCell(
                      '$day',
                      tone: _tone(status),
                      // Nothing to judge yet on a future day.
                      muted: status == null,
                      label: open == null ? null : 'View $day/$m/$year',
                      onTap: open == null ? null : () => open(date),
                    ),
                  ),
                );
              }),
            );
          }),
        ],
      ),
    );
  }
}
