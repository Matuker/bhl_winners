// Główne scenariusze M2 na prawdziwych kluczach demo i `Trust` z M1.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/core/codec.dart';
import 'package:sztafeta/core/crypto.dart';
import 'package:sztafeta/core/hlc.dart';
import 'package:sztafeta/core/store.dart';
import 'package:sztafeta/core/sync_client.dart';
import 'package:sztafeta/core/trust.dart';
import 'package:sztafeta/gen/sztafeta.pb.dart' as pb;

import 'm2_real.dart';
import 'm2_support.dart';

void main() {
  late Real real;
  setUp(() async {
    real = await Real.create();
    await real.hqNode();
  });

  test('dwa węzły z rozłącznymi zbiorami: zbieżność po jednej sesji', () async {
    final a = await real.phone('A', 1);
    final b = await real.phone('B', 2);
    for (var i = 0; i < 12; i++) {
      await real.chat(a, real.driver, 'wiadomosc $i');
    }
    await real.need(b);
    await real.need(b, qty: 5);
    final p = await pump(a, b);
    expect(p.sa.isDone && p.sb.isDone, isTrue);
    expect(a.store.meshHave(), b.store.meshHave());
    expect(keys(a), keys(b));
    expect(p.sb.stats.eventsAccepted, 12);
    expect(p.sa.stats.eventsAccepted, 2);
    expect(p.sa.stats.eventsRejected + p.sb.stats.eventsRejected, 0);
    var via = <Via>{};
    b.store.replay((e) {
      if (e.author[0] == real.driver.authorId[0]) via.add(e.via);
    });
    expect(via, {Via.nearby});
  });

  test('łańcuch A–B–C (A i C się nie widzą): zdarzenie z A dociera do C przez B', () async {
    final a = await real.phone('A', 1);
    final b = await real.phone('B', 2);
    final c = await real.phone('C', 3);
    await real.chat(a, real.driver, 'z A');
    await pump(a, b);
    await pump(b, c);
    expect(keys(c), keys(a));
    expect(keys(c).length, 4);
  });

  test('kontakt bez zmian: Hello + Done, łącznie ≤ 100 B', () async {
    final a = await real.phone('Telefon A', 1);
    final b = await real.phone('Telefon B', 2);
    await real.chat(a, real.driver, 'x');
    await pump(a, b);
    final again = await pump(a, b);
    expect(again.trace.length, 4);
    expect(again.trace.toSet(), {'A>hello', 'A>done', 'B>hello', 'B>done'});
    expect(again.sa.stats.wireBytesOut + again.sb.stats.wireBytesOut, lessThanOrEqualTo(100));
  });

  test('zdarzenie z nieważnym podpisem: odrzucone, nie idzie dalej', () async {
    final a = await real.phone('A', 1);
    final b = await real.phone('B', 2);
    final c = await real.phone('C', 3);
    await real.chat(a, real.driver, 'dobre');
    // Drugie zdarzenie ze zepsutym podpisem trafia do magazynu A „bokiem” (np. uszkodzona pamięć).
    final good = await signEvent(real.driver, 2, Hlc.of(t0, 9), 0, (x) => x.chat = pb.ChatMessage(text: 'zle'));
    final v = await a.verifier.verify(good, t0, Origin.local);
    final sig = Uint8List.fromList(good.sig)..[0] ^= 0xff;
    a.store.insert(
      Verified(
        author: v.author,
        seq: v.seq,
        hlc: v.hlc,
        ttlS: v.ttlS,
        body: v.body,
        cls: v.cls,
        scope: v.scope,
        kind: v.kind,
        raw: pb.SignedEvent(body: good.body, sig: sig),
      ),
      Via.local,
      t0,
    );
    final p = await pump(a, b);
    expect(p.sb.stats.eventsRejected, 1);
    expect(p.sb.stats.rejectedByReason[Reject.badSignature.code], 1);
    expect(b.store.have().contains(real.driver.authorId, 2), isFalse);
    expect(b.store.have().contains(real.driver.authorId, 1), isTrue);
    // B nie przekazuje zepsutego zdarzenia dalej.
    await pump(b, c);
    expect(c.store.have().contains(real.driver.authorId, 2), isFalse);
    expect(c.store.have().contains(real.driver.authorId, 1), isTrue);
  });

  test('StockSet nie idzie meshem, a idzie do serwera', () async {
    final w = await real.phone('Magazyn', 1);
    final b = await real.phone('B', 2);
    await real.stock(w);
    await real.chat(w, real.driver, 'mesh');
    final p = await pump(w, b);
    expect(p.sa.stats.eventsSent, 1);
    var kinds = <int>[];
    b.store.replay((e) => kinds.add(e.kind));
    expect(kinds.contains(40), isFalse);
    expect(w.store.meshHave().contains(real.warehouse.authorId, 1), isFalse);

    // Do serwera: bramą jest telefon magazyniera.
    final server = real.node('Serwer', 99);
    for (final g in real.grantEvents) {
      await server.ingest(g, Via.http, Origin.gateway, t0);
    }
    await real.announce(server, 'komunikat sztabu');
    final client = SyncClient();
    var rounds = 0;
    var again = true;
    while (again && rounds < 5) {
      final req = client.buildRequest(w, t0);
      final resp = await serverHandle(server, req, t0);
      again = await client.applyResponse(w, resp, t0);
      rounds++;
    }
    expect(again, isFalse);
    expect(rounds, lessThanOrEqualTo(3));
    expect(server.store.have().contains(real.warehouse.authorId, 1), isTrue, reason: 'StockSet dotarł do serwera');
    expect(w.store.have().contains(real.hq.authorId, 4), isTrue, reason: 'komunikat dotarł do telefonu');
    expect(w.store.meshHave(), server.store.meshHave());
    expect(client.pendingCount(w, t0), 0);
    expect(client.stats.eventsAccepted, greaterThan(0));
  });

  test('serwer nie dostaje zdarzeń zakresu serwer; telefon nie wysyła ich w żądaniu', () async {
    final w = await real.phone('Brama', 1);
    await real.chat(w, real.driver, 'x');
    final client = SyncClient();
    final r1 = client.buildRequest(w, t0);
    expect(r1.hasHave(), isTrue);
    expect(r1.hasBatch(), isFalse);
    expect(r1.hello.dict, 1);
  });

  group('wektory z prawdziwie podpisanych zdarzeń: podpisy weryfikuje Trust', () {
    Future<Trust> trustWithGrants(Real r) async {
      final trust = Trust(r.hq.publicKey);
      final hq = await r.hqNode();
      for (final g in r.grantEvents) {
        trust.apply(await trust.verify(g, t0, Origin.local));
      }
      expect(hq, isNotNull);
      return trust;
    }

    test('sync_order.json', () async {
      final o = jsonDecode(File('../testdata/vectors/sync_order.json').readAsStringSync()) as Map<String, dynamic>;
      final now = o['now_ms'] as int;
      // Wektor niesie nadanie tylko dla kierowcy; placówka i magazynier są nadani przez sztab demo.
      final trust = await trustWithGrants(real);
      final evs = (o['events'] as List).cast<Map<String, dynamic>>();
      // Nadania kluczy najpierw (są w wektorze, kind 10).
      final ordered = [...evs.where((e) => e['kind'] == 10), ...evs.where((e) => e['kind'] != 10)];
      var verified = 0;
      for (final e in ordered) {
        final raw = pb.SignedEvent(body: hexToBytes(e['body_hex'] as String), sig: hexToBytes(e['sig_hex'] as String));
        try {
          final v = await trust.verify(raw, now, Origin.local);
          trust.apply(v);
          verified++;
        } on RejectException catch (x) {
          // Podpis i autor są poprawne (kontrola 2 i 3 przeszły), a dozwolone są tylko dwa odrzucenia
          // zależne od polityki — te same, co w Rust (`Trust::verify`):
          // - zdarzenie z ttl_s, które w tym momencie już wygasło (expired),
          // - zdarzenia, które wektor (służy kolejności, nie autoryzacji) zawiera wbrew tabeli ról:
          //   StockSet magazyniera 1 dla punktu 10 (kind 40) i VehicleAvail od sztabu (kind 43) — unauthorized;
          //   odrzucenie po kontroli podpisu (3), więc podpis jest dobry.
          final ttl = e['ttl_s'] as int;
          final exp = ttl == 0 ? 0 : ((e['hlc'] as int) >> 16) + ttl * 1000;
          final id = '${e['author']}:${e['seq']}';
          if (e['kind'] == 40 || e['kind'] == 43) {
            expect(x.reason, Reject.unauthorized, reason: id);
          } else {
            expect(x.reason, Reject.expired, reason: id);
            expect(exp != 0 && now >= exp, isTrue, reason: id);
          }
        }
      }
      expect(verified, evs.length - 3, reason: 'odrzucone: wygasłe (1) i niezgodne z tabelą ról (2)');
    });

    test('sync_compress.json', () async {
      final o = jsonDecode(File('../testdata/vectors/sync_compress.json').readAsStringSync()) as Map<String, dynamic>;
      final trust = await trustWithGrants(real);
      for (final c in (o['cases'] as List).cast<Map<String, dynamic>>()) {
        for (final e in (c['events'] as List).cast<Map<String, dynamic>>()) {
          final raw = pb.SignedEvent(body: hexToBytes(e['body_hex'] as String), sig: hexToBytes(e['sig_hex'] as String));
          try {
            await trust.verify(raw, 1780000000000, Origin.local);
          } on RejectException catch (x) {
            // Zasady zaufania mogą odrzucić (np. wygasłe); podpis ma być dobry.
            expect(x.reason, isNot(Reject.badSignature), reason: c['name'] as String);
            expect(x.reason, isNot(Reject.malformed), reason: c['name'] as String);
            expect(x.reason, isNot(Reject.unknownAuthor), reason: c['name'] as String);
          }
        }
      }
    });
  });

  test('replay daje komplet dla projekcji: zdarzenie, via i receivedMs', () async {
    final a = await real.phone('A', 1);
    final b = await real.phone('B', 2);
    await real.chat(a, real.driver, 'projekcja');
    await pump(a, b, nowMs: t0 + 5000);
    StoredEvent? got;
    b.store.replay((e) {
      if (e.kind == 23) got = e;
    });
    expect(got, isNotNull);
    expect(got!.via, Via.nearby);
    expect(got!.receivedMs, t0 + 5000);
    expect(got!.body.chat.text, 'projekcja');
    expect(got!.verified.author, real.driver.authorId);
    expect(got!.verified.raw.sig.length, 64);
  });
}
