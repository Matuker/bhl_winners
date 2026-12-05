import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/contracts/peer_link.dart';
import 'package:sztafeta/transport/lan/framing.dart';
import 'package:sztafeta/transport/lan/lan_transport.dart';

const _idLow = '0000000000000001';
const _idHigh = 'ffffffffffffff02';

Uint8List _bytes(int n, int seed) => Uint8List.fromList(List.generate(n, (i) => (i * 13 + seed) & 0xff));

/// Porty UDP różne w każdej instancji testu, żeby testy nie wchodziły sobie w drogę.
int _port = 47500;

LanTransport _make(String id, {int? udp, bool broadcastLoop = false}) => LanTransport(
      deviceId: id,
      label: 'test-$id',
      discoveryPort: udp ?? _port++,
      broadcastTargets: broadcastLoop ? [InternetAddress.loopbackIPv4] : [],
      beaconEvery: const Duration(milliseconds: 200),
      bindAddress: InternetAddress.loopbackIPv4,
    );

Future<(PeerLink, PeerLink)> _pair(LanTransport a, LanTransport b, {bool manualFromHigh = false}) async {
  final la = a.links.first.timeout(const Duration(seconds: 8));
  final lb = b.links.first.timeout(const Duration(seconds: 8));
  await a.start();
  await b.start();
  if (manualFromHigh) {
    b.addManualPeer('127.0.0.1', a.tcpPort!);
  } else {
    a.addManualPeer('127.0.0.1', b.tcpPort!);
  }
  return (await la, await lb);
}

void main() {
  test('dwie instancje z ręcznym adresem: jedno PeerLink na parę, ramki 1 B, 1 KB, 32 KB w obie strony', () async {
    final a = _make(_idLow), b = _make(_idHigh);
    addTearDown(() async {
      await a.stop();
      await b.stop();
    });
    final (la, lb) = await _pair(a, b);
    expect(la.peerId, _idHigh);
    expect(lb.peerId, _idLow);
    expect(la.kind, TransportKind.lan);
    final ra = <Uint8List>[], rb = <Uint8List>[];
    la.frames.listen(ra.add);
    lb.frames.listen(rb.add);
    final sizes = [1, 1024, 32 * 1024];
    for (final n in sizes) {
      await la.send(_bytes(n, n));
      await lb.send(_bytes(n, n + 1));
    }
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(rb.map((f) => f.length), sizes);
    expect(ra.map((f) => f.length), sizes);
    expect(rb.last, _bytes(32 * 1024, 32 * 1024));
    expect(ra.last, _bytes(32 * 1024, 32 * 1024 + 1));
    // jedno łącze na parę, nawet po kilku taktach (wzajemne ręczne adresy)
    b.addManualPeer('127.0.0.1', a.tcpPort!);
    await Future<void>.delayed(const Duration(milliseconds: 700));
    expect(a.activeLinks.length, 1);
    expect(b.activeLinks.length, 1);
  });

  test('ręczny adres ze strony wyższego id: niższy oddzwania, kierunek kanoniczny', () async {
    final a = _make(_idLow), b = _make(_idHigh);
    addTearDown(() async {
      await a.stop();
      await b.stop();
    });
    final (la, lb) = await _pair(a, b, manualFromHigh: true);
    final got = Completer<Uint8List>();
    lb.frames.listen(got.complete);
    await la.send(_bytes(10, 1));
    expect(await got.future.timeout(const Duration(seconds: 3)), _bytes(10, 1));
    expect(a.activeLinks.length, 1);
    expect(b.activeLinks.length, 1);
  });

  test('zerwanie: obie strony widzą koniec strumienia, kolejne rozgłoszenie/takt łączy ponownie', () async {
    final a = _make(_idLow), b = _make(_idHigh);
    addTearDown(() async {
      await a.stop();
      await b.stop();
    });
    final (la, lb) = await _pair(a, b);
    final endedB = lb.frames.drain<void>().timeout(const Duration(seconds: 3));
    final second = a.links.first.timeout(const Duration(seconds: 8));
    final secondB = b.links.first.timeout(const Duration(seconds: 8));
    await la.close();
    await endedB;
    final na = await second, nb = await secondB;
    final got = Completer<Uint8List>();
    nb.frames.listen(got.complete);
    await na.send(_bytes(5, 9));
    expect(await got.future.timeout(const Duration(seconds: 3)), _bytes(5, 9));
    expect(identical(na, la), isFalse);
  });

  test('ramka większa niż limit zrywa połączenie', () async {
    final a = _make(_idLow), b = _make(_idHigh);
    addTearDown(() async {
      await a.stop();
      await b.stop();
    });
    final (la, lb) = await _pair(a, b);
    // wysyłanie za dużej ramki jest odrzucane lokalnie
    await expectLater(la.send(Uint8List(kLanMaxFrame + 1)), throwsA(isA<FrameTooLarge>()));
    // a surowa, za duża ramka od złośliwego sąsiada zrywa łącze
    final raw = await Socket.connect('127.0.0.1', b.tcpPort!);
    final hello = 'SZ1|0000000000000009|1'.codeUnits;
    final h = Uint8List(4 + hello.length);
    ByteData.view(h.buffer).setUint32(0, hello.length, Endian.big);
    h.setRange(4, h.length, hello);
    raw.add(h);
    final reply = <int>[];
    final done = Completer<void>();
    raw.listen(reply.addAll, onDone: done.complete, onError: (_) => done.complete());
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final head = Uint8List(4);
    ByteData.view(head.buffer).setUint32(0, kLanMaxFrame + 1, Endian.big);
    raw.add(head);
    await done.future.timeout(const Duration(seconds: 3));
    raw.destroy();
    expect(lb.peerId, _idLow); // pierwotne łącze nietknięte
  });

  test('stop sprząta gniazda: port TCP przestaje przyjmować połączenia', () async {
    final a = _make(_idLow);
    await a.start();
    final port = a.tcpPort!;
    await a.stop();
    await expectLater(Socket.connect('127.0.0.1', port, timeout: const Duration(seconds: 1)),
        throwsA(isA<SocketException>()));
    expect(a.activeLinks, isEmpty);
  });

  test('wykrywanie rozgłoszeniem UDP (255.255.255.255) zestawia łącze bez ręcznego adresu', () async {
    final udp = _port++;
    LanTransport mk(String id) => LanTransport(
          deviceId: id,
          label: id,
          discoveryPort: udp,
          beaconEvery: const Duration(milliseconds: 300),
        );
    final a = mk(_idLow), b = mk(_idHigh);
    addTearDown(() async {
      await a.stop();
      await b.stop();
    });
    final la = a.links.first.timeout(const Duration(seconds: 10));
    await a.start();
    await b.start();
    final link = await la;
    expect(link.peerId, _idHigh);
  });
}
