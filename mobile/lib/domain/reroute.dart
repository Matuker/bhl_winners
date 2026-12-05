// M11: objazdy na urządzeniu (docs/spec/06 §5). Telefon kierowcy trzyma własną trasę do celu;
// gdy odcinek z jej pozostałej części staje się blokujący (wiarygodne utrudnienie), liczy lokalnie
// trasę omijającą i proponuje ją. Trasa zmienia się dopiero po odpowiedzi kierowcy.
import 'dart:async';

import '../contracts/app_repository.dart';
import '../contracts/models.dart';
import '../routing/road_graph.dart';
import 'ports.dart';

class RerouteEngine implements RerouteSource {
  /// [obstructions] i [destination] to strumienie ze stanem bieżącym przy subskrypcji (jak strumienie
  /// repozytorium). [destination] `null` = brak celu (brak trasy, brak propozycji).
  RerouteEngine({
    required RoadGraph graph,
    required PositionSource position,
    required Stream<List<ObstructionVM>> obstructions,
    required Stream<GeoPoint?> destination,
  })  : _g = graph,
        _position = position {
    _subs.add(obstructions.listen((list) {
      _obstructions = list;
      _recompute();
    }));
    _subs.add(destination.listen((d) {
      _dest = d;
      _recompute();
    }));
    _subs.add(position.changes.listen((_) => _recompute()));
  }

  /// Cel i utrudnienia z repozytorium: cel to odbiór (zlecenie potwierdzone) albo dostawa
  /// (odebrane) pierwszego zlecenia kolejki — jak `currentRoute`.
  factory RerouteEngine.forRepository(AppRepository repo, RoadGraph graph, PositionSource position) {
    return RerouteEngine(
      graph: graph,
      position: position,
      obstructions: repo.obstructions,
      destination: repo.queue.map<GeoPoint?>((q) {
        if (q.isEmpty) return null;
        final head = q.first;
        final target = head.stage == QueueStage.confirmed ? head.from : head.to;
        return target.id == 0 ? null : target.pos;
      }),
    );
  }

  final RoadGraph _g;
  final PositionSource _position;
  final List<StreamSubscription<Object?>> _subs = [];
  final StreamController<RerouteVM?> _proposalOut = StreamController<RerouteVM?>.broadcast(sync: true);
  final StreamController<RouteVM?> _routeOut = StreamController<RouteVM?>.broadcast(sync: true);

  List<ObstructionVM> _obstructions = const [];
  GeoPoint? _dest;

  // Trasa kierowcy (przyjęta) i jej węzły; indeks węzła = indeks odcinka, od którego zostaje do przejechania.
  RouteResult? _active;
  List<int> _nodes = const [];
  int? _targetNode;
  final Set<int> _accepted = {}; // odcinki, które kierowca przyjął do omijania
  final Set<int> _declined = {}; // blokady odrzucone przez kierowcę

  RerouteVM? _proposal;
  ({RouteResult route, Set<int> hits, int from})? _pending;
  String? _proposalKey;
  String? _lastKey;
  bool _disposed = false;
  bool _noPassage = false; // reszta trasy przechodzi przez blokadę i nie ma objazdu

  /// Trasa kierowcy do bieżącego celu (od chwili wyznaczenia albo ostatniego przyjętego objazdu);
  /// `null` bez pozycji, bez celu albo gdy trasy nie ma.
  RouteVM? get currentRoute => _noPassage ? null : _active?.toRouteVM();

  /// Trasa kierowcy jako strumień: przy subskrypcji stan aktualny, potem zmiany (nowy cel,
  /// zjazd z trasy, przyjęty objazd).
  @override
  Stream<RouteVM?> get route {
    late StreamController<RouteVM?> c;
    StreamSubscription<RouteVM?>? s;
    c = StreamController<RouteVM?>(
      onListen: () {
        c.add(currentRoute);
        s = _routeOut.stream.listen(c.add);
      },
      onCancel: () => s?.cancel(),
    );
    return c.stream;
  }

  @override
  Stream<RerouteVM?> get proposal {
    late StreamController<RerouteVM?> c;
    StreamSubscription<RerouteVM?>? s;
    c = StreamController<RerouteVM?>(
      onListen: () {
        c.add(_proposal);
        s = _proposalOut.stream.listen(c.add);
      },
      onCancel: () => s?.cancel(),
    );
    return c.stream;
  }

  @override
  Future<void> answer(bool accept) async {
    final pending = _pending;
    if (pending == null || _disposed) return;
    if (accept) {
      _accepted.addAll(pending.hits);
      _setActive(pending.route, pending.from);
    } else {
      _declined.addAll(pending.hits);
    }
    _pending = null;
    _lastKey = null;
    _setProposal(null, null);
    _recompute();
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final s in _subs) {
      await s.cancel();
    }
    await _proposalOut.close();
    await _routeOut.close();
  }

  /// Brak przejazdu: trasa kierowcy to `null`, ale trasa bazowa zostaje do powrotu po wygaśnięciu
  /// blokady albo pojawieniu się objazdu.
  void _setNoPassage(bool v) {
    if (_noPassage == v) return;
    _noPassage = v;
    if (!_routeOut.isClosed) _routeOut.add(currentRoute);
  }

  void _setActive(RouteResult? r, int from) {
    _noPassage = false;
    _active = r;
    final nodes = <int>[from];
    if (r != null) {
      var cur = from;
      for (final e in r.edgeIds) {
        cur = _g.edgeA(e) == cur ? _g.edgeB(e) : _g.edgeA(e);
        nodes.add(cur);
      }
    }
    _nodes = nodes;
    if (!_routeOut.isClosed) _routeOut.add(r?.toRouteVM());
  }

  void _setProposal(RerouteVM? p, String? key) {
    if (key == _proposalKey && (p == null) == (_proposal == null)) return;
    _proposal = p;
    _proposalKey = key;
    if (!_proposalOut.isClosed) _proposalOut.add(p);
  }

  void _clear() {
    final had = _active != null && !_noPassage;
    _noPassage = false;
    _active = null;
    _nodes = const [];
    _targetNode = null;
    _accepted.clear();
    _declined.clear();
    _pending = null;
    _lastKey = null;
    _setProposal(null, null);
    if (had && !_routeOut.isClosed) _routeOut.add(null);
  }

  /// Indeks odcinka trasy, od którego zostaje do przejechania; -1 = pozycja poza trasą.
  int _locate(int from, GeoPoint p) {
    final k = _nodes.indexOf(from);
    if (k >= 0) return k;
    final e = _g.nearestEdge(p);
    return _active!.edgeIds.indexOf(e);
  }

  void _recompute() {
    if (_disposed) return;
    final p = _position.current;
    final d = _dest;
    if (p == null || d == null) {
      _clear();
      return;
    }
    final from = _g.nearestNode(p);
    final to = _g.nearestNode(d);

    // Utrudnienia blokujące routing (jak w `LiveRepository`).
    final blocking = <int>{
      for (final o in _obstructions)
        if (o.blocksRouting && o.edgeId >= 0 && o.edgeId < _g.edgeCount) o.edgeId,
    };
    _declined.retainAll(blocking);
    _accepted.retainAll(blocking);

    var fresh = false;
    if (_targetNode != to) {
      _clear();
      _targetNode = to;
      fresh = true;
    }
    var k = 0;
    if (_active == null) {
      // Nowy cel: trasa bazowa bez omijania utrudnień (kierowca jeszcze niczego nie przyjął).
      // Po zjeździe z trasy: omijamy tylko to, co kierowca przyjął.
      _setActive(_g.route(from, to, blocked: fresh ? const {} : _accepted), from);
      _lastKey = null;
    } else {
      k = _locate(from, p);
      if (k < 0) {
        _setActive(_g.route(from, to, blocked: _accepted), from);
        _lastKey = null;
        k = 0;
      }
    }
    final active = _active;
    if (active == null) {
      _pending = null;
      _setProposal(null, null);
      return;
    }

    final open = blocking.difference(_declined);
    final key = '$from>$to|k$k|${identityHashCode(active)}|${(open.toList()..sort()).join(',')}';
    if (key == _lastKey) return;
    _lastKey = key;

    final hits = <int>[
      for (final e in active.edgeIds.sublist(k.clamp(0, active.edgeIds.length)))
        if (open.contains(e)) e,
    ];
    if (hits.isEmpty) {
      _setNoPassage(false);
      _pending = null;
      _setProposal(null, null);
      return;
    }
    final detour = _g.route(from, to, blocked: open);
    if (detour == null) {
      _setNoPassage(true);
      _pending = null;
      _setProposal(null, null);
      return;
    }

    _setNoPassage(false);
    var oldSeconds = 0, oldMeters = 0;
    for (final e in active.edgeIds.sublist(k)) {
      oldSeconds += _g.edgeSeconds(e);
      oldMeters += _g.edgeLenM(e);
    }
    final oldRoute = RouteVM(line: active.line.sublist(k), seconds: oldSeconds, meters: oldMeters);
    final extra = detour.seconds - oldSeconds;
    final first = hits.first;
    final obstruction = _obstructions.firstWhere((o) => o.edgeId == first && o.blocksRouting);
    final avoids = hits.length == 1
        ? (_g.edgeIsBridge(first) ? 'zablokowany most' : 'zablokowany odcinek')
        : 'zablokowane odcinki (${hits.length})';
    _pending = (route: detour, hits: hits.toSet(), from: from);
    final vm = RerouteVM(
      addedMinutes: extra <= 0 ? 0 : (extra / 60).ceil(),
      avoids: avoids,
      obstruction: obstruction,
      newRoute: detour.toRouteVM(),
      oldRoute: oldRoute,
    );
    _setProposal(vm, '$key|${detour.seconds}|${detour.edgeIds.length}');
  }
}
