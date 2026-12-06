// LiveRepository: projekcja zdarzeń z węzła [Node] na modele widoków (contracts/app_repository.dart).
// Każdy telefon rzutuje zdarzenia sam; ten sam zbiór zdarzeń daje ten sam stan (spec 03 §7).
import 'dart:async';
import 'dart:typed_data';

import '../contracts/app_repository.dart';
import '../contracts/models.dart';
import '../core/crypto.dart' show hexOf;
import '../core/node.dart';
import '../core/ranges.dart' show bytesEqual;
import '../core/store.dart' show StoredEvent;
import '../gen/sztafeta.pb.dart' as pb;
import '../routing/road_graph.dart' show RoadGraph;
import 'convert.dart';
import 'eta.dart';
import 'fingerprint.dart';
import 'observable_node.dart';
import 'ports.dart';
import 'views.dart';
import 'world.dart';

class LiveRepository implements AppRepository {
  /// [node] — węzeł z magazynem i weryfikacją; z [ObservableNode] widoki odświeżają się
  /// natychmiast po każdym zdarzeniu, z innym [Node] — przez porównanie skrótu stanu co [pollEvery].
  /// [tick] odświeża widoki zależne od czasu (pilność, wygasanie); `null` wyłącza zegar.
  /// [debounce] to dolna granica opóźnienia zbijającego serię zdarzeń w jedno przeliczenie; realne
  /// opóźnienie rośnie adaptacyjnie do 5× czasu ostatniego przeliczenia (najwyżej 2 s), żeby przy
  /// dużym magazynie przeliczanie nie zajmowało ciągle wątku. `Duration.zero` wyłącza adaptację.
  /// Subskrypcja zawsze dostaje stan aktualny. Strumienie emitują tylko przy zmianie treści widoku.
  LiveRepository({
    required this.node,
    required this.keys,
    required this.sync,
    this.position = const NoPosition(),
    this.graph,
    RerouteSource? reroute,
    String deviceCode = '',
    String Function()? deviceCodeSource,
    this.vehicleCarrier = const {},
    int Function()? nowMs,
    Duration? tick = const Duration(seconds: 30),
    Duration pollEvery = const Duration(seconds: 1),
    Duration debounce = const Duration(milliseconds: 50),
  })  : _nowMs = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch),
        _deviceCodeSource = deviceCodeSource ?? (() => deviceCode),
        _debounce = debounce,
        _reroute = reroute {
    final n = node;
    if (n is ObservableNode) {
      _subs.add(n.changes.listen((_) => _markDirty()));
    } else {
      _pollTimer = Timer.periodic(pollEvery, (_) => _poll());
    }
    _subs.add(keys.changes.listen((_) => _markDirty(force: true)));
    _subs.add(position.changes.listen((_) => _invalidateViews()));
    _subs.add(sync.status.listen(_onSyncStatus));
    if (tick != null) _tickTimer = Timer.periodic(tick, (_) => _markDirty(immediate: true));
  }

  final Node node;
  final DeviceKeySource keys;
  final SyncControl sync;
  final PositionSource position;

  /// Graf drogowy (M6): trasa bieżącego celu, geometria utrudnień, przyciąganie zgłoszeń do odcinka.
  final RoadGraph? graph;

  /// Propozycje objazdu (M11); można podłączyć po utworzeniu repozytorium — także gdy ekran
  /// już słucha [rerouteProposal] (strumień przełącza się na nowe źródło).
  RerouteSource? get reroute => _reroute;
  set reroute(RerouteSource? s) {
    _reroute = s;
    if (!_disposed) _rerouteSwitch.add(null);
  }

  RerouteSource? _reroute;
  final StreamController<void> _rerouteSwitch = StreamController<void>.broadcast(sync: true);

  /// Kod urządzenia do rejestracji (`Identity.deviceCode`).
  String get deviceCode => _deviceCodeSource();
  final String Function() _deviceCodeSource;

  /// Tabela pojazd -> przewoźnik (z nadań jej nie da się odczytać); do zdań `Why` i `orgName`.
  final Map<int, int> vehicleCarrier;

  final int Function() _nowMs;
  final Duration _debounce;

  static const Duration _maxDebounce = Duration(seconds: 2);

  final List<StreamSubscription<Object?>> _subs = [];
  final Set<StreamController<Object?>> _open = {};
  Timer? _pollTimer;
  Timer? _tickTimer;
  Timer? _flushTimer;
  final StreamController<void> _updates = StreamController<void>.broadcast(sync: true);

  World? _world;
  bool _dirty = true;
  bool _force = false;
  Uint8List? _haveHash;
  int _builtAtMs = 0;
  String _builtViewer = '';
  Duration _lastRebuild = Duration.zero;
  int _rebuilds = 0;
  final Map<String, Object?> _memo = {};
  bool _disposed = false;

  DateTime? _lastContact;
  int _lastPending = -1;

  // route cache
  String? _routeKey;
  RouteVM? _routeVal;
  final Map<String, DateTime?> _etaCache = {};
  late final EtaEstimator _needEtas = EtaEstimator(graph);

  /// Czas ostatniego pełnego przeliczenia projekcji (diagnostyka).
  Duration get lastRebuild => _lastRebuild;

  /// Ile razy przeliczono projekcję (diagnostyka, testy).
  int get rebuildCount => _rebuilds;

  /// Zwalnia zegary i subskrypcje, kończy wszystkie strumienie widoków. Idempotentne.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _pollTimer?.cancel();
    _tickTimer?.cancel();
    _flushTimer?.cancel();
    _flushTimer = null;
    for (final s in _subs) {
      await s.cancel();
    }
    for (final c in List.of(_open)) {
      unawaited(c.close());
    }
    _open.clear();
    await _updates.close();
    await _rerouteSwitch.close();
  }

  // ───────────────────────── odświeżanie ─────────────────────────

  /// Wymusza przeliczenie projekcji teraz i powiadamia strumienie, których treść się zmieniła.
  void refresh() {
    _force = true;
    _dirty = true;
    _ensureFresh();
  }

  Duration get _effectiveDebounce {
    if (_debounce == Duration.zero) return Duration.zero;
    var d = Duration(microseconds: _lastRebuild.inMicroseconds * 5);
    if (d < _debounce) d = _debounce;
    final cap = _debounce > _maxDebounce ? _debounce : _maxDebounce;
    return d > cap ? cap : d;
  }

  void _markDirty({bool immediate = false, bool force = false}) {
    if (_disposed) return;
    _dirty = true;
    if (force) _force = true;
    if (immediate) {
      _ensureFresh();
      return;
    }
    _flushTimer ??= Timer(_effectiveDebounce, () {
      _flushTimer = null;
      if (!_disposed) _ensureFresh();
    });
  }

  void _poll() {
    if (_disposed) return;
    if (_stateChanged()) _markDirty();
  }

  bool _stateChanged() {
    final h = node.store.have().hash();
    return _haveHash == null || !bytesEqual(_haveHash!, h);
  }

  void _invalidateViews() {
    if (_disposed) return;
    _memo.clear();
    _emitUpdate();
  }

  bool _emitting = false;
  bool _emitAgain = false;

  /// Powiadamia widoki o zmianie. `_updates` jest synchroniczny, a słuchacz licząc widok może
  /// przeliczyć „brudną” projekcję i zażądać kolejnej emisji w trakcie bieżącej (np. gdy stan
  /// łączności zmienia się razem z dziennikiem po kontakcie z serwerem). Wtedy emisja jest
  /// powtarzana po zakończeniu bieżącej, zamiast wchodzić w nią ponownie.
  void _emitUpdate() {
    if (_emitting) {
      _emitAgain = true;
      return;
    }
    _emitting = true;
    try {
      do {
        _emitAgain = false;
        _updates.add(null);
      } while (_emitAgain && !_disposed);
    } finally {
      _emitting = false;
    }
  }

  void _onSyncStatus(SyncStatus s) {
    // `reachedHqAt` i krok „dotarło do sztabu” zmieniają się po kontakcie z serwerem.
    if (_lastContact != s.lastServerContact || _lastPending != s.pendingOut) {
      _lastContact = s.lastServerContact;
      _lastPending = s.pendingOut;
      _invalidateViews();
    }
  }

  World get _w {
    _ensureFresh();
    return _world!;
  }

  /// Przelicza projekcję, jeśli jest nieaktualna. Gdy skrót stanu magazynu, chwila i widz
  /// są te same co przy poprzednim przeliczeniu, świat zostaje (nic nie mogło się zmienić).
  /// [check] dodatkowo porównuje skrót stanu (dla zwykłego [Node], który nie powiadamia o zmianach).
  void _ensureFresh({bool check = false}) {
    if (_disposed) return;
    if (check && !_dirty && _world != null && node is! ObservableNode && _stateChanged()) _dirty = true;
    if (!_dirty && _world != null) return;
    _flushTimer?.cancel();
    _flushTimer = null;
    final viewer = hexOf(keys.keypair.authorId);
    final now = _nowMs();
    final hash = node.store.have().hash();
    if (!_force && _world != null && _haveHash != null && bytesEqual(_haveHash!, hash) && now == _builtAtMs && viewer == _builtViewer) {
      _dirty = false;
      return;
    }
    final sw = Stopwatch()..start();
    final events = <StoredEvent>[];
    node.store.replay(events.add);
    _world = World.build(events, nowMs: now, viewerAuthor: viewer, vehicleCarrier: vehicleCarrier);
    sw.stop();
    _lastRebuild = sw.elapsed;
    _rebuilds++;
    _haveHash = hash;
    _builtAtMs = now;
    _builtViewer = viewer;
    _dirty = false;
    _force = false;
    _memo.clear();
    _etaCache.clear();
    _emitUpdate();
  }

  T _memoized<T>(String key, T Function() compute) {
    if (_memo.containsKey(key)) return _memo[key] as T;
    final v = compute();
    _memo[key] = v;
    return v;
  }

  Viewer get _viewer => _memoized('viewer', () {
        final w = _w;
        final author = keys.keypair.authorId;
        final id = identityView(w, author, deviceCode);
        return Viewer(role: id.role, subject: id.subjectId, author: author, nowMs: w.nowMs, pos: position.current);
      });

  /// Strumień widoku: nowy słuchacz dostaje od razu stan bieżący, potem tylko zmiany treści
  /// (odcisk widoku różny od poprzednio wyemitowanego). Po `dispose` strumień jest pusty.
  Stream<T> _stream<T>(String key, T Function() compute) {
    if (_disposed) return Stream<T>.empty();
    late StreamController<T> c;
    StreamSubscription<void>? sub;
    var last = '';
    c = StreamController<T>(
      onListen: () {
        if (_disposed) {
          unawaited(c.close());
          return;
        }
        _open.add(c);
        _ensureFresh(check: true);
        final v = _memoized(key, compute);
        last = _memoized('$key#fp', () => fingerprint(v));
        c.add(v);
        sub = _updates.stream.listen((_) {
          if (c.isClosed) return;
          final nv = _memoized(key, compute);
          final f = _memoized('$key#fp', () => fingerprint(nv));
          if (f == last) return;
          last = f;
          c.add(nv);
        });
      },
      onCancel: () {
        _open.remove(c);
        return sub?.cancel();
      },
    );
    return c.stream;
  }

  // ───────────────────────── odczyty ─────────────────────────

  @override
  Stream<Identity> get identity => _stream('identity', () => identityView(_w, keys.keypair.authorId, deviceCode));

  @override
  Stream<SyncStatus> get syncStatus => sync.status;

  @override
  Stream<List<SiteVM>> get sites => _stream('sites', () => sitesView(_w, _viewer));

  @override
  Stream<List<AnnouncementVM>> get announcements => _stream('announcements', () => announcementsView(_w));

  @override
  Stream<List<ObstructionVM>> get obstructions => _stream('obstructions', _obstructionList);

  List<ObstructionVM> _obstructionList() => _memoized('obstructionList', () => obstructionsView(_w, _viewer, graph));

  @override
  Stream<GeoPoint?> get myPosition {
    if (_disposed) return const Stream<GeoPoint?>.empty();
    late StreamController<GeoPoint?> c;
    StreamSubscription<GeoPoint?>? sub;
    c = StreamController<GeoPoint?>(
      onListen: () {
        _open.add(c);
        c.add(position.current);
        sub = position.changes.listen(c.add);
      },
      onCancel: () {
        _open.remove(c);
        return sub?.cancel();
      },
    );
    return c.stream;
  }

  @override
  Stream<SiteVM?> get mySite => _stream('mySite', () => mySiteView(_w, _viewer));

  @override
  Stream<List<NeedVM>> get myNeeds => _stream('myNeeds', _needList);

  List<NeedVM> _needList() => _memoized(
        'needList',
        () => _viewer.role == Role.facility ? needsView(_w, _viewer, _ackOf, etaOf: _needEta) : const <NeedVM>[],
      );

  /// Szacunek dostawy dla zgłoszenia placówki (lokalny graf, bez mesh); blokady jak w trasie kierowcy.
  EtaResult? _needEta(NeedRt n) {
    final g = graph;
    if (g == null) return null;
    final blocked = {
      for (final o in _obstructionList())
        if (o.blocksRouting && o.edgeId >= 0 && o.edgeId < g.edgeCount) o.edgeId,
    };
    return _needEtas.forNeed(_w, n, blocked);
  }

  /// Chwila potwierdzenia przez serwer własnego zdarzenia [m]; cudzych nie dotyczy.
  DateTime? _ackOf(Meta m) {
    final author = keys.keypair.authorId;
    return m.authorHex == hexOf(author) ? sync.serverAckAt(author, m.seq) : null;
  }

  @override
  Stream<List<QueueItemVM>> get queue => _stream('queue', _queueList);

  List<QueueItemVM> _queueList() =>
      _memoized('queueList', () => _viewer.role == Role.driver ? queueView(_w, _viewer) : const <QueueItemVM>[]);

  @override
  Stream<List<ProposalVM>> get proposals => _stream('proposals', _proposalList);

  List<ProposalVM> _proposalList() =>
      _memoized('proposalList', () => _viewer.role == Role.driver ? proposalsView(_w, _viewer) : const <ProposalVM>[]);

  @override
  Stream<RouteVM?> get currentRoute {
    if (_disposed) return const Stream<RouteVM?>.empty();
    // Z podpiętym źródłem objazdów (M11) trasa pochodzi z niego i zmienia się dopiero po decyzji
    // kierowcy; bez źródła liczymy ją sami, z samoczynnym omijaniem blokad. Źródło można podpiąć
    // także po subskrypcji ekranu.
    late StreamController<RouteVM?> c;
    StreamSubscription<RouteVM?>? inner;
    StreamSubscription<void>? sw;
    void attach() {
      inner?.cancel();
      final src = _reroute;
      final s = src == null ? _stream('route', _route) : src.route;
      inner = s.listen(c.add, onError: c.addError);
    }

    c = StreamController<RouteVM?>(
      onListen: () {
        _open.add(c);
        attach();
        sw = _rerouteSwitch.stream.listen((_) => attach());
      },
      onCancel: () {
        _open.remove(c);
        inner?.cancel();
        return sw?.cancel();
      },
    );
    return c.stream;
  }

  /// Trasa do bieżącego celu: z pozycji do magazynu (zlecenie potwierdzone) albo do placówki
  /// (odebrane), z omijaniem utrudnień blokujących routing. Wynik jest buforowany do zmiany
  /// węzłów początku/końca albo zbioru blokad.
  RouteVM? _route() {
    final g = graph;
    final pos = position.current;
    if (g == null || pos == null || _viewer.role != Role.driver) return null;
    final q = _queueList();
    if (q.isEmpty) return null;
    final head = q.first;
    final target = head.stage == QueueStage.confirmed ? head.from : head.to;
    if (target.id == 0) return null;
    final blocked = {
      for (final o in _obstructionList())
        if (o.blocksRouting && o.edgeId >= 0 && o.edgeId < g.edgeCount) o.edgeId,
    };
    final from = g.nearestNode(pos);
    final to = g.nearestNode(target.pos);
    final key = '$from>$to|${(blocked.toList()..sort()).join(',')}';
    if (key != _routeKey) {
      _routeKey = key;
      _routeVal = g.route(from, to, blocked: blocked)?.toRouteVM();
    }
    return _routeVal;
  }

  /// Strumień źródła M11; przy zmianie [reroute] przełącza się na nowe źródło (bez źródła: `null`).
  @override
  Stream<RerouteVM?> get rerouteProposal {
    if (_disposed) return const Stream<RerouteVM?>.empty();
    late StreamController<RerouteVM?> c;
    StreamSubscription<RerouteVM?>? inner;
    StreamSubscription<void>? sw;
    void attach() {
      inner?.cancel();
      inner = null;
      final src = _reroute;
      if (src == null) {
        c.add(null);
      } else {
        inner = src.proposal.listen(c.add, onError: c.addError);
      }
    }

    c = StreamController<RerouteVM?>(
      onListen: () {
        _open.add(c);
        attach();
        sw = _rerouteSwitch.stream.listen((_) => attach());
      },
      onCancel: () {
        _open.remove(c);
        inner?.cancel();
        return sw?.cancel();
      },
    );
    return c.stream;
  }

  @override
  Stream<List<StockVM>> get myStock => _stream('stock', () => stockView(_w, _viewer, _stockReached));

  DateTime? _stockReached(Meta m) {
    final author = keys.keypair.authorId;
    if (m.authorHex != hexOf(author)) return DateTime.fromMillisecondsSinceEpoch(m.atMs);
    return sync.serverAckAt(author, m.seq);
  }

  @override
  Stream<List<PickupVM>> get pickups => _stream('pickups', () => pickupsView(_w, _viewer, _etaOf));

  /// Przewidywany przyjazd pojazdu po odbiór: ostatnia pozycja pojazdu + czas przejazdu do magazynu.
  DateTime? _etaOf(OrderRt o) {
    final g = graph;
    final w = _w;
    final veh = o.vehicle;
    final site = o.fromSite == null ? null : w.sites[o.fromSite];
    final b = veh == null ? null : w.beacons[veh];
    if (g == null || site == null || b == null) return null;
    final key = '$veh@${b.meta.atMs}>${o.fromSite}';
    return _etaCache.putIfAbsent(key, () {
      final r = g.route(g.nearestNode(GeoPoint(b.lat, b.lon)), g.nearestNode(GeoPoint(site.lat, site.lon)));
      if (r == null) return null;
      final at = b.meta.atMs + r.seconds * 1000;
      return DateTime.fromMillisecondsSinceEpoch(at < w.nowMs ? w.nowMs : at);
    });
  }

  // ───────────────────────── zapis ─────────────────────────

  Viewer _require(Role role, String what) {
    if (_disposed) throw StateError('LiveRepository jest zamknięte: $what niemożliwe');
    _ensureFresh(check: true);
    final v = _viewer;
    if (v.role != role) {
      throw NotPermittedException('$what wymaga roli ${role.name}; to urządzenie ma rolę ${v.role.name}');
    }
    return v;
  }

  Future<void> _emit(void Function(pb.EventBody) setPayload) async {
    await node.emit(keys.keypair, setPayload, _nowMs());
    refresh(); // własna akcja zmienia widok od razu
  }

  @override
  Future<void> setMyStatus(Availability avail, List<Product> lacking, String note, {int? freePlaces}) async {
    final v = _require(Role.facility, 'Ustawienie statusu placówki');
    await _emit((b) => b.siteStatus = pb.SiteStatusSet(
          siteId: v.subject,
          avail: availToPb(avail),
          lacking: [for (final p in lacking) productToPb(p)],
          note: note,
          freePlaces: freePlaces,
        ));
  }

  @override
  Future<void> reportNeed({
    required Product product,
    required int qty,
    required int lastsMin,
    bool lifeThreat = false,
    int ratePerH = 0,
    String note = '',
  }) async {
    final v = _require(Role.facility, 'Zgłoszenie potrzeby');
    await _emit((b) => b.need = pb.NeedReported(
          siteId: v.subject,
          product: productToPb(product),
          qty: qty,
          lastsMin: lastsMin,
          lifeThreat: lifeThreat,
          ratePerH: ratePerH,
          note: note,
        ));
  }

  @override
  Future<void> confirmDelivery(int orderId, {required int qtyReceived, int lastsMin = 0}) async {
    final v = _require(Role.facility, 'Potwierdzenie odbioru');
    final o = _w.orders[orderId];
    if (o == null || o.toSite != v.subject) return; // nieznane albo cudze zlecenie
    await _emit((b) => b.deliveryConfirmed = pb.DeliveryConfirmed(orderId: orderId, qtyReceived: qtyReceived, lastsMin: lastsMin));
  }

  @override
  Future<void> answerProposal(int proposalId, bool accept) async {
    _require(Role.driver, 'Odpowiedź na propozycję');
    final known = _proposalList().any((p) => p.proposalId == proposalId);
    if (!known) return; // już rozstrzygnięta albo nieaktualna
    await _emit((b) => b.proposalAnswer = pb.ProposalAnswer(proposalId: proposalId, accept: accept));
  }

  @override
  Future<void> progress(int orderId, Stage stage) async {
    _require(Role.driver, 'Zgłoszenie postępu');
    final item = _queueList().where((q) => q.orderId == orderId).firstOrNull;
    if (item == null) return; // zlecenia nie ma w kolejce kierowcy
    if (stage == Stage.pickedUp && item.stage == QueueStage.pickedUp) return; // etapy tylko rosną
    await _emit((b) => b.orderProgress = pb.OrderProgress(orderId: orderId, stage: stageToPb(stage)));
  }

  @override
  Future<void> reportObstruction({ObstructionKind kind = ObstructionKind.blocked, GeoPoint? at}) async {
    _require(Role.driver, 'Zgłoszenie utrudnienia');
    final g = graph;
    final p = at ?? position.current;
    if (g == null || p == null) {
      throw const ObstructionUnavailable('zgłoszenie utrudnienia wymaga grafu drogowego i pozycji (odcinek wybieramy po pozycji)');
    }
    final edge = g.nearestEdge(p);
    await _emit((b) => b.obstruction = pb.ObstructionObs(
          edgeId: edge,
          kind: obstructionKindToPb(kind),
          passable: false,
          latE5: toE5(p.lat),
          lonE5: toE5(p.lon),
        ));
  }

  @override
  Future<void> voteObstruction(int edgeId, {required bool passable}) async {
    _require(Role.driver, 'Ocena utrudnienia');
    final agg = _w.obstructions.where((o) => o.edgeId == edgeId).firstOrNull;
    if (agg == null) return; // utrudnienie wygasło
    await _emit((b) => b.obstruction = pb.ObstructionObs(
          edgeId: edgeId,
          kind: obstructionKindToPb(agg.kind),
          passable: passable,
          latE5: toE5(agg.lat),
          lonE5: toE5(agg.lon),
        ));
  }

  @override
  Future<void> answerReroute(bool accept) async => _reroute?.answer(accept);

  @override
  Future<void> setStock(Product product, int qty) async {
    final v = _require(Role.warehouse, 'Zapis stanu magazynu');
    await _emit((b) => b.stockSet = pb.StockSet(siteId: v.subject, product: productToPb(product), qty: qty));
  }

  // ───────────────────────── demo i diagnostyka (M10) ─────────────────────────

  @override
  Future<void> setSyncMode(SyncMode mode) => sync.setSyncMode(mode);

  @override
  Future<void> setServerCut(bool cut) => sync.setServerCut(cut);

  @override
  Future<void> injectFake(FakeVariant variant) => sync.injectFake(variant);

  @override
  Future<void> setDriveSimulation(bool on) => sync.setDriveSimulation(on);

  @override
  Future<void> setServerAddress(String url) => sync.setServerAddress(url);

  @override
  Future<void> addManualLanPeer(String hostPort) => sync.addManualLanPeer(hostPort);
}
