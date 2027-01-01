/// A lock without a screen, a network or a home of its own.
library;

import 'dart:convert';
import 'dart:io';

import 'package:diet_guard/models/kuchnia_dish.dart';
import 'package:diet_guard/models/nutrition.dart';
import 'package:diet_guard_pc/gate_window.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gatelock_window/gatelock_window.dart';

/// 2027-01-01 at 15:45, a Friday.
final DateTime kNow = DateTime(2027, 1, 1, 15, 45);

/// A monitor of this size at [left].
Monitor monitorOf(int width, int height, {int left = 0}) => (
  name: '$width',
  area: (left: left, top: 0, width: width, height: height),
  primary: left == 0,
);

/// Says yes to all.
class FakeScreen implements XScreen {
  /// The monitors.
  List<Monitor> on = [monitorOf(1366, 768)];

  /// What was asked, in order.
  final asked = <String>[];

  /// Whether the lock has the keys and the mouse.
  bool held = false;

  @override
  List<Monitor>? monitors() => on;

  @override
  void cover({required bool raise}) => asked.add('cover');

  @override
  void raise() => asked.add('raise');

  @override
  bool grab() {
    asked.add('grab');
    return held = true;
  }

  @override
  void ungrab() {
    asked.add('ungrab');
    held = false;
  }

  @override
  void focus() => asked.add('focus');

  @override
  List<String> raisePrompts() => const [];

  @override
  void corner(Area area) => asked.add('corner');

  @override
  void hide() => asked.add('hide');
}

/// The consoles, which only write down what was asked.
VtSwitch quietVt(List<String> asked) => VtSwitch(
  run: (program, args) async {
    asked.add(program);
    return 'options:       srvrkeys:none\n';
  },
  devices: () => 'keyboard',
  warn: asked.add,
);

/// The home folder of one test.
class GateBench {
  /// A home where nothing was logged.
  new() {
    addTearDown(() => _root.deleteSync(recursive: true));
  }

  final Directory _root = Directory.systemTemp.createTempSync('diet_gate');

  /// What was warned of.
  final warnings = <String>[];

  /// Whether a hold is on.
  bool onHold = false;

  /// The folder of the claims.
  late final Directory runtime = Directory('${_root.path}/run')..createSync();

  /// The files.
  late final DietHome home = DietHome(
    '${_root.path}/home',
    clock: () => kNow,
    warn: warnings.add,
    keyFile: File('${_root.path}/no-key'),
  );

  /// What is due.
  late final GateCheck gate = GateCheck(
    home,
    holdCovers: (_) => onHold,
    isDayOff: (_) async => false,
  );

  /// Writes a file of the state.
  void seed(String name, Object json) => File('${home.data}/$name')
    ..createSync(recursive: true)
    ..writeAsStringSync(jsonEncode(json));

  /// Another device logged a meal for each of [slots].
  void logElsewhere(Iterable<int> slots) {
    for (final slot in slots) {
      FoodLog(home).logMeal(
        'phone meal',
        const Nutrition(
          kcal: 300,
          proteinG: 10,
          carbsG: 30,
          fatG: 12,
          grams: 400,
          source: 'manual',
        ),
        slot: slot,
      );
    }
  }

  /// Much in every file, so that the tabs are as full as they get.
  void seedFull() {
    String day(int back) =>
        DateTime.utc(2027, 1, 1 - back).toIso8601String().substring(0, 10);
    const at = '2026-12-01T08:00:00+01:00';
    this
      ..seed('.budget', {'v': 2, 'b': 2100, 't': at})
      ..seed('body.json', {
        'v': 1,
        'profile': {
          'birth': {'v': '2000-05-22', 't': at},
          'height_cm': {'v': 169.0, 't': at},
          'sex': {'v': 'm', 't': at},
        },
        'weights': {
          for (var back = 0; back < 100; back += 1 + back % 3)
            day(back): {
              'kg': 78 + back / 20 + (back % 5) / 5,
              'src': 'manual',
              't': at,
            },
        },
        'bodyfat': {
          day(40): {'pct': 21.5, 't': at},
          day(3): {'pct': 20.3, 't': at},
        },
        'steps': {
          for (var back = 0; back < 20; back++)
            day(back): {'n': 15000 + back * 311, 't': at},
        },
        'activity': {
          't': at,
          'sessions': [
            for (var back = 1; back < 26; back += 2)
              {
                'day': day(back),
                'kind': back % 4 == 1 ? 'run' : 'strength',
                'min': 31.5 + back,
                'km': back % 4 == 1 ? 5.25 : null,
                'label': '',
                'src': 'phone',
                'start': null,
                'end': null,
              },
          ],
        },
      })
      ..seed('food_log.json', {
        for (var back = 1; back < 60; back++)
          day(back): [
            {
              'id': '$back',
              'time': '${day(back)}T12:00:00+01:00',
              'desc': 'chicken with rice and vegetables, a long name $back',
              'grams': 450.0,
              'kcal': 1900.0 + back * 7,
              'protein_g': 120.0,
              'carbs_g': 210.0,
              'fat_g': 70.0,
              'source': 'manual',
            },
          ],
      });
  }
}

/// The food log asks nobody.
class QuietLookup extends NutritionLookup {
  /// Over [home].
  new(super.home);

  @override
  Future<List<FoodHit>> candidates(String description, {double? grams}) async =>
      const [];
}

/// A catering without an account.
class QuietKuchnia extends Kuchnia {
  /// Over [home].
  new(super.home);

  @override
  Future<Delivery> refresh(DateTime day) async =>
      (dishes: const <KuchniaDish>[], reason: null);

  @override
  Future<Delivery> refreshOnce(DateTime day) => refresh(day);
}

/// Loads the fonts that the lock has on the PC, as the sizes depend on them.
Future<void> loadFonts() async {
  for (final family in ['Arial', 'DejaVu Sans', 'DejaVu Sans Mono']) {
    final found = Process.runSync('fc-match', ['-f', '%{file}', family]);
    final bytes = File(found.stdout as String).readAsBytesSync();
    await (FontLoader(
      family,
    )..addFont(Future.syncValue(ByteData.sublistView(bytes)))).load();
  }
}
