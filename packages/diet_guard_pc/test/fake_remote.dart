/// A shared store in memory, for Dart and for Python.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crdt_sync/crdt_sync.dart';
import 'package:diet_guard_pc/src/diet_home.dart';
import 'package:diet_guard_pc/src/sync/diet_sync.dart';

import 'twin_homes.dart';

/// Files by path, and the paths in the order of writing.
class MemoryStore implements RemoteStore, BulkMapReader {
  /// Creates it with [files].
  new(Map<String, String> files) : files = {...files};

  /// The files by path.
  final Map<String, String> files;

  /// The written paths.
  final List<String> puts = [];

  /// Whether every request fails.
  bool isDown = false;

  void _check() {
    if (isDown) throw RemoteSyncError('store is down');
  }

  Map<String, String> _under(String path) => {
    for (final MapEntry(:key, :value) in files.entries)
      if (key.startsWith('$path/')) key.substring(path.length + 1): value,
  };

  @override
  Future<List<String>> listDirectory(String path) async {
    _check();
    return {for (final name in _under(path).keys) name.split('/').first}
        .toList();
  }

  @override
  Future<String?> getFileText(String path) async {
    _check();
    return files[path];
  }

  @override
  Future<void> putFileText(
    String path,
    String text, {
    required String message,
  }) async {
    _check();
    puts.add(path);
    files[path] = text;
  }

  @override
  Future<void> deleteFile(String path, {String message = ''}) async {
    _check();
    files.remove(path);
  }

  @override
  Future<Map<String, String>> getStringMap(String path) async {
    _check();
    return {
      for (final MapEntry(:key, :value) in _under(path).entries)
        if (!key.contains('/')) key: value,
    };
  }

  @override
  Future<bool> canAccessRemote() async => !isDown;

  @override
  void close() {}
}

/// The Python side of the store: `primary` decides, `mirror` is the copy.
const String kPythonRemote = '''
from crdt_sync import Argon2Params, EncryptingStore, MirrorSyncClient
from diet_guard import _activity_sources
from diet_guard import _sync, _sync_client, _sync_e2e, _sync_refresh
_activity_sources.screen_locker_log_file = lambda: None
_sync_e2e.ARGON2_PARAMS = Argon2Params(8, 1, 1)
class Mem:
    def __init__(self, files):
        self.files, self.puts = dict(files), []
    def _under(self, path):
        return {k[len(path) + 1:]: v for k, v in self.files.items()
                if k.startswith(path + '/')}
    def list_directory(self, path):
        return list(dict.fromkeys(k.split('/')[0] for k in self._under(path)))
    def get_file_text(self, path):
        return self.files.get(path)
    def put_file_text(self, path, text, *, message):
        self.puts.append(path)
        self.files[path] = text
    def delete_file(self, path, message=''):
        self.files.pop(path, None)
    def get_string_map(self, path):
        return {k: v for k, v in self._under(path).items() if '/' not in k}
with open(os.path.expanduser('~/remote.json')) as f:
    primary, mirror = map(Mem, json.load(f))
raw = MirrorSyncClient(primary=primary, mirror=mirror)
_sync_client._raw_client_for_run = lambda: raw
def opened(mem):
    store = _sync_e2e.open_e2e(raw)
    seal = EncryptingStore(mem, store.key, store.layout)
    return {p: seal.get_file_text(p) for p in sorted(mem.files)
            if p != store.layout.e2e_path
            and not p.startswith('wake') and 'alarm' not in p}
def keep():
    with open(os.path.expanduser('~/remote.json'), 'w') as f:
        json.dump([primary.files, mirror.files], f)
''';

/// The shared store of one test, the same for both sides.
class TwinRemote {
  /// Creates the store with the files of the other devices: [primary] and
  /// [mirror] by `device/file`, [alarm] by device, [old] by path.
  new(
    this.homes, {
    Map<String, Object?> primary = const {},
    Map<String, Object?> mirror = const {},
    Map<String, Object?> alarm = const {},
    Map<String, String> old = const {},
  }) {
    for (final home in [homes.ours.home, homes.theirs]) {
      File('$home/.config/crdt-sync/password')
        ..createSync(recursive: true)
        ..writeAsStringSync('a test password\n');
      File('$home/remote.json').writeAsStringSync('[{}, {}]');
      File('$home/new.json')
          .writeAsStringSync(jsonEncode([primary, mirror, alarm, old]));
    }
    homes
      ..seed('.device_id', 'desk-1\n')
      ..python('''
$kPythonRemote
with open(os.path.expanduser('~/new.json')) as f:
    files, copies, alarms, old = json.load(f)
text = lambda v: v if isinstance(v, str) else json.dumps(v)
primary.files.update(old)
store = _sync_e2e.open_e2e(primary)
for path, value in files.items():
    at = store.layout.revs_path if path.startswith('revs/') else None
    path = path.removeprefix('revs/')
    store.put_file_text(f'{at or store.layout.prefix}/{path}', text(value), message='')
other = EncryptingStore(mirror, store.key, store.layout)
for path, value in copies.items():
    other.put_file_text(f'{store.layout.prefix}/{path}', text(value), message='')
alarm = _sync_e2e.open_e2e(primary, _sync_e2e.LEGACY_WAKE_ALARM_DIR)
for device, value in alarms.items():
    alarm.put_file_text(f'{alarm.layout.prefix}/{device}/alarm.json', text(value), message='')
keep()
''');
    File('${homes.theirs}/remote.json').copySync(_ourFile);
    final [Object? first, Object? second] =
        jsonDecode(File(_ourFile).readAsStringSync()) as List<Object?>;
    _primary = _storeOf(first);
    _mirror = _storeOf(second);
  }

  /// The two homes.
  final TwinHomes homes;

  late final MemoryStore _primary;
  late final MemoryStore _mirror;

  String get _ourFile => '${homes.ours.home}/remote.json';

  static MemoryStore _storeOf(Object? files) =>
      .new((files! as Map<String, Object?>).cast());

  /// The store of the Dart side, whose requests can be made to fail.
  MemoryStore get ours => _primary;

  /// The sync over the store of the Dart side.
  DietSync syncOf(DietHome home) => DietSync(
    home,
    open: (_) async => MirrorStore(primary: _primary, mirror: _mirror),
    params: const Argon2Params(memoryKiB: 8, iterations: 1, parallelism: 1),
  );

  /// Runs [code] over the store of the Python side; returns what it says,
  /// the written paths and the store in plain text.
  Object? python(String code) => homes.python('''
$kPythonRemote
primary.puts, out = [], None
$code
print(json.dumps([out, primary.puts, opened(primary), opened(mirror)]))
keep()
''');

  /// The same for the Dart side, where [out] is what it said. Python opens
  /// the files, so this also shows that it can read them.
  Object? oursAfter(Object? out) {
    File(_ourFile)
        .writeAsStringSync(jsonEncode([_primary.files, _mirror.files]));
    final read =
        homes.pythonOnOurs('''
$kPythonRemote
print(json.dumps([opened(primary), opened(mirror)]))
''')!
            as List<Object?>;
    final puts = [..._primary.puts];
    _primary.puts.clear();
    return [plain(out), puts, ...read];
  }
}
