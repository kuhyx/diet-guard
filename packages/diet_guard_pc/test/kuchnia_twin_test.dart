/// The catering import leaves the files that Python leaves.
library;

import 'dart:convert';
import 'dart:io';

import 'package:diet_guard/services/kuchnia_errors.dart';
import 'package:diet_guard_pc/src/gate_check.dart';
import 'package:diet_guard_pc/src/kuchnia.dart';
import 'package:diet_guard_pc/src/kuchnia_files.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

import 'twin_homes.dart';

Map<String, Object?> _meal(String name, int priority, {Object? id}) => {
  'menuMealName': name,
  'mealName': 'Posiłek $priority',
  'mealPriority': priority,
  'deliveryMealId': id,
  'nutrition': {
    'calories': 400,
    'protein': 20.5,
    'carbohydrate': 50,
    'fat': 12.25,
    'weight': 310,
  },
};

final Map<String, Object?> _panel = {
  'company/customer/order/active-ids': [7, 8],
  'company/customer/order/7': {'deliveries': <Object?>[]},
  'company/customer/order/8': {
    'deliveries': [
      {'date': '2027-01-01', 'deleted': true, 'deliveryId': 1},
      {'date': '2027-01-01', 'deliveryId': 99},
    ],
  },
  'company/general/menus/delivery/99/new': {
    'deliveryMenuMeal': [
      _meal('Owsianka z jabłkiem', 1, id: 501),
      _meal('Żurek', 2, id: ' k2 '),
      _meal('Ryż', 3),
      _meal('Sałatka', 4, id: 504),
      _meal('', 5),
    ],
  },
};

/// A panel that forgets the login `old`, and counts the logins.
class _Panel {
  int logins = 0;
  bool isDown = false;

  http.Client client() => MockClient((request) async {
    if (isDown) throw http.ClientException('no route');
    final path = request.url.path.replaceFirst('/api/', '');
    if (path == 'auth/login') {
      logins++;
      return http.Response('', 200, headers: {'set-cookie': 'SESSION=new'});
    }
    if (request.headers['Cookie'] != 'SESSION=new') {
      return http.Response('', 401);
    }
    return http.Response.bytes(utf8.encode(jsonEncode(_panel[path])), 200);
  });
}

void _login(TwinHomes twin) {
  for (final home in [twin.ours.home, twin.theirs]) {
    File('$home/.config/diet_guard/kuchnia_credentials')
      ..createSync(recursive: true)
      ..writeAsStringSync(' me@example.com \n\nsecret\n');
    File('$home/.config/diet_guard/kuchnia_session.json')
        .writeAsStringSync('{"SESSION": "old"}');
  }
}

void main() {
  test('an import and its automatic log', () async {
    final twin = TwinHomes()..seed('panel.json', _panel);
    _login(twin);
    final theirs = twin.python('''
from diet_guard import _kuchnia_import as i, _kuchnia_autolog as a, _kuchnia_client as c
from diet_guard import _gate as g
import freedays, sickdays
g.hold_covers = lambda at: False
freedays.is_free_day = lambda day: False
sickdays.stands_down = lambda *x: False
panel = json.load(open(os.environ['HOME'] + '/.local/share/diet_guard/panel.json'))
class S:
    def __init__(self, *x): c.save_session_cookie('new')
    def authenticate(self): pass
    def get_json(self, path): return panel[path]
i.PanelSession = S
said = []
count = a.autolog_due_delivery(said.append)
again = a.autolog_due_delivery(said.append)
print(json.dumps([count, again, said]))
''');
    final panel = _Panel();
    final kuchnia = Kuchnia(twin.ours, newClient: panel.client);
    final gate = GateCheck(
      twin.ours,
      holdCovers: (_) => false,
      isDayOff: (_) async => false,
    );
    final said = <String>[];
    expect([
      await kuchnia.autologDue(gate, said.add),
      await kuchnia.autologDue(gate, said.add),
      said,
    ], theirs);
    expect(said, hasLength(1));
    expect(panel.logins, 1, reason: 'the new login is kept');
    twin
      ..expectSame('food_log.json')
      ..expectSame('food_bank_manual.json')
      ..expectSame('kuchnia_delivery.json')
      ..expectSame('../../../.config/diet_guard/kuchnia_session.json');
    expect(twin.ours.kuchniaSession.statSync().modeString(), 'rw-------');

    // The panel is down: each side still has the dishes of today, and reads
    // the ones that the other wrote.
    panel.isDown = true;
    final kept = await kuchnia.refresh(twin.ours.now());
    expect(kept.reason, isNull);
    expect([for (final dish in kept.dishes) dish.name], hasLength(4));
    expect(
      KuchniaFiles(twin.homeAt(twin.theirs)).delivery('2027-01-01'),
      hasLength(4),
    );
    expect(
      twin.pythonOnOurs('''
from datetime import date
from diet_guard import _kuchnia_delivery_cache as d
print(json.dumps([x.dish_key for x in d.load_delivery(date(2027, 1, 1))]))
'''),
      ['501', 'k2', 'ryż', '504'],
    );
    final tomorrow = twin.ours.now().add(const Duration(days: 1));
    expect((await kuchnia.refresh(tomorrow)).reason, contains('unreachable'));
  });

  test('once a day, and no login at all', () async {
    final twin = TwinHomes();
    final panel = _Panel();
    final kuchnia = Kuchnia(twin.ours, newClient: panel.client);
    final none = await kuchnia.refreshOnce(twin.ours.now());
    expect(none.reason, contains('no catering credentials at'));
    _login(twin);
    await kuchnia.refreshOnce(twin.ours.now());
    expect(kuchnia.files.lastImportDay(), '2027-01-01');
    panel.isDown = true;
    final again = await kuchnia.refreshOnce(twin.ours.now());
    expect(again.dishes, hasLength(4));

    twin.ours.kuchniaCredentials.writeAsStringSync('only-one-line');
    expect(kuchnia.files.credentials, throwsA(isA<KuchniaError>()));
    twin.ours.kuchniaCredentials.deleteSync();
    twin.ours.kuchniaSyncedCredential.writeAsStringSync(
      '{"username": "phone", "password": "p", "t": "x"}',
    );
    expect(kuchnia.files.credentials().username, 'phone');
  });
}
