import 'dart:io';

import 'package:diet_guard_pc/src/cli/program.dart';
import 'package:diet_guard_pc/src/diet_home.dart';

/// The command line of diet_guard: `diet_guard status`, `ate`, `gate`, ...
Future<void> main(List<String> arguments) async {
  final folder = File(Platform.resolvedExecutable).parent;
  final code = await runReporting(
    dietErrors(),
    () => dietCli(DietHome.ofUser(), folder).run(arguments),
  );
  await stdout.flush();
  await stderr.flush();
  exit(code);
}
