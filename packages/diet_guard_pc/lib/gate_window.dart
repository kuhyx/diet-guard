/// What the lock window (`../diet_guard_gate`) needs of this package.
library;

export 'src/claude/claude_home.dart';
export 'src/claude/claude_model.dart';
export 'src/claude/estimate.dart' show Estimate;
export 'src/claude/estimator.dart';
export 'src/claude/meal_handler.dart' show kClaudeSource;
export 'src/cli/lock_window.dart'
    show kAlreadyRunning, kLoggedElsewhere, kNothingShown;
export 'src/cli/program.dart' show dietErrors;
export 'src/diet_home.dart';
export 'src/food_bank.dart';
export 'src/food_log.dart' show FoodLog;
export 'src/gate/body_glyphs.dart';
export 'src/gate/body_graph.dart';
export 'src/gate/body_model.dart';
export 'src/gate/calendar_model.dart';
export 'src/gate/day_texts.dart' show short;
export 'src/gate/gate_glyphs.dart';
export 'src/gate/log_form.dart';
export 'src/gate/meal_fields.dart';
export 'src/gate_check.dart';
export 'src/kuchnia.dart';
export 'src/nutrition_lookup.dart';
export 'src/publisher.dart';
export 'src/sync/diet_sync.dart';
export 'src/today.dart';
