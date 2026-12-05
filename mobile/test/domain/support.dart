// Pomoce testów M3: zdarzenia bez kryptografii (projekcja jest czystą funkcją zbioru zdarzeń),
// otwarta weryfikacja do testów repozytorium oraz zrzut widoków do porównań.
import 'dart:async';
import 'dart:typed_data';

import 'package:fixnum/fixnum.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/core/crypto.dart' show Keypair, authorOf, hexOf;
import 'package:sztafeta/core/hlc.dart';
import 'package:sztafeta/core/node.dart';
import 'package:sztafeta/core/priority.dart' show classOf, isExpired, kindOf, scopeOf;
import 'package:sztafeta/core/store.dart' as st;
import 'package:sztafeta/core/trust.dart';
import 'package:sztafeta/domain/domain.dart';
import 'package:sztafeta/gen/sztafeta.pb.dart' as pb;

/// 2026-05-26 ~ 17:46 UTC.
const int t0 = 1780000000000;
const int min1 = 60 * 1000;

/// Aktor z deterministycznym „kluczem” (wystarczy do `KeyGrant` i `AuthorId` w projekcji).
class Actor {
  Actor(this.role, this.subject, this.name, {Uint8List? pubkey, Uint8List? author})
      : pubkey = pubkey ?? Uint8List.fromList(List.generate(32, (i) => (role.value * 37 + subject * 11 + i * 3 + 1) & 0xff)),
        author = author ?? authorOf(pubkey ?? Uint8List.fromList(List.generate(32, (i) => (role.value * 37 + subject * 11 + i * 3 + 1) & 0xff)));

  /// Aktor o prawdziwym kluczu urządzenia.
  Actor.ofKey(Actor like, Keypair kp) : this(like.role, like.subject, like.name, pubkey: kp.publicKey, author: kp.authorId);

  final pb.Role role;
  final int subject;
  final String name;
  final Uint8List pubkey;
  final Uint8List author;
  String get ah => hexOf(author);
}

/// Sztab: autor bez nadania (klucz-korzeń).
final Actor hq = Actor(pb.Role.HQ, 0, 'Sztab', author: Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]));

final k3 = Actor(pb.Role.DRIVER, 3, 'K3 · Marek Wójcik');
final k5 = Actor(pb.Role.DRIVER, 5, 'K5 · Tomasz Lewandowski');
final k2 = Actor(pb.Role.DRIVER, 2, 'K2 · Piotr Zieliński');
final k1 = Actor(pb.Role.DRIVER, 1, 'K1 · Anna Nowak');
final k4 = Actor(pb.Role.DRIVER, 4, 'K4 · Ewa Kamińska');
final disp2 = Actor(pb.Role.DISPATCHER, 2, 'SpedPol');
final fac1 = Actor(pb.Role.FACILITY, 1, 'Szpital Praski');
final fac4 = Actor(pb.Role.FACILITY, 4, 'Punkt pomocy Plac Defilad');
final wh10 = Actor(pb.Role.WAREHOUSE, 10, 'Magazynier W1 Odolany');
final wh11 = Actor(pb.Role.WAREHOUSE, 11, 'Magazynier W2 Port Praski');

/// Fabryka zdarzeń: numeruje `seq` na autora, czas bierze z argumentu `t` (ms).
class Fx {
  final Map<String, int> _seq = {};
  int received = 0;

  st.StoredEvent make(
    Actor a,
    void Function(pb.EventBody) set,
    int t, {
    int counter = 0,
    int ttlS = 0,
    int? seq,
    st.Via via = st.Via.nearby,
    int? receivedMs,
  }) {
    final s = seq ?? ((_seq[a.ah] ?? 0) + 1);
    if (seq == null || s > (_seq[a.ah] ?? 0)) _seq[a.ah] = s;
    final hlc = Hlc.of(t, counter);
    final b = pb.EventBody(author: a.author, seq: Int64(s), hlc: hlc.value, ttlS: ttlS);
    set(b);
    final bytes = b.writeToBuffer();
    final kind = kindOf(b);
    return st.StoredEvent(
      author: a.author,
      seq: s,
      hlc: hlc,
      ttlS: ttlS,
      body: b,
      cls: classOf(b),
      kind: kind,
      scope: scopeOf(b),
      raw: pb.SignedEvent(body: bytes, sig: Uint8List(64)),
      via: via,
      receivedMs: receivedMs ?? (t + (++received)),
    );
  }

  // ── skróty ──
  st.StoredEvent grant(Actor a, int t) => make(
        hq,
        (b) => b.keyGrant = pb.KeyGrant(pubkey: a.pubkey, role: a.role, subjectId: a.subject, name: a.name),
        t,
      );

  st.StoredEvent revoke(Actor a, int lastValid, int t) =>
      make(hq, (b) => b.keyRevoked = pb.KeyRevoked(author: a.author, lastValidSeq: Int64(lastValid)), t);

  st.StoredEvent site(int id, pb.SiteKind kind, String name, double lat, double lon, int t, {String contact = ''}) => make(
        hq,
        (b) => b.siteUpsert = pb.SiteUpsert(
          siteId: id,
          kind: kind,
          name: name,
          latE5: (lat * 1e5).round(),
          lonE5: (lon * 1e5).round(),
          contact: contact,
        ),
        t,
      );

  st.StoredEvent status(Actor a, int siteId, pb.Availability av, int t,
          {List<pb.Product> lacking = const [], String note = '', int counter = 0}) =>
      make(a, (b) => b.siteStatus = pb.SiteStatusSet(siteId: siteId, avail: av, lacking: lacking, note: note), t, counter: counter);

  st.StoredEvent need(Actor a, int t,
          {pb.Product product = pb.Product.WATER, int qty = 6, int lasts = 90, bool life = false, int supersedes = 0, String note = ''}) =>
      make(
        a,
        (b) => b.need = pb.NeedReported(
          siteId: a.subject,
          product: product,
          qty: qty,
          lastsMin: lasts,
          lifeThreat: life,
          note: note,
          supersedesSeq: Int64(supersedes),
        ),
        t,
      );

  st.StoredEvent order(int id, int version, int t,
          {pb.Product product = pb.Product.WATER,
          int qty = 6,
          int from = 10,
          int to = 1,
          Actor? needBy,
          int needSeq = 0,
          int deadlineMin = 120,
          bool cancelled = false,
          bool critical = false}) =>
      make(
        hq,
        (b) => b.order = pb.OrderSet(
          orderId: id,
          version: version,
          status: cancelled ? pb.OrderStatus.CANCELLED : pb.OrderStatus.ACTIVE,
          needAuthor: needBy?.author ?? const <int>[],
          needSeq: Int64(needSeq),
          product: product,
          qty: qty,
          fromSite: from,
          toSite: to,
          deadlineS: Int64((t + deadlineMin * min1) ~/ 1000),
          critical: critical,
        ),
        t,
      );

  st.StoredEvent proposal(int id, pb.ProposalKind kind, int orderId, Actor veh, int t, {int position = 1, pb.Why? why}) => make(
        hq,
        (b) => b.proposal = pb.Proposal(
          proposalId: id,
          kind: kind,
          orderId: orderId,
          vehicleId: veh.subject,
          position: position,
          why: why,
        ),
        t,
      );

  st.StoredEvent answer(Actor a, int proposalId, bool accept, int t) =>
      make(a, (b) => b.proposalAnswer = pb.ProposalAnswer(proposalId: proposalId, accept: accept), t);

  st.StoredEvent progress(Actor a, int orderId, pb.Stage stage, int t) =>
      make(a, (b) => b.orderProgress = pb.OrderProgress(orderId: orderId, stage: stage), t);

  st.StoredEvent confirm(Actor a, int orderId, int qty, int t, {int lasts = 0}) =>
      make(a, (b) => b.deliveryConfirmed = pb.DeliveryConfirmed(orderId: orderId, qtyReceived: qty, lastsMin: lasts), t);

  st.StoredEvent obs(Actor a, int edge, int t, {bool passable = false, int ttlS = 7200, pb.ObstructionKind kind = pb.ObstructionKind.BLOCKED}) => make(
        a,
        (b) => b.obstruction = pb.ObstructionObs(
          edgeId: edge,
          kind: kind,
          passable: passable,
          latE5: (52.23 * 1e5).round(),
          lonE5: (21.01 * 1e5).round(),
        ),
        t,
        ttlS: ttlS,
      );

  st.StoredEvent stock(Actor a, int siteId, pb.Product p, int qty, int t) =>
      make(a, (b) => b.stockSet = pb.StockSet(siteId: siteId, product: p, qty: qty), t);

  st.StoredEvent announce(String text, int t, {bool alarm = false, int ttlS = 86400}) =>
      make(hq, (b) => b.announcement = pb.Announcement(text: text, alarm: alarm), t, ttlS: ttlS);

  st.StoredEvent beacon(Actor a, int t, double lat, double lon) =>
      make(a, (b) => b.beacon = pb.PositionBeacon(vehicleId: a.subject, latE5: (lat * 1e5).round(), lonE5: (lon * 1e5).round()), t, ttlS: 600);
}

/// Widz dla danego aktora (rola z kontraktu, podmiot z nadania).
Viewer viewerOf(Actor a, int nowMs, {GeoPoint? pos}) => Viewer(
      role: switch (a.role) {
        pb.Role.DRIVER => Role.driver,
        pb.Role.FACILITY => Role.facility,
        pb.Role.WAREHOUSE => Role.warehouse,
        _ => Role.resident,
      },
      subject: a.subject,
      author: a.author,
      nowMs: nowMs,
      pos: pos,
    );

World build(Iterable<st.StoredEvent> evs, int nowMs, {Actor? viewer, Map<int, int> vehicleCarrier = const {}}) =>
    World.build(evs, nowMs: nowMs, viewerAuthor: viewer?.ah, vehicleCarrier: vehicleCarrier);

// ───────────────────────── zrzut widoków ─────────────────────────

String _i(InfoVM? i) => i == null ? '-' : '${i.at.millisecondsSinceEpoch}/${i.authorLabel}/${i.via.name}';
String _r(SiteRef r) => '${r.id}:${r.name}:${r.pos.lat},${r.pos.lon}';

String dumpViews(World w, Actor who, {int? nowMs}) {
  final v = viewerOf(who, nowMs ?? w.nowMs);
  final b = StringBuffer();
  b.writeln('identity ${identityView(w, who.author, 'x').role.name}');
  for (final s in sitesView(w, v)) {
    b.writeln('site ${s.id} ${s.kind.name} ${s.name} ${s.avail?.name} ${s.lacking.map((e) => e.name)} ${s.note} ${_i(s.info)}');
  }
  for (final a in announcementsView(w)) {
    b.writeln('ann ${a.text} ${a.alarm} ${_i(a.info)}');
  }
  for (final o in obstructionsView(w, v, null)) {
    b.writeln('obs ${o.edgeId} ${o.kind.name} ${o.credibility.toStringAsFixed(6)} ${o.level.name} ${o.confirmations}/${o.denials} ${o.expiresAt.millisecondsSinceEpoch} ${o.blocksRouting} ${o.myVote} ${_i(o.info)}');
  }
  for (final n in needsView(w, v, (_) => null)) {
    b.writeln('need ${n.id} ${n.product.name} ${n.qty} ${n.lastsMin} ${n.lifeThreat} ${n.urgency.name} ${n.state.name} ${n.orderId} ${n.steps.map((s) => '${s.state.name}@${_i(s.info)}')} ${_i(n.info)}');
  }
  for (final q in queueView(w, v)) {
    b.writeln('queue ${q.orderId} ${q.product.name} ${q.qty} ${_r(q.from)} ${_r(q.to)} ${q.deadline.millisecondsSinceEpoch} ${q.urgency.name} ${q.stage.name} ${q.contact} ${q.cancelProposalId} ${q.history.map((h) => '${h.text}@${_i(h.info)}')} ${_i(q.info)}');
  }
  for (final p in proposalsView(w, v)) {
    b.writeln('prop ${p.proposalId} ${p.kind.name} ${p.orderId} ${p.qty} ${_r(p.from)} ${_r(p.to)} ${p.urgency.name} ${p.why} ${_i(p.info)}');
  }
  for (final s in stockView(w, v, (m) => DateTime.fromMillisecondsSinceEpoch(m.atMs))) {
    b.writeln('stock ${s.product.name} ${s.qty} ${s.reserved} ${s.available} ${_i(s.info)} ${s.reachedHqAt?.millisecondsSinceEpoch}');
  }
  for (final p in pickupsView(w, v, (_) => null)) {
    b.writeln('pickup ${p.orderId} ${p.product.name} ${p.qty} ${p.vehicleName} ${_r(p.to)} ${p.state.name} ${_i(p.info)}');
  }
  return b.toString();
}

/// Wszystkie widoki dla wszystkich aktorów (do porównań „ten sam stan”).
String dumpAll(World w) =>
    [for (final a in [k3, k5, k2, fac1, fac4, wh10, wh11, hq]) '== ${a.name}\n${dumpViews(w, a)}'].join('\n');

// ───────────────────────── węzeł i atrapy ─────────────────────────

/// Weryfikator bez kryptografii i bez sprawdzania ról (testy projekcji w repozytorium).
class OpenVerifier implements Verifier {
  @override
  Future<Verified> verify(pb.SignedEvent ev, int nowMs, Origin origin) async {
    final b = pb.EventBody.fromBuffer(ev.body);
    final hlc = Hlc(b.hlc);
    if (isExpired(hlc, b.ttlS, nowMs)) throw RejectException(Reject.expired);
    return Verified(
      author: Uint8List.fromList(b.author),
      seq: b.seq.toInt(),
      hlc: hlc,
      ttlS: b.ttlS,
      body: b,
      cls: classOf(b),
      scope: scopeOf(b),
      kind: kindOf(b),
      raw: ev,
    );
  }

  @override
  void apply(Verified v) {}
}

ObservableNode openNode({String label = 'telefon', int device = 1}) => ObservableNode(
      verifier: OpenVerifier(),
      store: st.EventStore.openInMemory(),
      device: Uint8List.fromList(List.filled(8, device)),
      label: label,
    );

/// Wstawia zdarzenia do węzła (zdarzenie z fabryki -> `SignedEvent`).
Future<void> feed(Node n, Iterable<st.StoredEvent> evs, {int nowMs = t0, st.Via via = st.Via.nearby}) async {
  for (final e in evs) {
    await n.ingest(e.raw, via, Origin.local, nowMs);
  }
}

/// Atrapa silnika synchronizacji: zapisuje wywołania, daje strumień stanu.
class FakeSync implements SyncControl {
  final StreamController<SyncStatus> ctrl = StreamController<SyncStatus>.broadcast();
  final List<String> calls = [];
  final Map<String, DateTime> acks = {};

  @override
  Stream<SyncStatus> get status => ctrl.stream;

  @override
  Future<void> setSyncMode(SyncMode mode) async => calls.add('mode:${mode.name}');
  @override
  Future<void> setServerCut(bool cut) async => calls.add('cut:$cut');
  @override
  Future<void> injectFake(FakeVariant variant) async => calls.add('fake:${variant.name}');
  @override
  Future<void> setDriveSimulation(bool on) async => calls.add('drive:$on');
  @override
  Future<void> setServerAddress(String url) async => calls.add('addr:$url');
  @override
  Future<void> addManualLanPeer(String hostPort) async => calls.add('peer:$hostPort');

  @override
  DateTime? serverAckAt(Uint8List author, int seq) => acks['${hexOf(author)}-$seq'];
}

class FakePosition implements PositionSource {
  FakePosition([this.current]);
  final StreamController<GeoPoint?> ctrl = StreamController<GeoPoint?>.broadcast();
  @override
  GeoPoint? current;
  @override
  Stream<GeoPoint?> get changes => ctrl.stream;
  void moveTo(GeoPoint? p) {
    current = p;
    ctrl.add(p);
  }
}

/// Repozytorium na węźle z otwartą weryfikacją; urządzenie = [me] (klucz demo z ziarna).
Future<({LiveRepository repo, ObservableNode node, FakeSync sync, Keypair kp, FakePosition pos})> openRepo(
  Actor me, {
  int Function()? nowMs,
  Map<int, int> vehicleCarrier = const {},
  dynamic graph,
  bool grantMe = true,
}) async {
  final kp = await Keypair.fromSeed(Uint8List.fromList(List.generate(32, (i) => me.subject * 7 + me.role.value + i)));
  final node = openNode();
  final fx = Fx();
  if (grantMe) {
    // nadanie dla klucza urządzenia (nie dla fikcyjnego klucza aktora)
    await feed(
      node,
      [
        fx.make(
          hq,
          (b) => b.keyGrant = pb.KeyGrant(pubkey: kp.publicKey, role: me.role, subjectId: me.subject, name: me.name),
          t0 - 10 * min1,
          seq: 9000, // poza zakresem seq używanym przez fabrykę w testach
        ),
      ],
    );
  }
  final sync = FakeSync();
  final pos = FakePosition();
  final repo = LiveRepository(
    node: node,
    keys: StaticDeviceKey(kp),
    sync: sync,
    position: pos,
    graph: graph,
    vehicleCarrier: vehicleCarrier,
    nowMs: nowMs ?? () => t0,
    tick: null,
    debounce: Duration.zero,
  );
  return (repo: repo, node: node, sync: sync, kp: kp, pos: pos);
}
