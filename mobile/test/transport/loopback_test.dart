import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/contracts/peer_link.dart';
import 'package:sztafeta/transport/loopback/loopback_transport.dart';

void main() {
  test('łańcuch trzech: środkowy ma dwa łącza, skrajne po jednym; ramki idą w obie strony', () async {
    final net = LoopbackTransport.chain(3);
    final t = net.transports;
    final links = List.generate(3, (_) => <PeerLink>[]);
    for (var i = 0; i < 3; i++) {
      t[i].links.listen(links[i].add);
    }
    for (final x in t) {
      await x.start();
    }
    await Future<void>.delayed(Duration.zero);
    expect(links.map((l) => l.length), [1, 2, 1]);
    expect(await t[1].peersInRange.first, 2);

    final got = Completer<Uint8List>();
    links[2].single.frames.listen(got.complete);
    // łącze skrajne 2 <-> środkowy: znajdź końcówkę środkowego z peerId lb02
    final mid = links[1].firstWhere((l) => l.peerId == t[2].id);
    await mid.send(Uint8List.fromList([1, 2, 3]));
    expect(await got.future, [1, 2, 3]);
    expect(links[2].single.kind, TransportKind.loopback);
  });

  test('zerwanie w zadanym momencie kończy strumienie, restore tworzy nowe łącze', () async {
    final net = LoopbackTransport.pair();
    final a = net.transports[0], b = net.transports[1];
    final la = <PeerLink>[], lb = <PeerLink>[];
    a.links.listen(la.add);
    b.links.listen(lb.add);
    await a.start();
    await b.start();
    await Future<void>.delayed(Duration.zero);
    final ended = lb.single.frames.drain<void>();
    net.cut(a, b);
    await ended.timeout(const Duration(seconds: 1));
    await expectLater(la.single.send(Uint8List(1)), throwsStateError);
    expect(await a.peersInRange.first, 0);
    net.restore(a, b);
    await Future<void>.delayed(Duration.zero);
    expect(la.length, 2);
    expect(lb.length, 2);
  });

  test('stop transportu zrywa jego łącza', () async {
    final net = LoopbackTransport.pair();
    final a = net.transports[0], b = net.transports[1];
    final lb = <PeerLink>[];
    b.links.listen(lb.add);
    await a.start();
    await b.start();
    await Future<void>.delayed(Duration.zero);
    final ended = lb.single.frames.drain<void>();
    await a.stop();
    await ended.timeout(const Duration(seconds: 1));
  });

  test('za duża ramka jest odrzucana', () async {
    final net = LoopbackTransport.pair();
    final la = <PeerLink>[];
    net.transports[0].links.listen(la.add);
    for (final t in net.transports) {
      await t.start();
    }
    await Future<void>.delayed(Duration.zero);
    await expectLater(la.single.send(Uint8List(kLoopbackMaxFrame + 1)), throwsArgumentError);
  });
}
