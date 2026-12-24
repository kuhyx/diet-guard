/// Today's budget card, always on screen in the public browser build.
///
/// The app shows the card only after a log. A visitor should see the budget at
/// once, so this reads the log again whenever the screen around it rebuilds.
library;

import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:diet_guard_app/screens/log_meal_progress.dart';
import 'package:diet_guard_app/services/log_storage_service.dart';
import 'package:diet_guard_app/site_app.dart';
import 'package:diet_guard_app/widgets/today_progress_card.dart';
import 'package:material_ui/material_ui.dart';

/// What closes the log screen: the public build always shows the budget, the
/// app only shows the card a log just made.
List<Widget> todayFooter(
  TodayProgress? progress, {
  required bool due,
  required bool typing,
}) {
  if (typing || (!siteApp && (progress == null || due))) return const [];
  return [
    const SizedBox(height: AppSpacing.sm),
    if (siteApp)
      SiteTodayCard(progress: progress)
    else
      TodayProgressCard(progress: progress!),
  ];
}

/// Shows [progress] (the card a log just made), else today's totals so far.
class SiteTodayCard extends StatefulWidget {
  /// Creates the card.
  const SiteTodayCard({this.progress, super.key});

  /// The card for the meal just logged, when there is one.
  final TodayProgress? progress;

  @override
  State<SiteTodayCard> createState() => _SiteTodayCardState();
}

class _SiteTodayCardState extends State<SiteTodayCard> {
  TodayProgress? _today;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  @override
  void didUpdateWidget(SiteTodayCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    unawaited(_read());
  }

  Future<void> _read() async {
    final log = await LogStorageService.instance.readLog();
    if (!mounted) return;
    setState(() => _today = buildTodayProgress(log));
  }

  @override
  Widget build(BuildContext context) {
    final shown = widget.progress ?? _today;
    if (shown == null) return const SizedBox.shrink();
    return TodayProgressCard(progress: shown);
  }
}
