/// The log tab of the lock window without its widgets: what is typed, what is
/// owed and what each button does. The Python twin is `_gatelock_mealflow.py`
/// with the files it builds on; the texts are the same.
library;

import 'dart:async';

import 'package:diet_guard/models/kuchnia_dish.dart';
import 'package:diet_guard/models/nutrition.dart';
import 'package:diet_guard/models/slot.dart';
import 'package:diet_guard/services/kuchnia_spread.dart';
import 'package:diet_guard/services/rough.dart';
import 'package:diet_guard_pc/src/food_bank.dart';
import 'package:diet_guard_pc/src/gate/day_texts.dart';
import 'package:diet_guard_pc/src/gate/gate_glyphs.dart';
import 'package:diet_guard_pc/src/gate/meal_fields.dart';
import 'package:diet_guard_pc/src/gate_check.dart';
import 'package:diet_guard_pc/src/kuchnia.dart';
import 'package:diet_guard_pc/src/log_edits.dart';
import 'package:diet_guard_pc/src/nutrition_lookup.dart';
import 'package:diet_guard_pc/src/publisher.dart';
import 'package:diet_guard_pc/src/python_math.dart';
import 'package:diet_guard_pc/src/staples.dart';
import 'package:diet_guard_pc/src/today.dart';

part 'log_form_delivery.dart';

/// How long the last message stays before the lock opens.
const Duration kUnlockDelay = Duration(milliseconds: 1200);

/// How long Claude may take.
const Duration kClaudeLimit = Duration(seconds: 45);

const _claudeFrame = Duration(milliseconds: 200);
const _fillIdle = '${Sign.fillAll} ${Sign.delivery}';
const _nothingToFill = '${Sign.ok} ${Sign.clock}';

/// Asks Claude about a meal: its name and its numbers.
typedef AskClaude = Future<FoodHit> Function(String text);

/// What a reconcile says when the lock opens, and when nothing is new.
typedef ReconcileTexts = ({String unlock, String nothingNew});

const ReconcileTexts _syncTexts = (
  unlock: '${Sign.ok} ${Sign.sync}',
  nothingNew: '${Sign.empty} ${Sign.sync}',
);
const ReconcileTexts _fillTexts = (
  unlock: '${Sign.ok} ${Sign.delivery}',
  nothingNew: '${Sign.ok} ${Sign.delivery}  ${Sign.food}',
);

/// A meal whose numbers are not known.
Nutrition unknownAmount(String source, [double grams = 0]) => Nutrition(
  kcal: 0,
  proteinG: 0,
  carbsG: 0,
  fatG: 0,
  grams: grams,
  source: source,
);

/// The form, shared by all monitors.
class LogForm {
  /// A form that owes [pending]; [close] opens the lock.
  new(
    this.gate, {
    required this.pending,
    required this.lookup,
    required this.kuchnia,
    required this.pull,
    required this.askClaude,
    required this.close,
    this.changed = _nothing,
    this.focus = _noFocus,
    this.isDemo = false,
    this.unlockDelay = kUnlockDelay,
    this.claudeLimit = kClaudeLimit,
  }) {
    _refreshDay();
  }

  static void _nothing() {}
  static void _noFocus(MealField field) {}

  /// Says which slots are due.
  final GateCheck gate;

  /// The slots that are still owed, in order.
  List<int> pending;

  /// Finds foods.
  final NutritionLookup lookup;

  /// The catering.
  final Kuchnia kuchnia;

  /// Gets the meals of the other devices; the reason when it failed.
  final Sync pull;

  /// Claude.
  final AskClaude askClaude;

  /// Opens the lock.
  final void Function() close;

  /// Runs when something to show changed.
  void Function() changed;

  /// Puts the cursor in a field.
  void Function(MealField field) focus;

  /// Whether this is the demo, which logs no slot and touches no network.
  final bool isDemo;

  /// How long the last message stays.
  final Duration unlockDelay;

  /// How long Claude may take.
  final Duration claudeLimit;

  late final Today _today = Today(gate.home);

  /// What is typed.
  final MealFields fields = MealFields();

  /// The last message.
  String status = '';

  /// Whether the last message is bad news.
  bool isError = false;

  /// What was eaten and what is left.
  String headline = '';

  /// The last meals.
  String dashboard = '';

  /// What is left after this meal.
  String projection = '';

  /// What would be logged.
  String preview = '';

  /// Whether the question "skipped or not sure?" stands.
  bool isAskingNothing = false;

  /// The text of the button that logs the whole delivery.
  String fillLabel = _fillIdle;

  /// The text of the Claude button.
  String claudeLabel = Sign.claude;

  /// The dishes of the delivery that are still to be offered.
  List<KuchniaDish> _offered = const [];

  List<SlottedDish> _plan = const [];
  String? _planDay;

  bool _isLookingUp = false;
  bool _isPulling = false;
  bool _isFetching = false;
  bool _isDeliveryAsked = false;
  bool _isFilling = false;
  Timer? _claudeTimer;
  Timer? _unlock;

  /// Whether the lock is about to open: nothing is taken any more.
  bool get isDone => pending.isEmpty;

  /// The slot that is asked about.
  String get header {
    if (pending.isEmpty) return Sign.ok;
    final place = pending.length == 1 ? '' : '   1/${pending.length}';
    return '${Sign.clock} ${slotLabel(pending.first)}$place';
  }

  /// Stops all timers.
  void dispose() {
    _claudeTimer?.cancel();
    _unlock?.cancel();
    changed = _nothing;
    focus = _noFocus;
  }

  // An error in one button must not take the window down: kuhy would be
  // locked out. It is reported, and the calories can still be typed.
  void _safely(void Function() action) {
    try {
      action();
    } on Object catch (error, stack) {
      _failed(error, stack);
    }
    changed();
  }

  Future<void> _safelyLater(Future<void> Function() action) async {
    try {
      await action();
    } on Object catch (error, stack) {
      _failed(error, stack);
    }
    changed();
  }

  void _failed(Object error, StackTrace stack) {
    gate.home.warn('the lock window failed: $error\n$stack');
    _say('${Sign.warn} kcal', isError: true);
    focus(.kcal);
  }

  void _say(String text, {bool isError = false}) {
    status = text;
    this.isError = isError;
  }

  /// The user typed [value] into [field].
  void typed(MealField field, String value) {
    if (fields.text(field) == value) return;
    _safely(() {
      fields.typed(field, value, lookup);
      _refreshPreview();
    });
  }

  /// The user chose grams or pieces.
  void setPieces({required bool pieces}) => _safely(() {
    fields.setPieces(pieces: pieces);
    _refreshPreview();
  });

  /// The user picked the row [index] of the list.
  void pickSuggestion(int index) {
    if (index < 0 || index >= fields.suggestions.length) return;
    _safely(() {
      fields.pick(index);
      _refreshPreview();
    });
  }

  void _refreshPreview() {
    final meal = fields.current;
    preview = meal == null ? '' : previewText(meal);
    projection = projectionText(_today, meal?.kcal ?? 0);
  }

  void _refreshDay() {
    headline = headlineText(_today);
    dashboard = dashboardText(_today);
    // Once all is logged, the fields hold a meal that the day counts already.
    final more = isDone ? 0.0 : fields.current?.kcal ?? 0;
    projection = projectionText(_today, more);
  }

  /// Reads the day again, after another tab changed the budget.
  void refresh() => _safely(_refreshDay);

  void _clear() {
    isAskingNothing = false;
    fields.clear();
    _refreshPreview();
  }

  /// The button that logs.
  void submit() {
    if (isDone) return;
    _safely(_submit);
  }

  void _submit() {
    final description = fields.desc;
    if (description.isEmpty) {
      _say('${Sign.error} ${Sign.food}', isError: true);
      focus(.desc);
      return;
    }
    final values = fields.values;
    if (values == null) {
      _say(
        '${Sign.error} ${Sign.protein}${Sign.carbs}${Sign.fat}',
        isError: true,
      );
      focus(.kcal);
      return;
    }
    final meal = fields.current;
    if (meal == null) {
      _submitWithoutKcal(description);
    } else {
      _record(description, meal);
    }
  }

  void _submitWithoutKcal(String description) {
    if (isNothing(description)) {
      final last = _today.recent(kAskAfter).map(toFoodEntry).toList();
      if (shouldAsk(last)) {
        isAskingNothing = true;
        _say('${Sign.empty} / ${Sign.unsure}');
      } else {
        _record(description, unknownAmount('manual'));
      }
    } else if (lookup.bank.lookup(description) != null ||
        stapleFor(description) != null) {
      unawaited(_lookUp(description));
    } else {
      _record(description, unknownAmount(kRoughSource, fields.eaten ?? 0));
    }
  }

  /// The answer to "skipped or not sure?": [source] is one of the two.
  void pickNothing(String source) {
    if (isDone) return;
    _safely(() {
      isAskingNothing = false;
      final typed = fields.desc;
      _record(
        typed.isEmpty ? sourceSign(source) : typed,
        unknownAmount(source),
      );
    });
  }

  Future<void> _lookUp(String description) async {
    if (_isLookingUp) return;
    _isLookingUp = true;
    _say(Sign.busy);
    var found = const <FoodHit>[];
    try {
      found = await lookup.candidates(description);
    } on Object catch (error) {
      gate.home.warn('food lookup failed: $error');
    }
    _isLookingUp = false;
    // The user typed on: the answer is for another meal.
    if (fields.desc != description || isDone) return;
    _safely(() => _showCandidates(found));
  }

  void _showCandidates(List<FoodHit> found) {
    if (found.isEmpty) {
      _say('${Sign.error} ${sourceSign('')} kcal', isError: true);
      focus(.kcal);
      return;
    }
    final best = found.first.$2;
    fields.showCandidates(found);
    _refreshPreview();
    final more = found.length > 1 ? '  ${Sign.times}${found.length}' : '';
    _say('${Sign.ok} ${sourceSign(best.source)}$more');
  }

  void _record(String description, Nutrition meal) {
    final slot = pending.first;
    _today.log.logMeal(description, meal, slot: isDemo ? null : slot);
    // The meal is logged: whatever fails from here on, its slot is paid.
    _owe(pending.skip(1).toList());
    try {
      lookup.bank.remember(description, meal);
    } on Object catch (error) {
      gate.home.warn('the food bank did not take the meal: $error');
    }
    final sign = sourceSign(meal.source);
    final summary = isBankable(description, meal.source)
        ? '${short(meal.kcal)} kcal $sign'
        : sign;
    _refreshDay();
    final logged = '${Sign.ok} ${slotLabel(slot)}  $summary';
    if (pending.isEmpty) {
      _sayOpen(logged);
      return;
    }
    _clear();
    if (_offered.isNotEmpty) {
      _offerNextDish(logged);
      return;
    }
    _say(logged);
    focus(.desc);
  }

  // First of all the lock opens, whatever the texts that follow do.
  void _owe(List<int> left) {
    pending = left;
    if (left.isEmpty) _unlock ??= Timer(unlockDelay, close);
  }

  void _sayOpen(String logged) {
    isAskingNothing = false;
    final eaten = {
      for (final row in _today.entries()) foodKey(toFoodEntry(row).desc),
    };
    final left = _offered
        .where((dish) => !eaten.contains(foodKey(dish.name)))
        .length;
    final more = left == 0 ? '' : '  ${Sign.delivery} +$left';
    _say('$logged$more  ${Sign.unlocking}');
  }

  /// The button that gets the meals of the other devices.
  Future<void> sync() async {
    if (isDone) return;
    if (isDemo) {
      _safely(() => _say('${Sign.demoOnly} ${Sign.sync}'));
      return;
    }
    if (_isPulling) return;
    _safely(() => _say('${Sign.busy} ${Sign.sync}'));
    final reason = await _pull();
    if (reason != null) {
      _safely(() => _say('${Sign.error} ${Sign.sync}', isError: true));
      return;
    }
    await reconcile();
  }

  /// Gets the meals of the other devices without a word; the watch on the log
  /// sees what came.
  Future<void> pullQuietly() async {
    if (_isPulling || isDemo) return;
    final reason = await _pull();
    if (reason != null) {
      gate.home.warn('the pull in the background failed: $reason');
    }
  }

  Future<String?> _pull() async {
    _isPulling = true;
    try {
      return await pull();
    } on Object catch (error) {
      return 'sync failed: $error';
    } finally {
      _isPulling = false;
    }
  }

  /// Whether every slot that is owed was logged somewhere else.
  Future<bool> isCovered() async {
    final owed = pending.toSet();
    if (owed.isEmpty) return false;
    final due = await gate.dueSlots();
    return !owed.any(due.contains);
  }

  /// Drops the slots that were logged somewhere else, and opens the lock when
  /// none is left.
  Future<void> reconcile([ReconcileTexts texts = _syncTexts]) =>
      _safelyLater(() async {
        final due = (await gate.dueSlots()).toSet();
        // All was logged while the slots were read: the lock opens already.
        if (isDone) return;
        final left = pending.where(due.contains).toList();
        final gone = pending.length - left.length;
        _owe(left);
        _refreshDay();
        if (gone == 0) {
          _say(texts.nothingNew);
          return;
        }
        if (left.isEmpty) {
          _sayOpen(texts.unlock);
          return;
        }
        _clear();
        _say('${Sign.ok} ${Sign.sync} $gone');
        focus(.desc);
      });

  /// The button that lets Claude find the numbers and log the meal.
  Future<void> claude() async {
    if (isDone || _claudeTimer != null) return;
    final asked = fields.desc;
    if (asked.isEmpty) {
      _safely(() => _say('${Sign.error} ${Sign.food}', isError: true));
      return;
    }
    final slot = pending.first;
    _claudeTimer = Timer.periodic(_claudeFrame, (timer) {
      claudeLabel = Sign.claudeBusy[timer.tick % Sign.claudeBusy.length];
      changed();
    });
    claudeLabel = Sign.claudeBusy.first;
    changed();
    FoodHit? found;
    try {
      found = await askClaude(asked).timeout(claudeLimit);
    } on Object catch (error) {
      gate.home.warn('Claude gave no numbers: $error');
    }
    _claudeTimer?.cancel();
    _claudeTimer = null;
    claudeLabel = found == null ? Sign.warn : Sign.claude;
    changed();
    // The slot was logged by hand meanwhile: the answer is for a past meal.
    if (found == null || pending.firstOrNull != slot) return;
    final (name, meal) = found;
    _safely(() => _record(name, meal));
  }
}
