// M3 — testy RECENZENTA: wymagania ze specyfikacji (rozdz. 03 §2, §3, §6, §7; rozdz. 04 §6, §8;
// rozdz. 07 §3, §6, §7; rozdz. 10 „R3 / M3” i „R3 — rezerwacje”) sprawdzane przez publiczne API
// (`LiveRepository` + `Node`, projekcja `World`). Testy napisane ze specyfikacji, nie z kodu:
// czerwony test = znalezisko (nie dopasowywać testu do kodu).
//
// Znaczniki w nazwach: [SPEC≠RUST] — rozbieżność wymagająca decyzji orkiestratora (spec dwuznaczna
// albo sprzeczna z Rust), [PERF] — pomiar czasu (wynik wypisywany na stdout).
import 'dart:async';
import 'dart:io' show stdout;
import 'dart:math';
import 'dart:typed_data';

import 'package:fixnum/fixnum.dart';
// `fake_async` jest zależnością `flutter_test`; służy do sprawdzenia zegarów bez czekania.
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/core/crypto.dart' show Keypair, hexOf;
import 'package:sztafeta/core/keys.dart';
import 'package:sztafeta/core/node.dart';
import 'package:sztafeta/core/priority.dart' show Scope;
import 'package:sztafeta/core/store.dart' as st;
import 'package:sztafeta/core/trust.dart';
import 'package:sztafeta/domain/domain.dart';
import 'package:sztafeta/gen/sztafeta.pb.dart' as pb;
import 'package:sztafeta/routing/routing.dart';

import 'support.dart';

// ───────────────────────── pomoce ─────────────────────────

/// Podmiot = numer pojazdu K3, żeby wykryć mylenie ról z numerami podmiotów.
final facAs3 = Actor(pb.Role.FACILITY, 3, 'Placówka 3');
final dispAs3 = Actor(pb.Role.DISPATCHER, 3, 'Spedytor 3');
final facAs2 = Actor(pb.Role.FACILITY, 2, 'Placówka 2');
final whAs3 = Actor(pb.Role.WAREHOUSE, 3, 'Magazyn 3');

/// Świat bazowy: nadania, punkty (1 szpital, 4 punkt pomocy, 10 i 11 magazyny).
List<st.StoredEvent> base(Fx fx) => [
      for (final a in [k3, k5, k2, k1, disp2, fac1, fac4, wh10, wh11, facAs3, dispAs3, facAs2, whAs3]) fx.grant(a, t0),
      fx.site(1, pb.SiteKind.HOSPITAL, 'Szpital Praski', 52.2519, 21.0326, t0, contact: 'dyżurny'),
      fx.site(4, pb.SiteKind.AID_POINT, 'Punkt pomocy', 52.2308, 21.0043, t0),
      fx.site(10, pb.SiteKind.WAREHOUSE_SITE, 'W1 Odolany', 52.2215, 20.9560, t0),
      fx.site(11, pb.SiteKind.WAREHOUSE_SITE, 'W2 Port Praski', 52.2505, 21.0250, t0),
    ];

/// Wszystkie permutacje (dla krótkich list).
List<List<T>> perms<T>(List<T> l) {
  if (l.length <= 1) return [l];
  final out = <List<T>>[];
  for (var i = 0; i < l.length; i++) {
    final rest = [...l]..removeAt(i);
    for (final p in perms(rest)) {
      out.add([l[i], ...p]);
    }
  }
  return out;
}

/// Klucz urządzenia gotowy przed wejściem w `fakeAsync` (`Keypair.fromSeed` jest asynchroniczny).
late Keypair _fixedKey;

class Tap<T> {
  Tap(Stream<T> s, {void Function()? onDone}) {
    sub = s.listen(items.add, onDone: () {
      done = true;
      onDone?.call();
    });
  }
  final List<T> items = [];
  bool done = false;
  late final StreamSubscription<T> sub;
  T get last => items.last;
  Future<void> close() => sub.cancel();
}

Future<void> pump([int ms = 4]) async {
  for (var i = 0; i < 4; i++) {
    await Future<void>.delayed(Duration(milliseconds: ms));
  }
}

/// Jak `feed`, ale pomija zdarzenia odrzucone przez węzeł (np. wygasłe).
Future<void> feedSafe(Node n, Iterable<st.StoredEvent> evs, {int nowMs = t0}) async {
  for (final e in evs) {
    try {
      await n.ingest(e.raw, st.Via.nearby, Origin.local, nowMs);
    } on RejectException {
      // zdarzenie odrzucone: nie trafia do magazynu
    }
  }
}

Future<Keypair> devKey(Actor like, [int salt = 0]) =>
    Keypair.fromSeed(Uint8List.fromList(List.generate(32, (i) => like.subject * 7 + like.role.value + salt + i)));

class Rig {
  Rig(this.repo, this.node, this.kp, this.sync, this.pos, this.me);
  final LiveRepository repo;
  final Node node;
  final Keypair kp;
  final FakeSync sync;
  final FakePosition pos;
  final Actor me;

  /// Zdarzenia napisane przez klucz urządzenia, rosnąco wg `seq`.
  List<pb.EventBody> own() {
    final l = <pb.EventBody>[];
    node.store.replay((e) {
      if (hexOf(e.author) == hexOf(kp.authorId)) l.add(e.body);
    });
    l.sort((a, b) => a.seq.compareTo(b.seq));
    return l;
  }
}

LiveRepository mkRepo(
  Node node,
  Keypair kp,
  FakeSync sync,
  FakePosition pos, {
  Duration? tick,
  Duration debounce = Duration.zero,
  Duration pollEvery = const Duration(seconds: 1),
  int Function()? nowMs,
  RoadGraph? graph,
  Map<int, int> vehicleCarrier = const {},
  DeviceKeySource? keys,
}) =>
    LiveRepository(
      node: node,
      keys: keys ?? StaticDeviceKey(kp),
      sync: sync,
      position: pos,
      graph: graph,
      vehicleCarrier: vehicleCarrier,
      nowMs: nowMs ?? () => t0,
      tick: tick,
      pollEvery: pollEvery,
      debounce: debounce,
    );

/// Repozytorium urządzenia o roli [like] (nadanie dla klucza urządzenia, o ile [grant]).
Future<Rig> rig(
  Actor like, {
  Node? node,
  int salt = 0,
  Duration? tick,
  Duration debounce = Duration.zero,
  Duration pollEvery = const Duration(seconds: 1),
  int Function()? nowMs,
  bool grant = true,
  RoadGraph? graph,
  Map<int, int> vehicleCarrier = const {},
}) async {
  final kp = await devKey(like, salt);
  final n = node ?? openNode();
  if (grant) {
    await feed(n, [
      Fx().make(
        hq,
        (b) => b.keyGrant = pb.KeyGrant(pubkey: kp.publicKey, role: like.role, subjectId: like.subject, name: like.name),
        t0 - 10 * min1,
        seq: 9000 + salt,
      ),
    ]);
  }
  final sync = FakeSync();
  final pos = FakePosition();
  final repo = mkRepo(n, kp, sync, pos,
      tick: tick, debounce: debounce, pollEvery: pollEvery, nowMs: nowMs, graph: graph, vehicleCarrier: vehicleCarrier);
  return Rig(repo, n, kp, sync, pos, Actor.ofKey(like, kp));
}

/// SZG1 z węzłów (lat_e6, lon_e6) i odcinków (a, b, len_m, speed, flags).
Uint8List szg(List<(int, int)> nodes, List<(int, int, int, int, int)> edges) {
  final b = BytesBuilder();
  void u32(int v) => b.add((ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List());
  void i32(int v) => b.add((ByteData(4)..setInt32(0, v, Endian.little)).buffer.asUint8List());
  b.add('SZG1'.codeUnits);
  u32(nodes.length);
  u32(edges.length);
  final lats = nodes.map((n) => n.$1), lons = nodes.map((n) => n.$2);
  i32(lats.reduce((a, c) => a < c ? a : c));
  i32(lons.reduce((a, c) => a < c ? a : c));
  i32(lats.reduce((a, c) => a > c ? a : c));
  i32(lons.reduce((a, c) => a > c ? a : c));
  for (final n in nodes) {
    i32(n.$1);
    i32(n.$2);
  }
  for (final e in edges) {
    u32(e.$1);
    u32(e.$2);
    b.add([e.$3 & 0xff, e.$3 >> 8, e.$4, e.$5]);
  }
  return b.toBytes();
}

/// Kwadrat 0-1-2-3 przy 52.0, 21.0; odcinek 0 to (0→1), jego środek 52.0, 21.00075.
RoadGraph squareGraph() {
  const base = 52000000, lon0 = 21000000;
  return RoadGraph.load(szg([
    (base, lon0),
    (base, lon0 + 1500),
    (base + 900, lon0 + 1500),
    (base + 900, lon0),
  ], [
    (0, 1, 100, 36, 0),
    (1, 2, 100, 36, 0),
    (2, 3, 100, 36, 0),
    (3, 0, 100, 36, 0),
  ]));
}

// ───────────────────────── zrzut widoków ze strumieni ─────────────────────────

String _i(InfoVM? i) => i == null ? '-' : '${i.at.millisecondsSinceEpoch}/${i.authorLabel}/${i.via.name}';
String _r(SiteRef r) => '${r.id}:${r.name}:${r.pos.lat},${r.pos.lon}';

String dIdentity(Identity i) => '${i.role.name}|${i.name}|${i.subjectId}|${i.grantedBy}|${i.orgName}|${i.deviceCode}';
String dSite(SiteVM? s) => s == null
    ? 'null'
    : '${s.id} ${s.kind.name} ${s.name} ${s.contact} ${s.avail?.name} ${s.lacking.map((e) => e.name)} ${s.note} ${_i(s.info)} ${s.distanceM}';
String dSites(List<SiteVM> l) => l.map(dSite).join('\n');
String dAnn(List<AnnouncementVM> l) => l.map((a) => '${a.text}|${a.alarm}|${_i(a.info)}').join('\n');
String dObs(List<ObstructionVM> l) => l
    .map((o) =>
        '${o.edgeId} ${o.kind.name} ${o.credibility.toStringAsFixed(9)} ${o.level.name} ${o.confirmations}/${o.denials} ${o.expiresAt.millisecondsSinceEpoch} ${o.blocksRouting} ${o.myVote} ${o.pos.lat},${o.pos.lon} ${o.line.length} ${_i(o.info)}')
    .join('\n');
String dNeeds(List<NeedVM> l) => l
    .map((n) =>
        '${n.id} ${n.product.name} ${n.qty} ${n.lastsMin} ${n.lifeThreat} ${n.depletesAt.millisecondsSinceEpoch} ${n.urgency.name} ${n.state.name} ${n.orderId} ${n.note} ${n.steps.map((s) => '${s.state.name}@${_i(s.info)}')} ${_i(n.info)}')
    .join('\n');
String dQueue(List<QueueItemVM> l) => l
    .map((q) =>
        '${q.orderId} ${q.product.name} ${q.qty} ${_r(q.from)} ${_r(q.to)} ${q.deadline.millisecondsSinceEpoch} ${q.urgency.name} ${q.stage.name} ${q.contact} ${q.cancelProposalId} ${q.history.map((h) => '${h.text}@${_i(h.info)}')} ${_i(q.info)}')
    .join('\n');
String dProps(List<ProposalVM> l) => l
    .map((p) =>
        '${p.proposalId} ${p.kind.name} ${p.orderId} ${p.product.name} ${p.qty} ${_r(p.from)} ${_r(p.to)} ${p.deadline.millisecondsSinceEpoch} ${p.urgency.name} ${p.why} ${_i(p.info)}')
    .join('\n');
String dStock(List<StockVM> l) => l
    .map((s) => '${s.product.name} ${s.qty} ${s.reserved} ${s.available} ${_i(s.info)} ${s.reachedHqAt?.millisecondsSinceEpoch}')
    .join('\n');
String dPick(List<PickupVM> l) => l
    .map((p) =>
        '${p.orderId} ${p.product.name} ${p.qty} ${p.vehicleName} ${_r(p.to)} ${p.state.name} ${p.eta?.millisecondsSinceEpoch} ${_i(p.info)}')
    .join('\n');

/// Wszystkie strumienie widoków jednego repozytorium; [dump] daje stan ostatnich emisji.
class AllTaps {
  AllTaps(LiveRepository r)
      : identity = Tap(r.identity),
        sites = Tap(r.sites),
        announcements = Tap(r.announcements),
        obstructions = Tap(r.obstructions),
        mySite = Tap(r.mySite),
        myNeeds = Tap(r.myNeeds),
        queue = Tap(r.queue),
        proposals = Tap(r.proposals),
        myStock = Tap(r.myStock),
        pickups = Tap(r.pickups);
  final Tap<Identity> identity;
  final Tap<List<SiteVM>> sites;
  final Tap<List<AnnouncementVM>> announcements;
  final Tap<List<ObstructionVM>> obstructions;
  final Tap<SiteVM?> mySite;
  final Tap<List<NeedVM>> myNeeds;
  final Tap<List<QueueItemVM>> queue;
  final Tap<List<ProposalVM>> proposals;
  final Tap<List<StockVM>> myStock;
  final Tap<List<PickupVM>> pickups;

  List<Tap<Object?>> get all => [identity, sites, announcements, obstructions, mySite, myNeeds, queue, proposals, myStock, pickups];
  int get totalEmissions => all.fold(0, (a, t) => a + t.items.length);

  Map<String, String> dump() => {
        'identity': dIdentity(identity.last),
        'sites': dSites(sites.last),
        'announcements': dAnn(announcements.last),
        'obstructions': dObs(obstructions.last),
        'mySite': dSite(mySite.last),
        'myNeeds': dNeeds(myNeeds.last),
        'queue': dQueue(queue.last),
        'proposals': dProps(proposals.last),
        'myStock': dStock(myStock.last),
        'pickups': dPick(pickups.last),
      };

  Future<void> close() async {
    for (final t in all) {
      await t.close();
    }
  }
}

/// Bogata historia dla testów niezależności od kolejności: wszystkie reguły łączenia naraz.
List<st.StoredEvent> richStory(Fx fx) {
  final e = <st.StoredEvent>[...base(fx)];
  e.addAll([
    // potrzeby przed statusami: numer seq potrzeby = numer w dzienniku autora
    fx.need(fac1, t0 + 2 * min1, qty: 6, lasts: 90, life: true, note: 'OIOM'), // fac1 seq 1
    fx.need(fac1, t0 + 3 * min1, product: pb.Product.MEDS, qty: 2, lasts: 300), // seq 2
    fx.need(fac1, t0 + 4 * min1, product: pb.Product.MEDS, qty: 3, lasts: 300, supersedes: 2), // seq 3 zamyka 2
    fx.need(fac4, t0 + 3 * min1, product: pb.Product.FOOD, qty: 8, lasts: 2000), // fac4 seq 1
    fx.need(fac4, t0 + 4 * min1, product: pb.Product.FOOD, qty: 1, lasts: 2000, supersedes: 1), // zamyka tylko własną
    fx.status(hq, 1, pb.Availability.CLOSED, t0 + 1 * min1),
    fx.status(fac1, 1, pb.Availability.LIMITED, t0 + 5 * min1, lacking: [pb.Product.WATER], note: 'brak wody'),
    fx.status(fac1, 1, pb.Availability.OPEN, t0 + 9 * min1),
    fx.status(fac1, 1, pb.Availability.FULL, t0 + 8 * min1), // wyższy seq, niższy hlc (ten sam autor)
    fx.status(fac4, 4, pb.Availability.OPEN, t0 + 2 * min1, counter: 3),
    fx.status(hq, 4, pb.Availability.CLOSED, t0 + 2 * min1, counter: 1),
    fx.order(101, 1, t0 + 6 * min1, needBy: fac1, needSeq: 1, from: 10),
    fx.order(101, 2, t0 + 7 * min1, needBy: fac1, needSeq: 1, from: 11),
    fx.proposal(201, pb.ProposalKind.ADD, 101, k3, t0 + 8 * min1, why: pb.Why(code: pb.WhyCode.ONLY_CAPACITY, freeUnits: 6)),
    fx.answer(k3, 201, true, t0 + 10 * min1),
    fx.answer(k5, 201, true, t0 + 10 * min1 + 1),
    fx.progress(k3, 101, pb.Stage.PICKED_UP, t0 + 20 * min1),
    fx.progress(k3, 101, pb.Stage.FAILED, t0 + 21 * min1),
    fx.progress(k3, 101, pb.Stage.DELIVERED, t0 + 40 * min1),
    fx.progress(k3, 101, pb.Stage.PICKED_UP, t0 + 41 * min1),
    fx.confirm(fac1, 101, 6, t0 + 45 * min1, lasts: 600),
    fx.confirm(fac4, 101, 6, t0 + 44 * min1), // inna placówka niż to_site
    fx.order(102, 1, t0 + 6 * min1, product: pb.Product.FOOD, qty: 4, from: 10, to: 4),
    fx.proposal(202, pb.ProposalKind.ADD, 102, k2, t0 + 11 * min1),
    fx.proposal(203, pb.ProposalKind.ADD, 102, k5, t0 + 12 * min1, position: 2),
    fx.answer(k5, 203, true, t0 + 16 * min1),
    fx.answer(k2, 202, true, t0 + 14 * min1),
    fx.proposal(204, pb.ProposalKind.CANCEL, 102, k5, t0 + 17 * min1),
    fx.order(103, 1, t0 + 6 * min1, product: pb.Product.BLANKETS, qty: 10, from: 11, to: 4),
    fx.proposal(205, pb.ProposalKind.ADD, 103, k3, t0 + 12 * min1, position: 2),
    fx.answer(k3, 205, true, t0 + 13 * min1),
    fx.order(103, 2, t0 + 30 * min1, product: pb.Product.BLANKETS, qty: 10, from: 11, to: 4, cancelled: true),
    fx.proposal(206, pb.ProposalKind.CANCEL, 103, k3, t0 + 31 * min1),
    fx.order(104, 1, t0 + 6 * min1, product: pb.Product.FUEL, qty: 2, from: 10, to: 11),
    fx.proposal(207, pb.ProposalKind.ADD, 104, k5, t0 + 12 * min1, position: 3),
    fx.answer(k5, 207, true, t0 + 13 * min1),
    fx.progress(k5, 104, pb.Stage.PICKED_UP, t0 + 25 * min1),
    fx.progress(k5, 104, pb.Stage.DELIVERED, t0 + 35 * min1),
    fx.order(105, 1, t0 + 6 * min1, product: pb.Product.WATER, qty: 5, from: 10, to: 1),
    fx.proposal(208, pb.ProposalKind.ADD, 105, k3, t0 + 50 * min1, position: 4),
    fx.stock(wh10, 10, pb.Product.WATER, 40, t0 + 1 * min1),
    fx.stock(wh10, 10, pb.Product.FUEL, 10, t0 + 1 * min1),
    fx.stock(hq, 10, pb.Product.FUEL, 12, t0 + 3 * min1),
    fx.stock(wh10, 10, pb.Product.FOOD, 3, t0 + 50 * min1),
    fx.obs(k3, 7, t0 + 20 * min1),
    fx.obs(k5, 7, t0 + 21 * min1),
    fx.obs(k2, 7, t0 + 22 * min1, passable: true),
    fx.obs(hq, 8, t0 + 23 * min1),
    fx.obs(k3, 9, t0 + 24 * min1),
    fx.obs(k3, 9, t0 + 26 * min1),
    fx.obs(k3, 10, t0 + 1 * min1, ttlS: 600),
    fx.announce('Most zamknięty', t0 + 30 * min1, alarm: true),
    fx.announce('Stare', t0 + 1 * min1, ttlS: 600),
    fx.beacon(k3, t0 + 50 * min1, 52.23, 21.0),
    fx.revoke(k1, 0, t0 + 50 * min1),
  ]);
  return e;
}

void main() {
  late Fx fx;
  setUp(() => fx = Fx());
  setUpAll(() async => _fixedKey = await devKey(k3, 99));
  const now = t0 + 55 * min1;

  // ═════════════════════════ reguły łączenia przy konfliktach ═════════════════════════

  group('reguły łączenia: konflikty', () {
    test('OrderSet: wyższa version wygrywa niezależnie od hlc i od statusu (6 permutacji)', () {
      final b = base(fx);
      final v1 = fx.order(5, 1, t0 + 9 * min1, from: 10, to: 1, qty: 3, cancelled: true);
      final v2 = fx.order(5, 2, t0 + 1 * min1, from: 11, to: 1, qty: 7); // starszy hlc, ACTIVE
      final v3 = fx.order(5, 3, t0 + 2 * min1, from: 10, to: 1, qty: 9, cancelled: true);
      for (final p in perms([v1, v2, v3])) {
        final o = build([...b, ...p], now).orders[5]!;
        expect((o.version, o.qty, o.fromSite, o.cancelRequested), (3, 9, 10, true));
      }
      for (final p in perms([v1, v2])) {
        final o = build([...b, ...p], now).orders[5]!;
        expect((o.version, o.qty, o.fromSite, o.cancelRequested), (2, 7, 11, false), reason: 'ACTIVE v2 wskrzesza zlecenie po CANCELLED v1');
      }
    });

    test('OrderSet: ta sama version i dwie treści — wynik nie zależy od kolejności', () {
      final b = base(fx);
      final a = fx.order(5, 1, t0 + 1 * min1, from: 10, to: 1);
      final c = fx.order(5, 1, t0 + 1 * min1, from: 11, to: 1);
      final r1 = build([...b, a, c], now).orders[5]!.fromSite;
      final r2 = build([...b, c, a], now).orders[5]!.fromSite;
      expect(r1, r2);
    });

    test('status punktu: licznik hlc rozstrzyga w tej samej milisekundzie; dla autora seq ponad hlc', () {
      final b = base(fx);
      // ta sama ms: placówka z licznikiem 5 bije sztab z licznikiem 1 niezależnie od kolejności
      final s1 = fx.status(fac1, 1, pb.Availability.OPEN, t0 + min1, counter: 5);
      final s2 = fx.status(hq, 1, pb.Availability.CLOSED, t0 + min1, counter: 1);
      for (final p in perms([s1, s2])) {
        expect(sitesView(build([...b, ...p], now), viewerOf(k3, now)).firstWhere((s) => s.id == 1).avail, Availability.open);
      }
      // ten sam autor: seq 2 ma NIŻSZE hlc niż seq 1 — wg spec rozstrzyga seq (zamknięte)
      final a1 = fx.status(fac4, 4, pb.Availability.OPEN, t0 + 9 * min1);
      final a2 = fx.status(fac4, 4, pb.Availability.CLOSED, t0 + 5 * min1);
      for (final p in perms([a1, a2])) {
        expect(sitesView(build([...b, ...p], now), viewerOf(k3, now)).firstWhere((s) => s.id == 4).avail, Availability.closed);
      }
      // zwycięzcy autorów: fac4 → seq 2 (hlc t0+5), hq → hlc t0+7; wygrywa wyższe hlc spośród zwycięzców
      final h = fx.status(hq, 4, pb.Availability.LIMITED, t0 + 7 * min1);
      for (final p in perms([a1, a2, h])) {
        expect(sitesView(build([...b, ...p], now), viewerOf(k3, now)).firstWhere((s) => s.id == 4).avail, Availability.limited);
      }
    });

    test('[SPEC≠RUST] hlc porównywane jak liczba BEZ znaku (u64): hlc z najwyższym bitem wygrywa', () {
      // Rust porządkuje `(hlc: u64, autor, seq)`. Dart trzyma hlc jako int ze znakiem — hlc ≥ 2^63
      // (zdarzenie uwierzytelnionego, ale wadliwego/złośliwego autora) trafia na koniec listy.
      final b = base(fx);
      final low = fx.status(fac1, 1, pb.Availability.OPEN, t0 + min1);
      final huge = fx.status(hq, 1, pb.Availability.CLOSED, 1 << 47); // wall = 2^47 ms → bit 63 hlc
      for (final p in perms([low, huge])) {
        expect(sitesView(build([...b, ...p], now), viewerOf(k3, now)).firstWhere((s) => s.id == 1).avail, Availability.closed);
      }
    });

    test('potrzeba: supersedes_seq zamyka tylko własne wpisy autora; łańcuch korekt zamyka wszystkie poprzednie', () {
      final evs = [
        ...base(fx),
        fx.need(fac1, t0 + min1, qty: 1), // fac1 seq 1
        fx.need(fac1, t0 + 2 * min1, qty: 2, supersedes: 1), // 2 zamyka 1
        fx.need(fac1, t0 + 3 * min1, qty: 3, supersedes: 2), // 3 zamyka 2
        fx.need(fac1, t0 + 5 * min1, qty: 4, supersedes: 99), // nieistniejąca
        fx.need(fac4, t0 + 4 * min1, qty: 8), // fac4 seq 1
        fx.need(fac4, t0 + 5 * min1, qty: 9, supersedes: 1), // fac4 seq 2 zamyka fac4-1, a nie fac1-1
      ];
      for (final p in [evs, evs.reversed.toList(), ([...evs]..shuffle(Random(7)))]) {
        final w = build(p, now);
        final byQty = {for (final n in needsView(w, viewerOf(fac1, now), (_) => null)) n.qty: n.state};
        expect(byQty, {1: NeedState.superseded, 2: NeedState.superseded, 3: NeedState.saved, 4: NeedState.saved});
        final by4 = {for (final n in needsView(w, viewerOf(fac4, now), (_) => null)) n.qty: n.state};
        expect(by4, {8: NeedState.superseded, 9: NeedState.saved});
      }
    });

    test('kolejka kierowcy powstaje wyłącznie z ProposalAnswer{accept} KIEROWCY o pojeździe z propozycji', () {
      // k2 = pojazd 2; spedytor disp2 i placówka facAs2 mają podmiot 2 (pułapka na mylenie ról)
      final head = [
        ...base(fx),
        fx.order(1, 1, t0 + min1, from: 10, to: 1),
        fx.proposal(1, pb.ProposalKind.ADD, 1, k2, t0 + 2 * min1),
      ];
      final noise = [
        fx.answer(disp2, 1, true, t0 + 3 * min1),
        fx.answer(facAs2, 1, true, t0 + 3 * min1),
        fx.answer(hq, 1, true, t0 + 3 * min1),
        fx.answer(k3, 1, true, t0 + 3 * min1),
        fx.answer(k2, 1, false, t0 + 3 * min1),
        fx.progress(k2, 1, pb.Stage.PICKED_UP, t0 + 4 * min1),
        fx.progress(disp2, 1, pb.Stage.DELIVERED, t0 + 4 * min1),
        fx.confirm(fac1, 1, 6, t0 + 5 * min1),
      ];
      var w = build([...head, ...noise.take(7)], now);
      expect(queueView(w, viewerOf(k2, now)), isEmpty);
      expect(queueView(w, viewerOf(k3, now)), isEmpty);
      expect(w.orders[1]!.stage, 0);
      // przyjęcie przez właściwego kierowcę po odrzuceniu... nie zmienia faktu, że przed nim kolejka była pusta
      w = build([...head, fx.answer(k2, 1, true, t0 + 6 * min1)], now);
      expect(queueView(w, viewerOf(k2, now)).map((q) => q.orderId), [1]);
      expect(queueView(w, viewerOf(k3, now)), isEmpty);
    });

    test('DeliveryConfirmed: tylko placówka będąca to_site zamyka zlecenie (także gdy numer podmiotu = pojazd)', () {
      final head = [
        ...base(fx),
        fx.order(1, 1, t0 + min1, from: 10, to: 1, needBy: fac1, needSeq: 1),
        fx.need(fac1, t0, qty: 6),
        fx.proposal(1, pb.ProposalKind.ADD, 1, k3, t0 + 2 * min1),
        fx.answer(k3, 1, true, t0 + 3 * min1),
        fx.progress(k3, 1, pb.Stage.PICKED_UP, t0 + 4 * min1),
      ];
      final foreign = [
        fx.confirm(fac4, 1, 6, t0 + 5 * min1), // inna placówka
        fx.confirm(k1, 1, 6, t0 + 5 * min1), // kierowca o numerze podmiotu = to_site
        fx.confirm(wh10, 1, 6, t0 + 5 * min1),
      ];
      var w = build([...head, ...foreign], now);
      expect(w.orders[1]!.state, OrderState.pickedUp);
      expect(needsView(w, viewerOf(fac1, now), (_) => null).single.state, NeedState.onTheWay);
      w = build([...head, ...foreign, fx.confirm(fac1, 1, 5, t0 + 6 * min1)], now);
      expect(w.orders[1]!.state, OrderState.closed);
      expect(w.orders[1]!.confirmQty, 5);
      expect(needsView(w, viewerOf(fac1, now), (_) => null).single.state, NeedState.delivered);
    });

    test('Stage.failed (odstępstwo a): dopisuje historię, nie usuwa pozycji z kolejki i nie zmienia etapu', () {
      final head = [
        ...base(fx),
        fx.order(1, 1, t0 + min1, from: 10, to: 1),
        fx.proposal(1, pb.ProposalKind.ADD, 1, k3, t0 + 2 * min1),
        fx.answer(k3, 1, true, t0 + 3 * min1),
      ];
      final failed = fx.progress(k3, 1, pb.Stage.FAILED, t0 + 4 * min1);
      final pick = fx.progress(k3, 1, pb.Stage.PICKED_UP, t0 + 5 * min1);
      final del = fx.progress(k3, 1, pb.Stage.DELIVERED, t0 + 6 * min1);
      var w = build([...head, failed], now);
      var q = queueView(w, viewerOf(k3, now)).single;
      expect(q.stage, QueueStage.confirmed);
      expect(q.history.map((h) => h.text), contains('Kierowca K3 zgłosił niepowodzenie dostawy'));
      expect(w.stock.values.where((s) => s.site == 10), isEmpty);
      for (final p in perms([failed, pick, del])) {
        w = build([...head, ...p], now);
        expect(w.orders[1]!.state, OrderState.delivered, reason: 'FAILED między etapami nic nie psuje');
      }
      w = build([...head, pick, failed], now);
      q = queueView(w, viewerOf(k3, now)).single;
      expect(q.stage, QueueStage.pickedUp);
    });

    test('[SPEC≠RUST] po przyjętym CANCEL późny postęp tego kierowcy nie wskrzesza zlecenia (spec 03 §2: „zlecenie w kolejce autora”)', () {
      // Znana usterka Rust (docs/STAN-PRAC.md §5, test autor_i_stan.rs); Dart ją powiela (`everAccepted`).
      final evs = [
        ...base(fx),
        fx.stock(wh10, 10, pb.Product.WATER, 40, t0),
        fx.order(1, 1, t0 + min1, from: 10, to: 1, qty: 6),
        fx.proposal(1, pb.ProposalKind.ADD, 1, k3, t0 + 2 * min1),
        fx.answer(k3, 1, true, t0 + 3 * min1),
        fx.order(1, 2, t0 + 4 * min1, from: 10, to: 1, qty: 6, cancelled: true),
        fx.proposal(2, pb.ProposalKind.CANCEL, 1, k3, t0 + 5 * min1),
        fx.answer(k3, 2, true, t0 + 6 * min1),
        fx.progress(k3, 1, pb.Stage.PICKED_UP, t0 + 7 * min1),
        fx.progress(k3, 1, pb.Stage.DELIVERED, t0 + 8 * min1),
      ];
      final w = build(evs, now);
      expect(w.orders[1]!.state, OrderState.cancelled);
      final s = stockView(w, viewerOf(wh10, now), (_) => null).singleWhere((s) => s.product == Product.water);
      expect(s.qty, 40, reason: 'towar nie został wydany');
    });

    test('odmowa CANCEL zostawia pozycję i pozwala jechać dalej', () {
      final evs = [
        ...base(fx),
        fx.order(1, 1, t0 + min1, from: 10, to: 1),
        fx.proposal(1, pb.ProposalKind.ADD, 1, k3, t0 + 2 * min1),
        fx.answer(k3, 1, true, t0 + 3 * min1),
        fx.order(1, 2, t0 + 4 * min1, from: 10, to: 1, cancelled: true),
        fx.proposal(2, pb.ProposalKind.CANCEL, 1, k3, t0 + 5 * min1),
        fx.answer(k3, 2, false, t0 + 6 * min1),
        fx.progress(k3, 1, pb.Stage.PICKED_UP, t0 + 7 * min1),
      ];
      final w = build(evs, now);
      expect(w.orders[1]!.state, OrderState.pickedUp);
      expect(queueView(w, viewerOf(k3, now)).single.stage, QueueStage.pickedUp);
    });

    test('[SPEC≠RUST] ostatnia obserwacja autora to ostatnia wg seq, a dopiero potem filtr wygasania (Rust)', () {
      // Spec 03 §7: „ostatnia obserwacja każdego autora (według seq); wiarygodność z niewygasłych”.
      // Rust: najpierw ostatnia wg seq na autora, potem odrzuca wygasłe — autor z wygasłą ostatnią
      // obserwacją nie wnosi nic. Dart najpierw odrzuca wygasłe, więc wskrzesza starszą obserwację autora.
      final evs = [
        ...base(fx),
        fx.obs(k3, 7, t0, ttlS: 7200), // „nieprzejezdne”, wygasa t0+2h
        fx.obs(k3, 7, t0 + min1, passable: true, ttlS: 600), // „przejezdne” ostatnie, wygasa t0+11min
      ];
      final w = build(evs, t0 + 30 * min1);
      expect(obstructionsView(w, viewerOf(k5, t0 + 30 * min1), null), isEmpty,
          reason: 'ostatnia obserwacja autora jest wygasła — autor nie wnosi obserwacji');
    });

    test('wartości z tabeli wiarygodności, wygasanie obniża wynik (granica wygasa)', () {
      List<ObstructionVM> at(List<st.StoredEvent> e, int n) => obstructionsView(build([...base(fx), ...e], n), viewerOf(k5, n), null);
      final o1 = fx.obs(k3, 7, t0);
      final o2 = fx.obs(k5, 7, t0 + 60 * min1); // ttl 7200 s: wygasa t0+3h
      expect(at([o1, o2], t0 + 61 * min1).single.credibility, closeTo(0.75, 1e-12));
      // dokładnie w chwili wygaśnięcia pierwszej: zostaje jeden kierowca = 0.5
      expect(at([o1, o2], t0 + 2 * 3600 * 1000).single.credibility, closeTo(0.5, 1e-12));
      expect(at([o1, o2], t0 + 2 * 3600 * 1000 - 1).single.credibility, closeTo(0.75, 1e-12));
      expect(at([o1, o2], t0 + 3 * 3600 * 1000 + 60 * min1), isEmpty);
    });
  });

  // ═════════════════════════ magazyn: wpisy, rezerwacje, wydania ═════════════════════════

  group('magazyn: stan z wpisów, rezerwacji i wydań (spec 04 §8, spec 10 „R3 — rezerwacje”)', () {
    (int, int, int)? row(World w, Actor wh, Product p) {
      final s = stockView(w, viewerOf(wh, w.nowMs), (_) => null).where((s) => s.product == p).firstOrNull;
      return s == null ? null : (s.qty, s.reserved, s.available);
    }

    test('suma stan/rezerwacje/dostępne zgadza się w każdym kroku cyklu zleceń', () {
      final e = <st.StoredEvent>[...base(fx), fx.stock(wh10, 10, pb.Product.WATER, 40, t0)];
      (int, int, int)? w1() => row(build(e, now), wh10, Product.water);
      expect(w1(), (40, 0, 40));
      e.addAll([
        fx.order(1, 1, t0 + 1 * min1, from: 10, to: 1, qty: 6),
        fx.order(2, 1, t0 + 1 * min1, from: 10, to: 4, qty: 4),
      ]);
      expect(w1(), (40, 0, 40), reason: 'zlecenie bez propozycji nie rezerwuje (stan unassigned)');
      e.addAll([
        fx.proposal(1, pb.ProposalKind.ADD, 1, k3, t0 + 2 * min1),
        fx.proposal(2, pb.ProposalKind.ADD, 2, k5, t0 + 2 * min1),
      ]);
      expect(w1(), (40, 10, 30), reason: 'propozycja ADD (awaiting_driver) rezerwuje');
      e.add(fx.answer(k3, 1, true, t0 + 3 * min1));
      expect(w1(), (40, 10, 30), reason: 'confirmed nadal rezerwuje');
      e.add(fx.answer(k5, 2, false, t0 + 3 * min1));
      expect(w1(), (40, 6, 34), reason: 'odrzucenie przez kierowcę zwalnia rezerwację');
      e.add(fx.progress(k3, 1, pb.Stage.PICKED_UP, t0 + 4 * min1));
      expect(w1(), (34, 0, 34), reason: 'odbiór zmniejsza stan i usuwa rezerwację');
      e.addAll([
        fx.order(3, 1, t0 + 5 * min1, from: 10, to: 1, qty: 5),
        fx.proposal(3, pb.ProposalKind.ADD, 3, k3, t0 + 5 * min1),
      ]);
      expect(w1(), (34, 5, 29));
      e.add(fx.order(3, 2, t0 + 6 * min1, from: 10, to: 1, qty: 5, cancelled: true));
      expect(w1(), (34, 0, 34), reason: 'anulowanie zlecenia z propozycją bez przyjęcia zwalnia rezerwację');
      e.add(fx.progress(k3, 1, pb.Stage.DELIVERED, t0 + 7 * min1));
      e.add(fx.confirm(fac1, 1, 6, t0 + 8 * min1));
      expect(w1(), (34, 0, 34), reason: 'dostawa i potwierdzenie nie ruszają już stanu źródła');
      // wpis bezwzględny: stan ustawiony, wcześniejsze wydania nie są odejmowane drugi raz
      e.add(fx.stock(wh10, 10, pb.Product.WATER, 50, t0 + 20 * min1));
      expect(w1(), (50, 0, 50));
      // wydanie PO wpisie liczy się
      e.addAll([
        fx.order(4, 1, t0 + 21 * min1, from: 10, to: 1, qty: 8),
        fx.proposal(4, pb.ProposalKind.ADD, 4, k3, t0 + 21 * min1),
        fx.answer(k3, 4, true, t0 + 22 * min1),
        fx.progress(k3, 4, pb.Stage.PICKED_UP, t0 + 23 * min1),
      ]);
      expect(w1(), (42, 0, 42));
      // wydanie między dwoma wpisami: stary wpis nie odejmuje
      e.add(fx.stock(wh10, 10, pb.Product.WATER, 100, t0 + 30 * min1));
      expect(w1(), (100, 0, 100));
    });

    test('wygaśnięcie ADD (CANCEL po nim bez odpowiedzi) i anulowanie zwalniają rezerwację; confirmed — dopiero po przyjęciu CANCEL', () {
      final b = [...base(fx), fx.stock(wh10, 10, pb.Product.WATER, 40, t0), fx.order(1, 1, t0 + min1, from: 10, to: 1, qty: 6)];
      final add = fx.proposal(1, pb.ProposalKind.ADD, 1, k3, t0 + 2 * min1);
      expect(row(build([...b, add], now), wh10, Product.water), (40, 6, 34));
      final expired = fx.proposal(2, pb.ProposalKind.CANCEL, 1, k3, t0 + 3 * min1); // wygaśnięcie oferty (spec 03 §7)
      expect(row(build([...b, add, expired], now), wh10, Product.water), (40, 0, 40));
      // confirmed + OrderSet CANCELLED: rezerwacja trwa do przyjęcia CANCEL (odstępstwo Rust opisane w docs/STAN-PRAC.md)
      final acc = fx.answer(k3, 1, true, t0 + 4 * min1);
      final cancelled = fx.order(1, 2, t0 + 5 * min1, from: 10, to: 1, qty: 6, cancelled: true);
      expect(row(build([...b, add, acc, cancelled], now), wh10, Product.water), (40, 6, 34));
      final cancel = fx.proposal(3, pb.ProposalKind.CANCEL, 1, k3, t0 + 6 * min1);
      final ok = fx.answer(k3, 3, true, t0 + 7 * min1);
      expect(row(build([...b, add, acc, cancelled, cancel, ok], now), wh10, Product.water), (40, 0, 40));
    });

    test('zmiana magazynu (version + 1) przenosi rezerwację ze źródła do nowego magazynu', () {
      final evs = [
        ...base(fx),
        fx.stock(wh10, 10, pb.Product.WATER, 40, t0),
        fx.stock(wh11, 11, pb.Product.WATER, 20, t0),
        fx.order(1, 1, t0 + min1, from: 10, to: 1, qty: 6),
        fx.proposal(1, pb.ProposalKind.ADD, 1, k3, t0 + 2 * min1),
      ];
      var w = build(evs, now);
      expect(row(w, wh10, Product.water), (40, 6, 34));
      expect(row(w, wh11, Product.water), (20, 0, 20));
      w = build([...evs, fx.order(1, 2, t0 + 3 * min1, from: 11, to: 1, qty: 6)], now);
      expect(row(w, wh10, Product.water), (40, 0, 40));
      expect(row(w, wh11, Product.water), (20, 6, 14));
    });

    test('rezerwacje wielu zleceń sumują się; zarezerwowane > stan daje dostępne 0 (bez liczb ujemnych)', () {
      final evs = [
        ...base(fx),
        fx.stock(wh10, 10, pb.Product.WATER, 5, t0),
        fx.order(1, 1, t0 + min1, from: 10, to: 1, qty: 4),
        fx.order(2, 1, t0 + min1, from: 10, to: 4, qty: 4),
        fx.proposal(1, pb.ProposalKind.ADD, 1, k3, t0 + 2 * min1),
        fx.proposal(2, pb.ProposalKind.ADD, 2, k5, t0 + 2 * min1),
      ];
      expect(row(build(evs, now), wh10, Product.water), (5, 8, 0));
    });

    test('rezerwacja dwóch akceptacji tego samego zlecenia liczy się raz', () {
      final evs = [
        ...base(fx),
        fx.stock(wh10, 10, pb.Product.WATER, 40, t0),
        fx.order(1, 1, t0 + min1, from: 10, to: 1, qty: 6),
        fx.proposal(1, pb.ProposalKind.ADD, 1, k3, t0 + 2 * min1),
        fx.proposal(2, pb.ProposalKind.ADD, 1, k5, t0 + 3 * min1),
        fx.answer(k3, 1, true, t0 + 4 * min1),
        fx.answer(k5, 2, true, t0 + 5 * min1),
      ];
      expect(row(build(evs, now), wh10, Product.water), (40, 6, 34));
    });

    test('przesunięcie: źródło rezerwuje i traci, cel rośnie po „Dostarczono”; wpis celu nowszy niż dostawa nie liczy dostawy drugi raz', () {
      final e = <st.StoredEvent>[
        ...base(fx),
        fx.stock(wh10, 10, pb.Product.FUEL, 10, t0),
        fx.stock(wh11, 11, pb.Product.FUEL, 3, t0),
        fx.order(1, 1, t0 + min1, product: pb.Product.FUEL, from: 10, to: 11, qty: 2),
        fx.proposal(1, pb.ProposalKind.ADD, 1, k5, t0 + 2 * min1),
      ];
      var w = build(e, now);
      expect(row(w, wh10, Product.fuel), (10, 2, 8));
      expect(row(w, wh11, Product.fuel), (3, 0, 3));
      e.addAll([
        fx.answer(k5, 1, true, t0 + 3 * min1),
        fx.progress(k5, 1, pb.Stage.PICKED_UP, t0 + 4 * min1),
      ]);
      w = build(e, now);
      expect(row(w, wh10, Product.fuel), (8, 0, 8));
      e.add(fx.progress(k5, 1, pb.Stage.DELIVERED, t0 + 5 * min1));
      w = build(e, now);
      expect(row(w, wh11, Product.fuel), (5, 0, 5));
      expect(w.orders[1]!.state, OrderState.closed, reason: 'zamknięte bez potwierdzenia placówki');
      e.add(fx.stock(wh11, 11, pb.Product.FUEL, 9, t0 + 10 * min1));
      expect(row(build(e, now), wh11, Product.fuel), (9, 0, 9));
    });

    test('StockSet: dwóch autorów — wyższe hlc; ten sam autor — wyższy seq (niezależnie od kolejności)', () {
      final a = fx.stock(wh10, 10, pb.Product.WATER, 11, t0 + 9 * min1);
      final b = fx.stock(wh10, 10, pb.Product.WATER, 22, t0 + 5 * min1); // seq wyższy, hlc niższy → wygrywa u autora
      final c = fx.stock(hq, 10, pb.Product.WATER, 33, t0 + 7 * min1);
      for (final p in perms([a, b, c])) {
        expect(row(build([...base(fx), ...p], now), wh10, Product.water), (33, 0, 33));
      }
      for (final p in perms([a, b])) {
        expect(row(build([...base(fx), ...p], now), wh10, Product.water), (22, 0, 22));
      }
    });

    test('ekstremalne ilości (u32::MAX) nie przepełniają sum ani nie rzucają wyjątku', () {
      const big = 4294967295;
      final evs = [
        ...base(fx),
        fx.stock(wh10, 10, pb.Product.WATER, big, t0),
        fx.order(1, 1, t0 + min1, from: 10, to: 1, qty: big),
        fx.order(2, 1, t0 + min1, from: 10, to: 4, qty: big),
        fx.proposal(1, pb.ProposalKind.ADD, 1, k3, t0 + 2 * min1),
        fx.proposal(2, pb.ProposalKind.ADD, 2, k5, t0 + 2 * min1),
        fx.need(fac1, t0, qty: big, lasts: big),
      ];
      final w = build(evs, now);
      expect(row(w, wh10, Product.water), (big, 2 * big, 0));
      expect(needsView(w, viewerOf(fac1, now), (_) => null), hasLength(1));
    });
  });

  // ═════════════════════════ wygasanie, urgencja, brzegi ═════════════════════════

  group('wygasanie (ttl) i pilność — warunki brzegowe', () {
    test('komunikat z ttl wygasa dokładnie w chwili hlc + ttl (≥), ttl = 0 nigdy', () {
      final a = fx.announce('x', t0, ttlS: 600);
      final forever = fx.make(hq, (b) => b.announcement = pb.Announcement(text: 'zawsze'), t0 - 1000 * 24 * 3600 * 1000);
      expect(announcementsView(build([a, forever], t0 + 600 * 1000 - 1)).map((x) => x.text), ['x', 'zawsze']);
      expect(announcementsView(build([a, forever], t0 + 600 * 1000)).map((x) => x.text), ['zawsze']);
    });

    test('nadanie klucza sprzed 10 dni działa (ttl = 0 nie wygasa)', () {
      final g = fx.grant(k3, t0 - 10 * 24 * 3600 * 1000);
      final w = build([g], t0);
      expect(w.identOf(k3.author)?.subject, 3);
    });

    test('pilność potrzeby: progi 120/360/1440 min z zaokrągleniem czasu w górę do minuty', () {
      // potrzeba zgłoszona w t0 na `lasts` minut; sprawdzamy pilność w chwili now = depletes − left
      Urgency urg(int lasts, int leftMsBeforeDeadline, {bool life = false}) {
        final w = build([...base(fx), fx.need(fac1, t0, lasts: lasts, life: life)], t0 + lasts * min1 - leftMsBeforeDeadline);
        return needsView(w, viewerOf(fac1, t0 + lasts * min1 - leftMsBeforeDeadline), (_) => null).single.urgency;
      }

      const m = min1;
      expect(urg(1000, 120 * m), Urgency.critical);
      expect(urg(1000, 120 * m - 1), Urgency.critical);
      expect(urg(1000, 120 * m + 1), Urgency.high, reason: '120 min + 1 ms zostało → ceil = 121 min');
      expect(urg(1000, 360 * m), Urgency.high);
      expect(urg(1000, 360 * m + 1), Urgency.normal);
      expect(urg(1000, 1440 * m), Urgency.normal);
      expect(urg(1000, 1440 * m + 1), Urgency.low);
      expect(urg(1000, -5 * m), Urgency.critical, reason: 'po terminie');
      expect(urg(5000, 4000 * m, life: true), Urgency.critical);
    });

    test('odstępstwo (c): deadline_s = 0 → termin 9999, pilność niska; krytyczne zostaje krytyczne', () {
      final head = [...base(fx)];
      final evs = [
        ...head,
        fx.make(
            hq,
            (b) => b.order = pb.OrderSet(orderId: 1, version: 1, status: pb.OrderStatus.ACTIVE, product: pb.Product.WATER, qty: 1, fromSite: 10, toSite: 1),
            t0),
        fx.make(
            hq,
            (b) => b.order = pb.OrderSet(
                orderId: 2, version: 1, status: pb.OrderStatus.ACTIVE, product: pb.Product.WATER, qty: 1, fromSite: 10, toSite: 1, critical: true),
            t0),
        fx.proposal(1, pb.ProposalKind.ADD, 1, k3, t0),
        fx.proposal(2, pb.ProposalKind.ADD, 2, k3, t0),
        fx.answer(k3, 1, true, t0 + 1),
        fx.answer(k3, 2, true, t0 + 1),
      ];
      final q = queueView(build(evs, now), viewerOf(k3, now));
      expect(q.map((x) => x.deadline), everyElement(DateTime.utc(9999)));
      expect(q.firstWhere((x) => x.orderId == 1).urgency, Urgency.low);
      expect(q.firstWhere((x) => x.orderId == 2).urgency, Urgency.critical);
    });

    test('termin zlecenia poza zakresem DateTime (deadline_s ogromne) nie psuje widoku kolejki', () {
      // Rust: `deadline_s.saturating_mul(1000)`. Dart: `toInt() * 1000` + `DateTime.fromMillisecondsSinceEpoch`
      // rzuca RangeError dla > 8.64e15 ms — jedno zlecenie z błędnym terminem kładzie cały strumień `queue`.
      final evs = [
        ...base(fx),
        fx.make(
            hq,
            (b) => b.order = pb.OrderSet(
                orderId: 1,
                version: 1,
                status: pb.OrderStatus.ACTIVE,
                product: pb.Product.WATER,
                qty: 1,
                fromSite: 10,
                toSite: 1,
                deadlineS: Int64(10000000000000)),
            t0),
        fx.proposal(1, pb.ProposalKind.ADD, 1, k3, t0),
        fx.answer(k3, 1, true, t0 + 1),
      ];
      expect(() => queueView(build(evs, now), viewerOf(k3, now)), returnsNormally);
    });
  });

  // ═════════════════════════ niezależność od kolejności: wszystkie strumienie ═════════════════════════

  group('niezależność od kolejności — przez strumienie LiveRepository, każda rola', () {
    final viewers = <(String, Actor)>[
      ('kierowca K3', k3),
      ('placówka 1', fac1),
      ('magazynier W1', wh10),
      ('mieszkaniec (brak nadania)', k3),
    ];

    Future<Map<String, String>> run(Actor like, bool grant, List<st.StoredEvent> evs, {int chunks = 1}) async {
      final r = await rig(like, grant: grant, nowMs: () => now);
      final taps = AllTaps(r.repo);
      await pump();
      final per = (evs.length / chunks).ceil();
      for (var i = 0; i < evs.length; i += per) {
        await feedSafe(r.node, evs.skip(i).take(per), nowMs: now);
        await pump();
      }
      await pump();
      final d = taps.dump();
      // restart: nowe repozytorium na tym samym dzienniku odtwarza ten sam stan (spec 07 §7)
      final fresh = mkRepo(r.node, r.kp, r.sync, r.pos, nowMs: () => now);
      final t2 = AllTaps(fresh);
      await pump();
      final d2 = t2.dump();
      for (final k in d.keys) {
        expect(d2[k], d[k], reason: 'po „restarcie” strumień $k różni się od żywego');
      }
      await taps.close();
      await t2.close();
      await r.repo.dispose();
      await fresh.dispose();
      return d;
    }

    for (final (name, like) in viewers) {
      test('$name: 20 permutacji i podział na paczki dają identyczne wszystkie strumienie', () async {
        final grant = !name.startsWith('mieszkaniec');
        final evs = richStory(Fx());
        final ref = await run(like, grant, evs);
        // zrzut nie jest pusty — sprawdzamy, że testujemy coś istotnego
        expect(ref['sites'], contains('Szpital Praski'));
        expect(ref['announcements'], contains('Most zamknięty'));
        expect(ref['obstructions'], contains('7 '));
        if (grant && like == k3) expect(ref['queue'], isNotEmpty);
        if (grant && like == fac1) expect(ref['myNeeds'], isNotEmpty);
        if (grant && like == wh10) expect(ref['myStock'], isNotEmpty);
        for (var i = 0; i < 20; i++) {
          final sh = [...evs]..shuffle(Random(500 + i));
          final got = await run(like, grant, sh, chunks: 1 + i % 4);
          for (final k in ref.keys) {
            expect(got[k], ref[k], reason: 'strumień $k, permutacja $i');
          }
        }
      }, timeout: const Timeout(Duration(minutes: 3)));
    }
  });

  // ═════════════════════════ uprawnienia ról przy zapisie ═════════════════════════

  group('uprawnienia ról: każda rola × każda metoda zapisu (spec 03 §3, spec 07 §6)', () {
    final methods = <String, Future<void> Function(LiveRepository r)>{
      'setMyStatus': (r) => r.setMyStatus(Availability.open, const [], ''),
      'reportNeed': (r) => r.reportNeed(product: Product.water, qty: 1, lastsMin: 60),
      'confirmDelivery': (r) => r.confirmDelivery(1, qtyReceived: 1),
      'answerProposal': (r) => r.answerProposal(1, true),
      'progress': (r) => r.progress(1, Stage.pickedUp),
      'reportObstruction': (r) => r.reportObstruction(at: const GeoPoint(52.0, 21.00075)),
      'voteObstruction': (r) => r.voteObstruction(7, passable: false),
      'setStock': (r) => r.setStock(Product.water, 5),
    };
    final allowed = <String, Set<String>>{
      'facility': {'setMyStatus', 'reportNeed', 'confirmDelivery'},
      'driver': {'answerProposal', 'progress', 'reportObstruction', 'voteObstruction'},
      'warehouse': {'setStock'},
      'none': {},
    };

    /// Świat, w którym każda metoda dozwolonej roli ma co zrobić.
    Future<Rig> world(Actor like, {bool grant = true, int debounce = 0}) async {
      final r = await rig(like, grant: grant, graph: squareGraph(), debounce: Duration(milliseconds: debounce));
      final f = Fx();
      await feed(r.node, [
        ...base(f),
        f.order(1, 1, t0 + min1, from: 10, to: 1), // to_site = 1 (placówka fac1)
        f.proposal(1, pb.ProposalKind.ADD, 1, like.role == pb.Role.DRIVER ? like : k3, t0 + 2 * min1),
        f.obs(k5, 7, t0 + 3 * min1),
      ]);
      return r;
    }

    for (final (label, like, grant, kind) in [
      ('mieszkaniec (brak nadania)', k3, false, 'none'),
      ('spedytor (nadanie DISPATCHER)', disp2, true, 'none'),
      ('placówka', fac1, true, 'facility'),
      ('kierowca', k3, true, 'driver'),
      ('magazynier', wh10, true, 'warehouse'),
    ]) {
      test('$label: dozwolone tylko ${allowed[kind]!.isEmpty ? 'nic' : allowed[kind]!.join(', ')}', () async {
        for (final m in methods.entries) {
          final r = await world(like, grant: grant);
          if (kind == 'driver' && m.key == 'progress') {
            await feed(r.node, [Fx().answer(r.me, 1, true, t0 + 3 * min1)]);
          }
          final before = r.own().length;
          String outcome;
          try {
            await m.value(r.repo);
            outcome = 'ok';
          } on NotPermittedException {
            outcome = 'denied';
          } catch (e) {
            outcome = 'error:${e.runtimeType}';
          }
          final emitted = r.own().length - before;
          if (allowed[kind]!.contains(m.key)) {
            expect(outcome, 'ok', reason: '$label.${m.key}');
            expect(emitted, 1, reason: '$label.${m.key} powinno zapisać dokładnie jedno zdarzenie');
          } else {
            expect(outcome, 'denied', reason: '$label.${m.key}');
            expect(emitted, 0, reason: '$label.${m.key} nie może nic zapisać');
          }
          await r.repo.dispose();
        }
      });
    }

    test('po KeyRevoked żadna metoda zapisu nie jest dostępna (także natychmiast, bez czekania na odświeżenie)', () async {
      for (final like in [fac1, k3, wh10]) {
        final r = await world(like, debounce: 50);
        final tap = Tap(r.repo.identity);
        await pump();
        expect(tap.last.role, isNot(Role.resident));
        await feed(r.node, [Fx().make(hq, (b) => b.keyRevoked = pb.KeyRevoked(author: r.kp.authorId, lastValidSeq: Int64.ZERO), t0 + 5 * min1, seq: 9500)]);
        // bez pump: debounce 50 ms jeszcze nie minął
        var denied = 0;
        for (final m in methods.entries) {
          try {
            await m.value(r.repo);
          } on NotPermittedException {
            denied++;
          }
        }
        expect(denied, methods.length, reason: '${like.name}: po unieważnieniu wszystkie metody zapisu mają być zabronione');
        await pump(30);
        expect(tap.last.role, Role.resident);
        await tap.close();
        await r.repo.dispose();
      }
    });

    test('po KeyGrant (z opóźnionym odświeżaniem) zapis działa od razu', () async {
      final r = await rig(fac1, grant: false, debounce: const Duration(milliseconds: 50));
      await feed(r.node, base(Fx()));
      await expectLater(r.repo.reportNeed(product: Product.water, qty: 1, lastsMin: 60), throwsA(isA<NotPermittedException>()));
      await feed(r.node, [Fx().make(hq, (b) => b.keyGrant = pb.KeyGrant(pubkey: r.kp.publicKey, role: pb.Role.FACILITY, subjectId: 4, name: 'P4'), t0, seq: 9700)]);
      await r.repo.reportNeed(product: Product.water, qty: 1, lastsMin: 60);
      expect(r.own().single.need.siteId, 4, reason: 'site_id z nadania, nie z domyślnej');
      await r.repo.dispose();
    });

    test('zmiana klucza urządzenia (DeviceKeySource.changes) przełącza tożsamość i uprawnienia', () async {
      final kpA = await devKey(k3);
      final kpB = await devKey(fac1);
      final node = openNode();
      await feed(node, [
        Fx().make(hq, (b) => b.keyGrant = pb.KeyGrant(pubkey: kpA.publicKey, role: pb.Role.DRIVER, subjectId: 3, name: 'K3'), t0, seq: 9001),
        Fx().make(hq, (b) => b.keyGrant = pb.KeyGrant(pubkey: kpB.publicKey, role: pb.Role.FACILITY, subjectId: 1, name: 'P1'), t0, seq: 9002),
      ]);
      final keys = _SwitchKey(kpA);
      final repo = mkRepo(node, kpA, FakeSync(), FakePosition(), keys: keys);
      final id = Tap(repo.identity);
      await pump();
      expect(id.last.role, Role.driver);
      keys.switchTo(kpB);
      await pump();
      expect(id.last.role, Role.facility);
      await repo.reportNeed(product: Product.water, qty: 1, lastsMin: 30);
      expect(node.store.have().rangesOf(kpB.authorId), isNotNull, reason: 'zdarzenie napisane nowym kluczem');
      await id.close();
      await repo.dispose();
    });
  });

  // ═════════════════════════ strumienie ═════════════════════════

  group('strumienie: emisja po ingest z zewnątrz, brak emisji bez zmian, spójność', () {
    test('każdy strumień widoku emituje po zdarzeniu przyjętym z zewnątrz (mesh / serwer / LAN) — wszystkie role', () async {
      // kolejność w AllTaps.all: identity 0, sites 1, announcements 2, obstructions 3, mySite 4, myNeeds 5, queue 6, proposals 7, myStock 8, pickups 9
      Future<Set<int>> step(Rig r, AllTaps t, List<int> snap, List<st.StoredEvent> e, st.Via via) async {
        await feed(r.node, e, nowMs: now, via: via);
        await pump();
        final cur = t.all.map((x) => x.items.length).toList();
        final changed = {for (var i = 0; i < cur.length; i++) if (cur[i] > snap[i]) i};
        snap
          ..clear()
          ..addAll(cur);
        return changed;
      }

      // kierowca
      var r = await rig(k3, nowMs: () => now, grant: false);
      var t = AllTaps(r.repo);
      await pump();
      var snap = t.all.map((x) => x.items.length).toList();
      final f = Fx();
      final grant = f.make(hq, (b) => b.keyGrant = pb.KeyGrant(pubkey: r.kp.publicKey, role: pb.Role.DRIVER, subjectId: 3, name: 'K3 · Marek'), t0, seq: 9300);
      expect(await step(r, t, snap, [grant], st.Via.server), contains(0), reason: 'KeyGrant → identity');
      expect(t.identity.last.role, Role.driver);
      expect(await step(r, t, snap, base(f), st.Via.server), contains(1), reason: 'SiteUpsert → sites');
      expect(await step(r, t, snap, [f.announce('A', t0 + 50 * min1)], st.Via.nearby), contains(2));
      expect(await step(r, t, snap, [f.obs(k5, 7, t0 + 50 * min1)], st.Via.lan), contains(3));
      expect(await step(r, t, snap, [f.order(1, 1, t0 + 51 * min1, from: 10, to: 1), f.proposal(1, pb.ProposalKind.ADD, 1, k3, t0 + 51 * min1)], st.Via.server),
          contains(7));
      expect(t.proposals.last, isNotEmpty);
      expect(await step(r, t, snap, [f.answer(r.me, 1, true, t0 + 52 * min1)], st.Via.nearby), containsAll([6, 7]),
          reason: 'odpowiedź kierowcy z innego telefonu (ten sam klucz) → queue i proposals');
      expect(t.queue.last.map((q) => q.orderId), [1]);
      await t.close();
      await r.repo.dispose();

      // placówka
      r = await rig(fac1, nowMs: () => now);
      t = AllTaps(r.repo);
      await pump();
      snap = t.all.map((x) => x.items.length).toList();
      expect(await step(r, t, snap, base(f), st.Via.server), containsAll([1, 4]), reason: 'punkt własnej placówki → sites i mySite');
      expect(await step(r, t, snap, [f.status(hq, 1, pb.Availability.CLOSED, t0 + 50 * min1)], st.Via.server), contains(4));
      expect(t.mySite.last!.avail, Availability.closed);
      expect(await step(r, t, snap, [f.need(r.me, t0 + 50 * min1, qty: 3)], st.Via.nearby), contains(5));
      expect(t.myNeeds.last.single.qty, 3);
      await t.close();
      await r.repo.dispose();

      // magazynier
      r = await rig(wh10, nowMs: () => now);
      t = AllTaps(r.repo);
      await pump();
      snap = t.all.map((x) => x.items.length).toList();
      expect(await step(r, t, snap, base(f), st.Via.server), contains(4), reason: 'własny magazyn → mySite');
      expect(await step(r, t, snap, [f.stock(r.me, 10, pb.Product.WATER, 7, t0 + 50 * min1)], st.Via.server), contains(8));
      expect(t.myStock.last.single.qty, 7);
      expect(
          await step(r, t, snap, [f.order(1, 1, t0 + 51 * min1, from: 10, to: 1), f.proposal(1, pb.ProposalKind.ADD, 1, k3, t0 + 51 * min1)], st.Via.server),
          containsAll([8, 9]),
          reason: 'rezerwacja → myStock i pickups');
      await t.close();
      await r.repo.dispose();
    });

    test('nowa propozycja dla pojazdu urządzenia trafia do proposals, a po własnej odpowiedzi do queue', () async {
      final r = await rig(k3, nowMs: () => now);
      final p = Tap(r.repo.proposals);
      final q = Tap(r.repo.queue);
      await pump();
      final f = Fx();
      await feed(r.node, [...base(f), f.order(1, 1, t0 + min1, from: 10, to: 1), f.proposal(1, pb.ProposalKind.ADD, 1, k3, t0 + 2 * min1)], nowMs: now);
      await pump();
      expect(p.last.map((x) => x.proposalId), [1]);
      expect(q.last, isEmpty);
      await r.repo.answerProposal(1, true);
      await pump();
      expect(p.last, isEmpty);
      expect(q.last.map((x) => x.orderId), [1]);
      await p.close();
      await q.close();
      await r.repo.dispose();
    });

    test('duplikat, zdarzenie odrzucone i zdarzenie bez wpływu na widok nie powodują ponownej emisji tej samej treści', () async {
      final r = await rig(k3, nowMs: () => now);
      final f = Fx();
      await feed(r.node, [...base(f), f.order(1, 1, t0 + min1, from: 10, to: 1), f.proposal(1, pb.ProposalKind.ADD, 1, k3, t0 + 2 * min1)], nowMs: now);
      final t = AllTaps(r.repo);
      await pump();
      final n0 = t.totalEmissions;
      // 1. duplikat tego samego zdarzenia inną drogą — węzeł zwraca null
      final dup = f.proposal(9, pb.ProposalKind.ADD, 1, k5, t0 + 3 * min1);
      await feed(r.node, [dup], nowMs: now);
      await pump();
      final n1 = t.totalEmissions;
      await feed(r.node, [dup], nowMs: now, via: st.Via.server);
      await pump();
      expect(t.totalEmissions, n1, reason: 'duplikat (author,seq) nie może nic emitować');
      // 2. wygasłe zdarzenie — węzeł odrzuca (RejectException), brak emisji
      final old = f.announce('stare', t0 - 3 * 3600 * 1000, ttlS: 60);
      await expectLater(r.node.ingest(old.raw, st.Via.nearby, Origin.local, now), throwsA(isA<RejectException>()));
      await pump();
      expect(t.totalEmissions, n1);
      // 3. zdarzenie, które nie zmienia żadnego widoku tego urządzenia (czat, pozycja cudzego pojazdu)
      final before = t.dump();
      await feed(r.node, [f.make(k5, (b) => b.chat = pb.ChatMessage(text: 'hej'), t0 + 56 * min1, ttlS: 86400), f.beacon(k5, t0 + 56 * min1, 52.1, 21.1)], nowMs: now);
      await pump();
      expect(t.dump(), before);
      expect(t.totalEmissions, n1, reason: 'czat/pozycja cudzego pojazdu nie zmieniają żadnego widoku — strumienie nie powinny emitować identycznej treści (n0=$n0)');
      await t.close();
      await r.repo.dispose();
    });

    test('własny zapis daje dokładnie jedną emisję na dotknięty strumień (bez podwójnego odświeżenia)', () async {
      final r = await rig(fac1, nowMs: () => now, debounce: const Duration(milliseconds: 20));
      await feed(r.node, base(Fx()), nowMs: now);
      final site = Tap(r.repo.mySite);
      await pump(30);
      final n0 = site.items.length;
      await r.repo.setMyStatus(Availability.closed, const [], 'x');
      await pump(40);
      expect(site.items.length - n0, 1);
      expect(site.last!.avail, Availability.closed);
      await site.close();
      await r.repo.dispose();
    });

    test('późny subskrybent dostaje od razu stan bieżący (także po zdarzeniach bez odświeżenia debounce)', () async {
      final r = await rig(fac1, nowMs: () => now, debounce: const Duration(milliseconds: 200));
      await feed(r.node, base(Fx()), nowMs: now);
      // debounce nie minął, nikt jeszcze nie słucha
      final first = await r.repo.sites.first;
      expect(first.map((s) => s.id), [1, 4, 10, 11], reason: 'facility widzi też magazyny');
      await r.repo.dispose();
    });

    test('anulowanie subskrypcji: kolejne zdarzenia nie wywołują błędów, ponowna subskrypcja działa', () async {
      final r = await rig(k3, nowMs: () => now);
      final f = Fx();
      final t1 = Tap(r.repo.sites);
      await pump();
      await t1.close();
      await feed(r.node, base(f), nowMs: now);
      await pump();
      final t2 = Tap(r.repo.sites);
      await pump();
      expect(t2.last, isNotEmpty);
      expect(t1.items.length, 1);
      await t2.close();
      await r.repo.dispose();
    });

    test('burza zdarzeń jest zbijana: 200 zdarzeń w jednej turze to najwyżej 2 emisje', () {
      fakeAsync((async) {
        final node = openNode();
        final kp = _fixedKey;
        final repo = mkRepo(node, kp, FakeSync(), FakePosition(), debounce: const Duration(milliseconds: 50), nowMs: () => now);
        final t = Tap(repo.sites);
        async.flushMicrotasks();
        final n0 = t.items.length;
        final f = Fx();
        final evs = [
          ...base(f),
          for (var i = 0; i < 200; i++) f.status(fac1, 1, pb.Availability.OPEN, t0 + i * 1000),
        ];
        unawaited(feed(node, evs, nowMs: now));
        async.flushMicrotasks();
        async.elapse(const Duration(milliseconds: 500));
        expect(t.items.length - n0, lessThanOrEqualTo(2));
        expect(t.last.firstWhere((s) => s.id == 1).avail, Availability.open);
        unawaited(repo.dispose());
        async.flushMicrotasks();
      });
    });

    test('myPosition: stan bieżący i zmiany; syncStatus to strumień z SyncControl', () async {
      final r = await rig(k3);
      final p = Tap(r.repo.myPosition);
      final s = Tap(r.repo.syncStatus);
      await pump();
      expect(p.last, isNull);
      r.pos.moveTo(const GeoPoint(52.1, 21.1));
      r.sync.ctrl.add(const SyncStatus(peersInRange: 3, pendingOut: 2));
      await pump();
      expect((p.last!.lat, p.last!.lon), (52.1, 21.1));
      expect(s.last.peersInRange, 3);
      await p.close();
      await s.close();
      await r.repo.dispose();
    });

    test('„dotarło do sztabu” magazyniera: strumień myStock odświeża się po zmianie SyncStatus', () async {
      final r = await rig(wh10, nowMs: () => now);
      await feed(r.node, base(Fx()), nowMs: now);
      await r.repo.setStock(Product.water, 5);
      final t = Tap(r.repo.myStock);
      await pump();
      expect(t.last.single.reachedHqAt, isNull);
      final seq = r.own().last.seq.toInt();
      r.sync.acks['${hexOf(r.kp.authorId)}-$seq'] = DateTime.fromMillisecondsSinceEpoch(now);
      r.sync.ctrl.add(SyncStatus(lastServerContact: DateTime.fromMillisecondsSinceEpoch(now)));
      await pump();
      expect(t.last.single.reachedHqAt, DateTime.fromMillisecondsSinceEpoch(now));
      await t.close();
      await r.repo.dispose();
    });

    test('zegar odświeżający (tick) bez zmian stanu nie emituje powtórnie tej samej treści', () {
      fakeAsync((async) {
        final node = openNode();
        final repo = mkRepo(node, _fixedKey, FakeSync(), FakePosition(), tick: const Duration(seconds: 1), nowMs: () => now);
        final f = Fx();
        unawaited(feed(node, base(f), nowMs: now));
        async.flushMicrotasks();
        final taps = AllTaps(repo);
        async.flushMicrotasks();
        async.elapse(const Duration(milliseconds: 100));
        final n0 = taps.totalEmissions;
        async.elapse(const Duration(seconds: 10)); // czas „stoi” (nowMs stałe), zbiór zdarzeń bez zmian
        expect(taps.totalEmissions, n0, reason: '10 taktów zegara bez żadnej zmiany: strumienie emitują tę samą treść ${taps.totalEmissions - n0} razy');
        unawaited(repo.dispose());
        async.flushMicrotasks();
      });
    });

    test('tick: pilność potrzeby rośnie z czasem bez żadnego zdarzenia (strumień emituje nową klasę)', () {
      fakeAsync((async) {
        var t = t0 + 10 * min1;
        final node = openNode();
        final repo = mkRepo(node, _fixedKey, FakeSync(), FakePosition(), tick: const Duration(seconds: 30), nowMs: () => t);
        final f = Fx();
        final me = Actor(pb.Role.FACILITY, 1, 'P1', pubkey: _fixedKey.publicKey, author: _fixedKey.authorId);
        unawaited(feed(node, [
          ...base(f),
          f.make(hq, (b) => b.keyGrant = pb.KeyGrant(pubkey: _fixedKey.publicKey, role: pb.Role.FACILITY, subjectId: 1, name: 'P1'), t0, seq: 9100),
          f.need(me, t0, lasts: 400),
        ], nowMs: t));
        async.flushMicrotasks();
        final tap = Tap(repo.myNeeds);
        async.flushMicrotasks();
        expect(tap.last.single.urgency, Urgency.normal, reason: 'zostało 390 min');
        t = t0 + 41 * min1; // zostało 359 min → high
        async.elapse(const Duration(seconds: 31));
        expect(tap.last.single.urgency, Urgency.high);
        unawaited(repo.dispose());
        async.flushMicrotasks();
      });
    });
  });

  // ═════════════════════════ zegary, zamykanie, wycieki ═════════════════════════

  group('zamykanie i zegary (Timer.periodic co 1 s, debounce, tick)', () {
    test('ObservableNode bez tick: żaden zegar nie chodzi w tle; debounce znika po wykonaniu', () {
      fakeAsync((async) {
        final node = openNode();
        final repo = mkRepo(node, _fixedKey, FakeSync(), FakePosition(), debounce: const Duration(milliseconds: 50));
        expect(async.pendingTimers.length, 0);
        unawaited(feed(node, base(Fx()), nowMs: now));
        async.flushMicrotasks();
        expect(async.pendingTimers.length, 1, reason: 'jeden timer debounce');
        async.elapse(const Duration(milliseconds: 60));
        expect(async.pendingTimers.length, 0);
        unawaited(repo.dispose());
        async.flushMicrotasks();
      });
    });

    test('zwykły Node: sondowanie skrótu co pollEvery wykrywa zmiany; po dispose zero timerów', () {
      fakeAsync((async) {
        final node = Node(verifier: OpenVerifier(), store: st.EventStore.openInMemory(), device: Uint8List(8));
        final repo = mkRepo(node, _fixedKey, FakeSync(), FakePosition(), pollEvery: const Duration(seconds: 1), nowMs: () => now);
        final t = Tap(repo.sites);
        async.flushMicrotasks();
        expect(t.last, isEmpty);
        expect(async.pendingTimers.length, 1, reason: 'periodic poll');
        unawaited(feed(node, base(Fx()), nowMs: now));
        async.flushMicrotasks();
        expect(t.last, isEmpty, reason: 'zwykły Node nie powiadamia — do następnego sondowania');
        async.elapse(const Duration(milliseconds: 1100));
        expect(t.last.map((s) => s.id), [1, 4], reason: 'mieszkaniec nie widzi magazynów');
        unawaited(repo.dispose());
        async.flushMicrotasks();
        expect(async.pendingTimers.length, 0);
        async.elapse(const Duration(hours: 1)); // nic nie wybucha po zamknięciu
      });
    });

    test('dispose z oczekującym debounce i tick: zero timerów, brak emisji i wyjątków po zamknięciu', () {
      fakeAsync((async) {
        final node = openNode();
        final repo = mkRepo(node, _fixedKey, FakeSync(), FakePosition(),
            tick: const Duration(seconds: 30), debounce: const Duration(milliseconds: 50), nowMs: () => now);
        final t = Tap(repo.sites);
        async.flushMicrotasks();
        expect(async.pendingTimers.length, 1, reason: 'tick');
        unawaited(feed(node, base(Fx()), nowMs: now));
        async.flushMicrotasks();
        expect(async.pendingTimers.length, 2, reason: 'tick + debounce');
        final n = t.items.length;
        unawaited(repo.dispose());
        async.flushMicrotasks();
        expect(async.pendingTimers.length, 0);
        unawaited(feed(node, [Fx().announce('po', t0 + 56 * min1)], nowMs: now));
        async.elapse(const Duration(hours: 2));
        expect(t.items.length, n);
      });
    });

    test('dispose jest idempotentne', () async {
      final r = await rig(k3);
      await r.repo.dispose();
      await r.repo.dispose();
    });

    test('po dispose strumienie się kończą (słuchacze nie wiszą w nieskończoność)', () async {
      final r = await rig(k3, nowMs: () => now);
      final t = AllTaps(r.repo);
      await pump();
      await r.repo.dispose();
      await pump();
      final notDone = [for (var i = 0; i < t.all.length; i++) if (!t.all[i].done) i];
      expect(notDone, isEmpty, reason: 'strumienie o indeksach $notDone nie zostały zamknięte po dispose');
      await t.close();
    });

    test('słuchanie strumienia i zapis po dispose nie kończą się wyjątkiem typu NPE', () async {
      final r = await rig(fac1, nowMs: () => now);
      await r.repo.dispose();
      Object? err;
      try {
        await r.repo.sites.first.timeout(const Duration(milliseconds: 50));
      } on TimeoutException {
        // dopuszczalne: strumień zamknięty/milczący
      } on StateError {
        // dopuszczalne: „Bad state: No element” po zamknięciu
      } catch (e) {
        err = e;
      }
      expect(err, isNull, reason: 'nieoczekiwany błąd przy słuchaniu po dispose: $err');
    });

    test('M11: źródło objazdu podpięte PO subskrypcji ekranu też dostarcza propozycje', () async {
      final r = await rig(k3);
      final t = Tap(r.repo.rerouteProposal);
      await pump();
      expect(t.items, [null]);
      final src = _FakeReroute();
      r.repo.reroute = src; // „można podłączyć po utworzeniu repozytorium” (komentarz w kodzie)
      final sub = Tap(r.repo.rerouteProposal);
      await pump();
      src.ctrl.add(null);
      await pump();
      expect(sub.items, isNotEmpty, reason: 'ekran subskrybujący po podpięciu M11 dostaje strumień źródła');
      expect(t.items.length, greaterThan(1),
          reason: 'ekran zasubskrybowany przed podpięciem M11 nigdy nie dostaje strumienia źródła (getter wiąże strumień przy wywołaniu)');
      await r.repo.answerReroute(true);
      expect(src.answers, [true]);
      await t.close();
      await sub.close();
      await r.repo.dispose();
    });
  });

  // ═════════════════════════ zdarzenia emitowane przez metody zapisu (po stronie drugiego węzła) ═════════════════════════

  group('zdarzenia emitowane przez metody zapisu — weryfikacja przez prawdziwe zaufanie drugiego węzła', () {
    late Keypair hqKp, drvKp, facKp, whKp;
    late Node hqNode;
    final grantRaw = <pb.SignedEvent>[];
    var clock = t0 + 5 * min1;

    Future<void> hqEmit(void Function(pb.EventBody) f, int t) async {
      final v = await hqNode.emit(hqKp, f, t);
      grantRaw.add(v.raw);
    }

    Node trustNode({bool observable = false}) {
      final v = TrustVerifier(Trust(hqKp.publicKey));
      final dev = Uint8List.fromList(List.filled(8, 7));
      return observable
          ? ObservableNode(verifier: v, store: st.EventStore.openInMemory(), device: dev)
          : Node(verifier: v, store: st.EventStore.openInMemory(), device: dev);
    }

    setUpAll(() async {
      hqKp = await Keypair.fromSeed(await demoSeed('sztafeta-bhl-2026', pb.Role.HQ, 0));
      drvKp = await Keypair.fromSeed(await demoSeed('sztafeta-bhl-2026', pb.Role.DRIVER, 5));
      facKp = await Keypair.fromSeed(await demoSeed('sztafeta-bhl-2026', pb.Role.FACILITY, 4));
      whKp = await Keypair.fromSeed(await demoSeed('sztafeta-bhl-2026', pb.Role.WAREHOUSE, 11));
      hqNode = trustNode();
      await hqEmit((b) => b.keyGrant = pb.KeyGrant(pubkey: drvKp.publicKey, role: pb.Role.DRIVER, subjectId: 5, name: 'K5 · Tomasz'), t0);
      await hqEmit((b) => b.keyGrant = pb.KeyGrant(pubkey: facKp.publicKey, role: pb.Role.FACILITY, subjectId: 4, name: 'Punkt pomocy'), t0);
      await hqEmit((b) => b.keyGrant = pb.KeyGrant(pubkey: whKp.publicKey, role: pb.Role.WAREHOUSE, subjectId: 11, name: 'W2'), t0);
      await hqEmit((b) => b.siteUpsert = pb.SiteUpsert(siteId: 4, kind: pb.SiteKind.AID_POINT, name: 'Punkt pomocy', latE5: 5223080, lonE5: 2100430), t0);
      await hqEmit((b) => b.siteUpsert = pb.SiteUpsert(siteId: 11, kind: pb.SiteKind.WAREHOUSE_SITE, name: 'W2', latE5: 5225050, lonE5: 2102500), t0);
      for (final (oid, qty) in [(7, 6), (8, 2)]) {
        await hqEmit(
            (b) => b.order = pb.OrderSet(
                orderId: oid, version: 1, status: pb.OrderStatus.ACTIVE, product: pb.Product.WATER, qty: qty, fromSite: 11, toSite: 4, deadlineS: Int64((t0 + 3 * 3600 * 1000) ~/ 1000)),
            t0 + 1000);
        await hqEmit(
            (b) => b.proposal = pb.Proposal(proposalId: oid - 4, kind: pb.ProposalKind.ADD, orderId: oid, vehicleId: 5, position: oid - 6),
            t0 + 2000);
      }
    });

    /// Urządzenie [kp] na węźle, który zna zdarzenia sztabu.
    Future<(LiveRepository, ObservableNode, Node)> device(Keypair kp, {RoadGraph? graph}) async {
      final n = trustNode(observable: true) as ObservableNode;
      for (final raw in grantRaw) {
        await n.ingest(raw, st.Via.server, Origin.mesh, t0 + 10 * min1);
      }
      final repo = mkRepo(n, kp, FakeSync(), FakePosition(), graph: graph, nowMs: () => clock);
      // peer, który zna tylko sztab
      final peer = trustNode();
      for (final raw in grantRaw) {
        await peer.ingest(raw, st.Via.server, Origin.mesh, t0 + 10 * min1);
      }
      return (repo, n, peer);
    }

    List<st.StoredEvent> ownOf(Node n, Keypair kp) {
      final l = <st.StoredEvent>[];
      n.store.replay((e) {
        if (hexOf(e.author) == hexOf(kp.authorId)) l.add(e);
      });
      l.sort((a, b) => a.seq.compareTo(b.seq));
      return l;
    }

    /// Przekazuje zdarzenia drugiemu węzłowi (mesh albo brama) i zwraca zweryfikowane albo przyczyny odrzucenia.
    Future<List<Object>> relay(List<st.StoredEvent> evs, Node peer, Origin origin) async {
      final out = <Object>[];
      for (final e in evs) {
        try {
          final v = await peer.ingest(e.raw, st.Via.nearby, origin, clock);
          out.add(v ?? 'dup');
        } on RejectException catch (x) {
          out.add(x.reason);
        }
      }
      return out;
    }

    test('placówka: SiteStatusSet, NeedReported (klasa 0/1), DeliveryConfirmed — pola, zakres mesh, TTL, podmiot z nadania', () async {
      final (repo, node, peer) = await device(facKp);
      await repo.setMyStatus(Availability.closed, [Product.food, Product.generator], 'nota');
      await repo.reportNeed(product: Product.blankets, qty: 9, lastsMin: 120, ratePerH: 3, note: 'n1');
      await repo.reportNeed(product: Product.meds, qty: 2, lastsMin: 121, lifeThreat: true);
      await repo.reportNeed(product: Product.fuel, qty: 1, lastsMin: 600);
      await repo.confirmDelivery(7, qtyReceived: 5, lastsMin: 30);
      final own = ownOf(node, facKp);
      expect(own.map((e) => e.seq), [1, 2, 3, 4, 5], reason: 'seq bez dziur');
      for (var i = 1; i < own.length; i++) {
        expect(own[i].hlc.compareTo(own[i - 1].hlc), greaterThan(0), reason: 'hlc rosnące');
      }
      final res = await relay(own, peer, Origin.mesh);
      expect(res.whereType<Verified>().length, 5, reason: 'drugi węzeł odrzucił: $res');
      final v = res.cast<Verified>();
      final s = v[0].body.siteStatus;
      expect((s.siteId, s.avail, s.note), (4, pb.Availability.CLOSED, 'nota'));
      expect(s.lacking.toList(), [pb.Product.FOOD, pb.Product.GENERATOR]);
      expect((v[0].scope, v[0].cls, v[0].ttlS), (Scope.mesh, 3, 0));
      final n1 = v[1].body.need;
      expect((n1.siteId, n1.product, n1.qty, n1.lastsMin, n1.lifeThreat, n1.ratePerH, n1.note), (4, pb.Product.BLANKETS, 9, 120, false, 3, 'n1'));
      expect(v[1].cls, 0, reason: 'lasts_min ≤ 120 → klasa 0');
      expect(v[2].cls, 0, reason: 'life_threat → klasa 0');
      expect(v[2].body.need.lifeThreat, true);
      expect(v[3].cls, 1);
      expect(v[3].body.need.ratePerH, 0);
      final d = v[4].body.deliveryConfirmed;
      expect((d.orderId, d.qtyReceived, d.lastsMin), (7, 5, 30));
      expect((v[4].scope, v[4].cls), (Scope.mesh, 1));
      await repo.dispose();
    });

    test('kierowca: ProposalAnswer, OrderProgress (3 etapy), ObstructionObs (5 rodzajów, TTL, pozycja, odcinek), ocena', () async {
      final (repo, node, peer) = await device(drvKp, graph: squareGraph());
      await repo.answerProposal(3, true); // zlecenie 7
      await repo.answerProposal(4, false); // zlecenie 8
      await repo.progress(7, Stage.pickedUp);
      await repo.progress(7, Stage.failed);
      await repo.progress(7, Stage.delivered);
      const at = GeoPoint(52.000123456, 21.000751234); // środek odcinka 0 (52.0, 21.00075)
      for (final k in ObstructionKind.values) {
        await repo.reportObstruction(kind: k, at: at);
      }
      node.demo = true;
      await repo.reportObstruction(at: at);
      node.demo = false;
      await repo.voteObstruction(0, passable: true);
      final own = ownOf(node, drvKp);
      final res = await relay(own, peer, Origin.mesh);
      expect(res.whereType<Verified>().length, own.length, reason: 'drugi węzeł odrzucił: $res');
      final v = res.cast<Verified>();
      expect((v[0].body.proposalAnswer.proposalId, v[0].body.proposalAnswer.accept), (3, true));
      expect((v[1].body.proposalAnswer.proposalId, v[1].body.proposalAnswer.accept), (4, false));
      expect([for (final i in [2, 3, 4]) (v[i].body.orderProgress.orderId, v[i].body.orderProgress.stage)],
          [(7, pb.Stage.PICKED_UP), (7, pb.Stage.FAILED), (7, pb.Stage.DELIVERED)]);
      for (final x in v.take(5)) {
        expect((x.scope, x.cls, x.ttlS), (Scope.mesh, 1, 0));
      }
      final kinds = [pb.ObstructionKind.BLOCKED, pb.ObstructionKind.FLOODED, pb.ObstructionKind.BRIDGE_OUT, pb.ObstructionKind.ACCIDENT, pb.ObstructionKind.DEBRIS];
      for (var i = 0; i < 5; i++) {
        final o = v[5 + i].body.obstruction;
        expect((o.kind, o.passable, o.edgeId, o.latE5, o.lonE5), (kinds[i], false, 0, 5200012, 2100075), reason: 'rodzaj $i');
        expect((v[5 + i].cls, v[5 + i].ttlS), (2, 7200));
      }
      expect(v[10].ttlS, 600, reason: 'tryb demo: TTL utrudnienia 600 s');
      final vote = v[11].body.obstruction;
      expect((vote.edgeId, vote.passable, vote.kind, vote.latE5, vote.lonE5), (0, true, pb.ObstructionKind.BLOCKED, 5200012, 2100075));
      await repo.dispose();
    });

    test('magazynier: StockSet — pola, wszystkie produkty, zakres bezpośredni (mesh odrzuca WrongScope, brama przyjmuje)', () async {
      final (repo, node, peer) = await device(whKp);
      for (final p in Product.values) {
        await repo.setStock(p, 10 + p.index);
      }
      final own = ownOf(node, whKp);
      expect(own, hasLength(6));
      final viaMesh = await relay(own, peer, Origin.mesh);
      expect(viaMesh, everyElement(Reject.wrongScope));
      final viaGw = await relay(own, peer, Origin.gateway);
      expect(viaGw.whereType<Verified>(), hasLength(6), reason: '$viaGw');
      final v = viaGw.cast<Verified>();
      for (var i = 0; i < 6; i++) {
        final s = v[i].body.stockSet;
        expect((s.siteId, s.product.value, s.qty), (11, i + 1, 10 + i));
        expect((v[i].scope, v[i].cls, v[i].ttlS), (Scope.direct, 1, 0));
      }
      await repo.dispose();
    });

    test('dostępność: wszystkie cztery wartości i produkty w liście „brakuje” przechodzą bez zmian', () async {
      final (repo, node, peer) = await device(facKp);
      for (final a in Availability.values) {
        await repo.setMyStatus(a, Product.values, '');
      }
      final res = await relay(ownOf(node, facKp), peer, Origin.mesh);
      final v = res.cast<Verified>();
      expect(v.map((x) => x.body.siteStatus.avail.value), [1, 2, 3, 4]);
      expect(v.first.body.siteStatus.lacking.map((p) => p.value), [1, 2, 3, 4, 5, 6]);
      await repo.dispose();
    });

    test('równoległe zapisy: seq bez dziur i bez duplikatów, hlc ściśle rosnące (stały zegar)', () async {
      final (repo, node, peer) = await device(facKp);
      await Future.wait([for (var i = 0; i < 20; i++) repo.reportNeed(product: Product.water, qty: i + 1, lastsMin: 500)]);
      final own = ownOf(node, facKp);
      expect(own.map((e) => e.seq), List.generate(20, (i) => i + 1));
      for (var i = 1; i < own.length; i++) {
        expect(own[i].hlc.compareTo(own[i - 1].hlc), greaterThan(0));
      }
      final res = await relay(own, peer, Origin.mesh);
      expect(res.whereType<Verified>(), hasLength(20));
      await repo.dispose();
    });

    test('argumenty spoza zakresu protobuf (qty < 0) nie zapisują uszkodzonego zdarzenia', () async {
      final (repo, node, _) = await device(facKp);
      Object? err;
      try {
        await repo.reportNeed(product: Product.water, qty: -1, lastsMin: 60);
      } catch (e) {
        err = e;
      }
      final own = ownOf(node, facKp);
      // dopuszczalne: wyjątek (preferowane) albo brak zdarzenia; niedopuszczalne: zdarzenie z qty zawiniętym do ~4,29 mld
      expect(own.where((e) => e.body.need.qty > 1000000), isEmpty, reason: 'zapisano qty=${own.isEmpty ? '-' : own.last.body.need.qty}; wyjątek: $err');
      await repo.dispose();
    });
  });

  // ═════════════════════════ uzupełnienia: węzeł bez powiadomień, ponowne nadania, CANCEL przez repozytorium ═════════════════════════

  group('uzupełnienia', () {
    test('zwykły Node (bez powiadomień): zapis tuż po nadaniu roli działa bez czekania na sondowanie', () async {
      final node = Node(verifier: OpenVerifier(), store: st.EventStore.openInMemory(), device: Uint8List(8));
      final r = await rig(fac1, node: node, grant: false, pollEvery: const Duration(hours: 1));
      await feed(node, base(Fx()));
      await expectLater(r.repo.reportNeed(product: Product.water, qty: 1, lastsMin: 60), throwsA(isA<NotPermittedException>()));
      await feed(node, [Fx().make(hq, (b) => b.keyGrant = pb.KeyGrant(pubkey: r.kp.publicKey, role: pb.Role.FACILITY, subjectId: 1, name: 'P1'), t0, seq: 9800)]);
      await r.repo.reportNeed(product: Product.water, qty: 1, lastsMin: 60);
      expect(r.own(), hasLength(1));
      await r.repo.dispose();
    });

    test('kilka nadań tego samego klucza: projekcja i warstwa zaufania (Trust) wskazują tę samą rolę, niezależnie od kolejności', () async {
      final hqKp = await Keypair.fromSeed(await demoSeed('sztafeta-bhl-2026', pb.Role.HQ, 0));
      final devKp = await Keypair.fromSeed(await demoSeed('sztafeta-bhl-2026', pb.Role.DRIVER, 3));
      final src = Node(verifier: TrustVerifier(Trust(hqKp.publicKey)), store: st.EventStore.openInMemory(), device: Uint8List.fromList(List.filled(8, 1)));
      final g1 = await src.emit(hqKp, (b) => b.keyGrant = pb.KeyGrant(pubkey: devKp.publicKey, role: pb.Role.DRIVER, subjectId: 3, name: 'K3 · A'), t0);
      final g2 = await src.emit(hqKp, (b) => b.keyGrant = pb.KeyGrant(pubkey: devKp.publicKey, role: pb.Role.FACILITY, subjectId: 1, name: 'P1'), t0 + 1000);
      for (final order in [
        [g1.raw, g2.raw],
        [g2.raw, g1.raw],
      ]) {
        final trust = Trust(hqKp.publicKey);
        final n = ObservableNode(verifier: TrustVerifier(trust), store: st.EventStore.openInMemory(), device: Uint8List.fromList(List.filled(8, 2)));
        for (final raw in order) {
          await n.ingest(raw, st.Via.server, Origin.mesh, t0 + 5000);
        }
        final repo = mkRepo(n, devKp, FakeSync(), FakePosition(), nowMs: () => t0 + 5000);
        final id = await repo.identity.first;
        final trustRole = trust.roleOf(devKp.authorId);
        expect(id.role, trustRole == pb.Role.DRIVER ? Role.driver : Role.facility, reason: 'rozjazd Trust ↔ projekcja dla kolejności ${order.length}');
        await repo.dispose();
      }
    });

    test('baner „Sztab prosi o anulowanie” przez repozytorium: Usuń z kolejki / Zostaw (strumienie queue i proposals)', () async {
      final r = await rig(k3, nowMs: () => now);
      final f = Fx();
      await feed(r.node, [
        ...base(f),
        f.order(1, 1, t0 + min1, from: 10, to: 1),
        f.proposal(1, pb.ProposalKind.ADD, 1, k3, t0 + 2 * min1),
      ], nowMs: now);
      final q = Tap(r.repo.queue);
      final p = Tap(r.repo.proposals);
      await pump();
      await r.repo.answerProposal(1, true);
      await pump();
      expect(q.last.single.cancelProposalId, isNull);
      await feed(r.node, [
        f.order(1, 2, t0 + 3 * min1, from: 10, to: 1, cancelled: true),
        f.proposal(2, pb.ProposalKind.CANCEL, 1, k3, t0 + 4 * min1),
      ], nowMs: now);
      await pump();
      expect(q.last.single.cancelProposalId, 2, reason: 'kolejka nie zmienia się bez dotknięcia, baner z propozycją');
      expect(p.last.single.kind, ProposalKind.cancel);
      await r.repo.answerProposal(2, false); // Zostaw
      await pump();
      expect(q.last.single.cancelProposalId, isNull);
      expect(p.last, isEmpty);
      await q.close();
      await p.close();
      await r.repo.dispose();

      final r2 = await rig(k3, nowMs: () => now);
      final g = Fx();
      await feed(r2.node, [
        ...base(g),
        g.order(1, 1, t0 + min1, from: 10, to: 1),
        g.proposal(1, pb.ProposalKind.ADD, 1, k3, t0 + 2 * min1),
      ], nowMs: now);
      await r2.repo.answerProposal(1, true);
      expect(await r2.repo.queue.first, hasLength(1));
      await feed(r2.node, [
        g.order(1, 2, t0 + 3 * min1, from: 10, to: 1, cancelled: true),
        g.proposal(2, pb.ProposalKind.CANCEL, 1, k3, t0 + 4 * min1),
      ], nowMs: now);
      await r2.repo.answerProposal(2, true); // Usuń z kolejki
      expect(await r2.repo.queue.first, isEmpty);
      await r2.repo.dispose();
    });
  });

  // ═════════════════════════ wydajność ═════════════════════════

  group('[PERF] pełne przeliczenie świata (10 000 zdarzeń)', () {
    /// Realistyczny skład: potrzeby, pełne ścieżki zleceń, utrudnienia, statusy, pozycje, wpisy magazynów.
    List<st.StoredEvent> big(Fx f, int n) {
      final e = <st.StoredEvent>[...base(f)];
      final drivers = [k1, k2, k3, k4, k5];
      final facs = [fac1, fac4];
      var t = t0 + 1000;
      var oid = 0;
      var k = 0;
      while (e.length < n) {
        k++;
        t += 50;
        final fac = facs[k % 2];
        final drv = drivers[k % 5];
        switch (k % 6) {
          case 0:
          case 1:
            e.add(f.need(fac, t, qty: 2, lasts: 600 + k % 900, life: k % 17 == 0));
          case 2:
            e.add(f.obs(drv, k % 40, t));
            e.add(f.status(fac, fac.subject, pb.Availability.OPEN, t + 1));
          case 3:
            e.add(f.beacon(drv, t, 52.2 + (k % 100) / 1000, 21.0 + (k % 100) / 1000));
            e.add(f.stock(wh10, 10, pb.Product.WATER, 1000 - k % 500, t + 1));
          default:
            oid++;
            e.add(f.order(oid, 1, t, from: 10, to: fac.subject, qty: 1));
            e.add(f.proposal(oid, pb.ProposalKind.ADD, oid, drv, t + 1, position: oid % 7));
            e.add(f.answer(drv, oid, true, t + 2));
            e.add(f.progress(drv, oid, pb.Stage.PICKED_UP, t + 3));
            e.add(f.progress(drv, oid, pb.Stage.DELIVERED, t + 4));
            e.add(f.confirm(fac, oid, 1, t + 5));
        }
      }
      return e.take(n).toList();
    }

    test('czas przeliczenia: World.build, replay z SQLite, refresh repozytorium, skrót stanu (odpytywanie)', () async {
      final f = Fx();
      final evs = big(f, 10000);
      final r = await rig(k3, nowMs: () => t0 + 60 * min1, tick: null);
      final tIngest = Stopwatch()..start();
      await feedSafe(r.node, evs, nowMs: t0 + 60 * min1);
      tIngest.stop();
      var best = <String, double>{};
      for (var round = 0; round < 3; round++) {
        final sw = Stopwatch()..start();
        final stored = <st.StoredEvent>[];
        r.node.store.replay(stored.add);
        final replayMs = sw.elapsedMicroseconds / 1000;
        sw.reset();
        final w = World.build(stored, nowMs: t0 + 60 * min1, viewerAuthor: hexOf(r.kp.authorId));
        final buildMs = sw.elapsedMicroseconds / 1000;
        sw.reset();
        r.repo.refresh();
        final refreshMs = sw.elapsedMicroseconds / 1000;
        sw.reset();
        final h = r.node.store.have().hash();
        final haveMs = sw.elapsedMicroseconds / 1000;
        sw.reset();
        final v = Viewer(role: Role.driver, subject: 3, author: r.kp.authorId, nowMs: w.nowMs);
        final q = queueView(w, v);
        final p = proposalsView(w, v);
        final s = sitesView(w, v);
        final o = obstructionsView(w, v, null);
        final viewsMs = sw.elapsedMicroseconds / 1000;
        expect(h, isNotEmpty);
        expect(w.orders.length, greaterThan(1000));
        expect(q.length + p.length + s.length + o.length, greaterThan(0));
        final cur = {'replay': replayMs, 'build': buildMs, 'refresh': refreshMs, 'have+hash': haveMs, 'views': viewsMs};
        if (best.isEmpty) {
          best = cur;
        } else {
          cur.forEach((k, v) => best[k] = min(best[k]!, v));
        }
      }
      // przyrost: jedno nowe zdarzenie + refresh (tyle kosztuje każde przeliczenie po debounce w sesji mesh)
      final incs = <double>[];
      final ings = <double>[];
      for (var i = 0; i < 7; i++) {
        final one = f.announce('nowy $i', t0 + (61 + i) * min1);
        final sw = Stopwatch()..start();
        await r.node.ingest(one.raw, st.Via.nearby, Origin.local, t0 + 62 * min1);
        ings.add(sw.elapsedMicroseconds / 1000);
        r.repo.refresh();
        incs.add(sw.elapsedMicroseconds / 1000);
      }
      incs.sort();
      ings.sort();
      final incMs = incs[incs.length ~/ 2];
      final ingMs = ings[ings.length ~/ 2];
      stdout.writeln('[PERF] 10 000 zdarzeń (JIT, flutter test; telefon w AOT może być wolniejszy): ingest 10k do SQLite ${tIngest.elapsedMilliseconds} ms; '
          'replay ${best['replay']!.toStringAsFixed(0)} ms; World.build ${best['build']!.toStringAsFixed(0)} ms; '
          'refresh() całość ${best['refresh']!.toStringAsFixed(0)} ms; have().hash() ${best['have+hash']!.toStringAsFixed(1)} ms; '
          'widoki ${best['views']!.toStringAsFixed(0)} ms; mediana „1 zdarzenie: ingest ${ingMs.toStringAsFixed(1)} ms + refresh” razem ${incMs.toStringAsFixed(0)} ms');
      // budżet: jedno pełne przeliczenie ma się mieścić w ~0,3 s na komputerze (telefon ≈ 3–8× wolniej)
      expect(best['refresh']!, lessThan(300), reason: 'pełne przeliczenie świata dla 10 000 zdarzeń trwa ${best['refresh']!.toStringAsFixed(0)} ms');
      await r.repo.dispose();
    }, timeout: const Timeout(Duration(minutes: 3)));
  });
}

class _SwitchKey implements DeviceKeySource {
  _SwitchKey(this._kp);
  Keypair _kp;
  final StreamController<void> _c = StreamController<void>.broadcast();
  @override
  Keypair get keypair => _kp;
  @override
  Stream<void> get changes => _c.stream;
  void switchTo(Keypair k) {
    _kp = k;
    _c.add(null);
  }
}

class _FakeReroute implements RerouteSource {
  final StreamController<RerouteVM?> ctrl = StreamController<RerouteVM?>.broadcast();
  final List<bool> answers = [];
  @override
  Stream<RerouteVM?> get proposal => ctrl.stream;
  @override
  Stream<RouteVM?> get route => const Stream<RouteVM?>.empty();
  @override
  Future<void> answer(bool accept) async => answers.add(accept);
}
