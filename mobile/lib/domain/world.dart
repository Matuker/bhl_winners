// Projekcja zdarzeń na stan świata widziany z telefonu (spec 03 §7). Lustro `sz-domain`
// (`world.rs` + `derive.rs` + część `views.rs`), z pominięciem tego, czego telefon nie ma:
// ofert i dostępności floty (zakres serwer) oraz scenariusza.
//
// Zasada niezależności od kolejności: [World.build] jest czystą funkcją ZBIORU zdarzeń
// (i chwili `nowMs`). Zdarzenia trafiają do map kluczowanych tożsamością `(autor, seq)`,
// a wszystkie wybory zwycięzców mają porządek całkowity `(hlc, autor, seq)`.
import 'dart:typed_data';

import '../contracts/models.dart';
import '../core/crypto.dart' show authorOf, hexOf;
import '../core/store.dart' as st;
import '../gen/sztafeta.pb.dart' as pb;
import 'convert.dart';

const int _signBit = -9223372036854775808;

/// Porównanie hlc jako liczb bez znaku (`u64` jak w Rust): hlc z bitem 63 jest największy.
int cmpHlc(int a, int b) => (a ^ _signBit).compareTo(b ^ _signBit);

/// Domyślny moment „bez terminu” (zlecenie z `deadline_s = 0`).
final DateTime noDeadline = DateTime.utc(9999);

// ───────────────────────── rekordy surowe ─────────────────────────

/// Skąd i kiedy pochodzi informacja.
class Meta {
  const Meta(this.atMs, this.authorHex, this.seq, this.via);
  final int atMs;
  final String authorHex;
  final int seq;
  final Via via;
}

/// Zdarzenie z metadanymi lokalnymi.
class Rec<T> {
  Rec(this.author, this.seq, this.hlc, this.ttlS, this.via, this.receivedMs, this.p) : ah = hexOf(author);
  final Uint8List author;
  final String ah;
  final int seq;
  final int hlc;
  final int ttlS;
  final st.Via via;
  final int receivedMs;
  final T p;

  /// Część czasowa HLC (ms).
  int get atMs => hlc >>> 16;

  /// Moment wygaśnięcia w ms (0 = nigdy).
  int get expiresMs => ttlS == 0 ? 0 : atMs + ttlS * 1000;
  Meta get meta => Meta(atMs, ah, seq, viaFromStore(via));
  String get key => '$ah-$seq';

  /// Porządek całkowity zdarzeń `(hlc, autor, seq)`.
  int ordCmp(Rec<Object?> o) {
    var c = cmpHlc(hlc, o.hlc);
    if (c != 0) return c;
    c = ah.compareTo(o.ah);
    if (c != 0) return c;
    return seq.compareTo(o.seq);
  }

  bool ordGt(Rec<Object?> o) => ordCmp(o) > 0;
  bool ordLt(Rec<Object?> o) => ordCmp(o) < 0;
}

int _viaRank(st.Via v) => v.code;

/// Wstawia po tożsamości; przy powtórce zostaje wariant o mniejszych metadanych.
void _putExact<T>(Map<String, Rec<T>> m, Rec<T> r) {
  final o = m[r.key];
  if (o != null) {
    final c = o.receivedMs != r.receivedMs ? o.receivedMs.compareTo(r.receivedMs) : _viaRank(o.via).compareTo(_viaRank(r.via));
    if (c <= 0) return;
  }
  m[r.key] = r;
}

/// Dla klucza zostaje zdarzenie o najwyższym `seq` (ten sam autor — rozstrzyga `seq`).
void _putLatest<T>(Map<String, Rec<T>> m, String k, Rec<T> r) {
  final o = m[k];
  if (o == null || r.seq > o.seq || (r.seq == o.seq && r.receivedMs < o.receivedMs)) m[k] = r;
}

Rec<T>? _maxOrd<T>(Iterable<Rec<T>> it) {
  Rec<T>? best;
  for (final r in it) {
    if (best == null || r.ordGt(best)) best = r;
  }
  return best;
}

Rec<T>? _minOrd<T>(Iterable<Rec<T>> it) {
  Rec<T>? best;
  for (final r in it) {
    if (best == null || r.ordLt(best)) best = r;
  }
  return best;
}

// ───────────────────────── stan pochodny ─────────────────────────

class Ident {
  const Ident({required this.role, required this.subject, required this.name, required this.grantSeq});
  final pb.Role role;
  final int subject;
  final String name;
  final int grantSeq;
}

class StatusRt {
  const StatusRt({required this.avail, required this.lacking, required this.note, required this.meta, this.freePlaces});
  final Availability avail;
  final List<Product> lacking;
  final String note;
  final int? freePlaces; // null = nie podano
  final Meta meta;
}

class SiteRt {
  SiteRt({required this.id, required this.kind, required this.name, required this.lat, required this.lon, required this.contact});
  final int id;
  final SiteKind kind;
  final String name;
  final double lat;
  final double lon;
  final String contact;
  StatusRt? status;
}

/// Propozycja sztabu (ADD albo CANCEL) dla pojazdu.
class ProposalRt {
  const ProposalRt({
    required this.id,
    required this.kind,
    required this.orderId,
    required this.vehicle,
    required this.position,
    required this.why,
    required this.meta,
    required this.hlc,
  });
  final int id;
  final ProposalKind kind;
  final int orderId;
  final int vehicle;
  final int position;
  final pb.Why? why;
  final Meta meta;
  final int hlc;
  int get atMs => hlc >>> 16;
}

class HolderRt {
  const HolderRt({required this.vehicle, required this.position, required this.acceptedAtMs, required this.meta});
  final int vehicle;
  final int position;
  final int acceptedAtMs;

  /// Zdarzenie pierwszego przyjęcia (`ProposalAnswer`).
  final Meta meta;
}

class PendingRt {
  const PendingRt({required this.vehicle, required this.proposal});
  final int vehicle;
  final ProposalRt proposal;
}

/// Stany zlecenia widoczne z telefonu (oferty są w zakresie serwer, więc brak `offered`).
enum OrderState { unassigned, awaitingDriver, confirmed, pickedUp, delivered, closed, cancelled }

class HistEntry {
  const HistEntry(this.atMs, this.ah, this.seq, this.text, this.meta);
  final int atMs;
  final String ah;
  final int seq;
  final String text;
  final Meta meta;
}

class OrderRt {
  OrderRt({
    required this.id,
    required this.version,
    required this.product,
    required this.qty,
    required this.needId,
    required this.fromSite,
    required this.toSite,
    required this.deadlineMs,
    required this.critical,
    required this.transfer,
    required this.cancelRequested,
    required this.meta,
  });

  final int id;
  final int version;
  final Product product;
  final int qty;
  final String? needId;
  final int? fromSite;
  final int toSite;
  final int deadlineMs; // 0 = brak terminu
  final bool critical;
  final bool transfer; // cel jest magazynem
  final bool cancelRequested;
  final Meta meta; // najnowsza wersja `OrderSet`

  OrderState state = OrderState.unassigned;
  int? vehicle;

  /// Zwycięzca pierwszy (po `hlc` pierwszego przyjęcia).
  List<HolderRt> holders = const [];
  List<PendingRt> pending = const [];

  /// Nierozstrzygnięte `CANCEL` dla pojazdów, które trzymają zlecenie: pojazd -> propozycja.
  Map<int, ProposalRt> openCancels = const {};
  ProposalRt? latestAdd;
  int stage = 0; // 0 nic, 1 odebrano, 2 dostarczono
  Meta? pickupMeta;
  int pickupHlc = 0;
  Meta? deliverMeta;
  int deliverHlc = 0;
  Meta? confirmMeta;
  int? confirmQty;
  Meta? firstSetMeta;
  Meta? firstAcceptMeta; // przyjęcie zwycięzcy (do osi zgłoszenia)
  List<HistEntry> history = const [];

  bool get terminal => state == OrderState.delivered || state == OrderState.closed || state == OrderState.cancelled;

  /// Zlecenie rezerwuje towar w magazynie źródłowym (spec 04 §8; bez `offered`).
  bool get reserves => state == OrderState.awaitingDriver || state == OrderState.confirmed;
}

enum NeedPhase { saved, reachedHq, driverConfirmed, onTheWay, delivered, superseded }

class NeedRt {
  NeedRt({
    required this.id,
    required this.rec,
    required this.siteId,
    required this.product,
    required this.qty,
    required this.lastsMin,
    required this.lifeThreat,
    required this.note,
    required this.phase,
    required this.order,
    required this.hqSeen,
  });
  final String id;
  final Rec<pb.NeedReported> rec;
  final int siteId;
  final Product product;
  final int qty;
  final int lastsMin;
  final bool lifeThreat;
  final String note;
  final NeedPhase phase;

  /// Zlecenie powiązane (nieanulowane) — albo `null`.
  final OrderRt? order;

  /// Najwcześniejsze zdarzenie sztabu o tej potrzebie (`OrderSet`), jeśli dotarło.
  final Meta? hqSeen;
  int get depletesAtMs => rec.atMs + lastsMin * 60000;
}

class StockRt {
  const StockRt({required this.site, required this.product, required this.qty, required this.reserved, required this.meta});
  final int site;
  final Product product;
  final int qty;
  final int reserved;
  final Meta meta;
}

/// Ostatnia znana pozycja pojazdu (`PositionBeacon`, krótki TTL).
class BeaconRt {
  const BeaconRt(this.vehicle, this.lat, this.lon, this.meta);
  final int vehicle;
  final double lat;
  final double lon;
  final Meta meta;
}

class AnnouncementRt {
  const AnnouncementRt(this.text, this.alarm, this.meta, this.hlc);
  final String text;
  final bool alarm;
  final Meta meta;
  final int hlc;
}

/// Wiarygodność utrudnienia na odcinku (spec 06 §4).
class ObsAgg {
  const ObsAgg({
    required this.edgeId,
    required this.kind,
    required this.lat,
    required this.lon,
    required this.credibility,
    required this.confirmations,
    required this.denials,
    required this.expiresAtMs,
    required this.meta,
    required this.votes,
  });
  final int edgeId;
  final ObstructionKind kind;
  final double lat;
  final double lon;
  final double credibility;
  final int confirmations;
  final int denials;
  final int expiresAtMs;
  final Meta meta;

  /// Ostatnia (niewygasła) obserwacja każdego autora: autor hex -> `passable`.
  final Map<String, bool> votes;
}

const double _eps = 1e-9;
const int _maxInt = 9223372036854775807;

/// Sekundy -> ms z nasyceniem (jak `saturating_mul` w Rust); liczba ujemna to `u64` ≥ 2^63.
int _secToMsSat(int sec) => (sec < 0 || sec > _maxInt ~/ 1000) ? _maxInt : sec * 1000;

/// Zaufanie do obserwacji wg roli autora (spec 06 §4).
double obsTrust(pb.Role role) {
  if (role == pb.Role.DRIVER) return 0.5;
  if (role == pb.Role.DISPATCHER) return 0.6;
  if (role == pb.Role.HQ) return 1.0;
  return 0.0;
}

CredibilityLevel levelOf(double c) {
  if (c >= 0.85 - _eps) return CredibilityLevel.confirmed;
  if (c >= 0.75 - _eps) return CredibilityLevel.probable;
  return CredibilityLevel.unconfirmed;
}

bool blocksRouting(double c) => c >= 0.5 - _eps;

/// Klasa pilności z czasu pozostałego do terminu (spec 04 §1).
Urgency urgencyOfLeft(int leftMin, bool lifeThreat) {
  if (lifeThreat || leftMin <= 120) return Urgency.critical;
  if (leftMin <= 360) return Urgency.high;
  if (leftMin <= 1440) return Urgency.normal;
  return Urgency.low;
}

/// Pilność na chwilę [nowMs] (czas do terminu zaokrąglany w górę do minut).
Urgency urgencyAt(int deadlineMs, int nowMs, bool lifeThreat) {
  final left = deadlineMs - nowMs;
  final neg = -left;
  final floorNeg = (neg - (neg % 60000)) ~/ 60000;
  return urgencyOfLeft(-floorNeg, lifeThreat);
}

// ───────────────────────── nazwy do tekstów ─────────────────────────

const Map<Product, String> productLabels = {
  Product.water: 'Woda',
  Product.food: 'Żywność',
  Product.meds: 'Leki',
  Product.fuel: 'Paliwo',
  Product.blankets: 'Koce',
  Product.generator: 'Agregaty',
};

/// Nazwy znane z nadań kluczy i `SiteUpsert` (telefon nie ma scenariusza).
class Names {
  Names(this.sites, this.vehicles, this.carriers, this.vehicleCarrier);
  final Map<int, SiteRt> sites;

  /// vehicleId -> nazwa pojazdu (część nazwy kierowcy przed „ · ”).
  final Map<int, String> vehicles;

  /// carrierId -> nazwa przewoźnika (nadanie dyspozytora).
  final Map<int, String> carriers;
  final Map<int, int> vehicleCarrier;

  String site(int id) => sites[id]?.name ?? 'punkt $id';
  String vehicle(int id) => vehicles[id] ?? 'pojazd $id';
  String carrier(int id) => carriers[id] ?? 'przewoźnik $id';
  String product(Product p) => productLabels[p] ?? p.name;

  /// „K3 (SpedPol)”, gdy znany jest przewoźnik pojazdu; inaczej „K3”.
  String vehicleWithCarrier(int id) {
    final c = vehicleCarrier[id];
    final cn = c == null ? null : carriers[c];
    return cn == null ? vehicle(id) : '${vehicle(id)} ($cn)';
  }
}

// ───────────────────────── świat ─────────────────────────

class _Ans {
  _Ans(this.rec, this.prop);
  final Rec<pb.ProposalAnswer> rec;
  final ProposalRt prop;
  bool get accept => rec.p.accept;
}

/// Zbudowany stan świata. Niezmienny po [World.build].
class World {
  World._();

  late final int nowMs;
  late final String? viewerAuthor;
  final Map<String, Ident> idents = {}; // autor hex -> nadanie
  final Map<String, int> revoked = {}; // autor hex -> najmniejsze last_valid_seq
  final Map<int, SiteRt> sites = {};
  final List<NeedRt> needs = [];
  final Map<int, OrderRt> orders = {};
  final Map<int, ProposalRt> proposals = {};
  final List<ObsAgg> obstructions = [];
  final Map<(int, Product), StockRt> stock = {};
  final List<AnnouncementRt> announcements = []; // najnowsze pierwsze
  final Map<int, BeaconRt> beacons = {}; // pojazd -> ostatnia niewygasła pozycja
  late final Names names;

  /// Rola autora z nadania; autor bez nadania to sztab (klucz-korzeń).
  pb.Role roleOf(String ah) => idents[ah]?.role ?? pb.Role.HQ;
  int subjectOf(String ah) => idents[ah]?.subject ?? 0;

  /// Etykieta autora do `InfoVM`: nazwa z nadania, a dla sztabu „Sztab”.
  String labelOf(String ah) {
    final n = idents[ah]?.name;
    return (n == null || n.isEmpty) ? 'Sztab' : n;
  }

  /// Rola i podmiot urządzenia o danym `AuthorId`, `null` bez nadania albo po `KeyRevoked`.
  Ident? identOf(Uint8List author) {
    final ah = hexOf(author);
    if (revoked.containsKey(ah)) return null;
    return idents[ah];
  }

  bool isRevoked(Uint8List author) => revoked.containsKey(hexOf(author));

  /// Buduje stan z [events] (dowolna kolejność). [viewerAuthor] (hex) pozwala pisać historię
  /// zadania w drugiej osobie dla własnych zdarzeń. [vehicleCarrier] to opcjonalna tabela
  /// pojazd -> przewoźnik (z nadań jej nie da się odczytać; do zdań `Why`).
  factory World.build(
    Iterable<st.StoredEvent> events, {
    required int nowMs,
    String? viewerAuthor,
    Map<int, int> vehicleCarrier = const {},
  }) {
    final w = World._()
      ..nowMs = nowMs
      ..viewerAuthor = viewerAuthor;
    w._build(events, vehicleCarrier);
    return w;
  }

  void _build(Iterable<st.StoredEvent> events, Map<int, int> vehicleCarrier) {
    // ── 1. surowe zdarzenia (bez wygasłych) ──
    final grants = <String, Rec<pb.KeyGrant>>{};
    final siteUpserts = <String, Rec<pb.SiteUpsert>>{};
    final statuses = <String, Rec<pb.SiteStatusSet>>{};
    final needsRaw = <String, Rec<pb.NeedReported>>{};
    final ordersRaw = <String, Rec<pb.OrderSet>>{};
    final proposalsRaw = <String, Rec<pb.Proposal>>{};
    final answersRaw = <String, Rec<pb.ProposalAnswer>>{};
    final progressRaw = <String, Rec<pb.OrderProgress>>{};
    final confirmsRaw = <String, Rec<pb.DeliveryConfirmed>>{};
    final obsRaw = <String, Rec<pb.ObstructionObs>>{};
    final announcementsRaw = <String, Rec<pb.Announcement>>{};
    final stockRaw = <String, Rec<pb.StockSet>>{};
    final beaconsRaw = <String, Rec<pb.PositionBeacon>>{};

    for (final e in events) {
      // obserwacje utrudnień: wygasanie dopiero po wyborze ostatniej obserwacji autora (jak Rust)
      if (e.body.whichPayload() != pb.EventBody_Payload.obstruction && st.isExpiredAt(st.expiresMs(e.hlc, e.ttlS), nowMs)) {
        continue;
      }
      final b = e.body;
      Rec<T> mk<T>(T p) => Rec<T>(e.author, e.seq, e.hlc.value.toInt(), e.ttlS, e.via, e.receivedMs, p);
      switch (b.whichPayload()) {
        case pb.EventBody_Payload.keyGrant:
          _putExact(grants, mk(b.keyGrant));
        case pb.EventBody_Payload.keyRevoked:
          final r = b.keyRevoked;
          if (r.author.length == 8) {
            final a = hexOf(r.author);
            final lv = r.lastValidSeq.toInt();
            final cur = revoked[a];
            revoked[a] = cur == null || lv < cur ? lv : cur;
          }
        case pb.EventBody_Payload.siteUpsert:
          _putLatest(siteUpserts, '${b.siteUpsert.siteId}/${hexOf(e.author)}', mk(b.siteUpsert));
        case pb.EventBody_Payload.siteStatus:
          _putLatest(statuses, '${b.siteStatus.siteId}/${hexOf(e.author)}', mk(b.siteStatus));
        case pb.EventBody_Payload.need:
          _putExact(needsRaw, mk(b.need));
        case pb.EventBody_Payload.order:
          _putExact(ordersRaw, mk(b.order));
        case pb.EventBody_Payload.proposal:
          _putExact(proposalsRaw, mk(b.proposal));
        case pb.EventBody_Payload.proposalAnswer:
          _putExact(answersRaw, mk(b.proposalAnswer));
        case pb.EventBody_Payload.orderProgress:
          _putExact(progressRaw, mk(b.orderProgress));
        case pb.EventBody_Payload.deliveryConfirmed:
          _putExact(confirmsRaw, mk(b.deliveryConfirmed));
        case pb.EventBody_Payload.obstruction:
          _putExact(obsRaw, mk(b.obstruction));
        case pb.EventBody_Payload.announcement:
          _putExact(announcementsRaw, mk(b.announcement));
        case pb.EventBody_Payload.stockSet:
          _putExact(stockRaw, mk(b.stockSet));
        case pb.EventBody_Payload.beacon:
          _putLatest(beaconsRaw, '${b.beacon.vehicleId}/${hexOf(e.author)}', mk(b.beacon));
        case pb.EventBody_Payload.chat:
        case pb.EventBody_Payload.offerIssued:
        case pb.EventBody_Payload.offerAnswered:
        case pb.EventBody_Payload.vehicleAvail:
        case pb.EventBody_Payload.notSet:
          break;
      }
    }

    bool live<T>(Rec<T> r) {
      final l = revoked[r.ah];
      return l == null || r.seq <= l;
    }

    List<Rec<T>> liveSorted<T>(Map<String, Rec<T>> m) {
      final l = m.values.where(live).toList()..sort((a, b) => a.ordCmp(b));
      return l;
    }

    // ── 2. tożsamości z nadań (rola tylko z KeyGrant) ──
    // Jak w `Trust.apply`: dla tego samego klucza obowiązuje nadanie o najniższym `seq`.
    for (final g in liveSorted(grants)) {
      final p = g.p;
      if (p.pubkey.length != 32 || p.role == pb.Role.ROLE_UNSPECIFIED || p.role == pb.Role.HQ) continue;
      final id = hexOf(authorOf(p.pubkey));
      final old = idents[id];
      if (old == null || old.grantSeq > g.seq) {
        idents[id] = Ident(role: p.role, subject: p.subjectId, name: p.name, grantSeq: g.seq);
      }
    }

    // ── 3. punkty ──
    for (final r in liveSorted(siteUpserts)) {
      final kind = siteKindFromPb(r.p.kind.value);
      if (kind == null) continue;
      // wygrywa najwyższy ord; liveSorted idzie rosnąco, więc ostatni nadpisuje
      sites[r.p.siteId] = SiteRt(
        id: r.p.siteId,
        kind: kind,
        name: r.p.name,
        lat: fromE5(r.p.latE5),
        lon: fromE5(r.p.lonE5),
        contact: r.p.contact,
      );
    }
    final bestStatus = <int, Rec<pb.SiteStatusSet>>{};
    for (final r in liveSorted(statuses)) {
      if (availFromPb(r.p.avail.value) == null || !sites.containsKey(r.p.siteId)) continue;
      final e = bestStatus[r.p.siteId];
      if (e == null || r.ordGt(e)) bestStatus[r.p.siteId] = r;
    }
    for (final MapEntry(key: id, value: r) in bestStatus.entries) {
      sites[id]!.status = StatusRt(
        avail: availFromPb(r.p.avail.value)!,
        lacking: [for (final p in r.p.lacking) ?productFromPb(p.value)],
        note: r.p.note,
        freePlaces: r.p.hasFreePlaces() ? r.p.freePlaces : null,
        meta: r.meta,
      );
    }

    // ── 4. nazwy ──
    final vehicleNames = <int, String>{};
    final carrierNames = <int, String>{};
    for (final MapEntry(key: ah, value: i) in (idents.entries.toList()..sort((a, b) => a.key.compareTo(b.key)))) {
      if (revoked.containsKey(ah)) continue;
      if (i.role == pb.Role.DRIVER) {
        vehicleNames.putIfAbsent(i.subject, () => i.name.split('·').first.trim());
      } else if (i.role == pb.Role.DISPATCHER) {
        carrierNames.putIfAbsent(i.subject, () => i.name);
      }
    }
    names = Names(sites, vehicleNames, carrierNames, vehicleCarrier);

    // ── 5. propozycje i odpowiedzi kierowców ──
    for (final p in liveSorted(proposalsRaw)) {
      if (p.p.kind != pb.ProposalKind.ADD && p.p.kind != pb.ProposalKind.CANCEL) continue;
      final cur = proposals[p.p.proposalId];
      // powtórzony `proposal_id`: zostaje zdarzenie o mniejszym kluczu (autor, seq)
      if (cur != null && _keyLess(cur.meta, p)) continue;
      proposals[p.p.proposalId] = ProposalRt(
        id: p.p.proposalId,
        kind: p.p.kind == pb.ProposalKind.ADD ? ProposalKind.add : ProposalKind.cancel,
        orderId: p.p.orderId,
        vehicle: p.p.vehicleId,
        position: p.p.position,
        why: p.p.hasWhy() ? p.p.why : null,
        meta: p.meta,
        hlc: p.hlc,
      );
    }
    final propsByOrder = <int, List<ProposalRt>>{};
    for (final p in proposals.values) {
      propsByOrder.putIfAbsent(p.orderId, () => []).add(p);
    }
    int propOrd(ProposalRt a, ProposalRt b) {
      final c = cmpHlc(a.hlc, b.hlc);
      return c != 0 ? c : _cmpMeta(a.meta, b.meta);
    }

    final ansByOrder = <int, List<_Ans>>{};
    for (final a in liveSorted(answersRaw)) {
      final p = proposals[a.p.proposalId];
      if (p == null) continue;
      // odpowiedź od autora, którego pojazd ≠ pojazd z propozycji, nie zmienia stanu
      if (roleOf(a.ah) != pb.Role.DRIVER || subjectOf(a.ah) != p.vehicle) continue;
      ansByOrder.putIfAbsent(p.orderId, () => []).add(_Ans(a, p));
    }

    // ── 6. zlecenia ──
    final setsByOrder = <int, List<Rec<pb.OrderSet>>>{};
    for (final s in liveSorted(ordersRaw)) {
      setsByOrder.putIfAbsent(s.p.orderId, () => []).add(s);
    }
    final progressByOrder = <int, List<Rec<pb.OrderProgress>>>{};
    for (final p in liveSorted(progressRaw)) {
      progressByOrder.putIfAbsent(p.p.orderId, () => []).add(p);
    }
    final confirmsByOrder = <int, List<Rec<pb.DeliveryConfirmed>>>{};
    for (final c in liveSorted(confirmsRaw)) {
      confirmsByOrder.putIfAbsent(c.p.orderId, () => []).add(c);
    }

    final oids = setsByOrder.keys.toList()..sort();
    for (final oid in oids) {
      final sets = setsByOrder[oid]!;
      Rec<pb.OrderSet> latest = sets.first;
      for (final s in sets) {
        if (s.p.version > latest.p.version || (s.p.version == latest.p.version && s.ordGt(latest))) latest = s;
      }
      final product = productFromPb(latest.p.product.value);
      if (product == null) continue;
      final cancelRequested = latest.p.status == pb.OrderStatus.CANCELLED;
      final toSite = latest.p.toSite;
      final fromSite = latest.p.fromSite != 0 ? latest.p.fromSite : null;
      final needId = (latest.p.needAuthor.length == 8 && latest.p.needSeq.toInt() > 0)
          ? '${hexOf(latest.p.needAuthor)}-${latest.p.needSeq}'
          : null;
      final o = OrderRt(
        id: oid,
        version: latest.p.version,
        product: product,
        qty: latest.p.qty,
        needId: needId,
        fromSite: fromSite,
        toSite: toSite,
        deadlineMs: _secToMsSat(latest.p.deadlineS.toInt()),
        critical: latest.p.critical,
        transfer: sites[toSite]?.kind == SiteKind.warehouse,
        cancelRequested: cancelRequested,
        meta: latest.meta,
      );
      o.firstSetMeta = sets.first.meta;

      final ordProps = (propsByOrder[oid] ?? const <ProposalRt>[]);
      final ordAns = ansByOrder[oid] ?? const <_Ans>[];
      final vehs = {for (final p in ordProps) p.vehicle}.toList()..sort();

      final holders = <(HolderRt, _Ans)>[];
      final pending = <PendingRt>[];
      final everAccepted = <int>{};
      final openCancels = <int, ProposalRt>{};
      for (final v in vehs) {
        final adds = ordProps.where((p) => p.vehicle == v && p.kind == ProposalKind.add).toList();
        final cancels = ordProps.where((p) => p.vehicle == v && p.kind == ProposalKind.cancel).toList();
        final ans = ordAns.where((a) => a.prop.vehicle == v).toList();
        _Ans? latestAcc;
        _Ans? firstAdd;
        for (final a in ans) {
          if (!a.accept) continue;
          if (latestAcc == null || a.rec.ordGt(latestAcc.rec)) latestAcc = a;
          if (a.prop.kind == ProposalKind.add && (firstAdd == null || a.rec.ordLt(firstAdd.rec))) firstAdd = a;
        }
        var holding = false;
        if (firstAdd != null) {
          everAccepted.add(v);
          if (latestAcc!.prop.kind == ProposalKind.add) {
            holding = true;
            holders.add((
              HolderRt(vehicle: v, position: firstAdd.prop.position, acceptedAtMs: firstAdd.rec.atMs, meta: firstAdd.rec.meta),
              firstAdd,
            ));
          }
        }
        bool answered(ProposalRt p) => ans.any((a) => a.prop.id == p.id);
        if (!holding) {
          ProposalRt? best;
          for (final p in adds) {
            if (answered(p) || cancels.any((c) => propOrd(c, p) > 0)) continue;
            if (best == null || propOrd(p, best) > 0) best = p;
          }
          if (best != null) pending.add(PendingRt(vehicle: v, proposal: best));
        } else {
          ProposalRt? best;
          for (final c in cancels) {
            if (answered(c)) continue;
            if (best == null || propOrd(c, best) > 0) best = c;
          }
          if (best != null) openCancels[v] = best;
        }
      }
      holders.sort((a, b) => a.$2.rec.ordCmp(b.$2.rec));
      pending.sort((a, b) => propOrd(a.proposal, b.proposal));
      o.holders = [for (final h in holders) h.$1];
      o.pending = pending;
      o.openCancels = openCancels;
      o.firstAcceptMeta = o.holders.isEmpty ? null : o.holders.first.meta;
      final adds = ordProps.where((p) => p.kind == ProposalKind.add).toList();
      if (adds.isNotEmpty) {
        adds.sort(propOrd);
        o.latestAdd = adds.last;
      }

      // postęp: tylko od kierowcy, którego kolejce zlecenie należało w chwili zdarzenia (spec 03 §2:
      // „zlecenie w kolejce autora”): ostatnia przyjęta odpowiedź tego pojazdu przed zdarzeniem to ADD
      // (po przyjętym CANCEL późny postęp nie wskrzesza zlecenia). Zdarzenie sprzed pierwszego
      // przyjęcia (rozbieżność zegarów) liczy się, jeśli pojazd kiedykolwiek przyjął ADD.
      bool progressAllowed(Rec<pb.OrderProgress> p, int veh) {
        _Ans? prior;
        for (final a in ordAns) {
          if (a.prop.vehicle != veh || !a.accept || a.rec.ordCmp(p) >= 0) continue;
          if (prior == null || a.rec.ordGt(prior.rec)) prior = a;
        }
        return prior == null ? everAccepted.contains(veh) : prior.prop.kind == ProposalKind.add;
      }

      final hist = <HistEntry>[];
      var stage = 0;
      (int, Meta)? pickMark; // (hlc, meta) najwcześniejszego odbioru
      (int, Meta)? delMark;
      (int, int)? progressVehicle; // (hlc, pojazd)
      for (final p in progressByOrder[oid] ?? const <Rec<pb.OrderProgress>>[]) {
        if (roleOf(p.ah) != pb.Role.DRIVER || !progressAllowed(p, subjectOf(p.ah))) continue;
        final veh = subjectOf(p.ah);
        final mine = p.ah == viewerAuthor;
        final sv = p.p.stage;
        final rank = sv == pb.Stage.PICKED_UP ? 1 : (sv == pb.Stage.DELIVERED ? 2 : 0);
        final text = sv == pb.Stage.PICKED_UP
            ? (mine ? 'Odebrano towar' : 'Odebrano towar (${names.vehicle(veh)})')
            : sv == pb.Stage.DELIVERED
                ? (mine ? 'Dostarczono' : 'Dostarczono (${names.vehicle(veh)})')
                : sv == pb.Stage.FAILED
                    ? (mine ? 'Zgłoszono niepowodzenie dostawy' : 'Kierowca ${names.vehicle(veh)} zgłosił niepowodzenie dostawy')
                    : null;
        if (text != null) hist.add(HistEntry(p.atMs, p.ah, p.seq, text, p.meta));
        if (rank == 0) continue;
        if (rank > stage) stage = rank;
        if (progressVehicle == null || cmpHlc(p.hlc, progressVehicle.$1) < 0) progressVehicle = (p.hlc, veh);
        if (pickMark == null || cmpHlc(p.hlc, pickMark.$1) < 0) pickMark = (p.hlc, p.meta);
        if (rank == 2 && (delMark == null || cmpHlc(p.hlc, delMark.$1) < 0)) delMark = (p.hlc, p.meta);
      }
      // potwierdzenie przez placówkę docelową
      final confirm = _minOrd(
        (confirmsByOrder[oid] ?? const <Rec<pb.DeliveryConfirmed>>[]).where(
          (c) => roleOf(c.ah) == pb.Role.FACILITY && subjectOf(c.ah) == toSite,
        ),
      );
      if (confirm != null) {
        if (stage < 2) stage = 2;
        hist.add(HistEntry(
          confirm.atMs,
          confirm.ah,
          confirm.seq,
          confirm.ah == viewerAuthor
              ? 'Potwierdziłeś odbiór: ${confirm.p.qtyReceived} j.ł.'
              : 'Placówka potwierdziła odbiór: ${confirm.p.qtyReceived} j.ł. (${names.site(toSite)})',
          confirm.meta,
        ));
        o.confirmMeta = confirm.meta;
        o.confirmQty = confirm.p.qtyReceived;
        if (delMark == null) {
          delMark = (confirm.hlc, confirm.meta);
          pickMark ??= delMark;
        }
      }
      o.stage = stage;
      o.pickupMeta = pickMark?.$2;
      o.pickupHlc = pickMark?.$1 ?? 0;
      o.deliverMeta = delMark?.$2;
      o.deliverHlc = delMark?.$1 ?? 0;

      if (confirm != null) {
        o.state = OrderState.closed;
      } else if (stage >= 2) {
        o.state = o.transfer ? OrderState.closed : OrderState.delivered;
      } else if (stage == 1) {
        o.state = OrderState.pickedUp;
      } else if (cancelRequested && o.holders.isEmpty) {
        o.state = OrderState.cancelled;
      } else if (o.holders.isNotEmpty) {
        o.state = OrderState.confirmed;
      } else if (o.pending.isNotEmpty) {
        o.state = OrderState.awaitingDriver;
      } else {
        o.state = OrderState.unassigned;
      }
      o.vehicle = o.holders.isNotEmpty
          ? o.holders.first.vehicle
          : (stage > 0 && progressVehicle != null)
              ? progressVehicle.$2
              : (o.pending.isNotEmpty ? o.pending.first.vehicle : null);

      // historia
      String lbl(int q) => '${names.product(product)} ×$q';
      for (final s in sets) {
        final t = s.p.status == pb.OrderStatus.CANCELLED
            ? 'Sztab anulował zlecenie (wersja ${s.p.version})'
            : s.p.version <= 1
                ? 'Utworzono zlecenie: ${lbl(s.p.qty)} z ${s.p.fromSite != 0 ? names.site(s.p.fromSite) : 'magazyn do wyboru'} do ${names.site(s.p.toSite)}'
                : 'Zmiana zlecenia (wersja ${s.p.version}): magazyn ${s.p.fromSite != 0 ? names.site(s.p.fromSite) : 'do wyboru'}';
        hist.add(HistEntry(s.atMs, s.ah, s.seq, t, s.meta));
      }
      for (final p in ordProps) {
        final t = p.kind == ProposalKind.cancel
            ? 'Sztab prosi o anulowanie (${names.vehicle(p.vehicle)})'
            : 'Propozycja dla kierowcy ${names.vehicle(p.vehicle)}';
        hist.add(HistEntry(p.atMs, p.meta.authorHex, p.meta.seq, t, p.meta));
      }
      for (final a in ordAns) {
        final mine = a.rec.ah == viewerAuthor;
        final vn = names.vehicle(a.prop.vehicle);
        final t = switch ((a.prop.kind, a.accept)) {
          (ProposalKind.add, true) => mine ? 'Przyjąłeś propozycję' : 'Kierowca $vn przyjął zlecenie',
          (ProposalKind.add, false) => mine ? 'Odrzuciłeś propozycję' : 'Kierowca $vn odrzucił zlecenie',
          (ProposalKind.cancel, true) => mine ? 'Usunąłeś zlecenie z kolejki' : 'Kierowca $vn przyjął anulowanie zlecenia',
          (ProposalKind.cancel, false) =>
            mine ? 'Zostawiłeś zlecenie mimo prośby o anulowanie' : 'Kierowca $vn zachował zlecenie mimo prośby o anulowanie',
        };
        hist.add(HistEntry(a.rec.atMs, a.rec.ah, a.rec.seq, t, a.rec.meta));
      }
      hist.sort((a, b) {
        var c = a.atMs.compareTo(b.atMs);
        if (c != 0) return c;
        c = a.ah.compareTo(b.ah);
        if (c != 0) return c;
        c = a.seq.compareTo(b.seq);
        return c != 0 ? c : a.text.compareTo(b.text);
      });
      o.history = hist;
      orders[oid] = o;
    }

    // ── 7. potrzeby ──
    final liveNeeds = liveSorted(needsRaw);
    final superseded = <String>{
      for (final n in liveNeeds)
        if (n.p.supersedesSeq.toInt() != 0) '${n.ah}-${n.p.supersedesSeq}',
    };
    final ordersByNeed = <String, List<OrderRt>>{};
    for (final o in orders.values) {
      if (o.needId != null) ordersByNeed.putIfAbsent(o.needId!, () => []).add(o);
    }
    for (final n in liveNeeds) {
      final product = productFromPb(n.p.product.value);
      if (product == null) continue;
      final id = n.key;
      final linked = (ordersByNeed[id] ?? const <OrderRt>[]).where((o) => o.state != OrderState.cancelled).toList();
      OrderRt? order;
      NeedPhase phase;
      if (superseded.contains(id)) {
        phase = NeedPhase.superseded;
      } else if ((order = _firstWhere(linked, (o) => o.state == OrderState.closed)) != null) {
        phase = NeedPhase.delivered;
      } else if ((order = _firstWhere(linked, (o) => o.stage >= 1)) != null) {
        phase = NeedPhase.onTheWay;
      } else if ((order = _firstWhere(linked, (o) => o.holders.isNotEmpty)) != null) {
        phase = NeedPhase.driverConfirmed;
      } else if (linked.isNotEmpty) {
        order = linked.first;
        phase = NeedPhase.reachedHq;
      } else {
        phase = NeedPhase.saved;
      }
      needs.add(NeedRt(
        id: id,
        rec: n,
        siteId: n.p.siteId,
        product: product,
        qty: n.p.qty,
        lastsMin: n.p.lastsMin,
        lifeThreat: n.p.lifeThreat,
        note: n.p.note,
        phase: phase,
        order: order,
        hqSeen: _earliest([for (final o in ordersByNeed[id] ?? const <OrderRt>[]) o.firstSetMeta!]),
      ));
    }
    needs.sort((a, b) => a.id.compareTo(b.id));

    // ── 8. ewidencja magazynów: ostatni wpis − wydania od tego czasu ──
    final perAuthor = <String, Rec<pb.StockSet>>{};
    for (final s in liveSorted(stockRaw)) {
      final p = productFromPb(s.p.product.value);
      if (p == null) continue;
      final k = '${s.p.siteId}/${p.index}/${s.ah}';
      final e = perAuthor[k];
      if (e == null || s.seq > e.seq) perAuthor[k] = s;
    }
    final base = <(int, Product), Rec<pb.StockSet>>{};
    for (final s in perAuthor.values) {
      final k = (s.p.siteId, productFromPb(s.p.product.value)!);
      final e = base[k];
      if (e == null || s.ordGt(e)) base[k] = s;
    }
    final fin = <(int, Product), (int, Meta)>{};
    for (final MapEntry(key: k, value: s) in base.entries) {
      fin[k] = (s.p.qty, s.meta);
    }
    final deltas = <((int, Product), int, int, Meta)>[];
    for (final oid in oids) {
      final o = orders[oid];
      if (o == null) continue;
      if (o.pickupMeta != null && o.fromSite != null) {
        deltas.add(((o.fromSite!, o.product), -o.qty, o.pickupHlc, o.pickupMeta!));
      }
      if (o.deliverMeta != null && o.transfer) {
        deltas.add(((o.toSite, o.product), o.qty, o.deliverHlc, o.deliverMeta!));
      }
    }
    for (final (k, d, h, m) in deltas) {
      final b = base[k]?.hlc;
      if (b != null && cmpHlc(h, b) <= 0) continue; // wpis `StockSet` jest nowszy — już obejmuje to zdarzenie
      final cur = fin[k];
      if (cur != null) {
        final q = cur.$1 + d;
        fin[k] = (q < 0 ? 0 : q, cur.$2);
      } else if (d > 0) {
        fin[k] = (d, m);
      }
    }
    final reserved = <(int, Product), int>{};
    for (final o in orders.values.where((o) => o.reserves)) {
      if (o.fromSite != null) reserved[(o.fromSite!, o.product)] = (reserved[(o.fromSite!, o.product)] ?? 0) + o.qty;
    }
    for (final MapEntry(key: k, value: v) in fin.entries) {
      stock[k] = StockRt(site: k.$1, product: k.$2, qty: v.$1 < 0 ? 0 : v.$1, reserved: reserved[k] ?? 0, meta: v.$2);
    }

    // ── 9. utrudnienia (spec 06 §4) ──
    final lastByAuthor = <String, Rec<pb.ObstructionObs>>{};
    for (final o in liveSorted(obsRaw)) {
      final k = '${o.p.edgeId}/${o.ah}';
      final e = lastByAuthor[k];
      if (e == null || o.seq > e.seq) lastByAuthor[k] = o;
    }
    final byEdge = <int, List<Rec<pb.ObstructionObs>>>{};
    for (final o in lastByAuthor.values) {
      if (st.isExpiredAt(o.expiresMs, nowMs)) continue; // wygasła ostatnia obserwacja: autor nic nie wnosi
      byEdge.putIfAbsent(o.p.edgeId, () => []).add(o);
    }
    final edges = byEdge.keys.toList()..sort();
    for (final edge in edges) {
      final obs = byEdge[edge]!..sort((a, b) => a.ah.compareTo(b.ah));
      final blocked = obs.where((o) => !o.p.passable).toList();
      final latest = _maxOrd(blocked);
      if (latest == null) continue;
      final clear = obs.where((o) => o.p.passable).toList();
      double t(Rec<pb.ObstructionObs> o) => obsTrust(roleOf(o.ah));
      var pBlock = 1.0;
      for (final o in blocked) {
        pBlock *= 1.0 - t(o);
      }
      pBlock = 1.0 - pBlock;
      var pClear = 1.0;
      for (final o in clear) {
        pClear *= 1.0 - t(o);
      }
      var exp = 0;
      var never = false;
      for (final o in obs) {
        final e = o.expiresMs;
        if (e == 0) {
          never = true;
        } else if (e > exp) {
          exp = e;
        }
      }
      obstructions.add(ObsAgg(
        edgeId: edge,
        kind: obstructionKindFromPb(latest.p.kind.value),
        lat: fromE5(latest.p.latE5),
        lon: fromE5(latest.p.lonE5),
        credibility: pBlock * pClear,
        confirmations: blocked.length,
        denials: clear.length,
        expiresAtMs: never ? 8640000000000000 : exp,
        meta: latest.meta,
        votes: {for (final o in obs) o.ah: o.p.passable},
      ));
    }

    // ── 9b. pozycje pojazdów: ostatnia wg ord na pojazd ──
    final bestBeacon = <int, Rec<pb.PositionBeacon>>{};
    for (final b in liveSorted(beaconsRaw)) {
      final e = bestBeacon[b.p.vehicleId];
      if (e == null || b.ordGt(e)) bestBeacon[b.p.vehicleId] = b;
    }
    for (final MapEntry(key: veh, value: b) in bestBeacon.entries) {
      beacons[veh] = BeaconRt(veh, fromE5(b.p.latE5), fromE5(b.p.lonE5), b.meta);
    }

    // ── 10. komunikaty (niewygasłe, najnowsze pierwsze) ──
    final ann = liveSorted(announcementsRaw).reversed;
    for (final a in ann) {
      announcements.add(AnnouncementRt(a.p.text, a.p.alarm, a.meta, a.hlc));
    }
  }
}

bool _keyLess(Meta cur, Rec<pb.Proposal> cand) {
  // true, gdy bieżący wpis ma mniejszy klucz (autor, seq) niż kandydat
  final c = cur.authorHex.compareTo(cand.ah);
  return c != 0 ? c < 0 : cur.seq <= cand.seq;
}

int _cmpMeta(Meta a, Meta b) {
  final c = a.authorHex.compareTo(b.authorHex);
  return c != 0 ? c : a.seq.compareTo(b.seq);
}

T? _firstWhere<T>(Iterable<T> it, bool Function(T) f) {
  for (final x in it) {
    if (f(x)) return x;
  }
  return null;
}

Meta? _earliest(List<Meta> ms) {
  Meta? best;
  for (final m in ms) {
    if (best == null || m.atMs < best.atMs) best = m;
  }
  return best;
}
