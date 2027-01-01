/// Prints the live credentials that `scripts/verify_claude_send.sh` needs, as
/// shell assignments: `DB`, `TOKEN` and `KEY` (the master key, hex). Signs in
/// and unlocks as the worker does; nothing is written.
library;

import 'dart:io';

import 'package:diet_guard_pc/src/claude/meal_server.dart';
import 'package:rtdb_relay_dart/rtdb_relay_pc.dart';

Future<void> main() async {
  final endpoint = await connect('diet_guard');
  final db = endpoint.client(kMealLayout);
  try {
    final key = await unlockRelay(db, await readPassphrase());
    final hex = [
      for (final byte in key.bytes) byte.toRadixString(16).padLeft(2, '0'),
    ].join();
    stdout.writeln(
      'DB=${endpoint.url}\nTOKEN=${await endpoint.idToken()}\nKEY=$hex',
    );
  } finally {
    db.close();
  }
  await stdout.flush();
  exit(0);
}
