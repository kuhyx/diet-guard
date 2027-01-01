/// The lock on one monitor: the three tabs, and what stands in the corners.
library;

import 'package:diet_guard_gate/src/bits.dart';
import 'package:diet_guard_gate/src/body_tab.dart';
import 'package:diet_guard_gate/src/gate_state.dart';
import 'package:diet_guard_gate/src/history_tab.dart';
import 'package:diet_guard_gate/src/log_tab.dart';
import 'package:diet_guard_pc/gate_window.dart';
import 'package:gatelock_window/gatelock_window.dart';
import 'package:kuhy_credit/kuhy_credit.dart';
import 'package:material_ui/material_ui.dart';

/// All that one monitor shows.
class GateScreen extends StatelessWidget {
  /// Draws [state] on the monitor [at].
  const new({
    required this.state,
    required this.window,
    required this.at,
    super.key,
  });

  /// What all monitors share.
  final GateState state;

  /// The lock.
  final GateWindow window;

  /// The monitor.
  final GateSurface at;

  Widget _tab() => switch (state.tab) {
    0 => LogTab(state, at),
    1 => HistoryTab(state, at.theme),
    _ => BodyTab(state, at.theme),
  };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([state, window]),
    builder: (context, _) {
      final theme = at.theme;
      return Padding(
        padding: EdgeInsets.all(theme.sm),
        child: Stack(
          children: [
            Positioned.fill(
              child: Column(
                children: [
                  GateChoice(
                    options: {
                      for (final (index, sign) in Sign.tabs.indexed)
                        index: sign,
                    },
                    picked: state.tab,
                    onPicked: (index) => state.tab = index,
                    theme: theme,
                  ),
                  SizedBox(height: theme.xs),
                  Expanded(
                    child: GateScroll(
                      key: ValueKey(state.tab),
                      name: '${at.monitor.name} ${Sign.tabs[state.tab]}',
                      center: true,
                      child: _tab(),
                    ),
                  ),
                ],
              ),
            ),
            const Positioned(right: 0, bottom: 0, child: KuhyCredit()),
            // A failure never ends the lock, so it has to show.
            if (window.failed)
              Positioned(
                left: 0,
                top: 0,
                child: Text(
                  Sign.warn,
                  style: theme.title(
                    Theme.of(context).colorScheme.error,
                    bold: true,
                  ),
                ),
              ),
            if (state.form.isDemo)
              Positioned(
                right: 0,
                top: 0,
                child: GateButton(Sign.close, window.close, theme: theme),
              ),
          ],
        ),
      );
    },
  );
}
