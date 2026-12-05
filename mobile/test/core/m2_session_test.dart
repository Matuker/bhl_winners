
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/core/compress.dart';
import 'package:sztafeta/core/ranges.dart';
import 'package:sztafeta/core/session.dart';

import 'm2_support.dart';

void main() {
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

  test('Hello niesie dict = 1', () {
    final a = makeNode('A', 1);
    final f = Session().start(a);
    expect(f.hello.dict, 1);
    expect(f.hello.proto, 1);
    expect(f.hello.haveHash.length, 8);
  });
}

