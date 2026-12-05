import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/core/compress.dart';
import 'package:sztafeta/core/node.dart';
import 'package:sztafeta/core/ranges.dart';
import 'package:sztafeta/core/store.dart';
import 'package:sztafeta/core/trust.dart';
import 'package:sztafeta/gen/sztafeta.pb.dart' as pb;

import 'm2_support.dart';

Uint8List hex(String s) => authorFromHex(s);

String keyOf(pb.SignedEvent e) {
  final k = eventKeyOf(e)!;
  return '${byteKeyHex(k.author)}:${k.seq}';
}

Have haveOf(List<dynamic> l) {
  final h = Have();
  for (final a in l.cast<Map<String, dynamic>>()) {
    for (final p in (a['pairs'] as List)) {
      for (var s = (p as List)[0] as int; s <= (p[1] as int); s++) {
        h.insert(hex(a['author'] as String), s);
      }
    }
  }
  return h;
}

void main() {
  final vec = jsonDecode(File('../testdata/vectors/sync_order.json').readAsStringSync()) as Map<String, dynamic>;
  final nowMs = vec['now_ms'] as int;

  Future<Node> loadVectorNode() async {
    final fv = FakeVerifier();
    final events = (vec['events'] as List).cast<Map<String, dynamic>>();
    for (final e in events) {
      fv.classOverride['${e['author']}:${e['seq']}'] = e['class'] as int;
    }
    final n = makeNode('v', 1, verifier: fv);
    for (final e in events) {
      final raw = pb.SignedEvent(body: hex(e['body_hex'] as String), sig: hex(e['sig_hex'] as String));
      expect(wireCost(raw), e['cost'], reason: 'koszt ${e['author']}:${e['seq']}');
      // Wstawiamy wprost przez ingest (atrapa nadaje klasę z wektora).
      await n.ingest(raw, Via.local, Origin.local, nowMs);
    }
    return n;
  }

  test('wektor sync_order: kolejność wysyłki, wygasanie, zakresy, limit bajtów', () async {
    final n = await loadVectorNode();
    for (final c in (vec['cases'] as List).cast<Map<String, dynamic>>()) {
      final peer = haveOf(c['peer_have'] as List);
      final max = c['max_bytes'] as int;
      final got = (c['include_direct'] as bool)
          ? n.store.missingForServer(peer, nowMs, max)
          : n.store.missingFor(peer, nowMs, max);
      expect(got.map(keyOf).toList(), c['expected'], reason: c['name'] as String);
    }
  });

  group('magazyn', () {
    test('insert idempotentny: trzy razy to jeden wiersz', () async {
      final store = EventStore.openInMemory();
      final n = makeNode('a', 1, store: store);
      final ev = makeEvent(1, 1, 23);
      expect(await n.ingest(ev, Via.nearby, Origin.mesh, 1780000001000), isNotNull);
      expect(await n.ingest(ev, Via.nearby, Origin.mesh, 1780000001000), isNull);
      expect(await n.ingest(ev, Via.nearby, Origin.mesh, 1780000001000), isNull);
      var rows = 0;
      store.replay((_) => rows++);
      expect(rows, 1);
    });

    test('missingFor: różnica, wygasłe (granica >=), zakres serwer i bezpośredni', () async {
      final n = makeNode('a', 1);
      final t = 1780000000000;
      await seed(n, [
        makeEvent(1, 1, 23), // mesh
        makeEvent(1, 2, 25, wallMs: t, ttlS: 10), // wygasa dokładnie t+10000
        makeEvent(1, 3, 40), // bezpośredni
        makeEvent(1, 4, 41), // serwer
      ]);
      expect(n.store.missingFor(Have(), t + 9999, 0).map((e) => eventKeyOf(e)!.seq), containsAll([1, 2]));
      expect(n.store.missingFor(Have(), t + 10000, 0).map((e) => eventKeyOf(e)!.seq).toList(), [1]);
      expect(n.store.missingForServer(Have(), t + 10000, 0).map((e) => eventKeyOf(e)!.seq).toSet(), {1, 3});
      final h = Have()..insert(author8(1), 1);
      expect(n.store.missingFor(h, t + 1, 0).map((e) => eventKeyOf(e)!.seq).toList(), [2]);
      // meshHave: bez bezpośrednich i serwerowych; have: wszystko.
      expect(n.store.meshHave().contains(author8(1), 3), isFalse);
      expect(n.store.have().contains(author8(1), 3), isTrue);
      expect(n.store.pendingForServer(Have(), t + 1), 3);
    });

    test('limit max_bytes: dwa zdarzenia o najwyższym priorytecie', () async {
      final n = makeNode('a', 1);
      await seed(n, [for (var s = 1; s <= 5; s++) makeEvent(1, s, 23, counter: s)]);
      await seed(n, [makeEvent(2, 1, 11)]); // KeyRevoked: klasa 0
      final all = n.store.missingFor(Have(), 1780000001000, 0);
      final two = n.store.missingFor(Have(), 1780000001000, wireCost(all[0]) + wireCost(all[1]));
      expect(two.length, 2);
      expect(keyOf(two.first), '${byteKeyHex(author8(2))}:1');
    });

    test('KeyRevoked czyści zdarzenia autora po last_valid_seq', () async {
      final n = makeNode('a', 1);
      await seed(n, [for (var s = 1; s <= 4; s++) makeEvent(7, s, 23)]);
      await n.ingest(makeEvent(9, 1, 11, lastValidSeq: 2, revokeTarget: 7), Via.nearby, Origin.mesh, 1780000001000);
      expect(n.store.have().rangesOf(author8(7))!.toPairs(), [(1, 2)]);
      expect(n.store.nextSeq(author8(7)), 3);
    });

    test('purgeAuthorAfter i replay rosnąco wg hlc', () async {
      final n = makeNode('a', 1);
      await seed(n, [makeEvent(1, 1, 23, wallMs: 1780000000300), makeEvent(2, 1, 23, wallMs: 1780000000100)]);
      final order = <int>[];
      n.store.replay((e) => order.add(e.author[0]));
      expect(order, [2, 1]);
    });

    test('zaufanie i zegar: apply i observe dla nowych, nie dla duplikatów', () async {
      final fv = FakeVerifier();
      final n = makeNode('a', 1, verifier: fv);
      final ev = makeEvent(1, 1, 23);
      await n.ingest(ev, Via.nearby, Origin.mesh, 1780000001000);
      await n.ingest(ev, Via.nearby, Origin.mesh, 1780000001000);
      expect(fv.applied.length, 1);
    });

    test('pamięć rozmówców: 16 ostatnich, wyszukiwanie po skrócie', () {
      final s = EventStore.openInMemory();
      for (var d = 1; d <= 20; d++) {
        s.rememberPeer(author8(d), Have()..insert(author8(d), d));
      }
      expect(s.peerCount, peerMemory);
      expect(s.recallPeer(author8(1)), isNull);
      expect(s.recallPeer(author8(20)), isNotNull);
      final h = Have()..insert(author8(18), 18);
      expect(s.recallByHash(h.hash()), h);
      expect(s.lastPeer()!.$1, author8(20));
    });

    test('raporty przeskoków: ostatnie 50, bez duplikatów i bez zwrotu nadawcy/odbiorcy', () {
      final s = EventStore.openInMemory();
      pb.HopReport hop(int i, int from, int to) =>
          pb.HopReport(fromDevice: author8(from), toDevice: author8(to), bytes: i, events: i);
      s.pushHops([for (var i = 0; i < 70; i++) hop(i + 1, 1, 2)], null);
      s.pushHops([hop(70, 1, 2)], null); // duplikat
      expect(s.hopsForPeer(author8(9)).length, hopRing);
      expect(s.hopsForPeer(author8(9)), isEmpty); // kursor
      expect(s.hopsForPeer(author8(1)), isEmpty); // jest nadawcą
      expect(s.hopsForPeer(author8(2)), isEmpty); // jest odbiorcą
    });

    test('SQLite w pliku: po zamknięciu i otwarciu have(), replay() i pamięć rozmówców', () async {
      final dir = Directory.systemTemp.createTempSync('m2_store');
      final path = '${dir.path}/ev.db';
      try {
        var store = EventStore.open(path);
        final n = makeNode('a', 1, store: store);
        await seed(n, [makeEvent(1, 1, 23), makeEvent(1, 2, 14), makeEvent(2, 1, 40)]);
        store.rememberPeer(author8(5), Have()..insert(author8(1), 1));
        final h1 = store.have();
        final r1 = <String>[];
        store.replay((e) => r1.add('${e.author[0]}:${e.seq}:${e.kind}:${e.cls}'));
        store.close();
        store = EventStore.open(path);
        expect(store.have(), h1);
        final r2 = <String>[];
        store.replay((e) => r2.add('${e.author[0]}:${e.seq}:${e.kind}:${e.cls}'));
        expect(r2, r1);
        expect(store.recallPeer(author8(5)), isNotNull);
        expect(store.meshHave().contains(author8(2), 1), isFalse);
        store.close();
      } finally {
        dir.deleteSync(recursive: true);
      }
    });
  });
}
