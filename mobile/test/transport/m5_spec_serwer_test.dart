// M5 z perspektywy specyfikacji (05 §2, 07 §6 „Odetnij serwer”): klient HTTP serwera sztabu.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/transport/server/server_client.dart';

void main() {
  late HttpServer server;
  late List<String> paths;
  late List<int> lastBody;
  var status = 200;
  var errorBody = '';
  late Uri base;

  setUp(() async {
    paths = [];
    lastBody = [];
    status = 200;
    errorBody = '';
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = Uri.parse('http://127.0.0.1:${server.port}');
    server.listen((req) async {
      paths.add('${req.method} ${req.uri.path}');
      lastBody = await req.fold<List<int>>([], (p, e) => p..addAll(e));
      req.response.statusCode = status;
      if (status >= 400) {
        req.response.headers.contentType = ContentType('application', 'json'); // bez charset, jak axum
        req.response.add(utf8.encode(errorBody));
      } else if (req.uri.path.endsWith('/v1/sync')) {
        req.response.add(lastBody);
      } else if (req.uri.path.endsWith('/v1/bootstrap')) {
        req.response.headers.contentType = ContentType('application', 'json');
        req.response.add(utf8.encode(jsonEncode({'hq_pubkey': 'ab', 'proto': 1, 'dict': 1})));
      } else {
        req.response.headers.contentType = ContentType('application', 'json');
        req.response.add(utf8.encode(jsonEncode({'code': '7F3A-91C2'})));
      }
      await req.response.close();
    });
  });

  tearDown(() => server.close(force: true));

  test('„Odetnij serwer”: żadna z metod nie wysyła żądania, wszystkie rzucają ServerUnreachable; po cofnięciu działa', () async {
    final c = ServerClient(baseUrl: base)..cut = true;
    addTearDown(c.close);
    await expectLater(c.postSync(Uint8List(3)), throwsA(isA<ServerUnreachable>()));
    await expectLater(c.bootstrap(), throwsA(isA<ServerUnreachable>()));
    await expectLater(c.enroll('ab', 'K3'), throwsA(isA<ServerUnreachable>()));
    expect(paths, isEmpty);
    c.cut = false;
    expect(await c.enroll('ab', 'K3'), '7F3A-91C2');
    expect(paths, ['POST /v1/enroll']);
  });

  test('paczka do 1 MB (limit POST /v1/sync) przechodzi bez zmian', () async {
    final c = ServerClient(baseUrl: base, timeout: const Duration(seconds: 20));
    addTearDown(c.close);
    final body = Uint8List.fromList(List.generate(1024 * 1024, (i) => (i * 31) & 0xff));
    final back = await c.postSync(body);
    expect(back.length, body.length);
    expect(back, body);
  });

  test('adres bazowy z prefiksem ścieżki i ukośnikiem na końcu daje poprawne ścieżki', () async {
    final c = ServerClient(baseUrl: Uri.parse('$base/sztab/'));
    addTearDown(c.close);
    await c.bootstrap();
    expect(paths.single, 'GET /sztab/v1/bootstrap');
  });

  test('osiągalność: błąd zapisuje przyczynę i czas, sukces przywraca „osiągalny” i zachowuje ostatni błąd', () async {
    var t = DateTime.utc(2026, 12, 5, 10, 0, 0);
    final c = ServerClient(baseUrl: base, now: () => t);
    addTearDown(c.close);
    expect(c.reachability.reachable, isFalse);
    expect(c.reachability.lastSuccess, isNull);

    c.cut = true;
    await expectLater(c.bootstrap(), throwsA(isA<ServerUnreachable>()));
    expect(c.reachability.reachable, isFalse);
    expect(c.reachability.lastError, isNotEmpty);
    expect(c.reachability.lastErrorAt, t);

    t = t.add(const Duration(seconds: 30));
    c.cut = false;
    await c.bootstrap();
    expect(c.reachability.reachable, isTrue);
    expect(c.reachability.lastSuccess, t);
    expect(c.reachability.lastErrorAt, isNotNull);

    t = t.add(const Duration(seconds: 30));
    await server.close(force: true);
    await expectLater(c.bootstrap(), throwsA(isA<ServerUnreachable>()));
    expect(c.reachability.reachable, isFalse);
    expect(c.reachability.lastSuccess, t.subtract(const Duration(seconds: 30)), reason: 'ostatni udany kontakt nie jest nadpisywany błędem');
  });

  test('odpowiedź 4xx: ServerHttpError z kodem, a polskie znaki w komunikacie błędu nie ulegają zniekształceniu', () async {
    status = 409;
    errorBody = jsonEncode({'ok': false, 'error': 'conflict', 'message': 'Zażółć gęślą jaźń'});
    final c = ServerClient(baseUrl: base);
    addTearDown(c.close);
    try {
      await c.enroll('ab', 'K3');
      fail('powinno rzucić');
    } on ServerHttpError catch (e) {
      expect(e.status, 409);
      expect(e.body, contains('Zażółć gęślą jaźń'));
    }
  });

  test('kolejne żądania po błędzie 5xx nadal działają (klient nie zostaje w złym stanie)', () async {
    final c = ServerClient(baseUrl: base);
    addTearDown(c.close);
    status = 503;
    await expectLater(c.postSync(Uint8List(1)), throwsA(isA<ServerHttpError>()));
    status = 200;
    expect(await c.postSync(Uint8List.fromList([5])), [5]);
  });
}
