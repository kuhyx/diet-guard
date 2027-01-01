/// The body commands against Python: the same words, exit codes and files.
library;

import 'package:diet_guard_pc/src/cli/body_commands.dart';
import 'package:diet_guard_pc/src/cli/command_line.dart';
import 'package:python_compat/arguments.dart';
import 'package:python_compat/python_compat.dart';
import 'package:test/test.dart';

import 'twin_homes.dart';

const List<List<String>> _calls = [
  ['profile'],
  ['profile', '--birth', '2000-05-22', '--height', '169', '--sex', 'm'],
  ['weight', '78.44', '--date', '2026-12-30'],
  ['weight', '78.1'],
  ['weight', '500'],
  ['weight'],
  ['weight', '--delete', '--date', '20261230'],
  ['weight', '--date', 'soon'],
  ['bodyfat', '20.25'],
  ['bodyfat', '2'],
  ['bodyfat'],
  ['body', '--target-kg', '70', '--save', '--auto', '--floor=1800'],
  ['body', '--target-kg', '7'],
  ['body', '--target-kg', '0', '--no-auto', '--at', '75.55'],
  ['body', '--direction', 'up'],
  ['body', '--dir', 'gain', '--amount', '-1'],
  ['plan-week', '--day', 'mon=2500', '--day', 'Friday=1000'],
  ['plan-week', '--target', '1900', '--day', 'x=1'],
  ['profile'],
];

void main() {
  test('every command says and writes the same', () async {
    final homes = TwinHomes()
      ..seed('.budget', {'v': 2, 'b': 2000, 't': '2026-12-01T08:00:00+01:00'});
    final theirs = homes.python('''
import contextlib, io
from diet_guard import _cli, _cli_body
_cli_body.publish_after_log = lambda: 'no net'
_cli._errors.install = lambda: None
out = []
for call in ${pythonStrOf(_calls)}:
    said = io.StringIO()
    with contextlib.redirect_stdout(said), contextlib.redirect_stderr(said):
        try:
            code = _cli.main(call)
        except SystemExit as stop:
            code = stop.code
    text = said.getvalue()
    out.append([code, text.split('error: ')[-1] if code == 2 else text])
print(json.dumps(out))
''');
    final ours = <Object?>[];
    for (final [command, ...rest] in _calls) {
      final said = StringBuffer();
      final commands = BodyCommands(
        homes.ours,
        emit: said.writeln,
        publish: () async => 'no net',
      );
      final run = {
        'body': commands.body,
        'bodyfat': commands.bodyFat,
        'weight': commands.weight,
        'profile': commands.profile,
        'plan-week': commands.planWeekDays,
      }[command]!;
      int code;
      try {
        code = await run(readArguments(command, rest));
      } on UsageError catch (error) {
        code = 2;
        said.writeln(error.message);
      }
      ours.add([code, '$said']);
    }
    expect(ours, theirs);
    homes
      ..expectSame('body.json')
      ..expectSame('.budget');
  });
}
