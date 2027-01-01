/// The worker at a database on a local port, and the `claude` program.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart' show E2eCipher;
import 'package:diet_guard_pc/src/claude/claude_home.dart';
import 'package:diet_guard_pc/src/claude/claude_model.dart';
import 'package:diet_guard_pc/src/claude/estimate.dart';
import 'package:diet_guard_pc/src/claude/estimator.dart';
import 'package:diet_guard_pc/src/claude/meal_handler.dart';
import 'package:diet_guard_pc/src/claude/meal_server.dart';
import 'package:diet_guard_pc/src/claude/turns.dart';
import 'package:diet_guard_pc/src/food_log.dart';
import 'package:diet_guard_pc/src/gate_check.dart';
import 'package:rtdb_relay_dart/rtdb_relay_pc.dart';
import 'package:rtdb_relay_dart/rtdb_relay_testing.dart';
import 'package:test/test.dart';

import 'python_twin.dart';
import 'twin_homes.dart';

const _rid = '01JD5Z8K3M7Q2W9XH4TBN6VR0E';
const _old = '01JD5Z8K3M7Q2W9XH4TBN6VR0F';
const _second = '01JD5Z8K3M7Q2W9XH4TBN6VR0G';
final String _requests = '${kMealLayout.root}/requests';
final int _nowMs = (kTwinNow * 1000).round();

const Map<String, Object?> _answer = {
  'desc': 'Jajka',
  'grams': 190,
  'kcal': 410,
  'protein_g': 17,
  'carbs_g': 22,
  'fat_g': 26,
};

ClaudeModel _modelOf(TwinHomes homes, String script, {bool login = true}) {
  final home = homes.ours.home;
  final end = _nowMs + 3600000;
  if (login) {
    File('$home/.claude/.credentials.json')
      ..createSync(recursive: true)
      ..writeAsStringSync(
        '{"claudeAiOauth":{"accessToken":"a","refreshToken":"r",'
        '"expiresAt":$end}}',
      );
  }
  final program = File('$home/claude')
    ..createSync(recursive: true)
    ..writeAsStringSync('#!/bin/bash\n$script\n');
  Process.runSync('chmod', ['+x', program.path]);
  return ClaudeModel(
    ClaudeHome(homes.ours, Directory('${repoRoot.path}/skills/diet-food')),
    program: program.path,
  );
}

Future<Object?> _ask(ClaudeModel model) => model.ask(
  'the rules',
  [
    {'type': 'text', 'text': 'Meal as typed: żurek'},
  ],
  kEstimateSchema,
  limit: const Duration(seconds: 2),
);

Matcher _fails(String message) => throwsA(
  isA<ModelError>().having((e) => e.message, 'message', contains(message)),
);

void main() {
  test('a request waits for a fresh log, is answered and cleaned up', () async {
    final homes = TwinHomes();
    final fake = await LiveRtdb.start();
    addTearDown(fake.close);
    fake.serverTime = _nowMs;
    final sealer = RelaySealer(
      E2eCipher(List.generate(32, (i) => i)),
      layout: kMealLayout,
    );
    final phone = fake.client(kMealLayout, sealer: sealer);
    final db = fake.client(kMealLayout, sealer: sealer);
    addTearDown(phone.close);
    addTearDown(db.close);
    var isOnline = false;
    var published = 0;
    final lines = <String>[];
    final server = MealServer(
      db,
      'claude-desk',
      MealHandler(
        GateCheck(
          homes.ours,
          holdCovers: (_) => false,
          isDayOff: (_) async => false,
        ),
        (text, _) async => text == 'bad'
            ? throw const EstimateError(EstimateError.timeout, 'slow')
            : Estimate.from(_answer),
        Turns(),
        log: (level, message) => lines.add('$level $message'),
      ),
      pull: () async => isOnline ? null : 'offline',
      publish: () async {
        published++;
        return null;
      },
      retryAfter: const Duration(milliseconds: 50),
    );
    fake.write('$_requests/$_old', {
      'claim': {'by': 'x'},
      'result': {'at': _nowMs - 25 * 3600000, '_e2e': 'AQ=='},
    });
    Future<void> send(String rid, String text) =>
        phone.put('$_requests/$rid/req', {
          'kind': 'meal',
          'created': kServerTime,
          'body': {'text': text, 'client_slot_min': 720, 'mode': 'normal'},
        });
    await send(_rid, 'jajka');
    final done = server.run();
    await eventually(() => lines.any((line) => line.contains('offline')));
    expect(fake.at('$_requests/$_rid/result'), isNull);
    isOnline = true;
    await eventually(() => published == 1);
    expect(fake.at('$_requests/$_rid/req'), isNull);
    expect(fake.at('$_requests/$_old'), isNull);
    final result = (await phone.get('$_requests/$_rid/result'))! as Map;
    expect(result, containsPair('status', 'logged'));
    expect(result, containsPair('id', _rid));
    expect(result, containsPair('kcal', 410));
    expect(FoodLog(homes.ours).load().values.single.single['source'], 'claude');

    await send(_second, 'bad');
    await eventually(() => published == 2);
    final failure = (await phone.get('$_requests/$_second/result'))! as Map;
    expect(failure, containsPair('status', 'error'));
    expect(failure, containsPair('error_code', 'estimate_timeout'));
    expect(failure, containsPair('retry', true));
    await server.stop();
    await done;
  });

  test('claude gets the question and a login it cannot renew', () async {
    final homes = TwinHomes();
    final model = _modelOf(homes, r'''
cat > "$CLAUDE_CONFIG_DIR/question"
printf '%s\n' "$@" > "$CLAUDE_CONFIG_DIR/flags"
pwd > "$CLAUDE_CONFIG_DIR/folder"
echo '{"type":"system"}'
echo '{"type":"result","is_error":false,"structured_output":{"desc":"x"}}'
''');
    expect(await _ask(model), {'desc': 'x'});
    final folder = model.home.folder.path;
    String read(String name) => File('$folder/$name').readAsStringSync();
    expect(read('question'), contains('żurek'));
    expect(read('flags'), contains('--system-prompt=the rules\n--tools=\n'));
    expect(read('folder').trim(), endsWith('/claude-sandbox/work'));
    expect(read('.credentials.json'), isNot(contains('refreshToken')));
    expect(read('skills/diet-food/SKILL.md'), contains('diet-food'));
    expect(
      File('$folder/.credentials.json').statSync().modeString(),
      'rw-------',
    );
  });

  test('each failure of claude has its reason', () async {
    Future<void> check(String script, String reason) =>
        expectLater(_ask(_modelOf(TwinHomes(), script)), _fails(reason));
    await check('exit 3', 'claude ended with 3');
    await check('echo "no login" >&2; exit 1', 'no login');
    await check('echo nonsense', 'FormatException');
    await check(
      '''echo '{"type":"result","is_error":true,"subtype":"s","result":"out"}' ''',
      's null out',
    );
    await check(
      '''echo '{"type":"result","is_error":false}' ''',
      'no structured object',
    );
    await expectLater(
      _ask(_modelOf(TwinHomes(), 'exec sleep 60')),
      throwsA(isA<ModelError>().having((e) => e.isTimeout, 'timeout', isTrue)),
    );
    await expectLater(
      _ask(_modelOf(TwinHomes(), 'exit 0', login: false)),
      _fails('no Claude login'),
    );
  });

  test('a big photo reaches claude', () async {
    final homes = TwinHomes();
    final model = _modelOf(homes, r'''
size=$(wc -c)
echo "{\"type\":\"result\",\"is_error\":false,\"structured_output\":{\"n\":$size}}"
''');
    final answer = await model.ask(
      'r',
      [
        {'type': 'text', 'text': base64.encode(List.filled(450000, 7))},
      ],
      const {},
      limit: const Duration(seconds: 5),
    );
    expect((answer! as Map)['n'], greaterThan(600000));
  });
}
