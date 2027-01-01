/// The sync against Python: the same files here and in the shared store.
library;

import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart' show Record;
import 'package:diet_guard_pc/src/cli/sync_commands.dart';
import 'package:test/test.dart';

import 'fake_remote.dart';
import 'twin_homes.dart';

String _clock(String time, [String node = 'phone-1']) => '${time}Z-0000-$node';

/// One record, as another device writes it.
Map<String, Object?> _record(
  String id,
  Map<String, (Object?, String)> fields, {
  String? deleted,
}) => {
  'id': id,
  'fields': {
    for (final MapEntry(:key, value: (value, time)) in fields.entries)
      key: [value, _clock(time)],
  },
  'deleted': deleted != null,
  'deleted_hlc': deleted == null ? null : _clock(deleted),
};

Map<String, Object?> _meal(String time, String desc, num kcal) => {
  'time': time,
  'desc': desc,
  'grams': 100.0,
  'kcal': kcal,
  'protein_g': 5.5,
  'carbs_g': 10,
  'fat_g': 2.0,
  'source': 'manual',
  'slot': 12,
  'unknown': {'kept': true, 'ż': 1.0},
};

const _early = '2026-12-31T10:00:00.000';
const _late = '2027-01-01T13:00:00.250';

final Map<String, Object?> _phone = {
  'phone-1/food_log.json': {
    'a1': _record('a1', {
      'body': (_meal('2026-12-31T11:00:00+01:00', 'Soup', 250), _early),
    }, deleted: _late),
    'b2': _record('b2', {
      'body': (_meal('2027-01-01T14:00:00+01:00', 'Żurek', 320.5), _late),
    }),
  },
  'phone-1/food_bank.json': {
    'żurek': _record('żurek', {
      'body': (
        {'desc': 'Żurek', 'kcal': 300.0, 'count': 7.0},
        '1970-01-01T00:00:00.007',
      ),
    }),
    'nowhere': _record('nowhere', {
      'body': ({'desc': 'Nowhere', 'count': 9}, '1970-01-01T00:00:00.009'),
    }),
  },
  'phone-1/food_bank_manual.json': {
    'bar': _record('bar', {
      'body': ({'desc': 'Bar', 'kcal': 210}, _late),
    }),
    'gone': _record('gone', {
      'body': (<String, Object?>{}, _early),
    }, deleted: _late),
  },
  'phone-1/budget.json': {
    'budget': _record('budget', {
      'value': ({'v': 2, 'b': 1900}, _late),
      'weight': (81.5, _late),
      'hist:2026-12-20': (2100, _early),
      'hist:2027-01-01': (1900, _late),
      'sched:2026-12-30': ({'f': 9, 'l': 19, 'n': 4, 'fm': 570}, _early),
      'sched:bad': ('no schedule', _early),
    }),
  },
  'phone-1/kuchnia.json': {
    'kuchnia': _record('kuchnia', {
      'username': ('a@b.pl', _late),
      'password': ('secret', _late),
    }),
  },
  'phone-1/body.json': {
    'profile': _record('profile', {
      'sex': ('m', _late),
      'goal': ({'direction': 'lose'}, _early),
    }),
    'w:2026-12-30': _record('w:2026-12-30', {
      'kg': ({'kg': 80.2, 'src': 'scale', 'x': 1}, _early),
    }),
    'bf:2026-12-30': _record('bf:2026-12-30', {
      'pct': ({'pct': 20}, _early),
    }),
    'st:2026-12-30': _record('st:2026-12-30', {
      'n': ({'n': 9000}, _early),
    }),
    'activity': _record('activity', {
      'sessions': (
        [
          {'day': '2026-12-30', 'kind': 'run', 'min': 30},
        ],
        _early,
      ),
    }),
  },
  'phone-1/meal_plans.json': {
    'p1': _record('p1', {
      'body': ({'title': 'Święta', 'from': '2026-12-24'}, _late),
    }),
  },
  'broken/food_log.json': '{"x": [1]}',
  'broken/budget.json': '{"budget": {"id": "budget"}}',
  'broken/body.json': 'nonsense',
  'revs/phone-1': 'rev-1',
};

final Map<String, Object?> _mirror = {
  'mirror-only/food_log.json': {
    '2026-12-29': [
      _meal('2026-12-29T09:00:00+01:00', 'Oats', 400),
      {..._meal('2026-12-29T08:00:00+01:00', 'Tea', 5), 'deleted': true},
    ],
  },
  'mirror-only/food_bank_manual.json': {
    'stale': _record('stale', {
      'body': ({'desc': 'Stale'}, _late),
    }),
  },
};

final Map<String, Object?> _alarm = {
  'alarm-1': {
    'alarm': _record('alarm', {
      'morning_sessions': (
        [
          {'date': '2026-12-31', 'weight_kg': 79.9},
          {'date': '2026-12-28', 'weight_kg': 5},
          'junk',
        ],
        _early,
      ),
      'latest_weight_kg': ({'date': '2027-01-01', 'kg': 79.4}, _late),
    }),
  },
};

TwinRemote _remote(TwinHomes homes) => TwinRemote(
  homes,
  primary: _phone,
  mirror: _mirror,
  alarm: _alarm,
  old: {
    'diet-guard-sync/devices/old-1/food_log.json':
        '{"o1": {"id": "o1", "fields": {"body": [{"time": '
        '"2026-11-01T12:00:00+01:00", "desc": "Old", "kcal": 1}, '
        '"2026-11-01T11:00:00.000Z-0000-old-1"]}, "deleted": false, '
        '"deleted_hlc": null}}',
    'diet-guard-sync/revs/old-1': 'old-rev',
  },
);

void _seedFiles(TwinHomes homes) => homes
  ..seed('food_log.json', {
    '2026-12-31': [
      {'id': 'a1', ..._meal('2026-12-31T11:00:00+01:00', 'Soup', 250)},
      _meal('2026-12-31T19:00:00+01:00', 'No id', 100),
    ],
    '2027-01-01': [
      {'id': 'c3', ..._meal('2027-01-01T09:00:00+01:00', 'Bread', 200)},
      {'id': 'd4', ..._meal('not a time', 'Odd', 20)},
    ],
  })
  ..seed('.budget', {
    'v': 2,
    'b': 2000,
    't': '2026-12-31T08:00:00+01:00',
    'w': 82,
  })
  ..seed('.budget_history', {
    'v': 1,
    'e': {
      '1970-01-01': {'b': 2000, 't': '2026-12-01T08:00:00+01:00'},
    },
  })
  ..seed('.meal_schedule', {
    'v': 1,
    'e': {
      '2026-12-30': {
        'f': 8,
        'l': 20,
        'n': 5,
        't': '2026-12-31T12:00:00.250999+01:00',
      },
    },
  })
  ..seed('food_bank_manual.json', {
    'bar': {'desc': 'Bar', 'kcal': 200, 't': '2026-12-01T08:00:00+01:00'},
    'nut': {'desc': 'Nut', 'kcal': 50.0},
  })
  ..seed('body.json', {
    'v': 1,
    'weights': {
      '2026-12-31': {
        'kg': 80.0,
        'src': 'manual',
        't': '2026-12-31T07:00:00+01:00',
      },
    },
    'profile': {
      'sex': {'v': 'f', 't': '2026-12-31T07:00:00+01:00'},
      'height_cm': {'v': 180, 't': '2026-12-31T07:00:00+01:00'},
    },
  })
  ..seed('meal_plans.json', {
    'p0': {'title': 'Zwykły', 't': '2026-12-31T07:00:00+01:00'},
  });

void _expectSameFiles(TwinHomes homes, {List<String> names = _names}) =>
    names.forEach(homes.expectSame);

const _names = [
  'food_log.json',
  'food_bank.json',
  'food_bank_manual.json',
  '.budget',
  '.budget_history',
  '.meal_schedule',
  'body.json',
  'meal_plans.json',
  '../../../.config/diet_guard/kuchnia_synced_credential.json',
];

void main() {
  test('a full sync, and a second one that sends no log', () async {
    final homes = TwinHomes();
    _seedFiles(homes);
    final remote = _remote(homes);
    final sync = remote.syncOf(homes.ours);
    for (final _ in const [1, 2]) {
      final days = await sync.run();
      expect(remote.oursAfter(days), remote.python('out = _sync.run_sync()'));
      _expectSameFiles(homes);
      expect(
        plain(homes.ours.syncState.readAsStringSync().replaceAll(' ', '')),
        File('${homes.theirs}/.local/share/diet_guard/sync_state.json')
            .readAsStringSync()
            .replaceAll(' ', ''),
      );
    }
  });

  test('a device with no files of its own', () async {
    final homes = TwinHomes();
    final remote = TwinRemote(homes);
    final ours = remote.oursAfter(await remote.syncOf(homes.ours).run());
    expect(ours, remote.python('out = _sync.run_sync()'));
    homes.expectSame('food_log.json');
  });

  test('the quick pull takes meals and sends nothing', () async {
    final homes = TwinHomes();
    _seedFiles(homes);
    final remote = _remote(homes);
    final sync = remote.syncOf(homes.ours);
    for (final _ in const [1, 2]) {
      expect(
        remote.oursAfter(await sync.tryPullMeals()),
        remote.python('out = _sync_refresh.pull_peer_logs()'),
      );
      homes.expectSame('food_log.json');
    }
  });

  test('a store that is down gives the reason and changes nothing', () async {
    final homes = TwinHomes();
    _seedFiles(homes);
    final remote = _remote(homes);
    await remote.syncOf(homes.ours).run();
    final before = homes.ours.foodLog.readAsStringSync();
    remote.ours.isDown = true;
    expect(
      await remote.syncOf(homes.ours).tryRun(),
      startsWith('sync unavailable ('),
    );
    expect(homes.ours.foodLog.readAsStringSync(), before);
  });

  test('without the password the store stays locked', () async {
    final homes = TwinHomes();
    final remote = _remote(homes);
    homes.ours.syncPassword.deleteSync();
    expect(
      await remote.syncOf(homes.ours).tryRun(),
      'sync unavailable (sync locked (end-to-end encryption): '
      'no crdt-sync passphrase on this device)',
    );
  });

  test('prune-peers', () async {
    final homes = TwinHomes();
    final log = {
      'b2': (_phone['phone-1/food_log.json']! as Map<String, Object?>)['b2'],
    };
    final remote = TwinRemote(
      homes,
      primary: {
        for (final MapEntry(:key, :value) in _phone.entries)
          if (!key.startsWith('broken/')) key: value,
        'dead/food_log.json': log,
        'dead/budget.json': _phone['phone-1/budget.json'],
      },
      mirror: {
        'lonely/food_log.json': {'z9': log['b2']},
      },
    );
    final folder = Directory('${homes.ours.home}/backup');
    final twin = Directory('${homes.theirs}/backup');
    for (final options in [
      (keep: <String>[], dir: null, apply: false),
      (keep: ['phone-1', 'lonely'], dir: null, apply: false),
      (keep: ['phone-1', 'lonely'], dir: null, apply: true),
      (keep: ['phone-1', 'lonely'], dir: 'backup', apply: true),
    ]) {
      final said = <String>[];
      final code =
          await SyncCommands(
            remote.syncOf(homes.ours),
            emit: (line) => said.add(line.replaceAll(folder.path, 'DIR')),
          ).prune({
            if (options.keep.isNotEmpty) '--keep': options.keep,
            if (options.dir != null) '--backup-dir': folder.path,
            if (options.apply) '--apply': true,
          });
      final keep = [for (final id in options.keep) "'$id'"].join(', ');
      expect(
        remote.oursAfter([code, said]),
        remote.python('''
from diet_guard import _cli_prune, _prune_peers
_prune_peers._client_for_run = lambda: _sync_e2e.open_e2e(raw)
said = []
code = _cli_prune.cmd_prune_peers(
    lambda line: said.append(line.replace('${twin.path}', 'DIR')),
    keep=[$keep], backup_dir=${options.dir == null ? 'None' : "'${twin.path}'"},
    apply=${options.apply ? 'True' : 'False'})
out = [code, said]
'''),
      );
    }
    expect(
      File('${folder.path}/dead/food_log.json').readAsStringSync(),
      File('${twin.path}/dead/food_log.json').readAsStringSync(),
    );
  });

  test('a record is a record of the shared package', () {
    final record = _record('x', {'body': (1, _early)});
    expect(Record.fromJson(record).toJson(), record);
  });
}
