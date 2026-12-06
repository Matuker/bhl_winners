// Szacunek godziny dostawy liczony na telefonie z lokalnego grafu drogowego (bez udziału mesh).
// Założenia jak na serwerze (`server/crates/planner/src/lib.rs`: `pickup_service_s` = 300,
// `dropoff_service_s` = 300; `travel.rs`: czas przejazdu z grafu z zablokowanymi odcinkami,
// ETA = chwila po dojeździe do punktu rozładunku, przed jego obsługą).
import '../contracts/models.dart';
import '../routing/road_graph.dart';
import 'world.dart';

/// Czas obsługi odbioru i rozładunku w sekundach (serwer: `pickup_service_s`, `dropoff_service_s`).
const int etaPickupServiceS = 300;
const int etaDropoffServiceS = 300;

/// Wynik szacunku: godzina dostawy i chwila, z której pochodzi pozycja startowa.
typedef EtaResult = ({DateTime eta, DateTime asOf});

/// Czysta funkcja: szacunek dostawy zlecenia [target] realizowanego przez pojazd, który je przyjął.
/// Start = ostatnia pozycja pojazdu ([beacon]) i jej czas; bez niej start w magazynie źródłowym
/// w chwili przyjęcia zlecenia (przed odbiorem) albo w chwili odbioru (po odbiorze).
/// [earlier] to wcześniejsze zlecenia kolejki pojazdu (ich przystanki jadą przed tym zleceniem);
/// uwzględniane tylko przy znanej pozycji. `null` = brak grafu, trasy albo zlecenie nieprzyjęte.
EtaResult? estimateDelivery({
  required RoadGraph? graph,
  required OrderRt target,
  required Map<int, SiteRt> sites,
  required BeaconRt? beacon,
  required int acceptedAtMs,
  List<OrderRt> earlier = const [],
  Set<int> blocked = const {},
}) {
  final g = graph;
  final toSite = sites[target.toSite];
  if (g == null || toSite == null || target.vehicle == null) return null;
  final picked = target.stage >= 1;
  final fromSite = target.fromSite == null ? null : sites[target.fromSite];
  if (!picked && fromSite == null) return null;

  GeoPoint pos;
  int startMs;
  if (beacon != null) {
    pos = GeoPoint(beacon.lat, beacon.lon);
    startMs = beacon.meta.atMs;
  } else {
    if (fromSite == null) return null;
    pos = GeoPoint(fromSite.lat, fromSite.lon);
    startMs = picked ? (target.pickupMeta?.atMs ?? acceptedAtMs) : acceptedAtMs;
    // bez pozycji pojazdu liczymy start w magazynie; odbiór jeszcze trzeba obsłużyć
    if (!picked) startMs += etaPickupServiceS * 1000;
  }

  var node = g.nearestNode(pos);
  var tMs = startMs;
  bool leg(SiteRt s) {
    final to = g.nearestNode(GeoPoint(s.lat, s.lon));
    final r = g.route(node, to, blocked: blocked);
    if (r == null) return false;
    tMs += r.seconds * 1000;
    node = to;
    return true;
  }

  if (beacon != null) {
    for (final o in earlier) {
      final dest = sites[o.toSite];
      final src = o.fromSite == null ? null : sites[o.fromSite];
      if (dest == null) continue;
      if (o.stage < 1) {
        if (src == null) continue;
        if (!leg(src)) return null;
        tMs += etaPickupServiceS * 1000;
      }
      if (!leg(dest)) return null;
      tMs += etaDropoffServiceS * 1000;
    }
    if (!picked) {
      if (!leg(fromSite!)) return null;
      tMs += etaPickupServiceS * 1000;
    }
  }
  if (!leg(toSite)) return null;
  return (eta: DateTime.fromMillisecondsSinceEpoch(tMs), asOf: DateTime.fromMillisecondsSinceEpoch(startMs));
}

/// Pamięć podręczna szacunków po kluczu danych wejściowych (zlecenie, etap, pojazd, pozycja,
/// kolejka przed zleceniem, zestaw blokad): trasa jest liczona tylko po zmianie któregoś z nich.
class EtaEstimator {
  EtaEstimator(this.graph);
  final RoadGraph? graph;
  final Map<String, EtaResult?> _cache = {};

  EtaResult? forNeed(World w, NeedRt n, Set<int> blocked) {
    final o = n.order;
    if (graph == null || o == null) return null;
    if (n.phase != NeedPhase.driverConfirmed && n.phase != NeedPhase.onTheWay) return null;
    final veh = o.vehicle;
    if (veh == null || o.terminal) return null;
    final mine = o.holders.where((h) => h.vehicle == veh).firstOrNull;
    if (mine == null) return null;
    final beacon = w.beacons[veh];

    // wcześniejsze zlecenia kolejki pojazdu (kolejność jak w `queueView`)
    final earlier = <OrderRt>[];
    if (beacon != null) {
      final rows = <(int, int, int, OrderRt)>[];
      for (final q in w.orders.values) {
        if (q.terminal || q.id == o.id) continue;
        final h = q.holders.where((h) => h.vehicle == veh).firstOrNull;
        if (h == null) continue;
        if (_before(h.position, h.acceptedAtMs, q.id, mine.position, mine.acceptedAtMs, o.id)) {
          rows.add((h.position, h.acceptedAtMs, q.id, q));
        }
      }
      rows.sort((a, b) {
        var c = a.$1.compareTo(b.$1);
        if (c == 0) c = a.$2.compareTo(b.$2);
        return c != 0 ? c : a.$3.compareTo(b.$3);
      });
      for (final r in rows) {
        earlier.add(r.$4);
      }
    }

    final b = (blocked.toList()..sort()).join(',');
    final key = '${o.id}.${o.version}|${o.stage}|$veh|${mine.acceptedAtMs}|'
        '${beacon == null ? '-' : '${beacon.meta.atMs}:${beacon.lat}:${beacon.lon}'}|'
        '${[for (final e in earlier) '${e.id}.${e.stage}'].join(',')}|$b';
    if (_cache.containsKey(key)) return _cache[key];
    if (_cache.length > 512) _cache.clear();
    return _cache[key] = estimateDelivery(
      graph: graph,
      target: o,
      sites: w.sites,
      beacon: beacon,
      acceptedAtMs: mine.acceptedAtMs,
      earlier: earlier,
      blocked: blocked,
    );
  }

  static bool _before(int p1, int a1, int id1, int p2, int a2, int id2) {
    if (p1 != p2) return p1 < p2;
    if (a1 != a2) return a1 < a2;
    return id1 < id2;
  }
}
