/// Meal plans <-> crdt_sync [Record] adapters.
///
/// One record per plan id carrying the whole plan as an opaque `body`, its
/// [Hlc] taken from the plan's `t` edit stamp -- the curated bank's shape
/// (`sync_merge_banks.dart`). A deletion is a newer `{"deleted": true}` body,
/// not a crdt tombstone, so a plan id can be written again later. Mirrors
/// `diet_guard/sync_merge/_meal_plans.py`.
library;

import 'dart:convert';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:diet_guard_app/services/sync_device_id.dart';

/// Converts the stored plans into a crdt_sync [Log].
Log mealPlansToLog(Map<String, Map<String, dynamic>> plans) => {
  for (final entry in plans.entries)
    entry.key: Record(
      id: entry.key,
      fields: {
        'body': (
          Map<String, dynamic>.from(entry.value)..remove('t'),
          Hlc.newTick(
            currentSyncDeviceId,
            wallTimeMsOverride:
                DateTime.tryParse(
                  '${entry.value['t'] ?? ''}',
                )?.toUtc().millisecondsSinceEpoch ??
                0,
          ),
        ),
      },
    ),
};

/// Converts a merged [Log] back into the stored shape, `t` rebuilt from the
/// winning clock so the stamp and what the merge compared never drift.
Map<String, Map<String, dynamic>> logToMealPlans(Log log) {
  final plans = <String, Map<String, dynamic>>{};
  for (final entry in log.entries) {
    if (entry.value.deleted) continue;
    final field = entry.value.fields['body'];
    final body = field?.$1;
    if (body is! Map) continue;
    final stored = Map<String, dynamic>.from(body.cast<String, dynamic>());
    final hlc = field?.$2;
    if (hlc != null) {
      stored['t'] = DateTime.fromMillisecondsSinceEpoch(
        hlc.wallTimeMs,
        isUtc: true,
      ).toIso8601String();
    }
    plans[entry.key] = stored;
  }
  return plans;
}

/// Parses one device's pushed `meal_plans.json` into a crdt_sync [Log].
Log parseRemoteMealPlans(String text) {
  final raw = jsonDecode(text);
  if (raw is! Map) {
    throw const FormatException(
      'top-level meal-plans payload is not a JSON object',
    );
  }
  return raw.cast<String, dynamic>().map(
    (id, data) => MapEntry(id, Record.fromJson(data as Map<String, dynamic>)),
  );
}

/// Serializes a merged meal-plans [Log] for push.
String encodeMealPlansForPush(Log log) => jsonEncode({
  for (final entry in log.entries) entry.key: entry.value.toJson(),
});
