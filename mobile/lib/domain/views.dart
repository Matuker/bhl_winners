// Modele widoków z projekcji [World] dla danego widza (rola, podmiot, pozycja, chwila).
// Lustro `views.rs`; rzutowanie na typy kontraktu (contracts/models.dart).
import 'dart:math' as math;
import 'dart:typed_data';

import '../contracts/models.dart';
import '../core/crypto.dart' show hexOf;
import '../gen/sztafeta.pb.dart' as pb;
import '../routing/road_graph.dart' show RoadGraph;
import 'why.dart';
import 'world.dart';

/// Kto patrzy: rola z nadania (mieszkaniec bez nadania), podmiot, pozycja i „teraz”.
class Viewer {
  Viewer({required this.role, required this.subject, required this.author, required this.nowMs, this.pos}) : ah = hexOf(author);
  final Role role;
  final int subject;
  final Uint8List author;
  final String ah;
  final int nowMs;
  final GeoPoint? pos;
}

/// Rola z nadania -> rola kontraktu. Sztab i spedytor nie mają widoków na telefonie.
Role? roleFromPb(pb.Role r) {
  if (r == pb.Role.DRIVER) return Role.driver;
  if (r == pb.Role.FACILITY) return Role.facility;
  if (r == pb.Role.WAREHOUSE) return Role.warehouse;
  return null;
}

const int _maxDateMs = 8640000000000000;

/// ms -> `DateTime` z obcięciem do zakresu `DateTime` (termin z błędnego zdarzenia nie wywraca widoku).
DateTime _dt(int ms) => DateTime.fromMillisecondsSinceEpoch(ms.clamp(-_maxDateMs, _maxDateMs));

InfoVM infoOf(World w, Meta m) => InfoVM(at: _dt(m.atMs), authorLabel: w.labelOf(m.authorHex), via: m.via);

SiteRef siteRef(World w, int id) {
  final s = w.sites[id];
  if (s == null) return SiteRef(id: id, name: id == 0 ? 'magazyn do wyboru' : 'punkt $id', pos: const GeoPoint(0, 0));
  return SiteRef(id: id, name: s.name, pos: GeoPoint(s.lat, s.lon));
}

double distanceM(GeoPoint a, GeoPoint b) {
  const r = 6371000.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(b.lat - a.lat);
  final dLon = rad(b.lon - a.lon);
  final h = math.pow(math.sin(dLat / 2), 2) + math.cos(rad(a.lat)) * math.cos(rad(b.lat)) * math.pow(math.sin(dLon / 2), 2);
  return 2 * r * math.asin(math.sqrt(h.toDouble()));
}

/// Tożsamość urządzenia: rola z `KeyGrant` (po `KeyRevoked` albo bez nadania — mieszkaniec).
Identity identityView(World w, Uint8List author, String deviceCode) {
  final i = w.identOf(author);
  final role = i == null ? null : roleFromPb(i.role);
  if (i == null || role == null) return Identity(role: Role.resident, deviceCode: deviceCode);
  var org = '';
  if (role == Role.driver) {
    final c = w.names.vehicleCarrier[i.subject];
    org = c == null ? '' : (w.names.carriers[c] ?? '');
  }
  return Identity(role: role, name: i.name, subjectId: i.subject, grantedBy: 'sztab', orgName: org, deviceCode: deviceCode);
}

SiteVM _siteVM(World w, SiteRt s, Viewer v) {
  final st = s.status;
  final pos = GeoPoint(s.lat, s.lon);
  return SiteVM(
    id: s.id,
    kind: s.kind,
    name: s.name,
    pos: pos,
    contact: s.contact,
    avail: st?.avail,
    lacking: st?.lacking ?? const [],
    note: st?.note ?? '',
    freePlaces: st?.freePlaces,
    info: st == null ? null : infoOf(w, st.meta),
    distanceM: v.pos == null ? null : distanceM(v.pos!, pos),
  );
}

/// Publiczne punkty ze statusem; mieszkaniec nie widzi magazynów.
List<SiteVM> sitesView(World w, Viewer v) => [
      for (final s in (w.sites.values.toList()..sort((a, b) => a.id.compareTo(b.id))))
        if (!(v.role == Role.resident && s.kind == SiteKind.warehouse)) _siteVM(w, s, v),
    ];

/// Własny punkt: placówka albo magazyn (po `subject_id`); inni — `null`.
SiteVM? mySiteView(World w, Viewer v) {
  if (v.role != Role.facility && v.role != Role.warehouse) return null;
  final s = w.sites[v.subject];
  return s == null ? null : _siteVM(w, s, v);
}

List<AnnouncementVM> announcementsView(World w) => [
      for (final a in w.announcements) AnnouncementVM(text: a.text, alarm: a.alarm, info: infoOf(w, a.meta)),
    ];

List<ObstructionVM> obstructionsView(World w, Viewer v, RoadGraph? graph) => [
      for (final a in w.obstructions)
        // Odwołane przez sztab (wiarygodność 0) nie są już utrudnieniem.
        if (a.credibility > 1e-9)
        ObstructionVM(
          edgeId: a.edgeId,
          kind: a.kind,
          pos: GeoPoint(a.lat, a.lon),
          line: (graph != null && a.edgeId >= 0 && a.edgeId < graph.edgeCount)
              ? graph.edgeLine(a.edgeId)
              : [GeoPoint(a.lat, a.lon)],
          credibility: a.credibility,
          level: levelOf(a.credibility),
          confirmations: a.confirmations,
          denials: a.denials,
          expiresAt: _dt(a.expiresAtMs),
          blocksRouting: blocksRouting(a.credibility),
          myVote: a.votes.containsKey(v.ah) ? !a.votes[v.ah]! : null,
          info: infoOf(w, a.meta),
        ),
    ];

int _urgencyRank(Urgency u) => u.index; // critical, high, normal, low

Urgency _orderUrgency(OrderRt o, int nowMs) {
  if (o.deadlineMs == 0) return o.critical ? Urgency.critical : Urgency.low;
  return urgencyAt(o.deadlineMs, nowMs, o.critical);
}

DateTime _deadline(OrderRt o) => o.deadlineMs == 0 ? noDeadline : _dt(o.deadlineMs);

/// Zgłoszenia placówki (o `site_id` = podmiot widza): kolejność jak na serwerze —
/// pilność, czas do wyczerpania, identyfikator. [serverAck] mówi, kiedy serwer potwierdził
/// zdarzenie (krok „dotarło do sztabu”, zanim sztab odpowie zleceniem); `null` = jeszcze nie.
List<NeedVM> needsView(World w, Viewer v, DateTime? Function(Meta m) serverAck,
    {({DateTime eta, DateTime asOf})? Function(NeedRt n)? etaOf}) {
  final mine = [for (final n in w.needs) if (n.siteId == v.subject) n];
  final rows = <(NeedVM, int)>[];
  for (final n in mine) {
    rows.add((_needVM(w, n, v, serverAck, etaOf?.call(n)), n.depletesAtMs));
  }
  rows.sort((a, b) {
    var c = _urgencyRank(a.$1.urgency).compareTo(_urgencyRank(b.$1.urgency));
    if (c != 0) return c;
    c = a.$2.compareTo(b.$2);
    return c != 0 ? c : a.$1.id.compareTo(b.$1.id);
  });
  return [for (final r in rows) r.$1];
}

const _stepLabels = <(NeedState, String)>[
  (NeedState.saved, 'Zapisane'),
  (NeedState.reachedHq, 'Dotarło do sztabu'),
  (NeedState.driverConfirmed, 'Kierowca potwierdził'),
  (NeedState.onTheWay, 'W drodze'),
  (NeedState.delivered, 'Dostarczone'),
];

NeedVM _needVM(World w, NeedRt n, Viewer v, DateTime? Function(Meta m) serverAck, ({DateTime eta, DateTime asOf})? est) {
  final ack = n.rec.ah == v.ah ? serverAck(n.rec.meta) : null;
  var phase = n.phase;
  if (phase == NeedPhase.saved && ack != null) phase = NeedPhase.reachedHq;
  final state = switch (phase) {
    NeedPhase.saved => NeedState.saved,
    NeedPhase.reachedHq => NeedState.reachedHq,
    NeedPhase.driverConfirmed => NeedState.driverConfirmed,
    NeedPhase.onTheWay => NeedState.onTheWay,
    NeedPhase.delivered => NeedState.delivered,
    NeedPhase.superseded => NeedState.superseded,
  };
  final o = n.order;
  // znaczniki kroków (każdy z wiekiem i źródłem), jeśli już nastąpiły
  final ackMeta = ack == null ? null : Meta(ack.millisecondsSinceEpoch, '', 0, Via.server);
  final marks = <Meta?>[
    n.rec.meta,
    ackMeta ?? n.hqSeen,
    o?.firstAcceptMeta,
    o?.pickupMeta,
    o?.confirmMeta,
  ];
  final reached = switch (phase) {
    NeedPhase.saved => 0,
    NeedPhase.reachedHq => 1,
    NeedPhase.driverConfirmed => 2,
    NeedPhase.onTheWay => 3,
    NeedPhase.delivered => 4,
    NeedPhase.superseded => -1,
  };
  final steps = <NeedStepVM>[];
  if (reached >= 0) {
    for (var i = 0; i < _stepLabels.length; i++) {
      Meta? m;
      if (i <= reached) {
        // własny znacznik; gdy go brak (np. przesunięcie bez potwierdzenia), znacznik następnego kroku
        for (var j = i; j <= reached && m == null; j++) {
          m = marks[j];
        }
        m ??= n.rec.meta;
      }
      steps.add(NeedStepVM(state: _stepLabels[i].$1, label: _stepLabels[i].$2, info: m == null ? null : infoOf(w, m)));
    }
  }
  return NeedVM(
    id: n.id,
    product: n.product,
    qty: n.qty,
    lastsMin: n.lastsMin,
    lifeThreat: n.lifeThreat,
    depletesAt: _dt(n.depletesAtMs),
    urgency: urgencyAt(n.depletesAtMs, v.nowMs, n.lifeThreat),
    state: state,
    orderId: o?.id,
    note: n.note,
    steps: steps,
    eta: est?.eta,
    etaAsOf: est?.asOf,
    info: infoOf(w, n.rec.meta),
  );
}

/// Pozycje kolejki kierowcy (pojazd = podmiot widza): wyłącznie zlecenia, które pojazd przyjął
/// (`ProposalAnswer{accept}` na `ADD`) i których nie usunął przyjętym `CANCEL`.
List<QueueItemVM> queueView(World w, Viewer v) {
  final rows = <(int, int, int, QueueItemVM)>[];
  for (final o in w.orders.values) {
    if (o.terminal) continue;
    final h = o.holders.where((h) => h.vehicle == v.subject).firstOrNull;
    if (h == null) continue;
    rows.add((
      h.position,
      h.acceptedAtMs,
      o.id,
      QueueItemVM(
        orderId: o.id,
        product: o.product,
        qty: o.qty,
        from: siteRef(w, o.fromSite ?? 0),
        to: siteRef(w, o.toSite),
        deadline: _deadline(o),
        urgency: _orderUrgency(o, v.nowMs),
        stage: o.stage >= 1 ? QueueStage.pickedUp : QueueStage.confirmed,
        contact: w.sites[o.toSite]?.contact ?? '',
        cancelProposalId: o.openCancels[v.subject]?.id,
        history: [for (final e in o.history) HistoryEntryVM(text: e.text, info: infoOf(w, e.meta))],
        info: infoOf(w, o.meta),
      ),
    ));
  }
  rows.sort((a, b) {
    for (final c in [a.$1.compareTo(b.$1), a.$2.compareTo(b.$2), a.$3.compareTo(b.$3)]) {
      if (c != 0) return c;
    }
    return 0;
  });
  return [for (final r in rows) r.$4];
}

/// Propozycje czekające na decyzję kierowcy: `ADD` bez odpowiedzi (do zleceń nadal aktualnych)
/// i `CANCEL` dla zleceń, które kierowca trzyma w kolejce. Najnowsze pierwsze.
List<ProposalVM> proposalsView(World w, Viewer v) {
  final rows = <(int, ProposalVM)>[];
  for (final o in w.orders.values) {
    if (o.terminal) continue;
    for (final p in o.pending) {
      if (p.vehicle != v.subject) continue;
      if (o.cancelRequested) continue; // sztab anulował zlecenie, zanim kierowca je przyjął
      rows.add((p.proposal.hlc, _proposalVM(w, o, p.proposal, v, w.names)));
    }
    final c = o.openCancels[v.subject];
    if (c != null) rows.add((c.hlc, _proposalVM(w, o, c, v, w.names)));
  }
  rows.sort((a, b) => b.$1.compareTo(a.$1));
  return [for (final r in rows) r.$2];
}

ProposalVM _proposalVM(World w, OrderRt o, ProposalRt p, Viewer v, Names n) {
  String why;
  if (p.kind == ProposalKind.add) {
    why = p.why == null ? '' : whySentence(p.why!, p.vehicle, n);
  } else if (p.why != null) {
    why = whySentence(p.why!, p.vehicle, n);
  } else if (o.cancelRequested) {
    why = 'Sztab anulował zlecenie.';
  } else if (o.holders.length > 1 && o.holders.first.vehicle != p.vehicle) {
    why = 'Zlecenie przejął pojazd ${n.vehicle(o.holders.first.vehicle)}.';
  } else {
    why = '';
  }
  return ProposalVM(
    proposalId: p.id,
    kind: p.kind,
    orderId: o.id,
    product: o.product,
    qty: o.qty,
    from: siteRef(w, o.fromSite ?? 0),
    to: siteRef(w, o.toSite),
    deadline: _deadline(o),
    urgency: _orderUrgency(o, v.nowMs),
    why: why,
    info: infoOf(w, p.meta),
  );
}

/// Własny magazyn: ostatni wpis `StockSet` − wydania od tego czasu. [reachedHq] mówi, kiedy
/// wpis dotarł do sztabu (`null` = czeka na łączność).
List<StockVM> stockView(World w, Viewer v, DateTime? Function(Meta m) reachedHq) {
  if (v.role != Role.warehouse) return const [];
  final rows = [for (final s in w.stock.values) if (s.site == v.subject) s]..sort((a, b) => a.product.index.compareTo(b.product.index));
  return [
    for (final s in rows)
      StockVM(
        product: s.product,
        qty: s.qty,
        reserved: s.reserved,
        available: s.qty > s.reserved ? s.qty - s.reserved : 0,
        info: infoOf(w, s.meta),
        reachedHqAt: reachedHq(s.meta),
      ),
  ];
}

/// Zlecenia do wydania z magazynu widza: zarezerwowane (czeka na kierowcę), w drodze po
/// odbiór (kierowca potwierdził), odebrane. [eta] podaje przewidywany przyjazd, jeśli znany.
List<PickupVM> pickupsView(World w, Viewer v, DateTime? Function(OrderRt o) eta) {
  if (v.role != Role.warehouse) return const [];
  final rows = <PickupVM>[];
  for (final o in (w.orders.values.toList()..sort((a, b) => a.id.compareTo(b.id)))) {
    if (o.fromSite != v.subject) continue;
    final state = switch (o.state) {
      OrderState.awaitingDriver => PickupState.reserved,
      OrderState.confirmed => PickupState.enRoute,
      OrderState.pickedUp => PickupState.pickedUp,
      _ => null,
    };
    if (state == null || o.vehicle == null) continue;
    rows.add(PickupVM(
      orderId: o.id,
      product: o.product,
      qty: o.qty,
      vehicleName: w.names.vehicle(o.vehicle!),
      to: siteRef(w, o.toSite),
      state: state,
      eta: state == PickupState.enRoute ? eta(o) : null,
      info: infoOf(w, o.pickupMeta != null && state == PickupState.pickedUp ? o.pickupMeta! : (o.firstAcceptMeta ?? o.latestAdd?.meta ?? o.meta)),
    ));
  }
  return rows;
}
