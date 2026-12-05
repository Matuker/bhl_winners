import 'dart:collection';

import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/core/compress.dart';
import 'package:sztafeta/core/node.dart';
import 'package:sztafeta/core/ranges.dart';
import 'package:sztafeta/core/session.dart';
import 'package:sztafeta/core/store.dart';
import 'package:sztafeta/core/trust.dart';
import 'package:sztafeta/gen/sztafeta.pb.dart' as pb;

import 'm2_support.dart';

const t0 = 1780000001000;

class Pumped {
  Pumped(this.sa, this.sb);
  final Session sa;
  final Session sb;
  final List<String> trace = []; // "A>Hello", "B>Batch", ...
  int delivered = 0;
  final List<pb.Frame> toA = [];
  final List<pb.Frame> toB = [];
}

String _name(pb.Frame f) => f.whichKind().name;

/// Przepuszcza ramki między dwoma węzłami; `cutAfter` = ile ramek dostarczyć, zanim łącze zerwie.
Future<Pumped> pump(Node a, Node b, {int? cutAfter, int? maxBytesA, int maxBytesB = 0, int nowMs = t0}) async {
  final p = Pumped(Session(), Session());
  final qa = Queue<pb.Frame>()..add(p.sb.start(b, maxBytes: maxBytesB));
  final qb = Queue<pb.Frame>()..add(p.sa.start(a, maxBytes: maxBytesA ?? 0));
  p.trace
    ..add('A>${_name(qb.first)}')
    ..add('B>${_name(qa.first)}');
  while (qa.isNotEmpty || qb.isNotEmpty) {
    if (cutAfter != null && p.delivered >= cutAfter) break;
    if (qa.isNotEmpty) {
      final f = qa.removeFirst();
      p.delivered++;
      p.toA.add(f);
      final o = await p.sa.onFrame(a, f, Via.nearby, nowMs);
      for (final x in o.frames) {
        qb.add(x);
        p.trace.add('A>${_name(x)}');
      }
    }
    if (cutAfter != null && p.delivered >= cutAfter) break;
    if (qb.isNotEmpty) {
      final f = qb.removeFirst();
      p.delivered++;
      p.toB.add(f);
      final o = await p.sb.onFrame(b, f, Via.nearby, nowMs);
      for (final x in o.frames) {
        qa.add(x);
        p.trace.add('B>${_name(x)}');
      }
    }
  }
  return p;
}

Set<String> keys(Node n) {
  final s = <String>{};
  n.store.replay((e) => s.add('${e.author[0]}:${e.seq}'));
  return s;
}

void main() {
  test('dwa węzły z rozłącznymi zbiorami: zbieżność po jednej sesji, bez zakresów bezpośrednich', () async {
    final a = makeNode('A', 1);
    final b = makeNode('B', 2);
    await seed(a, [for (var s = 1; s <= 30; s++) makeEvent(10, s, 23, counter: s), makeEvent(10, 31, 40)]);
    await seed(b, [for (var s = 1; s <= 20; s++) makeEvent(20, s, 14, counter: s), makeEvent(20, 21, 41)]);
    final p = await pump(a, b);
    expect(p.sa.isDone && p.sb.isDone, isTrue);
    expect(a.store.meshHave(), b.store.meshHave());
    expect(keys(a).length, 30 + 1 + 20 + 1 - 1); // A nie dostał serwerowego B; B nie dostał bezpośredniego A
    expect(keys(b).contains('10:31'), isFalse);
    expect(keys(a).contains('20:21'), isFalse);
    expect(p.sa.stats.eventsAccepted, 20);
    expect(p.sb.stats.eventsAccepted, 30);
    // Liczniki: bajty na łączu i przed kompresją są policzone, a paczka mniejsza niż surowa.
    expect(p.sb.stats.batchRawIn, greaterThan(p.sb.stats.batchWireIn - 1));
    expect(p.sa.stats.batchWireOut, p.sb.stats.batchWireIn);
    expect(p.sa.stats.batchRawOut, p.sb.stats.batchRawIn);
    expect(p.sa.stats.wireBytesOut, p.sb.stats.wireBytesIn);
    // Raport przeskoku zapisany u odbiorcy.
    expect(b.store.hopsForPeer(author8(99)), isNotEmpty);
  });

  test('kontakt bez zmian kończy się na Hello + Done, łącznie ≤ 100 B', () async {
    final a = makeNode('Telefon A', 1);
    final b = makeNode('Telefon B', 2);
    final common = [for (var s = 1; s <= 5; s++) makeEvent(10, s, 23, counter: s)];
    await seed(a, common);
    await seed(b, common);
    final p = await pump(a, b);
    expect(p.trace.toSet(), {'A>hello', 'A>done', 'B>hello', 'B>done'});
    expect(p.trace.length, 4);
    expect(p.sa.stats.wireBytesOut + p.sb.stats.wireBytesOut, lessThanOrEqualTo(100));
    expect(p.sa.isDone && p.sb.isDone, isTrue);
  });

  test('known_peer_hash: przy drugim kontakcie strona o niezmienionym stanie nie wysyła Have', () async {
    final a = makeNode('A', 1);
    final b = makeNode('B', 2);
    await seed(a, [makeEvent(10, 1, 23), makeEvent(10, 2, 23)]);
    await seed(b, [makeEvent(20, 1, 14)]);
    final first = await pump(a, b);
    expect(first.trace.where((t) => t.endsWith('>have')).length, 2);
    // B dostaje nowe zdarzenie skądinąd; A bez zmian.
    await seed(b, [makeEvent(30, 1, 23)]);
    final second = await pump(a, b);
    expect(second.trace.contains('A>have'), isFalse, reason: 'B pamięta stan A');
    expect(second.trace.contains('B>have'), isTrue);
    expect(a.store.meshHave(), b.store.meshHave());
  });

  test('zerwanie po dowolnej ramce i ponowna sesja kończą się zbieżnością bez dubli', () async {
    for (var cut = 0; cut < 9; cut++) {
      final a = makeNode('A', 1);
      final b = makeNode('B', 2);
      await seed(a, [for (var s = 1; s <= 12; s++) makeEvent(10, s, 23, counter: s)]);
      await seed(b, [for (var s = 1; s <= 9; s++) makeEvent(20, s, 14, counter: s)]);
      await pump(a, b, cutAfter: cut);
      final p = await pump(a, b);
      expect(p.sa.isDone && p.sb.isDone, isTrue, reason: 'cut=$cut');
      expect(a.store.meshHave(), b.store.meshHave(), reason: 'cut=$cut');
      expect(keys(a), keys(b));
      expect(keys(a).length, 21);
    }
  });

  test('krótki kontakt: przy max_bytes na 2 zdarzenia dochodzą dwa o najwyższym priorytecie', () async {
    final a = makeNode('A', 1);
    final b = makeNode('B', 2);
    await seed(a, [
      for (var s = 1; s <= 6; s++) makeEvent(10, s, 23, counter: s), // czat: klasa 4
      makeEvent(11, 1, 14), // potrzeba: klasa 1
      makeEvent(12, 1, 11), // KeyRevoked: klasa 0
    ]);
    final all = a.store.missingFor(Have(), t0, 0);
    final limit = wireCost(all[0]) + wireCost(all[1]);
    final p = await pump(a, b, maxBytesB: limit);
    expect(p.sb.stats.eventsAccepted, 2);
    expect(keys(b), {'12:1', '11:1'});
  });

  test('zdarzenie z nieważnym podpisem: odrzucone, reszta przyjęta, nie idzie dalej', () async {
    final a = makeNode('A', 1);
    final b = makeNode('B', 2);
    final c = makeNode('C', 3);
    // A ma dobre zdarzenia i jedno zepsute, które jego (zbyt łatwa) atrapa wpuściła lokalnie.
    final fvA = FakeVerifier();
    final aa = makeNode('A', 1, verifier: fvA);
    await seed(aa, [makeEvent(10, 1, 23), makeEvent(10, 3, 23)]);
    // Zepsute zdarzenie wprowadzamy bezpośrednio do magazynu A przez atrapę, która je przepuszcza.
    final lax = _LaxVerifier();
    final aLax = makeNode('A', 1, verifier: lax, store: aa.store);
    await aLax.ingest(makeEvent(10, 2, 23, bad: true), Via.local, Origin.local, t0);
    expect(keys(aa).length, 3);
    final p = await pump(aa, b);
    expect(keys(b), {'10:1', '10:3'});
    expect(p.sb.stats.eventsRejected, 1);
    expect(p.sb.stats.rejectedByReason[Reject.badSignature.code], 1);
    // B nie przekazuje zepsutego dalej do C.
    await pump(b, c);
    expect(keys(c), {'10:1', '10:3'});
    expect(a.store.have().isEmpty, isTrue); // sanity: pierwszy A nietknięty
  });

  test('łańcuch A–B–C: zdarzenie z A dociera do C przez B', () async {
    final a = makeNode('A', 1);
    final b = makeNode('B', 2);
    final c = makeNode('C', 3);
    await seed(a, [makeEvent(10, 1, 14)]);
    await pump(a, b);
    await pump(b, c);
    expect(keys(c), {'10:1'});
  });

  test('Hello niesie dict zgodnie z obsługiwaną wersją słownika', () {
    final a = makeNode('A', 1);
    final f = Session().start(a);
    expect(f.hello.dict, advertisedDictVersion);
    expect(f.hello.proto, 1);
    expect(f.hello.haveHash.length, 8);
  });
}

class _LaxVerifier implements Verifier {
  final FakeVerifier _inner = FakeVerifier();
  @override
  Future<Verified> verify(pb.SignedEvent ev, int nowMs, Origin origin) async {
    final clean = pb.SignedEvent(body: ev.body, sig: List.filled(64, 1));
    final v = await _inner.verify(clean, nowMs, origin);
    return Verified(
      author: v.author,
      seq: v.seq,
      hlc: v.hlc,
      ttlS: v.ttlS,
      body: v.body,
      cls: v.cls,
      scope: v.scope,
      kind: v.kind,
      raw: ev, // zachowuje zepsuty podpis w zapisie
    );
  }

  @override
  void apply(Verified v) {}
}
