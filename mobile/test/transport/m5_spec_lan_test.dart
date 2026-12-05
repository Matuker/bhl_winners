// M5 z perspektywy specyfikacji (07 §4 „Transport LAN”, 03 „Ramki”, 10-testy M4/M5/M10):
// rozgłoszenie `SZ1|<device hex>|<port tcp>`, połączenie TCP inicjuje urządzenie o NIŻSZYM
// identyfikatorze, ramki z 4-bajtową długością (big endian), ręczny adres sąsiada.
// Sąsiad-atrapa mówi prostym protokołem z komentarza nagłówkowego transportu (uzgodnienie SZ1).

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/contracts/peer_link.dart';
import 'package:sztafeta/transport/lan/lan_transport.dart';

const _mine = '8000000000000000';
const _higher = 'ffffffffffffff01';
const _lower = '0000000000000001';

int _udp = 48100;

LanTransport _make(
  String id,
  int udp, {
  Duration beacon = const Duration(milliseconds: 200),
}) => LanTransport(
  deviceId: id,
  label: 't-$id',
  discoveryPort: udp,
  broadcastTargets: [InternetAddress.loopbackIPv4],
  beaconEvery: beacon,
  bindAddress: InternetAddress.loopbackIPv4,
);

Uint8List _frame(List<int> body) {
  final out = Uint8List(4 + body.length);
  ByteData.view(out.buffer).setUint32(0, body.length, Endian.big);
  out.setRange(4, out.length, body);
  return out;
}

void _beacon(RawDatagramSocket s, int port, String text) =>
    s.send(text.codeUnits, InternetAddress.loopbackIPv4, port);

/// Sąsiad-atrapa: gniazdo TCP + wysyłka rozgłoszeń na port wykrywania transportu.
class _Fake {
  _Fake(this.id, this.discoveryPort);
  final String id;
  final int discoveryPort;
  late ServerSocket server;
  late RawDatagramSocket udp;
  final accepted = <Socket>[];
  final received = <int>[];

  Future<void> start() async {
    server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    udp = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((s) {
      accepted.add(s);
      s.listen(received.addAll, onError: (_) {}, onDone: () {});
    });
  }

  void beacon() => _beacon(udp, discoveryPort, 'SZ1|$id|${server.port}');

  Future<void> stop() async {
    udp.close();
    for (final s in accepted) {
      s.destroy();
    }
    await server.close();
  }
}

void main() {
  test('stałe z specyfikacji: port rozgłoszeń 47474, co 2 s', () {
    expect(kLanDiscoveryPort, 47474);
    expect(kLanBeaconEvery, const Duration(seconds: 2));
  });

  group('kierunek połączenia (07 §4)', () {
    test(
      'sąsiad o WYŻSZYM id: transport (niższy) łączy się do niego po TCP',
      () async {
        final port = _udp++;
        final t = _make(_mine, port);
        final fake = _Fake(_higher, port);
        addTearDown(() async {
          await t.stop();
          await fake.stop();
        });
        await fake.start();
        await t.start();
        fake.beacon();
        for (var i = 0; i < 30 && fake.accepted.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          fake.beacon();
        }
        expect(
          fake.accepted,
          isNotEmpty,
          reason: 'niższe id powinno zainicjować połączenie',
        );
      },
    );

    test(
      'sąsiad o NIŻSZYM id: transport (wyższy) nie inicjuje połączenia, tylko czeka',
      () async {
        final port = _udp++;
        final t = _make(_mine, port);
        final fake = _Fake(_lower, port);
        addTearDown(() async {
          await t.stop();
          await fake.stop();
        });
        await fake.start();
        await t.start();
        for (var i = 0; i < 12; i++) {
          fake.beacon();
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        expect(
          fake.accepted,
          isEmpty,
          reason: 'połączenie ma inicjować urządzenie o niższym id',
        );
      },
    );
  });

  group('wykrywanie: rozgłoszenia', () {
    test(
      'własne i błędne rozgłoszenia są ignorowane: brak sąsiadów i brak połączeń',
      () async {
        final port = _udp++;
        final t = _make(_mine, port);
        final fake = _Fake(_higher, port);
        addTearDown(() async {
          await t.stop();
          await fake.stop();
        });
        await fake.start();
        await t.start();
        final counts = <int>[];
        final sub = t.peersInRange.listen(counts.add);
        for (final bad in [
          'SZ1|$_mine|1234', // własne
          'SZ2|$_higher|${fake.server.port}', // inna wersja
          'SZ1|ZZZZ|${fake.server.port}', // id nie-hex
          'SZ1|ffff|${fake.server.port}', // za krótkie id
          'SZ1|$_higher|abc', // port nie jest liczbą
          'SZ1|$_higher', // brak pola
          'cokolwiek',
          '',
        ]) {
          _beacon(fake.udp, port, bad);
        }
        await Future<void>.delayed(const Duration(milliseconds: 600));
        expect(counts.last, 0);
        expect(fake.accepted, isEmpty);
        await sub.cancel();
      },
    );

    test(
      'liczba sąsiadów rośnie po rozgłoszeniu i spada, gdy sąsiad przestaje rozgłaszać',
      () async {
        final port = _udp++;
        final t = _make(_mine, port);
        final fake = _Fake(
          _lower,
          port,
        ); // niższy: nie wywoła łączenia z naszej strony
        addTearDown(() async {
          await t.stop();
          await fake.stop();
        });
        await fake.start();
        await t.start();
        final counts = <int>[];
        final sub = t.peersInRange.listen(counts.add);
        fake.beacon();
        await Future<void>.delayed(const Duration(milliseconds: 150));
        expect(counts.last, 1);
        // 3 × 200 ms bez rozgłoszeń + zapas na takt
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        expect(
          counts.last,
          0,
          reason: 'sąsiad, który zniknął, nie może wisieć w „W pobliżu”',
        );
        await sub.cancel();
      },
    );
  });

  group('ramki w strumieniu TCP (03: 4 bajty długości, big endian)', () {
    test(
      'wysyłka i odbiór po uzgodnieniu: długość big endian, kilka ramek w jednym kawałku',
      () async {
        final port = _udp++;
        final t = _make(_mine, port);
        final fake = _Fake(_higher, port);
        addTearDown(() async {
          await t.stop();
          await fake.stop();
        });
        await fake.start();
        final linkF = t.links.first.timeout(const Duration(seconds: 6));
        await t.start();
        for (var i = 0; i < 30 && fake.accepted.isEmpty; i++) {
          fake.beacon();
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        final sock = fake.accepted.first;
        // Uzgodnienie: sąsiad odpowiada ramką z własnym SZ1.
        sock.add(_frame('SZ1|$_higher|${fake.server.port}'.codeUnits));
        await sock.flush();
        final link = await linkF;
        expect(link.peerId, _higher);

        fake.received.clear();
        final got = <Uint8List>[];
        link.frames.listen(got.add);
        await link.send(Uint8List.fromList([9, 8, 7, 6, 5]));
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(fake.received, [0, 0, 0, 5, 9, 8, 7, 6, 5]);

        // Dwie ramki sklejone w jednym kawałku, trzecia pocięta na pół.
        final third = _frame([1, 2, 3, 4]);
        sock.add([
          ..._frame([1]),
          ..._frame([2, 2]),
          ...third.sublist(0, 3),
        ]);
        await sock.flush();
        await Future<void>.delayed(const Duration(milliseconds: 100));
        sock.add(third.sublist(3));
        await sock.flush();
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(got.map((f) => f.toList()), [
          [1],
          [2, 2],
          [1, 2, 3, 4],
        ]);
      },
    );

    test(
      'batch 16 KB (maksimum z rozdz. 03) przechodzi w jednej ramce',
      () async {
        final port = _udp++;
        final a = _make(_lower, port);
        final b = _make(_higher, port + 1);
        addTearDown(() async {
          await a.stop();
          await b.stop();
        });
        final la = a.links.first.timeout(const Duration(seconds: 6));
        final lb = b.links.first.timeout(const Duration(seconds: 6));
        await a.start();
        await b.start();
        a.addManualPeer('127.0.0.1', b.tcpPort!);
        final pa = await la, pb = await lb;
        final got = <Uint8List>[];
        pb.frames.listen(got.add);
        await pa.send(Uint8List(16 * 1024));
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(got.single.length, 16 * 1024);
      },
    );
  });

  group('okna synchronizacji: start/stop transportu w pętli (07 §4)', () {
    test(
      'trzy cykle stop -> start jednej strony: za każdym razem powstaje nowe łącze',
      () async {
        final port = _udp++;
        final a = _make(_lower, port);
        final b = _make(_higher, port);
        addTearDown(() async {
          await a.stop();
          await b.stop();
        });
        await b.start();
        for (var i = 0; i < 3; i++) {
          final lb = b.links.first.timeout(const Duration(seconds: 6));
          await a.start();
          // Rozgłoszenia kierujemy ręcznie: A zna adres B.
          a.addManualPeer('127.0.0.1', b.tcpPort!);
          final link = await lb;
        await Future<void>.delayed(const Duration(milliseconds: 200));
          expect(link.peerId, _lower, reason: 'cykl $i');
          expect(a.activeLinks, isNotEmpty, reason: 'cykl $i');
          await a.stop();
          expect(a.activeLinks, isEmpty);
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      },
    );

    test(
      'stop wywołany w trakcie start nie zostawia nasłuchujących gniazd',
      () async {
        final port = _udp++;
        final t = _make(_mine, port);
        final starting = t.start();
        await t.stop();
        await starting;
        final tcp = t.tcpPort;
        if (tcp != null) {
          // Jeśli start dokończył się po stopie, port TCP nadal nasłuchuje: wyciek.
          Socket? s;
          try {
            s = await Socket.connect(
              InternetAddress.loopbackIPv4,
              tcp,
              timeout: const Duration(seconds: 1),
            );
          } on SocketException {
            s = null;
          }
          s?.destroy();
          await t.stop();
          expect(
            s,
            isNull,
            reason: 'gniazdo TCP zostało po stop() wywołanym w trakcie start()',
          );
        }
      },
    );
  });
}
