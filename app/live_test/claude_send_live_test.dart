/// Live check for `perf.slow: slow wait: claude.estimate` (578a7554): the real
/// [RtdbClaudeRelay] against the live RTDB, timed from the tap to the end of
/// the spinner ([ClaudeRelaySent]).
///
/// Not part of `flutter test` (it lives outside `test/`). Run it through
/// `scripts/verify_claude_send.sh`, which signs in as the PC worker does and
/// passes `DG_LIVE_DB`, `DG_LIVE_TOKEN` and `DG_LIVE_KEY` (hex master key).
///
/// The request ids are not ULIDs, so `rtdb_relay` never serves them: no
/// Claude run, no meal logged. Every node written is deleted at the end.
library;

import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:diet_guard_app/services/claude_relay_client.dart';
import 'package:diet_guard_app/services/claude_relay_firebase.dart';
import 'package:diet_guard_app/services/claude_relay_rtdb.dart';
import 'package:diet_guard_app/services/claude_relay_wire.dart';
import 'package:flutter_test/flutter_test.dart';

/// The spinner must be gone within this.
const _budget = Duration(seconds: 1);

List<int> _hex(String text) => [
  for (var i = 0; i < text.length; i += 2)
    int.parse(text.substring(i, i + 2), radix: 16),
];

/// A JPEG-headed blob the size of a real 1024 px meal photo.
Uint8List _photo() {
  final rng = Random(7);
  final bytes = Uint8List(180 * 1024);
  for (var i = 0; i < bytes.length; i++) {
    bytes[i] = rng.nextInt(256);
  }
  bytes
    ..[0] = 0xFF
    ..[1] = 0xD8;
  return bytes;
}

void main() {
  final env = Platform.environment;
  final db = env['DG_LIVE_DB'];
  final token = env['DG_LIVE_TOKEN'];
  final keyHex = env['DG_LIVE_KEY'];
  if (db == null || token == null || keyHex == null) {
    test('live credentials', () {
      fail('run through scripts/verify_claude_send.sh');
    });
    return;
  }

  final nodes = RtdbNodes(databaseUrl: db, idToken: () async => token);
  final written = <String>[];
  var opens = 0;

  // What the phone's open does on the network: read the E2E header, then
  // build the cipher from the (keystore-cached) key.
  Future<E2eCipher> openCipher() async {
    opens++;
    final header = await nodes.get('diet-guard-sync/e2e');
    if (header == null) throw StateError('no e2e header');
    final key = await E2eKey.fromBytes(_hex(keyHex));
    return key.cipher(acceptPlaintext: false);
  }

  RtdbClaudeRelay relay() => RtdbClaudeRelay(
    openNodes: () async => nodes,
    openCipher: openCipher,
    deviceId: () => 'live-check',
  );

  /// Seconds from the tap to the spinner ending, and the event that ended it.
  Future<(double, ClaudeRelayEvent)> timedSend(
    RtdbClaudeRelay relay, {
    Uint8List? photo,
  }) async {
    final rid = 'livecheck-${DateTime.now().microsecondsSinceEpoch}';
    written.add(requestNode(rid));
    final request = ClaudeRelayRequest(
      requestId: rid,
      slotMinute: 720,
      text: 'live check, not a meal',
      photoJpeg: photo,
    );
    final watch = Stopwatch()..start();
    final first = await relay.send(request).first;
    watch.stop();
    return (watch.elapsedMicroseconds / 1e6, first);
  }

  tearDownAll(() async {
    for (final node in written) {
      await nodes.delete(node);
    }
    for (final node in written) {
      expect(await nodes.keys(node), isEmpty, reason: '$node left behind');
    }
  });

  test('tap to stored: under a second, warmed or not', () async {
    final results = <String, double>{};

    // A cold relay: no warm-up, the open is paid inside the tap.
    final cold = relay();
    final (coldS, coldEvent) = await timedSend(cold);
    expect(coldEvent, isA<ClaudeRelaySent>());
    results['cold text'] = coldS;

    // The screen warms the relay while the user types.
    final warm = relay();
    final warmup = Stopwatch()..start();
    await warm.warmUp();
    results['warm-up (while typing)'] = warmup.elapsedMicroseconds / 1e6;
    final before = opens;
    for (var i = 1; i <= 3; i++) {
      final (s, event) = await timedSend(warm);
      expect(event, isA<ClaudeRelaySent>());
      results['warm text #$i'] = s;
    }
    final (photoS, photoEvent) = await timedSend(warm, photo: _photo());
    expect(photoEvent, isA<ClaudeRelaySent>());
    results['warm text+photo 180 KB'] = photoS;
    expect(opens, before, reason: 'a warmed send must not reopen the key');

    for (final MapEntry(:key, :value) in results.entries) {
      // The script greps these lines: printing is the report.
      // ignore: avoid_print
      print('claude.estimate live: $key ${value.toStringAsFixed(3)} s');
    }
    final spinners = results.entries
        .where((e) => !e.key.startsWith('warm-up'))
        .map((e) => e.value);
    final longest = spinners.reduce(max);
    // The longest one is the number the ticket asks for.
    // ignore: avoid_print
    print(
      'claude.estimate live: longest spinner ${longest.toStringAsFixed(3)} s',
    );
    expect(longest, lessThan(_budget.inMicroseconds / 1e6));
  }, timeout: const Timeout(Duration(minutes: 2)));
}
