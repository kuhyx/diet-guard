/// One question to Claude, with an answer that follows a JSON schema.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:diet_guard_pc/src/claude/claude_home.dart';

/// Claude did not answer: the login, the program, the service or the time.
class ModelError implements Exception {
  /// Creates it with the reason.
  const new(this.message, {this.isTimeout = false});

  /// For the log.
  final String message;

  /// Whether the time was over.
  final bool isTimeout;
}

/// Runs the `claude` program of the user's own plan, without tools, settings,
/// servers or a saved session.
class ClaudeModel {
  /// Runs [program] in the folder of [home]; without one, the installed one.
  const new(this.home, {this.program});

  /// The model that answers.
  static const String model = 'claude-sonnet-5-5';

  /// The config folder.
  final ClaudeHome home;

  /// The program to start.
  final String? program;

  /// The words on the command line.
  static List<String> argumentsFor(
    String system,
    Map<String, Object?> schema,
  ) => [
    '-p',
    '--output-format',
    'stream-json',
    '--verbose',
    '--system-prompt=$system',
    '--tools=',
    '--model=$model',
    '--strict-mcp-config',
    '--setting-sources=',
    '--disable-slash-commands',
    '--no-session-persistence',
    '--effort=low',
    '--json-schema=${jsonEncode(schema)}',
    '--input-format',
    'stream-json',
  ];

  /// The answer to [content] under the rules of [system]; throws [ModelError]
  /// also after [limit].
  Future<Object?> ask(
    String system,
    List<Map<String, Object?>> content,
    Map<String, Object?> schema, {
    required Duration limit,
  }) async {
    Process? running;
    try {
      return await _ask(
        system,
        content,
        schema,
        (process) => running = process,
      ).timeout(limit);
    } on TimeoutException {
      running?.kill(ProcessSignal.sigkill);
      throw ModelError(
        'model call exceeded ${limit.inSeconds} s',
        isTimeout: true,
      );
    } on ModelError {
      rethrow;
    } on Exception catch (error) {
      throw ModelError('${error.runtimeType}');
    }
  }

  Future<Object?> _ask(
    String system,
    List<Map<String, Object?>> content,
    Map<String, Object?> schema,
    void Function(Process) started,
  ) async {
    final folder = await home.prepare();
    if (folder == null) {
      throw const ModelError('no Claude login to copy into the sandbox');
    }
    final process = await Process.start(
      program ?? home.program,
      argumentsFor(system, schema),
      workingDirectory: '${folder.path}/work',
      environment: {
        ...home.cleanEnvironment,
        'CLAUDE_CONFIG_DIR': folder.path,
        'CLAUDE_CODE_DISABLE_AUTO_MEMORY': '1',
        'DISABLE_TELEMETRY': '1',
        'DISABLE_AUTOUPDATER': '1',
      },
      includeParentEnvironment: false,
    );
    started(process);
    final complaints = process.stderr.transform(utf8.decoder).join();
    process.stdin.writeln(
      jsonEncode({
        'type': 'user',
        'message': {'role': 'user', 'content': content},
        'parent_tool_use_id': null,
      }),
    );
    // A program that ends early breaks the pipe; its exit code says more.
    unawaited(process.stdin.close().catchError((_) {}));
    unawaited(process.stdin.done.catchError((_) {}));
    Map<String, Object?>? result;
    await for (final line
        in process.stdout
            .transform(utf8.decoder)
            .transform(const LineSplitter())) {
      if (jsonDecode(line)
          case {'type': 'result'} && final Map<String, Object?> end) {
        result = end;
      }
    }
    final code = await process.exitCode;
    if (result == null) {
      throw ModelError('claude ended with $code: ${_short(await complaints)}');
    }
    if (result['is_error'] == true) {
      throw ModelError(
        '${result['subtype']} ${result['errors']} ${result['result']}',
      );
    }
    final answer = result['structured_output'];
    if (answer is! Map) {
      throw const ModelError('model returned no structured object');
    }
    return answer;
  }

  static String _short(String text) {
    final line = text.trim().split('\n').last;
    return line.length > 200 ? line.substring(0, 200) : line;
  }
}
