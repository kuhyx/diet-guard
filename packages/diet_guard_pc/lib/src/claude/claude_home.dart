/// The folder that Claude runs in: the login, the skill and nothing else.
library;

import 'dart:convert';
import 'dart:io';

import 'package:diet_guard_pc/src/diet_home.dart';
import 'package:diet_guard_pc/src/json_file.dart';
import 'package:python_compat/python_compat.dart';

/// Makes a Claude config folder without the settings, hooks and memory of the
/// user.
class ClaudeHome {
  /// The folder under the cache of [home]; [skill] is the skill's folder.
  const new(this.home, this.skill, {this.environment});

  /// The home folder with the login of the user.
  final DietHome home;

  /// Where `SKILL.md` is.
  final Directory skill;

  /// The environment to start from, without which the own one counts.
  final Map<String, String>? environment;

  static const _refreshLimit = Duration(seconds: 40);

  // A login that ends within this time is made new first.
  static const _margin = Duration(minutes: 5);

  /// The config folder.
  Directory get folder =>
      Directory('${home.home}/.cache/diet_guard/claude-sandbox');

  File get _hostLogin => File('${home.home}/.claude/.credentials.json');

  /// The environment of a `claude` that is not part of a running one.
  Map<String, String> get cleanEnvironment => {
    for (final MapEntry(:key, :value)
        in (environment ?? Platform.environment).entries)
      if (key != 'CLAUDECODE') key: value,
  };

  /// The `claude` program. A service of systemd has a PATH without the
  /// programs of the user, so their folder is looked at last.
  String get program {
    final folders = [
      ...?cleanEnvironment['PATH']?.split(':'),
      '${home.home}/.local/bin',
    ];
    for (final folder in folders) {
      if (folder.isNotEmpty && File('$folder/claude').existsSync()) {
        return '$folder/claude';
      }
    }
    return 'claude';
  }

  /// The rules for the model: the skill without its header.
  String skillText() {
    final text = File('${skill.path}/SKILL.md').readAsStringSync();
    const end = '\n---\n';
    if (!text.startsWith('---\n')) return pythonStrip(text);
    final at = text.indexOf(end, 4);
    return at < 0 ? '' : pythonStrip(text.substring(at + end.length));
  }

  /// Copies the login of the user without its refresh token, so that this
  /// copy can never use it up. Gives the time at which the login ends.
  DateTime? _copyLogin() {
    final Map<String, Object?> login;
    try {
      final raw = jsonDecode(_hostLogin.readAsStringSync());
      login = {
        ...(raw as Map<String, Object?>)['claudeAiOauth']!
            as Map<String, Object?>,
      }..remove('refreshToken');
    } on Object catch (error) {
      home.warn('no host Claude login to copy: ${error.runtimeType}');
      return null;
    }
    writeSecret(
      File('${folder.path}/.credentials.json'),
      jsonEncode({'claudeAiOauth': login}),
    );
    final end = login['expiresAt'];
    return end is num ? .fromMillisecondsSinceEpoch(end.toInt()) : null;
  }

  /// Starts the `claude` of the user once, which makes its own login new.
  Future<void> _refreshHostLogin() async {
    final work = Directory('${folder.path}/refresh')
      ..createSync(recursive: true);
    try {
      final process = await Process.start(
        program,
        const [
          '-p',
          'Reply with OK.',
          '--tools=',
          '--setting-sources=',
          '--strict-mcp-config',
          '--max-turns=1',
          '--no-session-persistence',
        ],
        workingDirectory: work.path,
        environment: cleanEnvironment,
        includeParentEnvironment: false,
      );
      final drained = [
        process.stdout.drain<void>(),
        process.stderr.drain<void>(),
      ];
      await process.stdin.close();
      final code = await process.exitCode.timeout(
        _refreshLimit,
        onTimeout: () {
          process.kill(ProcessSignal.sigkill);
          return -1;
        },
      );
      await Future.wait(drained);
      if (code != 0) home.warn('could not refresh the Claude login: $code');
    } on ProcessException catch (error) {
      home.warn('could not refresh the Claude login: ${error.message}');
    }
  }

  /// Makes the folder ready; null when there is no login to copy.
  Future<Directory?> prepare() async {
    final end = _copyLogin();
    if (end == null) return null;
    if (end.difference(home.now()) <= _margin) {
      await _refreshHostLogin();
      _copyLogin();
    }
    final name = skill.uri.pathSegments.lastWhere((part) => part.isNotEmpty);
    final copy = File('${folder.path}/skills/$name/SKILL.md')
      ..createSync(recursive: true);
    File('${skill.path}/SKILL.md').copySync(copy.path);
    Directory('${folder.path}/work').createSync();
    return folder;
  }
}
