/// The food banks and the meal plans as records, one for each name.
library;

import 'package:crdt_sync/crdt_sync.dart';
import 'package:diet_guard_pc/src/sync/wire.dart';

/// One food or one plan, by its field names.
typedef Item = Map<String, Object?>;

/// The learned foods in [bank]. The clock of a food is how often it was
/// eaten, so the device that ate it most wins.
Log foodsToRecords(Map<String, Item> bank, String node) => {
  for (final MapEntry(:key, :value) in bank.entries)
    key: wholeRecord(
      key,
      kBodyField,
      value,
      Hlc.newTick(
        node,
        wallTimeMsOverride: switch (value['count']) {
          final num count => count.toInt(),
          _ => 0,
        },
      ),
    ),
};

/// The learned foods in [log].
Map<String, Item> recordsToFoods(Log log) => {
  for (final MapEntry(:key, :value) in log.entries)
    if (!value.deleted)
      if (value.fields[kBodyField]?.$1 ?? const <String, Object?>{}
          case final Item item)
        key: item,
};

/// The [items] that carry the time of their last edit in `t`.
Log editedToRecords(Map<String, Item> items, String node) => {
  for (final MapEntry(:key, :value) in items.entries)
    key: wholeRecord(
      key,
      kBodyField,
      {...value}..remove('t'),
      clockAt(node, value['t'] is String ? value['t'] : null),
    ),
};

/// The items in [log], with the time of their last edit.
Map<String, Item> recordsToEdited(Log log) => {
  for (final MapEntry(:key, :value) in log.entries)
    if (!value.deleted)
      if (value.fields[kBodyField] case (final Item item, final clock))
        key: {...item, 't': stampOf(clock)},
};
