/// The public build's way into the lock demo.
library;

import 'dart:async';

import 'package:diet_guard_app/site/meal_lock_demo.dart';
import 'package:material_ui/material_ui.dart';

/// A floating padlock that opens the meal lock demo.
class LockDemoButton extends StatelessWidget {
  /// Creates the button.
  const LockDemoButton({super.key});

  @override
  Widget build(BuildContext context) => FloatingActionButton(
    tooltip: 'Lock',
    onPressed: () => unawaited(showMealLockDemo(context)),
    child: const Icon(Icons.lock, semanticLabel: 'Lock demo'),
  );
}
