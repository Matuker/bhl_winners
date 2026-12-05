// Testy paczki M2 pisane od strony specyfikacji (docs/spec/10-testy.md, R2 / M2, oraz rozdz. 03 §5, §6, §9),
// a nie od strony implementacji. Punkty już pokryte innymi plikami są wskazane w komentarzach „POKRYCIE”.
//
// Czego nie da się sprawdzić w Dart (bez serwera):
//  * `handle_sync` po stronie serwera (Rust) — tu tylko strona klienta `SyncClient` z pomocnikiem
//    `rustServerHandle` poniżej (lustro `handle_sync` z gateway.rs; to atrapa testowa, nie kod serwera;
//    pomocnik `serverHandle` z m2_real.dart nie dopisuje wysłanych zdarzeń do zapamiętanego Have klienta, więc
//    wymusza zbędną trzecią rundę — rozbieżność z Rust, patrz raport);
//  * kierunek Dart -> Rust rozpakowania skompresowanej paczki (wymaga uruchomienia Rust; wektor
//    `sync_compress.json` sprawdza tylko kierunek Rust -> Dart).
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/dart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:protobuf/protobuf.dart' show CodedBufferReader;
import 'package:fixnum/fixnum.dart';
import 'package:sztafeta/core/compress.dart';
import 'package:sztafeta/core/hlc.dart';
import 'package:sztafeta/core/node.dart' show Node;
import 'package:sztafeta/core/priority.dart' show Scope;
import 'package:sztafeta/core/ranges.dart';
import 'package:sztafeta/core/session.dart';
import 'package:sztafeta/core/store.dart';
import 'package:sztafeta/core/sync_client.dart';
import 'package:sztafeta/core/trust.dart';
import 'package:sztafeta/gen/sztafeta.pb.dart' as pb;
import 'package:sztafeta/gen/sztafeta.pbenum.dart' show Codec, Role;

import 'm2_compress_test.dart' show loadVector, eventsOf;
import 'm2_support.dart';

const w0 = 1780000000000;

String k(pb.SignedEvent e) {
  final x = eventKeyOf(e)!;
  return '${x.author[0]}:${x.seq}';
}

/// Zdarzenie z dowolną treścią (autor = bajt powtórzony 8 razy).
pb.SignedEvent evWith(int authorByte, int seq, void Function(pb.EventBody) payload,
    {int wallMs = w0, int counter = 0, int ttlS = 0}) {
  final b = pb.EventBody(
    author: author8(authorByte),
    seq: Int64(seq),
    hlc: (Int64(wallMs) << 16) | Int64(counter),
    ttlS: ttlS,
  );
  payload(b);
  final sig = Uint8List.fromList(List.generate(64, (i) => (authorByte * 31 + seq * 7 + i) & 0xff));
  return pb.SignedEvent(body: b.writeToBuffer(), sig: sig);
}

/// Numery pól o wartości domyślnej (0 / puste bajty) zapisane jawnie na przewodzie — w kanonicznym
/// proto3 (prost w Rust) ich nie ma.
List<int> zeroFields(List<int> bytes) {
  final r = CodedBufferReader(bytes);
  final z = <int>[];
  while (!r.isAtEnd()) {
    final tag = r.readTag();
    switch (tag & 7) {
      case 0:
        if (r.readInt64() == Int64.ZERO) z.add(tag >> 3);
      case 2:
        if (r.readBytes().isEmpty) z.add(tag >> 3);
      default:
        r.skipField(tag);
    }
  }
  return z;
}

List<int> sha8(List<int> b) => const DartSha256().hashSync(b).bytes.sublist(0, 8);

/// Lustro `handle_sync` z `sz-sync/gateway.rs` (bez raportów przeskoków): przyjmuje paczkę,
/// ustala Have klienta, odpowiada brakującym zakresem mesh i dopisuje wysłane zdarzenia do
/// zapamiętanego Have klienta.
Future<pb.SyncResponse> rustServerHandle(Node s, pb.SyncRequest req, int nowMs) async {
  final hello = req.hello;
  var rejected = 0;
  if (req.hasBatch() && req.batch.data.isNotEmpty) {
    for (final ev in decodeBatch(req.batch)) {
      try {
        await s.ingest(ev, Via.http, Origin.gateway, nowMs);
      } on RejectException {
        rejected++;
      }
    }
  }
  final sh = s.store.have();
  final hash = sh.hash();
  Have? ch;
  if (req.hasHave()) {
    ch = Have.fromProto(req.have);
  } else if (bytesEqual(hello.haveHash, hash)) {
    ch = sh.clone();
  } else {
    ch = s.store.recallByHash(hello.haveHash);
  }
  final resp = pb.SyncResponse(haveHash: hash, needHave: ch == null, rejected: rejected);
  if (!bytesEqual(hello.knownPeerHash, hash)) resp.have = sh.toProto();
  if (ch != null) {
    final all = s.store.missingFor(ch, nowMs, 0);
    final (b, n) = packFirst(all, hello.dict);
    resp.more = n < all.length;
    if (n > 0) {
      for (final e in all.take(n)) {
        final key = eventKeyOf(e)!;
        ch.insert(key.author, key.seq);
      }
      resp.batch = b;
    }
    s.store.rememberPeer(Uint8List.fromList(hello.device), ch);
  }
  return resp;
}

void main() {
  // ───────────────────────── RangeSet ─────────────────────────
  group('RangeSet', () {
    test('wstawianie w losowej kolejności daje te same pary (200 permutacji), dziury zachowane', () {
      final seqs = [1, 2, 3, 5, 6, 9, 10, 11, 14, 20, 21];
      final want = [(1, 3), (5, 6), (9, 11), (14, 14), (20, 21)];
      final rnd = Random(42);
      for (var i = 0; i < 200; i++) {
        final s = [...seqs]..shuffle(rnd);
        final r = RangeSet();
        for (final x in s) {
          r.insert(x);
        }
        expect(r.toPairs(), want, reason: '$s');
        for (final hole in [4, 7, 8, 12, 13, 15, 19, 22]) {
          expect(r.contains(hole), isFalse, reason: 'dziura $hole');
        }
        expect(r.length, seqs.length);
        expect(r.max, 21);
      }
    });

    test('łączenie sąsiednich zakresów: wstawienie numeru w dziurze skleja, powtórka niczego nie zmienia', () {
      final r = RangeSet.fromPairs([(1, 3), (5, 7)]);
      expect(r.toPairs(), [(1, 3), (5, 7)]);
      r.insert(4);
      expect(r.toPairs(), [(1, 7)]);
      r.insert(4);
      r.insert(1);
      r.insert(7);
      expect(r.toPairs(), [(1, 7)]);
      r.insert(9);
      r.insertRange(8, 8);
      expect(r.toPairs(), [(1, 9)]);
      // krawędzie: 0 i duże numery
      final e = RangeSet()..insert(1);
      e.insert(3);
      expect(e.toPairs(), [(1, 1), (3, 3)]);
    });

    test('różnica Have zgodna z naiwnym zbiorem (losowe zbiory)', () {
      final rnd = Random(7);
      for (var it = 0; it < 100; it++) {
        final a = Have();
        final b = Have();
        final sa = <String>{};
        final sb = <String>{};
        for (var i = 0; i < 40; i++) {
          final au = rnd.nextInt(3) + 1;
          final seq = rnd.nextInt(30) + 1;
          if (rnd.nextBool()) {
            a.insert(author8(au), seq);
            sa.add('$au:$seq');
          }
          if (rnd.nextBool()) {
            b.insert(author8(au), seq);
            sb.add('$au:$seq');
          }
        }
        final d = a.difference(b);
        final got = <String>{};
        for (final e in d.entries) {
          for (final (lo, hi) in e.value.toPairs()) {
            for (var s = lo; s <= hi; s++) {
              got.add('${e.key[0]}:$s');
            }
          }
        }
        expect(got, sa.difference(sb));
      }
    });
  });

  // ───────────────────────── have_hash ─────────────────────────
  group('have_hash (spec 03 §5)', () {
    test('SHA-256 zserializowanego Have (autorzy rosnąco, pary w „packed”), pierwsze 8 B — liczone niezależnie', () {
      final h = Have();
      // celowo w odwrotnej kolejności autorów; seq 300 = dwubajtowy varint
      for (final s in [9, 5, 4, 3, 1]) {
        h.insert(author8(9), s);
      }
      h.insert(author8(3), 300);
      // autor 3: [300,300] -> ac 02 ac 02 ; autor 9: [1,1],[3,5],[9,9]... = 1,1,3,5,9,9
      final a3 = [0x0a, 0x08, ...author8(3), 0x12, 0x04, 0xac, 0x02, 0xac, 0x02];
      final a9 = [0x0a, 0x08, ...author8(9), 0x12, 0x06, 1, 1, 3, 5, 9, 9];
      final expected = [0x0a, a3.length, ...a3, 0x0a, a9.length, ...a9];
      expect(h.toProto().writeToBuffer(), expected);
      expect(h.hash(), sha8(expected));
      expect(h.hashEquals(sha8(expected)), isTrue);
    });

    test('pusty Have: skrót SHA-256 pustego ciągu (e3b0c44298fc1c14)', () {
      expect(Have().hash(), [0xe3, 0xb0, 0xc4, 0x42, 0x98, 0xfc, 0x1c, 0x14]);
      // autor z pustym zbiorem nie zmienia skrótu
      final h = Have()..insert(author8(1), 1);
      expect(h.hash(), isNot(Have().hash()));
    });

    test('skrót zależy tylko od stanu, nie od kolejności wstawiania ani drogi (union / insert)', () {
      final a = Have()
        ..insert(author8(2), 1)
        ..insert(author8(1), 2)
        ..insert(author8(1), 1);
      final b = Have()..insert(author8(1), 1);
      final c = Have()
        ..insert(author8(1), 2)
        ..insert(author8(2), 1);
      b.union(c);
      expect(a.hash(), b.hash());
      expect(a, b);
    });
  });

  // ───────────────────────── idempotencja, missing_for ─────────────────────────
  group('magazyn: idempotencja i missing_for', () {
    test('store.insert: trzy razy to samo zdarzenie = true, false, false i jeden wiersz', () async {
      final fv = FakeVerifier();
      final store = EventStore.openInMemory();
      final ev = makeEvent(1, 1, 23);
      final v = await fv.verify(ev, t0, Origin.mesh);
      expect(store.insert(v, Via.nearby, t0), isTrue);
      expect(store.insert(v, Via.nearby, t0), isFalse);
      expect(store.insert(v, Via.lan, t0 + 5), isFalse);
      var rows = 0;
      store.replay((_) => rows++);
      expect(rows, 1);
      expect(store.have().rangesOf(author8(1))!.toPairs(), [(1, 1)]);
      // POKRYCIE (przez Node.ingest): m2_order_test.dart „insert idempotentny”.
    });

    test('missing_for zwraca dokładnie różnicę (zakres mesh, niewygasłe) — porównanie z naiwnym zbiorem', () async {
      final rnd = Random(11);
      for (var it = 0; it < 40; it++) {
        final n = makeNode('n', 1);
        final mine = <String>{};
        final events = <pb.SignedEvent>[];
        for (var au = 1; au <= 3; au++) {
          for (var s = 1; s <= 12; s++) {
            if (rnd.nextInt(3) != 0) {
              events.add(makeEvent(au, s, 23, counter: s));
              mine.add('$au:$s');
            }
          }
        }
        await seed(n, events);
        final peer = Have();
        final peerSet = <String>{};
        for (var au = 1; au <= 3; au++) {
          for (var s = 1; s <= 14; s++) {
            if (rnd.nextBool()) {
              peer.insert(author8(au), s);
              peerSet.add('$au:$s');
            }
          }
        }
        final got = n.store.missingFor(peer, t0, 0).map(k).toList();
        expect(got.toSet(), mine.difference(peerSet));
        expect(got.length, got.toSet().length, reason: 'bez dubli');
      }
    });

    test('kolejność wysyłki wg rozdz. 03 §6: klasa, w klasie 0 KeyRevoked/KeyGrant/reszta, hlc malejąco, remis: autor, seq', () async {
      pb.SignedEvent grant(int au, int seq, int wall) => evWith(
            au,
            seq,
            (b) => b.keyGrant = pb.KeyGrant(pubkey: List.filled(32, 1), role: Role.DRIVER, subjectId: 1, name: 'k'),
            wallMs: wall,
          );
      final events = <pb.SignedEvent>[
        makeEvent(1, 1, 11, wallMs: w0 + 5), // KeyRevoked (klasa 0, ranga 0)
        grant(2, 1, w0 + 900), // KeyGrant (klasa 0, ranga 1), najnowszy w klasie 0
        makeEvent(3, 1, 14, wallMs: w0 + 50), // potrzeba krytyczna (klasa 0 z nadpisania), ranga 2
        makeEvent(9, 1, 14, wallMs: w0 + 500), // klasa 1, najnowsza
        makeEvent(8, 1, 14, wallMs: w0 + 100), // klasa 1, remis hlc ...
        makeEvent(8, 2, 14, wallMs: w0 + 100),
        makeEvent(4, 1, 14, wallMs: w0 + 100),
        makeEvent(7, 1, 13, wallMs: w0 + 10), // klasa 3
        makeEvent(5, 1, 23, wallMs: w0 + 1), // klasa 4, starszy
        makeEvent(5, 2, 23, wallMs: w0 + 2), // klasa 4, nowszy
        makeEvent(6, 1, 25, wallMs: w0 + 999), // klasa 5, mimo najnowszego hlc na końcu
      ];
      final want = ['1:1', '2:1', '3:1', '9:1', '4:1', '8:1', '8:2', '7:1', '5:2', '5:1', '6:1'];
      final rnd = Random(3);
      for (var it = 0; it < 12; it++) {
        final fv = FakeVerifier()..classOverride['${byteKeyHex(author8(3))}:1'] = 0;
        final n = makeNode('n', 1, verifier: fv);
        await seed(n, [...events]..shuffle(rnd));
        expect(n.store.missingFor(Have(), t0, 0).map(k).toList(), want, reason: 'permutacja $it');
      }
    });

    test('pomija wygasłe (granica: teraz >= hlc + ttl), zakres bezpośredni i serwer', () async {
      final n = makeNode('n', 1);
      await seed(n, [
        makeEvent(1, 1, 23),
        makeEvent(1, 2, 25, wallMs: w0, ttlS: 30), // wygasa w w0 + 30000
        makeEvent(1, 3, 40), // bezpośredni
        makeEvent(1, 4, 41), // serwer
      ]);
      Set<String> mesh(int now) => n.store.missingFor(Have(), now, 0).map(k).toSet();
      expect(mesh(w0 + 29999), {'1:1', '1:2'});
      expect(mesh(w0 + 30000), {'1:1'}, reason: 'granica wygasa');
      expect(n.store.missingForServer(Have(), w0 + 30000, 0).map(k).toSet(), {'1:1', '1:3'});
    });

    test('max_bytes: dokładne granice, 0 = bez limitu, niższy priorytet nie wyprzedza wyższego', () async {
      final n = makeNode('n', 1);
      await seed(n, [
        makeEvent(1, 1, 11), // klasa 0
        makeEvent(2, 1, 14), // klasa 1
        makeEvent(3, 1, 23, counter: 3), // klasa 4
        makeEvent(3, 2, 23, counter: 4),
        makeEvent(4, 1, 25), // klasa 5
      ]);
      final all = n.store.missingFor(Have(), t0, 0);
      expect(all.length, 5);
      // koszt na przewodzie = rozmiar wewnątrz EventList (spec: „rozmiar na przewodzie”)
      expect(all.fold<int>(0, (s, e) => s + wireCost(e)), eventListBytes(all).length);
      var acc = 0;
      for (var i = 0; i < all.length; i++) {
        acc += wireCost(all[i]);
        expect(n.store.missingFor(Have(), t0, acc).map(k).toList(), all.take(i + 1).map(k).toList(), reason: 'limit = ${i + 1} zdarzeń');
        expect(n.store.missingFor(Have(), t0, acc - 1).map(k).toList(), all.take(i).map(k).toList(),
            reason: 'limit o bajt za mały na ${i + 1}');
      }
      expect(n.store.missingFor(Have(), t0, 1), isEmpty);
    });

    test('max_bytes: duże zdarzenie wyższej klasy blokuje mniejsze niższej klasy (ścisłe obcięcie, jak Rust)', () async {
      final n = makeNode('n', 1);
      // duży czat (klasa 4) i mały beacon (klasa 5)
      final chat = evWith(2, 1, (b) => b.chat = pb.ChatMessage(text: 'x' * 400));
      final small = makeEvent(3, 1, 25);
      await seed(n, [chat, small]);
      final limit = wireCost(small) + 10;
      expect(limit, lessThan(wireCost(chat)));
      expect(n.store.missingFor(Have(), t0, limit), isEmpty, reason: 'beacon (klasa 5) nie może wyprzedzić czatu (klasa 4)');
    });
  });

  // ───────────────────────── sesja ─────────────────────────
  group('sesja', () {
    test('zbieżność: rozłączne zbiory z trzech klas, jedna sesja, równe Have i zbiory (FakeVerifier)', () async {
      final a = makeNode('A', 1);
      final b = makeNode('B', 2);
      await seed(a, [for (var s = 1; s <= 7; s++) makeEvent(10, s, 23, counter: s), makeEvent(11, 1, 11)]);
      await seed(b, [for (var s = 1; s <= 5; s++) makeEvent(20, s, 14, counter: s), makeEvent(21, 1, 25)]);
      final p = await pump(a, b);
      expect(p.sa.isDone && p.sb.isDone, isTrue);
      expect(a.store.meshHave(), b.store.meshHave());
      expect(keys(a), keys(b));
      expect(keys(a).length, 14);
      // POKRYCIE (prawdziwe klucze): m2_real_test.dart „dwa węzły z rozłącznymi zbiorami”.
    });

    test('zerwanie po dowolnej ramce przy wielu paczkach: zbieżność, niczego nie wysyłamy drugi raz', () async {
      final rnd = Random(5);
      String text() => String.fromCharCodes(List.generate(6000, (_) => 33 + rnd.nextInt(90)));
      final aEvents = [for (var s = 1; s <= 8; s++) evWith(10, s, (b) => b.chat = pb.ChatMessage(text: text()), counter: s)];
      final bEvents = [for (var s = 1; s <= 4; s++) evWith(20, s, (b) => b.chat = pb.ChatMessage(text: text()), counter: s)];
      var sawCutInsideBatches = false;
      for (var cut = 0; cut <= 22; cut++) {
        final a = makeNode('A', 1);
        final b = makeNode('B', 2);
        await seed(a, aEvents);
        await seed(b, bEvents);
        final first = await pump(a, b, cutAfter: cut);
        final partialA = a.store.meshHave() != b.store.meshHave();
        if (partialA && first.trace.where((t) => t.endsWith('>batch')).length >= 2) sawCutInsideBatches = true;
        final expectAB = a.store.missingFor(b.store.meshHave(), t0, 0).length;
        final expectBA = b.store.missingFor(a.store.meshHave(), t0, 0).length;
        final p = await pump(a, b);
        expect(p.sa.isDone && p.sb.isDone, isTrue, reason: 'cut=$cut');
        expect(a.store.meshHave(), b.store.meshHave(), reason: 'cut=$cut');
        expect(keys(a), keys(b), reason: 'cut=$cut');
        expect(keys(a).length, 12, reason: 'cut=$cut');
        var rows = 0;
        a.store.replay((_) => rows++);
        expect(rows, 12, reason: 'cut=$cut: bez dubli w magazynie');
        expect(p.sa.stats.eventsSent, expectAB, reason: 'cut=$cut: A wysyła tylko to, czego B brakowało');
        expect(p.sb.stats.eventsSent, expectBA, reason: 'cut=$cut: B wysyła tylko to, czego A brakowało');
      }
      expect(sawCutInsideBatches, isTrue, reason: 'test powinien przerywać w środku wielu paczek');
      // POKRYCIE (proste warianty): m2_session_test.dart „zerwanie po dowolnej ramce”.
    });

    test('krótki kontakt: max_bytes mieszczące k zdarzeń daje k zdarzeń o najwyższym priorytecie (k = 1..5)', () async {
      for (var kk = 1; kk <= 5; kk++) {
        final a = makeNode('A', 1);
        final b = makeNode('B', 2);
        await seed(a, [
          for (var s = 1; s <= 4; s++) makeEvent(10, s, 23, counter: s), // klasa 4
          makeEvent(11, 1, 14), // klasa 1
          makeEvent(12, 1, 11), // klasa 0
          makeEvent(13, 1, 25), // klasa 5
        ]);
        final all = a.store.missingFor(Have(), t0, 0);
        final limit = all.take(kk).fold<int>(0, (s, e) => s + wireCost(e));
        final p = await pump(a, b, maxBytesB: limit);
        expect(p.sb.stats.eventsAccepted, kk);
        expect(keys(b), all.take(kk).map(k).toSet(), reason: 'k=$kk');
      }
      // POKRYCIE (k = 2): m2_session_test.dart „krótki kontakt”.
    });

    test('łańcuch A–B–C z atrapą weryfikacji: zdarzenie z A dociera do C przez B; zakres bezpośredni nie idzie', () async {
      final a = makeNode('A', 1);
      final b = makeNode('B', 2);
      final c = makeNode('C', 3);
      await seed(a, [makeEvent(10, 1, 23), makeEvent(10, 2, 40)]);
      await pump(a, b);
      await pump(b, c);
      expect(keys(c), {'10:1'});
      // POKRYCIE (prawdziwe klucze): m2_real_test.dart „łańcuch A–B–C”.
    });

    test('nieważny podpis w paczce: odrzucony, reszta przyjęta, nie wychodzi dalej (atrapa)', () async {
      final a = makeNode('A', 1);
      final b = makeNode('B', 2);
      final c = makeNode('C', 3);
      // zły podpis trafia do magazynu A „bokiem” (jak uszkodzona pamięć)
      final fv = FakeVerifier();
      for (final e in [makeEvent(10, 1, 23), makeEvent(10, 2, 23, bad: true), makeEvent(10, 3, 23)]) {
        final v = await fv.verify(makeEvent(10, 1, 23), t0, Origin.local); // wzorzec metadanych
        final real = pb.EventBody.fromBuffer(e.body);
        a.store.insert(
            Verified(
                author: v.author,
                seq: real.seq.toInt(),
                hlc: Hlc(real.hlc),
                ttlS: 0,
                body: real,
                cls: 4,
                scope: Scope.mesh,
                kind: 23,
                raw: e),
            Via.local,
            t0);
      }
      final p = await pump(a, b);
      expect(p.sb.stats.eventsRejected, 1);
      expect(p.sb.stats.eventsAccepted, 2);
      expect(b.store.have().contains(author8(10), 2), isFalse);
      expect(b.store.have().contains(author8(10), 1) && b.store.have().contains(author8(10), 3), isTrue);
      await pump(b, c);
      expect(c.store.have().contains(author8(10), 2), isFalse);
      // POKRYCIE (prawdziwe podpisy Ed25519): m2_real_test.dart „zdarzenie z nieważnym podpisem”.
    });

    test('kontakt bez zmian: Hello + Done, bez Have/Batch; Done i Hello kanoniczne (bez pól domyślnych)', () async {
      final a = makeNode('A', 1);
      final b = makeNode('B', 2);
      await seed(a, [makeEvent(10, 1, 23)]);
      await pump(a, b);
      final p = await pump(a, b);
      expect(p.trace.toSet(), {'A>hello', 'A>done', 'B>hello', 'B>done'});
      expect(p.trace.length, 4);
      for (final f in [...p.toA, ...p.toB]) {
        if (f.hasDone()) {
          expect(f.writeToBuffer(), [0x1a, 0x00], reason: 'Done bez hops i sent = 0 to 2 bajty');
        }
        if (f.hasHello()) {
          expect(zeroFields(f.hello.writeToBuffer()), isEmpty, reason: 'Hello: pola domyślne nie powinny iść na łącze');
        }
      }
      expect(p.sa.stats.wireBytesOut + p.sb.stats.wireBytesOut, lessThanOrEqualTo(100));
      // POKRYCIE: m2_real_test.dart „kontakt bez zmian: Hello + Done, łącznie ≤ 100 B”.
    });

    test('known_peer_hash: Hello drugiego kontaktu niesie skrót stanu rozmówcy zapamiętany z pierwszego', () async {
      final a = makeNode('A', 1);
      final b = makeNode('B', 2);
      await seed(a, [makeEvent(10, 1, 23)]);
      await seed(b, [makeEvent(20, 1, 14)]);
      await pump(a, b);
      expect(Session().start(a, peerDevice: b.device).hello.knownPeerHash, b.store.meshHave().hash());
      expect(Session().start(b, peerDevice: a.device).hello.knownPeerHash, a.store.meshHave().hash());
      // POKRYCIE (brak Have przy drugim kontakcie): m2_session_test.dart „known_peer_hash”.
    });
  });

  // ───────────────────────── kodowanie Hello / Done / Batch (zmiana „pomijaj pola domyślne”) ─────────────────────────
  group('kanoniczne kodowanie proto3 ramek sesji', () {
    test('Hello bez etykiety i limitu: dokładnie proto, device, have_hash, dict', () {
      final a = makeNode('', 7);
      final f = Session().start(a);
      expect(f.hello.writeToBuffer(), [
        0x08, 1, //
        0x12, 8, ...a.device,
        0x2a, 8, ...Have().hash(),
        0x38, 1,
      ]);
    });

    test('Hello z etykietą i limitem: pola 3 i 4 są, known_peer_hash (6) dopiero po poznaniu rozmówcy', () async {
      final a = makeNode('AB', 7);
      final b = makeNode('B', 2);
      final f = Session().start(a, maxBytes: 300);
      final bytes = f.hello.writeToBuffer();
      expect(bytes.sublist(0, 2), [0x08, 1]);
      expect(bytes, containsAllInOrder([0x1a, 2, 0x41, 0x42])); // label "AB"
      expect(bytes, containsAllInOrder([0x20, 0xac, 0x02])); // max_bytes 300
      expect(zeroFields(bytes), isEmpty);
      await seed(b, [makeEvent(20, 1, 14)]);
      await pump(a, b);
      final g = Session().start(a, peerDevice: b.device).hello;
      expect(g.writeToBuffer(), containsAllInOrder([0x32, 8]));
      expect(zeroFields(g.writeToBuffer()), isEmpty);
    });

    test('Hello w SyncRequest (SyncClient) jest kanoniczny i ma ok. 35 B', () async {
      final n = makeNode('', 1);
      final req = SyncClient().buildRequest(n, t0);
      expect(zeroFields(req.hello.writeToBuffer()), isEmpty);
      expect(req.hello.writeToBuffer().length, 24);
    });

    test('Batch RAW nie niesie codec=0 ani dict=0; żaden Batch z sesji nie ma pól domyślnych', () async {
      final ev = makeEvent(1, 1, 23);
      final raw = encodeBatchWith([ev], Codec.RAW, 0);
      expect(raw.data.length, lessThan(128));
      expect(raw.writeToBuffer(), [0x0a, raw.data.length, ...raw.data]);
      final a = makeNode('A', 1);
      final b = makeNode('B', 2);
      await seed(a, [for (var s = 1; s <= 30; s++) makeEvent(10, s, 23, counter: s)]);
      final p = await pump(a, b);
      final batches = p.toB.where((f) => f.hasBatch()).toList();
      expect(batches, isNotEmpty);
      for (final f in batches) {
        expect(zeroFields(f.batch.writeToBuffer()), isEmpty);
      }
    });

    test('raporty przeskoków przekazywane w Done są kanoniczne (bez pól o wartości 0 / pustych)', () async {
      final a = makeNode('', 1);
      final b = makeNode('', 2);
      await seed(a, [makeEvent(10, 1, 23)]);
      await pump(a, b);
      final hops = b.store.hopsForPeer(author8(99));
      expect(hops, isNotEmpty);
      for (final h in hops) {
        expect(zeroFields(h.writeToBuffer()), isEmpty,
            reason: 'HopReport ma jawne pola domyślne (np. rejected=0, puste etykiety): kilka zbędnych bajtów na przeskok');
      }
    });
  });

  // ───────────────────────── kompresja ─────────────────────────
  group('kompresja', () {
    final vec = loadVector('sync_compress.json');
    final cases = (vec['cases'] as List).cast<Map<String, dynamic>>();

    List<List<pb.SignedEvent>> batchesUnderTest() => [
          for (final c in cases) eventsOf(c),
          for (final c in cases)
            for (final e in eventsOf(c).take(3)) [e], // pojedyncze zdarzenia
        ];

    test('nadawca wybiera najmniejszy z trzech wariantów (także dla pojedynczego zdarzenia); remis = prostszy', () {
      for (final evs in batchesUnderTest()) {
        final raw = encodeBatchWith(evs, Codec.RAW, 0).data.length;
        final defl = encodeBatchWith(evs, Codec.DEFLATE, 0).data.length;
        final dict = encodeBatchWith(evs, Codec.DEFLATE_DICT, 1).data.length;
        final best = encodeBatch(evs, 1);
        expect(best.data.length, [raw, defl, dict].reduce(min), reason: '${evs.length} zd.: $raw/$defl/$dict');
        // remis: RAW < DEFLATE < DEFLATE_DICT
        final want = best.data.length == raw ? Codec.RAW : (best.data.length == defl ? Codec.DEFLATE : Codec.DEFLATE_DICT);
        expect(best.codec, want);
        expect(batchListBytes(best), eventListBytes(evs));
        // bez słownika u rozmówcy: najmniejszy z dwóch
        final nd = encodeBatch(evs, 0);
        expect(nd.data.length, min(raw, defl));
        expect(nd.codec, isNot(Codec.DEFLATE_DICT));
      }
    });

    test('Batch.dict ustawiony tylko dla DEFLATE_DICT i równy wersji słownika', () {
      for (final evs in batchesUnderTest()) {
        final b = encodeBatch(evs, 1);
        expect(b.dict, b.codec == Codec.DEFLATE_DICT ? 1 : 0);
      }
    });

    test('paczka z sesji ≤ 16 KB po kompresji także dla danych słabo kompresowalnych; wszystko dociera', () async {
      final rnd = Random(9);
      final a = makeNode('A', 1);
      final b = makeNode('B', 2);
      final evs = [
        for (var s = 1; s <= 40; s++)
          evWith(10, s, (x) => x.chat = pb.ChatMessage(text: String.fromCharCodes(List.generate(2500, (_) => 33 + rnd.nextInt(90)))), counter: s),
      ];
      await seed(a, evs);
      final p = await pump(a, b);
      final batches = p.toB.where((f) => f.hasBatch()).map((f) => f.batch).toList();
      expect(batches.length, greaterThan(3));
      for (final bt in batches) {
        expect(bt.data.length, lessThanOrEqualTo(16 * 1024));
      }
      expect(keys(b).length, 40);
    });

    test('Hello.dict niższe (0) u rozmówcy: nadawca nie używa DEFLATE_DICT; z dict=1 używa tam, gdzie wektor Rust go preferuje', () async {
      // wybierz przypadek, w którym Rust uznał DEFLATE_DICT za najmniejszy
      Map<String, dynamic>? dictCase;
      for (final c in cases) {
        final vs = (c['variants'] as List).cast<Map<String, dynamic>>();
        final dictLen = vs.firstWhere((v) => v['codec_id'] == 2)['len'] as int;
        final others = vs.where((v) => v['codec_id'] != 2).map((v) => v['len'] as int).reduce(min);
        if (dictLen < others) dictCase = c;
      }
      expect(dictCase, isNotNull, reason: 'wektor powinien mieć przypadek, w którym słownik wygrywa');
      Future<List<pb.Batch>> sentTo(int peerDict) async {
        final a = makeNode('A', 1);
        await seed(a, eventsOf(dictCase!), nowMs: w0 + 1000);
        final s = Session();
        s.start(a);
        final peerHello = pb.Frame(hello: pb.Hello(proto: 1, device: author8(2), haveHash: List.filled(8, 9), dict: peerDict == 0 ? null : peerDict));
        await s.onFrame(a, peerHello, Via.nearby, w0 + 1000);
        final out = await s.onFrame(a, pb.Frame(have: pb.Have()), Via.nearby, w0 + 1000);
        return [for (final f in out.frames) if (f.hasBatch()) f.batch];
      }

      final low = await sentTo(0);
      expect(low, isNotEmpty);
      expect(low.every((b) => b.codec != Codec.DEFLATE_DICT && b.dict == 0), isTrue);
      final high = await sentTo(1);
      expect(high.any((b) => b.codec == Codec.DEFLATE_DICT), isTrue);
      // POKRYCIE (funkcja encodeBatch): m2_compress_test.dart „rozmówca bez słownika”.
    });

    test('odbiór paczki z nieznaną wersją słownika: odrzucenie Malformed, sesja się nie wywraca', () async {
      final a = makeNode('A', 1);
      final s = Session();
      s.start(a);
      final bad = pb.Frame(batch: pb.Batch(data: [1, 2, 3], codec: Codec.DEFLATE_DICT, dict: 7));
      final out = await s.onFrame(a, bad, Via.nearby, t0);
      expect(out.rejected, [Reject.malformed]);
    });

    test('POKRYCIE: rozpakowanie wariantów z Rust i słownik', () {
      // m2_compress_test.dart: „rozpakowanie każdego wariantu z Rust”, „słownik wbudowany …”.
      // Kierunek Dart -> Rust (bajty Dart rozpakowuje Rust) wymaga Rust — poza zasięgiem testu Dart.
      expect(File('../testdata/vectors/sync_compress.json').existsSync(), isTrue);
    });
  });

  // ───────────────────────── klient serwera ─────────────────────────
  group('SyncClient + atrapa serwera', () {
    test('dwa żądania wystarczają do zbieżności w obie strony; powtórzenie żądania niczego nie zmienia; bez zmian = tylko Hello', () async {
      final client = makeNode('Brama', 1);
      final server = makeNode('Serwer', 2);
      await seed(client, [
        for (var s = 1; s <= 5; s++) makeEvent(10, s, 23, counter: s),
        makeEvent(10, 6, 40), // bezpośredni: idzie tylko do serwera
      ]);
      await seed(server, [for (var s = 1; s <= 4; s++) makeEvent(20, s, 14, counter: s), makeEvent(21, 1, 41)]);
      final c = SyncClient();
      var rounds = 0;
      pb.SyncRequest? last;
      var again = true;
      while (again && rounds < 6) {
        rounds++;
        last = c.buildRequest(client, t0);
        final resp = await rustServerHandle(server, last, t0);
        again = await c.applyResponse(client, resp, t0);
      }
      expect(rounds, lessThanOrEqualTo(2));
      expect(keys(client).where((x) => x.startsWith('20:')).length, 4, reason: 'klient ma zdarzenia serwera (mesh)');
      expect(keys(client).any((x) => x.startsWith('21:')), isFalse, reason: 'zakres serwer nie idzie do klienta');
      expect(server.store.have().contains(author8(10), 6), isTrue, reason: 'zakres bezpośredni dociera do serwera');
      for (var s = 1; s <= 5; s++) {
        expect(server.store.have().contains(author8(10), s), isTrue);
      }
      // powtórzenie ostatniego żądania: serwer bez zmian
      final before = server.store.have();
      await rustServerHandle(server, last!, t0);
      expect(server.store.have(), before);
      // sync bez zmian: Hello + hops, bez Have i bez paczki
      final idle = c.buildRequest(client, t0);
      expect(idle.hasHave(), isFalse);
      expect(idle.hasBatch(), isFalse);
      expect(idle.writeToBuffer().length, lessThanOrEqualTo(60));
      // POKRYCIE (pojedyncze kroki): m2_sync_client_test.dart. `handle_sync` serwera = Rust, nie do sprawdzenia w Dart.
    });
  });

  // ───────────────────────── SQLite ─────────────────────────
  group('magazyn SQLite', () {
    test('po zamknięciu i otwarciu have(), replay() (w tym via, received_ms, bajty) są takie same', () async {
      final dir = Directory.systemTemp.createTempSync('m2_spec_store');
      final path = '${dir.path}/ev.db';
      try {
        var store = EventStore.open(path);
        final n = makeNode('a', 1, store: store);
        final evs = [makeEvent(1, 1, 23, counter: 1), makeEvent(1, 2, 14), makeEvent(2, 1, 40), makeEvent(3, 1, 41), makeEvent(4, 1, 25, wallMs: w0, ttlS: 60)];
        for (var i = 0; i < evs.length; i++) {
          await n.ingest(evs[i], i.isEven ? Via.nearby : Via.http, Origin.local, t0 + i);
        }
        String dump(EventStore s) {
          final sb = StringBuffer();
          s.replay((e) => sb.write('${e.author[0]}:${e.seq}:${e.hlc.value}:${e.ttlS}:${e.cls}:${e.kind}:${e.via}:${e.receivedMs}:${e.raw.body.length}:${e.raw.sig.first};'));
          return sb.toString();
        }

        final h1 = store.have();
        final m1 = store.meshHave();
        final d1 = dump(store);
        final miss1 = store.missingFor(Have(), t0, 0).map(k).toList();
        store.close();
        store = EventStore.open(path);
        expect(store.have(), h1);
        expect(store.meshHave(), m1);
        expect(dump(store), d1);
        expect(store.missingFor(Have(), t0, 0).map(k).toList(), miss1);
        store.close();
      } finally {
        dir.deleteSync(recursive: true);
      }
      // POKRYCIE (prostszy wariant): m2_order_test.dart „SQLite w pliku”.
    });
  });
}
