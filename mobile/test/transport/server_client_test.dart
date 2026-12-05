import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/transport/server/server_client.dart';

void main() {
  late HttpServer server;
  late List<HttpRequest> seen;
  late List<List<int>> bodies;
  var slow = false;
  var status = 200;
  late Uri base;

  setUp(() async {
    seen = [];
    bodies = [];
    slow = false;
    status = 200;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = Uri.parse('http://127.0.0.1:${server.port}');
    server.listen((req) async {
      seen.add(req);
      final b = await req.fold<List<int>>([], (p, e) => p..addAll(e));
      bodies.add(b);
      if (slow) await Future<void>.delayed(const Duration(seconds: 2));
      req.response.statusCode = status;
      switch (req.uri.path) {
        case '/v1/sync':
          req.response.headers.contentType = ContentType('application', 'x-protobuf');
          req.response.add(b.reversed.toList());
        case '/v1/bootstrap':
          req.response.write(jsonEncode({'hq_pubkey': 'ab', 'proto': 1}));
        case '/v1/enroll':
          req.response.write(jsonEncode({'code': '7F3A-91C2'}));
      }
      await req.response.close();
    });
  });

  tearDown(() => server.close(force: true));

  test('postSync: protobuf, nagłówek Content-Type, odpowiedź jako bajty', () async {
    final c = ServerClient(baseUrl: base);
    addTearDown(c.close);
    final r = await c.postSync(Uint8List.fromList([1, 2, 3]));
    expect(r, [3, 2, 1]);
    expect(seen.single.method, 'POST');
    expect(seen.single.headers.contentType?.mimeType, 'application/x-protobuf');
    expect(c.reachability.reachable, isTrue);
    expect(c.reachability.lastSuccess, isNotNull);
  });

  test('bootstrap i enroll', () async {
    final c = ServerClient(baseUrl: base);
    addTearDown(c.close);
    expect((await c.bootstrap())['proto'], 1);
    expect(await c.enroll('aabb', 'Kierowca'), '7F3A-91C2');
    expect(jsonDecode(utf8.decode(bodies.last)), {'pubkey': 'aabb', 'label': 'Kierowca'});
  });

  test('jedno utrzymywane połączenie dla kolejnych żądań', () async {
    final c = ServerClient(baseUrl: base);
    addTearDown(c.close);
    await c.postSync(Uint8List(1));
    await c.postSync(Uint8List(1));
    await c.bootstrap();
    final ports = seen.map((r) => r.connectionInfo!.remotePort).toSet();
    expect(ports.length, 1);
  });

  test('limit czasu: ServerUnreachable i zapisany błąd', () async {
    slow = true;
    final c = ServerClient(baseUrl: base, timeout: const Duration(milliseconds: 200));
    addTearDown(c.close);
    await expectLater(c.postSync(Uint8List(1)), throwsA(isA<ServerUnreachable>()));
    expect(c.reachability.lastError, contains('limit czasu'));
    expect(c.reachability.reachable, isFalse);
  });

  test('cut: żadne żądanie nie wychodzi', () async {
    final c = ServerClient(baseUrl: base);
    addTearDown(c.close);
    c.cut = true;
    await expectLater(c.postSync(Uint8List(1)), throwsA(isA<ServerUnreachable>()));
    await expectLater(c.bootstrap(), throwsA(isA<ServerUnreachable>()));
    await expectLater(c.enroll('a', 'b'), throwsA(isA<ServerUnreachable>()));
    expect(seen, isEmpty);
    c.cut = false;
    await c.bootstrap();
    expect(seen.length, 1);
  });

  test('adres bazowy zmienialny w locie; serwer wyłączony daje ServerUnreachable', () async {
    final c = ServerClient(baseUrl: Uri.parse('http://127.0.0.1:1'));
    addTearDown(c.close);
    await expectLater(c.bootstrap(), throwsA(isA<ServerUnreachable>()));
    c.baseUrl = base;
    expect((await c.bootstrap())['proto'], 1);
  });

  test('status inny niż 2xx: ServerHttpError, ale serwer jest osiągalny', () async {
    status = 500;
    final c = ServerClient(baseUrl: base);
    addTearDown(c.close);
    await expectLater(c.postSync(Uint8List(1)), throwsA(isA<ServerHttpError>()));
    expect(c.reachability.reachable, isTrue);
  });

  test('strumień stanu osiągalności', () async {
    final c = ServerClient(baseUrl: base);
    addTearDown(c.close);
    final states = <ServerReachability>[];
    final sub = c.reachabilityStream.listen(states.add);
    await c.bootstrap();
    c.cut = true;
    await c.bootstrap().then((_) {}, onError: (_) {});
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();
    expect(states.length, 3);
    expect(states[1].reachable, isTrue);
    expect(states[2].reachable, isFalse);
  });
}
