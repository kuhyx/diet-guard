// Proof for three phone reports (build 300 / 1.0.204), all
// `sync.failed: RemoteSyncError: both primary and mirror backends failed
// during <op>`:
//   11c1803e  getFileText diet-guard-sync/devices-e2e/<uuid>/body.json (syncBody)
//   c247847f  listDirectory diet-guard-sync/devices-e2e (_syncKuchniaCredential)
//   9b6b9e3a  getFileText .../devices-e2e/desktop/kuchnia.json (same step)
// MirrorStore drops each backend's cause, so a connection lost on both sides
// read as an app bug. Each case runs the real runSync/attemptSync path twice:
// against the bare MirrorStore (reproduces) and the syncBackend() one (gone).

import 'package:crdt_sync/crdt_sync.dart';
import 'package:diet_guard_app/services/kuchnia_credential_service.dart';
import 'package:diet_guard_app/services/sync_device_id.dart';
import 'package:diet_guard_app/services/sync_e2e.dart';
import 'package:diet_guard_app/services/sync_health.dart';
import 'package:diet_guard_app/services/sync_merge_kuchnia.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sync_both_backends_drop_harness.dart';
import 'sync_both_backends_drop_support.dart';

const _peer = '3f9c2a1e-7b4d-4e8a-9c61-2d5f0a8b7e14';
const _bodyPath = '$syncDevicesDir/$_peer/body.json';
const _kuchniaPath = '$syncDevicesDir/desktop/kuchnia.json';
const _unreachable =
    'RemoteSyncError: network error: both backends unreachable during';

void main() {
  final h = DropHarness();
  late BackendRig rig;

  setUp(() async {
    await h.setUp();
    rig = BackendRig(peers: const [_peer, 'desktop']);
  });
  tearDown(h.tearDown);

  group('11c1803e getFileText devices-e2e/<uuid>/body.json (syncBody)', () {
    test('bare 1.0.204: REPRODUCES sync.failed', () async {
      rig.faults.rules.add(FaultRule(_bodyPath));
      final t = await h.tick(rig.bare());
      await h.say('11c1803e bare', t);
      expect(t.attempts, 1, reason: 'not recognised as a drop');
      h.expectReported('getFileText $_bodyPath');
    });

    test('wired: no report, retried once, recorded offline', () async {
      rig.faults.rules.add(FaultRule(_bodyPath));
      final t = await h.tick(rig.wired());
      await h.say('11c1803e wired persistent drop', t);
      await h.expectOffline(t);
      expect(
        t.errors.last,
        contains(
          'primary: FirebaseSyncError: network error reading $_bodyPath: '
          'Software caused connection abort',
        ),
      );
      expect(
        t.errors.last,
        contains('mirror: GitHubSyncError: network error reading $_bodyPath'),
      );
    });

    test('wired: drop clears before the retry -> the tick lands', () async {
      rig.faults.rules.add(FaultRule(_bodyPath, hits: 2));
      final t = await h.tick(rig.wired());
      await h.say('11c1803e wired drop clears', t);
      expect((t.landed, t.attempts), (true, 2));
      expect(h.queue.entries, isEmpty);
      expect((await SyncHealth.read()).failureKind, isNull);
    });

    test(
      'wired: non-network cause on both -> one report, both causes',
      () async {
        rig.faults.rules.add(FaultRule(_bodyPath, fault: Fault.serverError));
        final t = await h.tick(rig.wired());
        await h.say('11c1803e wired HTTP 5xx', t);
        expect((t.landed, t.attempts), (false, 1));
        expect(h.queue.entries.single.kind, 'sync.failed');
        expect(
          h.queue.entries.single.error,
          allOf(
            startsWith(
              '$bareMessage getFileText $_bodyPath — primary: '
              'FirebaseSyncError: reading $_bodyPath failed: HTTP 503',
            ),
            contains('; mirror: GitHubSyncError: GET $_bodyPath failed: 502'),
          ),
        );
      },
    );
  });

  group('c247847f listDirectory devices-e2e (kuchnia step)', () {
    test('bare 1.0.204: REPRODUCES sync.failed', () async {
      // Down from the kuchnia step on: that step now swallows it (1.0.205),
      // so the next listing (syncBody) is what fails the tick.
      rig.faults.rules.add(
        FaultRule(syncDevicesDir, armOnPut: 'food_bank_manual.json'),
      );
      final t = await h.tick(rig.bare());
      await h.say('c247847f bare', t);
      expect(t.attempts, 1, reason: 'not recognised as a drop');
      h.expectReported('listDirectory $syncDevicesDir');
    });

    test('wired: drop only at the kuchnia step -> lands, no report', () async {
      final rule = FaultRule(
        syncDevicesDir,
        hits: 2,
        armOnPut: 'food_bank_manual.json',
      );
      rig.faults.rules.add(rule);
      final t = await h.tick(rig.wired());
      await h.say('c247847f wired kuchnia-step drop', t);
      expect(rule.fired, 2, reason: 'both backends dropped the listing');
      expect((t.landed, t.attempts), (true, 1));
      expect(h.queue.entries, isEmpty);
    });

    test('wired: drop on every step -> retried, offline, no report', () async {
      rig.faults.rules.add(FaultRule(syncDevicesDir));
      final t = await h.tick(rig.wired());
      await h.say('c247847f wired every-step drop', t);
      await h.expectOffline(t);
    });
  });

  group('9b6b9e3a getFileText devices-e2e/desktop/kuchnia.json', () {
    test('bare 1.0.204: REPRODUCES sync.failed', () async {
      // 1.0.204's kuchnia step had no catch; on main it swallows the error
      // (the spy shows it raised), so its unguarded call is replayed here.
      rig.faults.rules.add(FaultRule(_kuchniaPath));
      final spy = ReadSpy(rig.bare());
      final onMain = await h.tick(spy);
      await h.say('9b6b9e3a bare, main runSync', onMain, seen: spy.errors);
      expect(spy.errors, contains('$bareMessage getFileText $_kuchniaPath'));
      final t = await h.tick(
        spy,
        run: () async {
          await syncLog(
            client: await openDietGuardStore(spy),
            deviceId: currentSyncDeviceId,
            pathPrefix: syncDevicesDir,
            localLog: credentialToLog(
              'kuhy',
              'secret',
              KuchniaCredentialService.editedAt,
            ),
            encode: encodeCredentialForPush,
            decode: parseRemoteCredential,
            filename: 'kuchnia.json',
          );
        },
      );
      await h.say('9b6b9e3a bare, 1.0.204 kuchnia step', t);
      expect(t.attempts, 1, reason: 'not recognised as a drop');
      h.expectReported('getFileText $_kuchniaPath');
    });

    test('wired: tick lands, no report, credential unchanged', () async {
      final before = KuchniaCredentialService.editedAt;
      final rule = FaultRule(_kuchniaPath);
      rig.faults.rules.add(rule);
      final spy = ReadSpy(rig.wired());
      final t = await h.tick(spy);
      await h.say('9b6b9e3a wired', t, seen: spy.errors);
      expect(rule.fired, 2, reason: 'both backends dropped the read');
      expect(
        spy.errors.single,
        startsWith(
          '$_unreachable getFileText $_kuchniaPath (primary: '
          'FirebaseSyncError: network error reading',
        ),
      );
      expect((t.landed, t.attempts), (true, 1));
      expect(h.queue.entries, isEmpty);
      expect(
        (
          KuchniaCredentialService.username,
          KuchniaCredentialService.password,
          KuchniaCredentialService.editedAt,
        ),
        ('kuhy', 'secret', before),
      );
    });

    test('wired: primary drops, mirror has no copy -> still a drop', () async {
      // The primary is asked first: one hit is the primary's read only.
      rig.faults.rules.add(FaultRule(_kuchniaPath, hits: 1));
      final spy = ReadSpy(rig.wired());
      final t = await h.tick(spy);
      await h.say('9b6b9e3a wired, mirror absent', t, seen: spy.errors);
      expect(spy.errors.single, startsWith('$_unreachable getFileText'));
      expect(spy.errors.single, endsWith('; mirror: absent)'));
      expect((t.landed, h.queue.entries.length), (true, 0));
    });
  });
}
