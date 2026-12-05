import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/core/compress.dart';
import 'package:sztafeta/core/ranges.dart';
import 'package:sztafeta/core/sync_client.dart';
import 'package:sztafeta/gen/sztafeta.pb.dart' as pb;

import 'm2_support.dart';

const t0 = 1780000001000;

void main() {
  test('pierwsze żądanie: Hello z have_hash i pełne Have, bez paczki; druga runda niesie paczkę', () async {
    final n = makeNode('Brama', 1);
    await seed(n, [
      for (var s = 1; s <= 4; s++) makeEvent(10, s, 23, counter: s),
      makeEvent(10, 5, 40), // bezpośredni: idzie do serwera
      makeEvent(10, 6, 41), // serwerowy: nigdy
    ]);
    final c = SyncClient();
    final r1 = c.buildRequest(n, t0);
    expect(r1.hello.haveHash, n.store.have().hash());
    expect(r1.hello.dict, advertisedDictVersion);
    expect(r1.hasHave(), isTrue);
    expect(r1.hasBatch(), isFalse);
    expect(c.pendingCount(n, t0), 5);

    // Serwer: pusty, prosi o Have i podaje własne (puste) Have.
    final srv = Have();
    final resp = pb.SyncResponse(haveHash: srv.hash(), have: srv.toProto(), needHave: true);
    expect(await c.applyResponse(n, resp, t0), isTrue);

    final r2 = c.buildRequest(n, t0);
    expect(r2.hasBatch(), isTrue);
    final sent = decodeBatch(r2.batch).map((e) => eventKeyOf(e)!.seq).toSet();
    expect(sent, {1, 2, 3, 4, 5});
    expect(c.stats.eventsSent, 5);
    expect(c.stats.batchRawOut, greaterThan(0));
  });

  test('odpowiedź z paczką z serwera: zdarzenia zapisane, kolejna runda gdy more', () async {
    final n = makeNode('Brama', 1);
    final c = SyncClient();
    c.buildRequest(n, t0);
    final batch = encodeBatch([makeEvent(20, 1, 14), makeEvent(20, 2, 14)], 0);
    final resp = pb.SyncResponse(haveHash: Have().hash(), batch: batch, more: true);
    expect(await c.applyResponse(n, resp, t0), isTrue);
    expect(n.store.have().rangesOf(author8(20))!.toPairs(), [(1, 2)]);
    expect(c.stats.eventsAccepted, 2);
  });

  test('zdarzenie odrzucone w paczce z serwera jest liczone z przyczyną', () async {
    final n = makeNode('Brama', 1);
    final c = SyncClient();
    c.buildRequest(n, t0);
    final batch = encodeBatch([makeEvent(20, 1, 14, bad: true), makeEvent(20, 2, 14)], 0);
    await c.applyResponse(n, pb.SyncResponse(haveHash: Have().hash(), batch: batch), t0);
    expect(c.stats.eventsRejected, 1);
    expect(c.stats.eventsAccepted, 1);
    expect(n.store.have().contains(author8(20), 1), isFalse);
  });
}
