// X2: zgodność klienta Dart z PRAWDZIWYM serwerem (`sz-server`).
// Uruchomienie (serwer na 127.0.0.1:18110, świeża baza):
//   SZ_SERVER=http://127.0.0.1:18110 flutter test test/conformance
// Bez SZ_SERVER cały plik jest pomijany, żeby zwykły `flutter test` nie wymagał serwera.
// Testy zmieniają stan serwera (zdarzenia, prośby o rolę): kierować tylko na serwer demonstracyjny.
import 'dart:convert';
import 'dart:io' show File, Platform;
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:protobuf/protobuf.dart' show GeneratedMessageGenericExtensions;
import 'package:sztafeta/core/codec.dart' show signEvent;
import 'package:sztafeta/core/compress.dart';
import 'package:sztafeta/core/crypto.dart';
import 'package:sztafeta/core/keys.dart';
import 'package:sztafeta/core/node.dart';
import 'package:sztafeta/core/priority.dart' show Scope;
import 'package:sztafeta/core/ranges.dart';
import 'package:sztafeta/core/store.dart';
import 'package:sztafeta/core/sync_client.dart';
import 'package:sztafeta/core/trust.dart';
import 'package:sztafeta/gen/sztafeta.pb.dart' as pb;
import 'package:sztafeta/gen/sztafeta.pbenum.dart';
import 'package:sztafeta/transport/server/server_client.dart';

const _demoPhrase = 'sztafeta-bhl-2026';

String? get _server {
  final s = Platform.environment['SZ_SERVER'];
  return (s == null || s.isEmpty) ? null : s;
}

String _hex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
Uint8List _unhex(String s) =>
    Uint8List.fromList([for (var i = 0; i < s.length; i += 2) int.parse(s.substring(i, i + 2), radix: 16)]);

Future<Keypair> _demoKey(Role role, int subject) async => Keypair.fromSeed(await demoSeed(_demoPhrase, role, subject));

int _now() => DateTime.now().millisecondsSinceEpoch;

/// Jedna runda wymiany zarejestrowana do asercji.
class Round {
  Round(this.req, this.resp, this.reqBytes, this.respBytes);
  final pb.SyncRequest req;
  final pb.SyncResponse resp;
  final int reqBytes;
  final int respBytes;
}

/// Telefon: prawdziwy `Node` + `SyncClient` + `ServerClient`.
class Phone {
  Phone(this.node, this.http, this.hq);
  Node node;
  final ServerClient http;
  final Keypair? hq;
  SyncClient client = SyncClient();
  final List<Round> rounds = [];

  static Future<Phone> create(String base, Uint8List hqPub, String label, int deviceByte) async {
    final sc = ServerClient(baseUrl: Uri.parse(base));
    final node = Node(
      verifier: TrustVerifier(Trust(hqPub)),
      store: EventStore.openInMemory(),
      device: Uint8List.fromList(List.filled(8, deviceByte)),
      label: label,
    )..demo = true;
    return Phone(node, sc, null);
  }

  /// Synchronizacja do zbieżności (najwyżej 8 rund, jak `SimDevice::server_sync`).
  Future<List<Round>> sync() async {
    final out = <Round>[];
    for (var i = 0; i < 8; i++) {
      final req = client.buildRequest(node, _now());
      final body = req.writeToBuffer();
      final respBytes = await http.postSync(Uint8List.fromList(body));
      final resp = pb.SyncResponse.fromBuffer(respBytes);
      out.add(Round(req, resp, body.length, respBytes.length));
      if (!await client.applyResponse(node, resp, _now())) {
        rounds.addAll(out);
        return out;
      }
    }
    throw StateError('synchronizacja nie zbiegła po 8 rundach');
  }

  List<StoredEvent> events() {
    final l = <StoredEvent>[];
    node.store.replay(l.add);
    return l;
  }

  void close() => http.close();
}

void main() {
  final base = _server;
  final skip = base == null ? 'ustaw SZ_SERVER (np. http://127.0.0.1:18110), żeby uruchomić test na prawdziwym serwerze' : null;

  late Uint8List hqPub;
  late Keypair hq, facility, warehouse;
  final hc = http.Client();

  Future<Map<String, dynamic>> state() async {
    final r = await hc.get(Uri.parse('$base/api/state'));
    expect(r.statusCode, 200);
    return jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
  }

  Future<http.Response> hqPost(String path, Map<String, dynamic> body) => hc.post(Uri.parse('$base$path'),
      headers: {'Content-Type': 'application/json', 'X-Actor': 'hq'}, body: jsonEncode(body));

  Future<Phone> newPhone(String label, int dev) => Phone.create(base!, hqPub, label, dev);

  Future<pb.SignedEvent> signed(Phone p, Keypair kp, void Function(pb.EventBody) set, {int? seq}) async {
    final s = seq ?? p.node.store.nextSeq(kp.authorId);
    return signEvent(kp, s, p.node.clock.now(_now()), 3600, set);
  }

  /// Surowe żądanie z paczką zdarzeń (jak `replay_through_gate`): zwraca odpowiedź serwera.
  Future<pb.SyncResponse> postBatch(List<pb.SignedEvent> evs, pb.Batch batch, String label, int dev) async {
    final c = ServerClient(baseUrl: Uri.parse(base!));
    addTearDown(c.close);
    final req = pb.SyncRequest(
      hello: pb.Hello(proto: 1, device: List.filled(8, dev), label: label, dict: advertisedDictVersion),
      batch: batch,
    );
    return pb.SyncResponse.fromBuffer(await c.postSync(Uint8List.fromList(req.writeToBuffer())));
  }

  setUpAll(() async {
    if (base == null) return;
    final c = ServerClient(baseUrl: Uri.parse(base));
    final boot = await c.bootstrap();
    c.close();
    hqPub = _unhex(boot['hq_pubkey'] as String);
    hq = await _demoKey(Role.HQ, 0);
    facility = await _demoKey(Role.FACILITY, 1);
    warehouse = await _demoKey(Role.WAREHOUSE, 10);
    // Klucz sztabu z `/v1/bootstrap` ma być tym, który Dart wyprowadza z klucza demo.
    expect(_hex(hqPub), _hex(hq.publicKey), reason: 'bootstrap.hq_pubkey != klucz demo sztabu wyliczony w Dart');
  });
  tearDownAll(() => hc.close());

  test('1. bootstrap i pierwsza synchronizacja pustego telefonu: komplet zdarzeń, zgodny skrót, podpisy', skip: skip, () async {
    final boot = await ServerClient(baseUrl: Uri.parse(base!)).bootstrap();
    expect(boot['proto'], 1);
    expect(boot['dict'], 1);
    final before = await state();
    final p = await newPhone('Kierowca K3', 0x31);
    addTearDown(p.close);
    final rounds = await p.sync();
    final last = rounds.last.resp;

    // `have_hash` serwera obejmuje cały jego dziennik, także zdarzenia spoza zakresu mesh (zasiane
    // `StockSet` sztabu, kind 40, są „direct” i do telefonu nie idą). Telefon ma więc wszystko z mesh,
    // a różnica „Have serwera − Have telefonu” to dokładnie zasiane `StockSet` ze scenariusza.
    final serverHaveProto = rounds.map((r) => r.resp).where((r) => r.hasHave()).last.have;
    final missing = Have.fromProto(serverHaveProto).difference(p.node.store.have());
    final missingCount = missing.entries.fold<int>(0, (a, e) => a + e.value.length);
    final scenario = jsonDecode(File('../data/scenario/warszawa.json').readAsStringSync()) as Map<String, dynamic>;
    final stockSeeds = (scenario['stock'] as List).length;
    expect(missingCount, stockSeeds,
        reason: 'telefonowi brakuje $missingCount zdarzeń serwera, a zasianych StockSet jest $stockSeeds');
    final evs = p.events();
    expect(evs, isNotEmpty);
    expect(evs.every((e) => e.scope == Scope.mesh), isTrue);
    expect(evs.every((e) => e.via == Via.server), isTrue);
    expect(evs.length, ((before['stats'] as Map)['events_total'] as int) - stockSeeds,
        reason: 'telefon nie ma kompletu zdarzeń mesh serwera');
    // Skrót: Have telefonu + brakujące zdarzenia direct = Have serwera = `have_hash` z odpowiedzi.
    final union = p.node.store.have()..union(missing);
    expect(_hex(union.hash()), _hex(last.haveHash), reason: 'skrót serwera != Have telefonu uzupełniony o zdarzenia direct');
    // Każde zdarzenie przeszło weryfikację podpisu w Dart (Trust.verify w ingest); żadne nie zostało odrzucone.
    expect(p.client.stats.eventsAccepted, evs.length);
    expect(p.client.stats.eventsRejected, 0, reason: '${p.client.stats.rejectedByReason}');
  });

  test('2. zdarzenie podpisane w Dart kluczem placówki jest przyjęte i widoczne w /api/state (via http)', skip: skip, () async {
    final p = await newPhone('Placówka 1', 0x32);
    addTearDown(p.close);
    await p.sync();
    final total0 = ((await state())['stats'] as Map)['events_total'] as int;
    final needsBefore = ((await state())['needs'] as List).length;
    final v = await p.node.emit(
      facility,
      (b) => b.need = pb.NeedReported(siteId: 1, product: Product.WATER, qty: 7, lastsMin: 45),
      _now(),
    );
    await p.sync();
    final s = await state();
    expect((s['stats'] as Map)['events_total'], total0 + 1);
    final needs = (s['needs'] as List).cast<Map<String, dynamic>>();
    expect(needs.length, needsBefore + 1);
    final n = needs.firstWhere((x) => x['qty'] == 7 && x['site_id'] == 1 && x['product'] == 'water');
    final info = n['info'] as Map;
    expect(info['via'], 'http');
    expect(info['author'], _hex(v.author), reason: 'autor w stanie serwera != autor zdarzenia z Dart');
  });

  test('3. powtórzenie tej samej synchronizacji niczego nie zmienia (idempotencja)', skip: skip, () async {
    final p = await newPhone('Placówka 1', 0x33);
    addTearDown(p.close);
    await p.sync();
    await p.node.emit(facility, (b) => b.chat = pb.ChatMessage(text: 'idempotencja'), _now());
    await p.sync();
    final s1 = await state();
    final total = (s1['stats'] as Map)['events_total'];
    final count = p.events().length;

    // Ten sam telefon, ale klient synchronizacji „zapomniał” wszystko: wysyła od początku.
    p.client = SyncClient();
    await p.sync();
    // Surowe powtórzenie tej samej paczki jako inne urządzenie.
    final mine = p.events().where((e) => e.via == Via.local).map((e) => e.raw).toList();
    expect(mine, isNotEmpty);
    final resp = await postBatch(mine, encodeBatch(mine, advertisedDictVersion), 'Powtórka', 0x3a);
    expect(resp.rejected, 0, reason: 'duplikat nie jest odrzuceniem');

    final s2 = await state();
    expect((s2['stats'] as Map)['events_total'], total, reason: 'powtórka zmieniła events_total');
    expect((s2['stats'] as Map)['rejected'], (s1['stats'] as Map)['rejected']);
    expect(p.events().length, count);
  });

  test('4. kontakt bez zmian: sam Hello, odpowiedź bez Have/Batch, razem <= 120 B z nazwą opisową', skip: skip, () async {
    final p = await newPhone('Kierowca K3', 0x34);
    addTearDown(p.close);
    await p.sync();
    // Drugi kontakt bez żadnych zmian po obu stronach.
    final req = p.client.buildRequest(p.node, _now());
    final reqB = req.writeToBuffer();
    final respB = await p.http.postSync(Uint8List.fromList(reqB));
    final resp = pb.SyncResponse.fromBuffer(respB);
    expect(req.hasHave(), isFalse, reason: 'żądanie bez zmian nie niesie Have');
    expect(req.hasBatch(), isFalse);
    expect(resp.hasHave(), isFalse, reason: 'serwer odesłał Have mimo równych stanów');
    expect(resp.hasBatch(), isFalse);
    expect(resp.more, isFalse);
    expect(resp.needHave, isFalse);
    expect(await p.client.applyResponse(p.node, resp, _now()), isFalse);
    expect(reqB.length + respB.length, lessThanOrEqualTo(120),
        reason: 'żądanie ${reqB.length} B + odpowiedź ${respB.length} B (limit spec 10: 120 B)');
  });

  test('5. paczki ze słownikiem: serwer -> Dart oraz Dart -> serwer', skip: skip, () async {
    // Serwer -> Dart: świeży telefon ogłasza słownik, pierwsza paczka ma być DEFLATE_DICT i rozpakować się poprawnie.
    final p = await newPhone('Kierowca K3', 0x35);
    addTearDown(p.close);
    expect(advertisedDictVersion, 1, reason: 'Dart ma ogłaszać słownik v1');
    final rounds = await p.sync();
    final withBatch = rounds.where((r) => r.resp.hasBatch()).toList();
    expect(withBatch, isNotEmpty);
    expect(withBatch.first.resp.batch.codec, Codec.DEFLATE_DICT,
        reason: 'serwer powinien użyć słownika dla rozmówcy, który go ogłosił');
    expect(withBatch.first.resp.batch.dict, 1);
    expect(p.client.stats.eventsRejected, 0);
    expect(p.events(), isNotEmpty);

    // Dart -> serwer: paczka wymuszona na DEFLATE_DICT, serwer ma ją przyjąć w całości.
    final total0 = ((await state())['stats'] as Map)['events_total'] as int;
    final evs = <pb.SignedEvent>[];
    final first = p.node.store.nextSeq(facility.authorId);
    for (var i = 0; i < 4; i++) {
      evs.add(await signEvent(facility, first + i, p.node.clock.now(_now()), 3600,
          (b) => b.chat = pb.ChatMessage(text: 'Woda dla Szpitala Praskiego, paleta $i')));
    }
    final batch = encodeBatchWith(evs, Codec.DEFLATE_DICT, 1);
    expect(batch.codec, Codec.DEFLATE_DICT);
    final resp = await postBatch(evs, batch, 'Słownik', 0x3b);
    expect(resp.rejected, 0);
    expect(((await state())['stats'] as Map)['events_total'], total0 + 4,
        reason: 'serwer nie przyjął paczki DEFLATE_DICT z Dart');
  });

  test('6. zdarzenia zakresu direct/server nie wracają do telefonu', skip: skip, () async {
    final a = await newPhone('Magazyn 1', 0x36);
    addTearDown(a.close);
    await a.sync();
    final total0 = ((await state())['stats'] as Map)['events_total'] as int;
    final st = await a.node.emit(
      warehouse,
      (b) => b.stockSet = pb.StockSet(siteId: 10, product: Product.WATER, qty: 42),
      _now(),
    );
    expect(st.scope, Scope.direct);
    await a.sync();
    expect(((await state())['stats'] as Map)['events_total'], total0 + 1, reason: 'serwer powinien przyjąć StockSet od magazynu');

    // Drugi, świeży telefon nie dostaje ani tego, ani żadnego innego zdarzenia direct/server.
    final b = await newPhone('Kierowca K3', 0x37);
    addTearDown(b.close);
    await b.sync();
    final bad = b.events().where((e) => e.scope != Scope.mesh).toList();
    expect(bad, isEmpty, reason: 'do telefonu wróciły zdarzenia spoza zakresu mesh: ${bad.map((e) => e.kind)}');
    expect(b.events().any((e) => _hex(e.author) == _hex(st.author) && e.seq == st.seq), isFalse);
    // I sam nadawca po kolejnej rundzie nie dostaje własnego zdarzenia „z serwera”.
    expect(a.events().where((e) => e.via == Via.server && e.scope != Scope.mesh), isEmpty);
  });

  test('7. /v1/enroll -> prośba w stanie -> nadanie roli -> telefon ma rolę po synchronizacji', skip: skip, () async {
    final rnd = Random.secure();
    final kp = await Keypair.fromSeed(Uint8List.fromList(List.generate(32, (_) => rnd.nextInt(256))));
    final p = await newPhone('Nowy telefon', 0x38);
    addTearDown(p.close);
    await p.sync();
    expect(p.node.verifier is TrustVerifier, isTrue);
    final trust = (p.node.verifier as TrustVerifier).trust;
    expect(trust.roleOf(kp.authorId), isNull);

    final code = await p.http.enroll(_hex(kp.publicKey), 'Nowy telefon');
    expect(code, isNotEmpty);
    final enr = ((await state())['enrollments'] as List).cast<Map<String, dynamic>>();
    final mine = enr.where((e) => e['code'] == code).toList();
    expect(mine, hasLength(1), reason: 'prośba o rolę nie jest widoczna w /api/state');
    expect(mine.single['author'], _hex(kp.authorId));
    expect(mine.single['label'], 'Nowy telefon');

    final r = await hqPost('/api/enrollments/$code/grant', {'role': 'driver', 'subject_id': 6, 'name': 'K6 zapasowy'});
    expect(r.statusCode, 200, reason: r.body);
    expect(((await state())['enrollments'] as List).where((e) => e['code'] == code), isEmpty);

    await p.sync();
    expect(trust.roleOf(kp.authorId), Role.DRIVER);
    expect(trust.subjectOf(kp.authorId), 6);
    expect(trust.nameOf(kp.authorId), 'K6 zapasowy');
  });

  test('8. zdarzenie z błędnym podpisem jest odrzucone przez serwer i policzone w stats.rejected', skip: skip, () async {
    final p = await newPhone('Placówka 1', 0x39);
    addTearDown(p.close);
    await p.sync();
    final s0 = await state();
    final rej0 = (s0['stats'] as Map)['rejected'] as Map;
    final total0 = (s0['stats'] as Map)['events_total'] as int;

    final ev = await signed(p, facility, (b) => b.chat = pb.ChatMessage(text: 'fałszywka'));
    final bad = ev.deepCopy()..sig = (Uint8List.fromList(ev.sig)..[0] ^= 0xff);
    final resp = await postBatch([bad], encodeBatch([bad], advertisedDictVersion), 'Fałszerz', 0x3c);
    expect(resp.rejected, 1);

    final s1 = await state();
    final rej1 = (s1['stats'] as Map)['rejected'] as Map;
    expect(rej1['bad_signature'], (rej0['bad_signature'] as int) + 1);
    expect((s1['stats'] as Map)['events_total'], total0, reason: 'zdarzenie z błędnym podpisem trafiło do dziennika');
  });
}
