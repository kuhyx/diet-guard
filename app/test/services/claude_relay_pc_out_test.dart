/// Which failures prove that the PC will never run a meal: only those may
/// hand it to the phone.
library;

import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:diet_guard_app/services/claude_relay_client.dart';
import 'package:diet_guard_app/services/claude_relay_firebase.dart';
import 'package:diet_guard_app/services/claude_relay_rtdb.dart';
import 'package:diet_guard_app/services/relay_http_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'claude_relay_test_support.dart';

const _rid = '01JD3Z0000000000000000000A';

/// A PUT that fails as [error], after storing the request when [stored].
class _FailingPut extends MemoryNodes {
  _FailingPut(this.error, {this.stored = false, this.claimed = false});

  final RelayTransportError error;
  final bool stored;
  final bool claimed;

  @override
  Future<void> put(String path, Object value) async {
    if (stored) data[path] = value;
    if (claimed)
      data['${path.substring(0, path.length - 4)}/claim'] = {'by': 'pc'};
    throw error;
  }
}

Future<ClaudeRelayFailed> _send(MemoryNodes nodes) async {
  final cipher = E2eCipher(List.filled(32, 3), acceptPlaintext: false);
  final relay = RtdbClaudeRelay(
    openNodes: () async => nodes,
    openCipher: () async => cipher,
    deviceId: () => 'phone-1',
  );
  final events = await relay
      .send(
        const ClaudeRelayRequest(requestId: _rid, slotMinute: 720, text: 'x'),
      )
      .toList();
  return events.single as ClaudeRelayFailed;
}

void main() {
  test('only a call that never connected was never sent', () {
    for (final message in [
      'Failed host lookup: db.example',
      'Connection failed',
      'Connection refused',
      'HTTP connection timed out after 0:00:08',
    ]) {
      expect(neverConnected(SocketException(message)), isTrue, reason: message);
    }
    expect(neverConnected(const SocketException('Read failed')), isFalse);
    expect(neverConnected(http.ClientException('Connection failed')), isFalse);
  });

  Future<RelayTransportError> thrown(
    Future<String> Function() token,
    Object? failure,
  ) async {
    final nodes = RtdbNodes(
      databaseUrl: 'https://db.example/',
      idToken: token,
      client: MockClient((_) async => throw failure!),
    );
    try {
      await nodes.put('r/requests/X/req', {'a': 1});
    } on RelayTransportError catch (error) {
      return error;
    }
    fail('the put went through');
  }

  test('no ID token, or no connection, is never sent', () async {
    final noToken = await thrown(() async => throw Exception('offline'), null);
    expect(noToken.neverSent, isTrue);
    final lost = await thrown(
      () async => 'TOKEN',
      http.ClientException('connection closed'),
    );
    expect(lost.neverSent, isFalse);
  });

  test('the PC is out when nothing was stored or it was taken back', () async {
    final never = _FailingPut(
      const RelayTransportError('no', neverSent: true),
      claimed: true,
    );
    expect((await _send(never)).pcOut, isTrue);
    final withdrawn = _FailingPut(const RelayTransportError('x'), stored: true);
    expect((await _send(withdrawn)).pcOut, isTrue);
    expect(withdrawn.data, isEmpty);
    final running = _FailingPut(
      const RelayTransportError('x'),
      stored: true,
      claimed: true,
    );
    expect((await _send(running)).pcOut, isFalse);
  });
}
