/// The program around the commands: the lock program, and errors.
library;

import 'dart:io';

import 'package:diet_guard_pc/src/claude/claude_home.dart';
import 'package:diet_guard_pc/src/cli/lock_window.dart';
import 'package:diet_guard_pc/src/cli/program.dart';
import 'package:gatelock/gatelock.dart';
import 'package:test/test.dart';

import 'twin_homes.dart';

void main() {
  late Directory folder;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('program');
    addTearDown(() => folder.deleteSync(recursive: true));
  });

  File script(String name, String body) {
    final file = File('${folder.path}/$name')
      ..createSync(recursive: true)
      ..writeAsStringSync('#!/bin/bash\n$body\n');
    Process.runSync('chmod', ['+x', file.path]);
    return file;
  }

  LockWindow lock(
    String body, {
    bool hasScreen = true,
    void Function(String)? emit,
  }) => LockWindow(
    script('lock', body).path,
    emit: emit ?? (_) {},
    waitForScreen: () async => hasScreen,
  );

  test('the exit code of the lock says whether there was one', () async {
    expect(await lock('exit 0').show(isDemo: false), isTrue);
    expect(await lock('exit 3').show(isDemo: false), isFalse);
    expect(await lock(r'[ "$*" = --demo ]').show(isDemo: true), isTrue);
    await expectLater(
      lock('exit 7').show(isDemo: false),
      throwsA(isA<ProcessException>()),
    );
  });

  // 2027-01-01: a restart of the display manager was reported as an error of
  // the gate, "ProcessException: the lock broke".
  test('a lock whose X server ended is no error', () async {
    final lines = <String>[];
    final window = lock('exit 4', emit: lines.add);
    expect(await window.show(isDemo: false), isFalse);
    expect(lines.single, contains('the screen went away'));
  });

  test('without a screen no lock starts', () async {
    final lines = <String>[];
    final mark = File('${folder.path}/started');
    final window = lock(
      'touch ${mark.path}',
      hasScreen: false,
      emit: lines.add,
    );
    expect(await window.show(isDemo: false), isFalse);
    expect(lines.single, contains('next timer tick'));
    expect(mark.existsSync(), isFalse);
  });

  test('an unexpected error is reported and ends with 1', () async {
    final spool = '${folder.path}/spool';
    final errors = ErrorReporter(
      app: 'diet-guard-gate',
      repo: 'kuhyx/diet-guard',
      spool: spool,
    );
    expect(await runReporting(errors, () async => 4), 4);
    expect(Directory(spool).existsSync(), isFalse);
    final code = await runReporting(errors, () async => throw StateError('x'));
    expect(code, 1);
    expect(
      File('$spool/diet-guard-gate.jsonl').readAsStringSync(),
      allOf(contains('"kind": "uncaught"'), contains('StateError')),
    );
  });

  test('the whole program answers as one', () async {
    final homes = TwinHomes();
    expect(await dietCli(homes.ours, folder).run(['status']), 0);
    expect(await dietCli(homes.ours, folder).run(['nonsense']), 2);
    // The command itself reads these, after the arguments are split.
    expect(
      await dietCli(homes.ours, folder).run(['plan-week', '--day', '2=1800']),
      2,
    );
  });

  test('claude is found without the PATH of the user', () {
    final home = TwinHomes().ours;
    final skill = Directory(folder.path);
    final claude = File('${home.home}/.local/bin/claude');
    String found() =>
        ClaudeHome(home, skill, environment: {'PATH': folder.path}).program;
    expect(found(), 'claude');
    claude.createSync(recursive: true);
    expect(found(), claude.path);
    final first = script('claude', '');
    expect(found(), first.path);
  });
}
