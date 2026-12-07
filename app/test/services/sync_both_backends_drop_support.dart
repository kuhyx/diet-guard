// Fixtures for sync_both_backends_drop_test.dart: the REAL crdt_sync clients
// (FirebaseRestClient as primary, GitHubClient as mirror) over in-memory
// HTTP fakes, with faults injected at the HTTP layer. A drop is an
// `http.ClientException`, exactly what a reset socket raises, so the error
// text is whatever the real clients word it as -- nothing is copied here.

import 'dart:convert';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:diet_guard_app/services/sync_backend_causes.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'sync_service_test_support.dart';

/// What a faulted read gets instead of an answer.
enum Fault {
  /// The connection is cut, as on the phone ("Software caused connection
  /// abort" from Firebase, a half-read response from GitHub).
  drop,

  /// The server answers with a 5xx: a real fault, not being offline.
  serverError,
}

/// One read (a GET of [path], on either backend) that fails with [fault].
class FaultRule {
  FaultRule(this.path, {this.fault = Fault.drop, this.hits, this.armOnPut});

  /// The logical path read: a directory for a listing, a file otherwise.
  final String path;
  final Fault fault;

  /// Failures left across both backends; null means for good.
  int? hits;

  /// When set, the rule only starts once a PUT ends with this suffix, so a
  /// fault can target one step of the tick (e.g. the one after the curated
  /// food bank push, which is the kuchnia step).
  String? armOnPut;

  /// How many requests this rule actually failed.
  int fired = 0;

  bool get _live => armOnPut == null && (hits ?? 1) > 0;

  bool _take(String method, String logicalPath) {
    if (method != 'GET' || logicalPath != path || !_live) return false;
    fired++;
    if (hits != null) hits = hits! - 1;
    return true;
  }
}

/// The faults currently injected into both backends.
class Faults {
  final List<FaultRule> rules = [];

  void _sawPut(String logicalPath) {
    for (final rule in rules) {
      final arm = rule.armOnPut;
      if (arm != null && logicalPath.endsWith(arm)) rule.armOnPut = null;
    }
  }

  FaultRule? _match(String method, String logicalPath) {
    if (method == 'PUT') _sawPut(logicalPath);
    for (final rule in rules) {
      if (rule._take(method, logicalPath)) return rule;
    }
    return null;
  }
}

/// A minimal Realtime Database over REST: a flat `path -> value` map.
class FakeRtdb {
  final Map<String, Object?> db = {};

  Future<http.Response> handle(http.Request req) async {
    final path = _logicalPath(req.url);
    final shallow = req.url.queryParameters['shallow'] == 'true';
    switch (req.method) {
      case 'PUT':
        db[path] = jsonDecode(req.body);
        return http.Response('null', 200);
      case 'DELETE':
        db.remove(path);
        return http.Response('null', 200);
    }
    if (db.containsKey(path)) return http.Response(jsonEncode(db[path]), 200);
    final children = <String, Object?>{};
    for (final MapEntry(:key, :value) in db.entries) {
      if (path.isNotEmpty && !key.startsWith('$path/')) continue;
      final rest = path.isEmpty ? key : key.substring(path.length + 1);
      final head = rest.split('/').first;
      children[encodeKey(head)] = shallow || rest.contains('/') ? true : value;
    }
    return http.Response(children.isEmpty ? 'null' : jsonEncode(children), 200);
  }
}

String _logicalPath(Uri url) {
  var path = url.path.replaceFirst(RegExp('^/'), '');
  path = path.replaceFirst(RegExp(r'\.json$'), '');
  return path.split('/').map(decodeKey).join('/');
}

class _Token extends FirebaseTokenProvider {
  _Token() : super(apiKey: 'k', store: InMemoryCredentialStore());

  @override
  Future<String> idToken() async => 'fake-token';
}

/// Both backends of one device, sharing [faults].
class BackendRig {
  BackendRig({List<String> peers = const []})
    : github = FakeGitHub(deviceDirs: peers);

  final Faults faults = Faults();
  final FakeRtdb rtdb = FakeRtdb();
  final FakeGitHub github;

  RemoteStore get _primary => FirebaseRestClient(
    databaseUrl: 'https://rtdb.example',
    auth: _Token(),
    httpClient: MockClient((req) async {
      final rule = faults._match(req.method, _logicalPath(req.url));
      if (rule?.fault == Fault.drop) {
        throw http.ClientException('Software caused connection abort', req.url);
      }
      if (rule != null) return http.Response('{"error":"unavailable"}', 503);
      return await rtdb.handle(req);
    }),
  );

  RemoteStore get _mirror => GitHubClient(
    owner: 'o',
    repo: 'r',
    token: 't',
    httpClient: MockClient((req) async {
      final path = req.url.path.replaceFirst('/repos/o/r/contents/', '');
      final rule = faults._match(req.method, path);
      if (rule?.fault == Fault.drop) {
        throw http.ClientException(
          'Connection closed before full header was received',
          req.url,
        );
      }
      if (rule != null) return http.Response('', 502);
      return await github.handle(req);
    }),
  );

  /// What 1.0.204 synced against: crdt_sync's [MirrorStore], unwrapped.
  RemoteStore bare() => MirrorStore(primary: _primary, mirror: _mirror);

  /// What `syncBackend()` returns now.
  RemoteStore wired() => mirrorWithCauses(primary: _primary, mirror: _mirror);
}

/// Passes everything through, remembering every read error it saw.
///
/// For steps the tick swallows (the kuchnia credential), so a test can still
/// see the error the step raised.
class ReadSpy implements RemoteStore, BulkMapReader {
  ReadSpy(this._inner);

  final RemoteStore _inner;
  final List<String> errors = [];

  Future<T> _watch<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on RemoteSyncError catch (error) {
      errors.add('$error');
      rethrow;
    }
  }

  @override
  Future<List<String>> listDirectory(String path) =>
      _watch(() => _inner.listDirectory(path));

  @override
  Future<String?> getFileText(String path) =>
      _watch(() => _inner.getFileText(path));

  @override
  Future<Map<String, String>> getStringMap(String path) => _watch(
    () async => switch (_inner) {
      final BulkMapReader reader => await reader.getStringMap(path),
      _ => const <String, String>{},
    },
  );

  @override
  Future<void> putFileText(
    String path,
    String text, {
    required String message,
  }) => _inner.putFileText(path, text, message: message);

  @override
  Future<void> deleteFile(String path, {String message = ''}) =>
      _inner.deleteFile(path, message: message);

  @override
  Future<bool> canAccessRemote() => _inner.canAccessRemote();

  @override
  void close() => _inner.close();
}
