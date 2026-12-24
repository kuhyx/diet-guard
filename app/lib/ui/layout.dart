/// Width caps and motion timing: layout only, no colour or control look.
library;

import 'package:design_system/design_system.dart';
import 'package:flutter/widgets.dart';

/// Line-length and layout caps for the desktop surface.
///
/// The desktop app is this same Dart running as Flutter web in a Chrome
/// `--app` window, so every screen is laid out at whatever width that window
/// is. Without a cap a phone-width single-column design simply stretches.
abstract final class AppWidth {
  /// The prose/paragraph cap.
  static const double prose = kProseMaxWidth;

  /// Cap for a single-purpose input (a number, a short name).
  static const double field = 420;

  /// Cap for a date/time picker dialog (7 day columns + year wheel).
  static const double picker = 440;
}

/// [duration], or nothing when the OS asks for reduced motion.
Duration motion(BuildContext context, Duration duration) =>
    MediaQuery.disableAnimationsOf(context) ? AppDuration.instant : duration;
