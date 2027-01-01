/// What a Claude session can ask and do. The budget itself is never told:
/// only how the day stands against it.
library;

import 'dart:io';

import 'package:diet_guard/models/period_average.dart';
import 'package:diet_guard/models/slot.dart';
import 'package:diet_guard/models/slot_early.dart';
import 'package:diet_guard_pc/src/budget_store.dart';
import 'package:diet_guard_pc/src/food_log.dart';
import 'package:diet_guard_pc/src/gate_check.dart';
import 'package:diet_guard_pc/src/nutrition_lookup.dart';
import 'package:diet_guard_pc/src/publisher.dart';
import 'package:diet_guard_pc/src/recent_averages.dart';
import 'package:diet_guard_pc/src/today.dart';
import 'package:python_compat/python_compat.dart';

/// An answer, as JSON.
typedef Answer = Map<String, Object?>;

/// A slot that the caller named wrongly.
class SlotError implements Exception {
  /// Creates it with what to say.
  const new(this.message);

  /// For the caller.
  final String message;
}

final _clock = RegExp(r'^([0-9]{1,2})(?::([0-9]{2}))?$');

/// The minute of the day in a typed time such as `7` or `07:15`.
int minuteOfTyped(String text) {
  final match = _clock.firstMatch(pythonStrip(text));
  if (match == null) {
    throw SlotError(
      'invalid time ${pythonReprOf(text)}, expected HH:MM (e.g. 07:15) or HH',
    );
  }
  final hour = int.parse(match[1]!);
  final minute = int.parse(match[2] ?? '0');
  if (hour >= 24 || minute >= 60) {
    throw SlotError(
      'invalid time ${pythonReprOf(text)}: hour must be 0-23 and minutes 0-59',
    );
  }
  return hour * 60 + minute;
}

/// The tools over one home folder.
class MealTools {
  /// Creates them; [publish] sends a logged meal to the other devices.
  new(this.gate, this.lookup, {required this.publish});

  /// Knows which meals are due.
  final GateCheck gate;

  /// Finds what a meal is worth.
  final NutritionLookup lookup;

  /// The sync.
  final Sync publish;

  late final Today _today = Today(gate.home);

  /// How the day stands.
  Future<Answer> status() async {
    String? band;
    try {
      band = _today.band();
    } on BudgetError {
      band = null;
    }
    final schedule = _today.schedule.current();
    final eaten = _today.totalMacros();
    return {
      'consumed_kcal': _today.totalKcal(),
      'consumed_macros_g': {
        'protein': eaten.proteinG,
        'carbs': eaten.carbsG,
        'fat': eaten.fatG,
      },
      'consumption_band': band,
      'budget_initialized': band != null,
      'due_slots': (await gate.dueSlots()).map(slotLabel).toList(),
      'logged_slots': _today.loggedSlots(schedule).toList()..sort(),
      'current_slot': currentSlot(gate.home.now(), schedule),
    };
  }

  static Answer _view(Entry entry) => {
    for (final key in const [
      'time',
      'desc',
      'kcal',
      'protein_g',
      'carbs_g',
      'fat_g',
      'grams',
      'source',
    ])
      key: entry[key],
    'slot': entrySlotMinute(entry),
  };

  /// The meals of today.
  Answer meals() {
    final entries = _today.entries();
    return {'count': entries.length, 'entries': entries.map(_view).toList()};
  }

  static Answer _period(PeriodAverage period) => {
    'start': period.start,
    'end': period.end,
    'logged_days': period.loggedDays,
    'elapsed_days': period.elapsedDays,
    'avg_kcal': period.avgKcal,
    'band': switch (period.band) {
      null => null,
      AverageBand.under => 'under',
      AverageBand.slightlyOver => 'slightly_over',
      AverageBand.veryOver => 'very_over',
    },
    'band_label': bandLabel(period.band),
  };

  /// The average intake of the last weeks and months.
  Answer averages() {
    final int budget;
    try {
      budget = _today.budget.daily();
    } on BudgetError {
      return {'budget_initialized': false, 'periods': <String, Object?>{}};
    }
    return {
      'budget_initialized': true,
      'excludes_today': true,
      'periods': {
        for (final MapEntry(:key, :value) in recentAverages(
          _today,
          fallback: budget,
        ).entries)
          key.replaceAll(' ', '_'): _period(value),
      },
    };
  }

  /// The meal times of today.
  Answer slots() {
    final schedule = _today.schedule.current();
    return {
      'day_slots': [
        for (final slot in daySlots(schedule))
          {'minute': slot, 'label': slotLabel(slot)},
      ],
      'current_slot': currentSlot(gate.home.now(), schedule),
    };
  }

  int _slotOf(Object? slot) {
    final schedule = _today.schedule.current();
    if (slot == null) {
      final logged = _today.loggedSlots(schedule);
      return slotForMeal(gate.home.now(), logged, schedule);
    }
    final minute = switch (slot) {
      final String typed => minuteOfTyped(typed),
      final int hour when hour >= 0 && hour < 24 => hour * 60,
      _ => throw SlotError(
        "slot $slot is not an hour 0-23; pass a time like '07:15'",
      ),
    };
    final slots = daySlots(schedule);
    if (slots.contains(minute)) return minute;
    throw SlotError(
      '${slotLabel(minute)} is not a meal slot today; choose one of '
      '${slots.map(slotLabel).join(', ')}',
    );
  }

  static Answer _refusal(String reason) => {'ok': false, 'reason': reason};

  /// Shows what would be logged, and logs it with [isConfirmed].
  Future<Answer> log(
    String description, {
    double? grams,
    ManualMacros? macros,
    Object? slot,
    bool isConfirmed = false,
  }) async {
    final int target;
    try {
      target = _slotOf(slot);
    } on SlotError catch (error) {
      return _refusal(error.message);
    }
    final food = await lookup.resolve(
      description,
      grams: grams,
      macros: macros,
    );
    if (food == null) {
      return _refusal(
        'could not resolve "$description" from the food bank, staples, or '
        'Open Food Facts. Pass kcal=<number> to log it manually.',
      );
    }
    final resolved = {
      'kcal': food.kcal,
      'protein_g': food.proteinG,
      'carbs_g': food.carbsG,
      'fat_g': food.fatG,
      'grams': food.grams,
      'source': food.source,
    };
    final head = {
      'action': 'log_meal',
      'description': description,
      'target_slot': target,
    };
    if (!isConfirmed) {
      return {
        'ok': true,
        'preview': true,
        ...head,
        'resolved': resolved,
        'confirm_required': true,
      };
    }
    final Entry entry;
    try {
      entry = _today.log.logMeal(description, food, slot: target);
    } on FileSystemException catch (error) {
      gate.home.warn('log_meal write failed: $error');
      return _refusal('could not write the food log.');
    }
    return {
      'ok': true,
      'applied': true,
      ...head,
      'logged': resolved,
      'signed': entry.containsKey('hmac'),
      'published': await publish() == null,
    };
  }
}
