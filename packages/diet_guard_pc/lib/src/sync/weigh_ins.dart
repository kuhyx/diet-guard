/// The weigh-ins that the alarm program on the phone publishes.
library;

import 'package:crdt_sync/crdt_sync.dart';
import 'package:diet_guard_pc/src/body_store.dart';
import 'package:diet_guard_pc/src/diet_home.dart';
import 'package:diet_guard_pc/src/sync/remote_access.dart';
import 'package:python_compat/python_compat.dart';

/// The value and the clock of [field] in the one record of an alarm file.
(Object?, String) _pair(Object? log, String field) => switch (log) {
  {'alarm': {'fields': final Map<String, Object?> fields}} =>
    switch (fields[field]) {
      [final value, final clock, ...] => (value, pythonStrOf(clock)),
      _ => (null, ''),
    },
  _ => (null, ''),
};

double? _kg(Object? value) => switch (value) {
  final num kg when kg >= kMinKg && kg <= kMaxKg => kg.toDouble(),
  _ => null,
};

String? _stampOf(String clock) {
  final int wall;
  try {
    wall = Hlc.fromStr(clock).wallTimeMs;
  } on FormatException {
    return null;
  }
  final moment = DateTime.fromMillisecondsSinceEpoch(wall, isUtc: true);
  return '${moment.toIso8601String().substring(0, 19)}+00:00';
}

Iterable<WeightCandidate> _candidatesOf(Object? log) sync* {
  final (sessions, _) = _pair(log, 'morning_sessions');
  for (final entry in sessions is List<Object?> ? sessions : const []) {
    if (entry case {'date': final String day, 'weight_kg': final weight}) {
      final kg = _kg(weight);
      if (kg == null) continue;
      yield (day: day, kg: kg, src: 'phone', t: '${day}T00:00:00+00:00');
    }
  }
  final (latest, clock) = _pair(log, 'latest_weight_kg');
  if (latest case {'date': final String day, 'kg': final weight}) {
    final (kg, stamp) = (_kg(weight), _stampOf(clock));
    if (kg != null && stamp != null) {
      yield (day: day, kg: kg, src: 'phone', t: stamp);
    }
  }
}

bool _isNewer(WeightCandidate a, WeightCandidate b) {
  final byTime = stampMs(a.t).compareTo(stampMs(b.t));
  return byTime != 0 ? byTime > 0 : a.kg > b.kg;
}

/// The newest weigh-in of each day in the alarm files [published].
List<WeightCandidate> weighInsOf(Iterable<String> published) {
  final best = <String, WeightCandidate>{};
  for (final text in published) {
    final Object? log;
    try {
      log = pythonJsonDecode(text);
    } on FormatException {
      continue;
    }
    for (final found in _candidatesOf(log)) {
      final held = best[found.day];
      if (held == null || _isNewer(found, held)) best[found.day] = found;
    }
  }
  return [for (final day in best.keys.toList()..sort()) best[day]!];
}

/// The alarm file of every device that has one.
///
/// Read from the deciding backend only. Any trouble gives none: the meals
/// must not wait for the scales.
Future<List<String>> readAlarmFiles(
  DietHome home,
  RemoteStore raw, {
  Argon2Params params = Argon2Params.recommended,
}) async {
  try {
    final store = await openSealed(
      home,
      primaryOf(raw),
      oldPrefix: kOldAlarmDevices,
      params: params,
    );
    final folder = store.layout.prefix;
    return [
      for (final device in await store.all.listDirectory(folder))
        ?await store.read('$folder/$device/alarm.json', home.warn),
    ];
  } on SyncError {
    return const [];
  } on RemoteSyncError {
    return const [];
  }
}
