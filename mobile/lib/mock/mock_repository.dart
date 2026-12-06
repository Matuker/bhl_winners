// Dane wzorcowe ze scenariusza data/scenario/warszawa.json.
// Akcje zmieniają stan w pamięci, więc ekrany da się przeklikać bez rdzenia.
// Uwaga: mock nie uruchamia żadnych timerów (testy widżetów nie zostają z oczekującymi zegarami).

import 'dart:async';
import 'dart:math' as math;

import '../contracts/app_repository.dart';
import '../contracts/identity_service.dart';
import '../contracts/models.dart';

/// Strumień z bieżącą wartością: nowy słuchacz dostaje ją od razu.
class _Live<T> {
  _Live(this._value);

  T _value;
  final _controller = StreamController<T>.broadcast();

  T get value => _value;

  Stream<T> get stream async* {
    yield _value;
    yield* _controller.stream;
  }

  void set(T v) {
    _value = v;
    _controller.add(v);
  }
}

// ── Tożsamości demo ──

const _carriers = {1: 'TransMaz', 2: 'SpedPol', 3: 'Flota Miejska'};
const _vehicleCarrier = {1: 1, 2: 1, 3: 2, 4: 2, 5: 3, 6: 3};

const _demoIdentities = <DemoIdentity>[
  DemoIdentity(role: Role.facility, subjectId: 1, name: 'Szpital Praski'),
  DemoIdentity(role: Role.facility, subjectId: 2, name: 'Szpital Dzieciątka Jezus'),
  DemoIdentity(role: Role.facility, subjectId: 3, name: 'Szpital Czerniakowski'),
  DemoIdentity(role: Role.facility, subjectId: 4, name: 'Punkt pomocy Plac Defilad'),
  DemoIdentity(role: Role.facility, subjectId: 5, name: 'Punkt pomocy Politechnika'),
  DemoIdentity(role: Role.facility, subjectId: 6, name: 'Schronienie Torwar'),
  DemoIdentity(role: Role.driver, subjectId: 1, name: 'K1 · Anna Nowak'),
  DemoIdentity(role: Role.driver, subjectId: 2, name: 'K2 · Piotr Zieliński'),
  DemoIdentity(role: Role.driver, subjectId: 3, name: 'K3 · Marek Wójcik'),
  DemoIdentity(role: Role.driver, subjectId: 4, name: 'K4 · Ewa Kamińska'),
  DemoIdentity(role: Role.driver, subjectId: 5, name: 'K5 · Tomasz Lewandowski'),
  DemoIdentity(role: Role.driver, subjectId: 6, name: 'K6 · Julia Dąbrowska'),
  DemoIdentity(role: Role.warehouse, subjectId: 10, name: 'Magazynier W1 Odolany'),
  DemoIdentity(role: Role.warehouse, subjectId: 11, name: 'Magazynier W2 Port Praski'),
  DemoIdentity(role: Role.warehouse, subjectId: 12, name: 'Magazynier W3 Siekierki'),
];

class MockIdentityService implements IdentityService {
  MockIdentityService({Identity initial = Identity.resident}) : _identity = _Live(initial);

  /// Tożsamość startowa dla podglądu roli (`--dart-define=DEMO_ROLE=...`):
  /// kierowca K3, Szpital Praski, magazyn W1 Odolany.
  factory MockIdentityService.forRole(Role role) {
    if (role == Role.resident) return MockIdentityService();
    final who = _demoIdentities.firstWhere(
      (d) =>
          d.role == role &&
          d.subjectId == switch (role) {
            Role.driver => 3,
            Role.facility => 1,
            _ => 10,
          },
    );
    return MockIdentityService(initial: _identityFor(who));
  }

  static const _code = '7F3A-91C2';
  final _Live<Identity> _identity;

  static Identity _identityFor(DemoIdentity who) => Identity(
        role: who.role,
        name: who.name,
        subjectId: who.subjectId,
        grantedBy: 'sztab',
        orgName: who.role == Role.driver ? _carriers[_vehicleCarrier[who.subjectId]] ?? '' : '',
        deviceCode: _code,
      );

  @override
  Stream<Identity> get identity => _identity.stream;

  @override
  String get deviceCode => _code;

  @override
  Future<String> requestEnrollment(String label) async => _code;

  @override
  List<DemoIdentity> get demoIdentities => _demoIdentities;

  @override
  Future<void> activateDemo(DemoIdentity who) async => _identity.set(_identityFor(who));

  @override
  Future<void> resetDevice() async => _identity.set(Identity.resident);
}

// ── Repozytorium ──

class MockRepository implements AppRepository {
  MockRepository({IdentityService? identityService, DateTime Function()? clock})
      : _identityService = identityService ?? MockIdentityService(),
        _clock = clock ?? DateTime.now {
    _seed();
  }

  final IdentityService _identityService;
  final DateTime Function() _clock;

  DateTime _ago(Duration d) => _clock().subtract(d);
  DateTime _in(Duration d) => _clock().add(d);

  // Punkty ze scenariusza (id → dane stałe).
  static const _siteData = <int, (SiteKind, String, double, double, String)>{
    1: (SiteKind.hospital, 'Szpital Praski', 52.2519, 21.0326, 'dyżurny 22 555 01 01'),
    2: (SiteKind.hospital, 'Szpital Dzieciątka Jezus', 52.2262, 21.0030, 'dyżurny 22 555 01 02'),
    3: (SiteKind.hospital, 'Szpital Czerniakowski', 52.2079, 21.0453, 'dyżurny 22 555 01 03'),
    4: (SiteKind.aidPoint, 'Punkt pomocy Plac Defilad', 52.2318, 21.0067, 'koordynator 22 555 02 01'),
    5: (SiteKind.aidPoint, 'Punkt pomocy Politechnika', 52.2204, 21.0102, 'koordynator 22 555 02 02'),
    6: (SiteKind.shelter, 'Schronienie Torwar', 52.2226, 21.0447, 'kierownik 22 555 03 01'),
    7: (SiteKind.waterPoint, 'Punkt wody Plac Wileński', 52.2553, 21.0345, ''),
    8: (SiteKind.waterPoint, 'Punkt wody Pole Mokotowskie', 52.2130, 21.0010, ''),
    10: (SiteKind.warehouse, 'W1 Odolany', 52.2215, 20.9560, 'magazyn 22 555 10 01'),
    11: (SiteKind.warehouse, 'W2 Port Praski', 52.2505, 21.0250, 'magazyn 22 555 10 02'),
    12: (SiteKind.warehouse, 'W3 Siekierki', 52.1950, 21.0760, 'magazyn 22 555 10 03'),
  };

  static const _myPos = GeoPoint(52.2297, 21.0122);
  static const _mySiteId = 1; // Szpital Praski (demo: rola placówki)
  static const _myWarehouseId = 10; // W1 Odolany (demo: rola magazyniera)

  SiteRef _ref(int id) {
    final d = _siteData[id]!;
    return SiteRef(id: id, name: d.$2, pos: GeoPoint(d.$3, d.$4));
  }

  static double _distanceM(GeoPoint a, GeoPoint b) {
    const r = 6371000.0;
    double rad(double d) => d * math.pi / 180;
    final dLat = rad(b.lat - a.lat);
    final dLon = rad(b.lon - a.lon);
    final h = math.pow(math.sin(dLat / 2), 2) +
        math.cos(rad(a.lat)) * math.cos(rad(b.lat)) * math.pow(math.sin(dLon / 2), 2);
    return 2 * r * math.asin(math.sqrt(h.toDouble()));
  }

  SiteVM _site(
    int id, {
    Availability? avail,
    List<Product> lacking = const [],
    String note = '',
    int? freePlaces,
    InfoVM? info,
  }) {
    final d = _siteData[id]!;
    final pos = GeoPoint(d.$3, d.$4);
    return SiteVM(
      id: id,
      kind: d.$1,
      name: d.$2,
      pos: pos,
      contact: d.$5,
      avail: avail,
      lacking: lacking,
      note: note,
      freePlaces: freePlaces,
      info: info,
      distanceM: _distanceM(_myPos, pos),
    );
  }

  // Stan w pamięci.
  late final _Live<SyncStatus> _sync;
  late final _Live<List<SiteVM>> _sites;
  late final _Live<List<AnnouncementVM>> _announcements;
  late final _Live<List<ObstructionVM>> _obstructions;
  late final _Live<GeoPoint?> _position;
  late final _Live<SiteVM?> _mySite;
  late final _Live<List<NeedVM>> _needs;
  late final _Live<List<QueueItemVM>> _queue;
  late final _Live<List<ProposalVM>> _proposals;
  late final _Live<RouteVM?> _route;
  late final _Live<RerouteVM?> _reroute;
  late final _Live<List<StockVM>> _stock;
  late final _Live<List<PickupVM>> _pickups;

  late RouteVM _newRoute;
  var _nextNeedSeq = 4;
  var _nextEdgeId = 5100;
  var _driveSimulation = false;

  /// Czy symulacja jazdy jest włączona (do podglądu w ekranie łączności).
  bool get driveSimulation => _driveSimulation;

  InfoVM _local(String who) => InfoVM(at: _clock(), authorLabel: who, via: Via.local);

  void _seed() {
    _position = _Live(_myPos);

    _sync = _Live(SyncStatus(
      lastServerContact: _ago(const Duration(minutes: 2)),
      peersInRange: 3,
      pendingOut: 4,
      relayedCount: 17,
      rejected: const {'nieważny podpis': 1},
      mode: SyncMode.demo,
      bytesIn: 18420,
      bytesOut: 9310,
      rawBytes: 61200,
      jsonEquivBytes: 214000,
    ));

    // Punkty o różnych statusach i wiekach (mieszkaniec nie widzi magazynów).
    _sites = _Live([
      _site(1,
          avail: Availability.limited,
          lacking: const [Product.water, Product.meds],
          note: 'Wejście od strony SOR. Brakuje wody pitnej.',
          info: InfoVM(at: _ago(const Duration(minutes: 4)), authorLabel: 'Szpital Praski', via: Via.server)),
      _site(2,
          avail: Availability.open,
          info: InfoVM(at: _ago(const Duration(minutes: 25)), authorLabel: 'Szpital Dzieciątka Jezus', via: Via.nearby)),
      _site(3,
          avail: Availability.full,
          lacking: const [Product.blankets],
          note: 'Brak wolnych łóżek. Przyjęcia tylko w stanie zagrożenia życia.',
          info: InfoVM(at: _ago(const Duration(minutes: 70)), authorLabel: 'Szpital Czerniakowski', via: Via.nearby)),
      _site(4,
          avail: Availability.open,
          lacking: const [Product.food],
          info: InfoVM(at: _ago(const Duration(minutes: 2)), authorLabel: 'Punkt pomocy Plac Defilad', via: Via.server)),
      _site(5,
          avail: Availability.limited,
          note: 'Kolejka ok. 40 minut.',
          info: InfoVM(at: _ago(const Duration(hours: 3)), authorLabel: 'Punkt pomocy Politechnika', via: Via.nearby)),
      _site(6,
          avail: Availability.closed,
          note: 'Otwarcie o 18:00.',
          freePlaces: 40,
          info: InfoVM(at: _ago(const Duration(minutes: 40)), authorLabel: 'Schronienie Torwar', via: Via.server)),
      _site(7,
          avail: Availability.open,
          info: InfoVM(at: _ago(const Duration(minutes: 12)), authorLabel: 'Punkt wody Plac Wileński', via: Via.nearby)),
      _site(8), // brak informacji
    ]);

    _mySite = _Live(_sites.value.firstWhere((s) => s.id == _mySiteId));

    _announcements = _Live([
      AnnouncementVM(
        text: 'Most Poniatowskiego zamknięty dla ruchu. Korzystaj z mostu Łazienkowskiego.',
        alarm: true,
        info: InfoVM(at: _ago(const Duration(minutes: 6)), authorLabel: 'Sztab', via: Via.server),
      ),
      AnnouncementVM(
        text: 'Punkt wody Plac Wileński czynny do 20:00.',
        alarm: false,
        info: InfoVM(at: _ago(const Duration(minutes: 45)), authorLabel: 'Sztab', via: Via.nearby),
      ),
      AnnouncementVM(
        text: 'Wydawanie koców w schronieniu Torwar od 18:00.',
        alarm: false,
        info: InfoVM(at: _ago(const Duration(hours: 3)), authorLabel: 'Sztab', via: Via.nearby),
      ),
    ]);

    // Utrudnienia o różnej wiarygodności.
    final bridge = ObstructionVM(
      edgeId: 5001,
      kind: ObstructionKind.bridgeOut,
      pos: const GeoPoint(52.2370, 21.0395),
      line: const [GeoPoint(52.2362, 21.0372), GeoPoint(52.2379, 21.0421)],
      credibility: 0.85,
      level: CredibilityLevel.confirmed,
      confirmations: 4,
      denials: 0,
      expiresAt: _in(const Duration(hours: 5)),
      blocksRouting: true,
      info: InfoVM(at: _ago(const Duration(minutes: 8)), authorLabel: 'K5 · Tomasz Lewandowski', via: Via.nearby),
    );
    final debris = ObstructionVM(
      edgeId: 5002,
      kind: ObstructionKind.debris,
      pos: const GeoPoint(52.2260, 21.0170),
      line: const [GeoPoint(52.2257, 21.0160), GeoPoint(52.2264, 21.0182)],
      credibility: 0.3,
      level: CredibilityLevel.unconfirmed,
      confirmations: 1,
      denials: 0,
      expiresAt: _in(const Duration(hours: 2)),
      blocksRouting: false,
      info: InfoVM(at: _ago(const Duration(minutes: 55)), authorLabel: 'mieszkaniec', via: Via.nearby),
    );
    _obstructions = _Live([bridge, debris]);

    // Placówka: 3 potrzeby w różnych stanach.
    _needs = _Live([
      _need(
        'a1b2-1',
        Product.water,
        qty: 6,
        lastsMin: 90,
        lifeThreat: true,
        state: NeedState.onTheWay,
        orderId: 101,
        note: 'Oddział intensywnej terapii.',
        ageMin: 50,
        etaInMin: 25,
      ),
      _need('a1b2-2', Product.meds, qty: 2, lastsMin: 300, state: NeedState.driverConfirmed, orderId: 102, ageMin: 35),
      _need('a1b2-3', Product.blankets, qty: 10, lastsMin: 1200, state: NeedState.saved, ageMin: 1),
    ]);

    // Kierowca K3: kolejka z 2 pozycjami (druga z prośbą o anulowanie), 1 propozycja ADD.
    _queue = _Live([
      QueueItemVM(
        orderId: 101,
        product: Product.water,
        qty: 6,
        from: _ref(10),
        to: _ref(1),
        deadline: _in(const Duration(minutes: 85)),
        urgency: Urgency.critical,
        stage: QueueStage.confirmed,
        contact: 'dyżurny 22 555 01 01',
        info: InfoVM(at: _ago(const Duration(minutes: 20)), authorLabel: 'Sztab', via: Via.server),
      ),
      QueueItemVM(
        orderId: 103,
        product: Product.food,
        qty: 4,
        from: _ref(12),
        to: _ref(6),
        deadline: _in(const Duration(hours: 4)),
        urgency: Urgency.normal,
        stage: QueueStage.confirmed,
        contact: 'kierownik 22 555 03 01',
        cancelProposalId: 202,
        info: InfoVM(at: _ago(const Duration(minutes: 90)), authorLabel: 'Sztab', via: Via.nearby),
      ),
    ]);
    _proposals = _Live([
      ProposalVM(
        proposalId: 201,
        kind: ProposalKind.add,
        orderId: 104,
        product: Product.meds,
        qty: 3,
        from: _ref(10),
        to: _ref(3),
        deadline: _in(const Duration(hours: 3)),
        urgency: Urgency.high,
        why: 'Najbliższy pojazd z wolnym miejscem; magazyn W1 jest po drodze do Szpitala Praskiego.',
        info: InfoVM(at: _ago(const Duration(minutes: 1)), authorLabel: 'Sztab', via: Via.server),
      ),
      ProposalVM(
        proposalId: 202,
        kind: ProposalKind.cancel,
        orderId: 103,
        product: Product.food,
        qty: 4,
        from: _ref(12),
        to: _ref(6),
        deadline: _in(const Duration(hours: 4)),
        urgency: Urgency.normal,
        why: 'Zapotrzebowanie pokryła inna dostawa.',
        info: InfoVM(at: _ago(const Duration(minutes: 3)), authorLabel: 'Sztab', via: Via.server),
      ),
    ]);

    const oldLine = [
      GeoPoint(52.2215, 20.9560),
      GeoPoint(52.2290, 20.9800),
      GeoPoint(52.2370, 21.0100),
      GeoPoint(52.2362, 21.0372),
      GeoPoint(52.2519, 21.0326),
    ];
    const newLine = [
      GeoPoint(52.2215, 20.9560),
      GeoPoint(52.2250, 20.9900),
      GeoPoint(52.2200, 21.0300),
      GeoPoint(52.2400, 21.0470),
      GeoPoint(52.2519, 21.0326),
    ];
    const oldRoute = RouteVM(line: oldLine, seconds: 1260, meters: 9800);
    _newRoute = const RouteVM(line: newLine, seconds: 1680, meters: 13400);
    _route = _Live(oldRoute);
    _reroute = _Live(RerouteVM(
      addedMinutes: 7,
      avoids: 'most Poniatowskiego',
      obstruction: bridge,
      newRoute: _newRoute,
      oldRoute: oldRoute,
    ));

    // Magazyn W1 Odolany (stany ze scenariusza).
    final entry = InfoVM(at: _ago(const Duration(minutes: 3)), authorLabel: 'Magazynier W1 Odolany', via: Via.local);
    final reached = _ago(const Duration(minutes: 3));
    StockVM stock(Product p, int qty, {int reserved = 0, bool pending = false}) => StockVM(
          product: p,
          qty: qty,
          reserved: reserved,
          available: qty - reserved,
          info: entry,
          reachedHqAt: pending ? null : reached,
        );
    _stock = _Live([
      stock(Product.water, 40, reserved: 6),
      stock(Product.food, 30),
      stock(Product.meds, 12, reserved: 3),
      stock(Product.fuel, 20, reserved: 2, pending: true),
      stock(Product.blankets, 50),
      stock(Product.generator, 4),
    ]);
    _pickups = _Live([
      PickupVM(
        orderId: 101,
        product: Product.water,
        qty: 6,
        vehicleName: 'K3',
        to: _ref(1),
        state: PickupState.enRoute,
        info: InfoVM(at: _ago(const Duration(minutes: 20)), authorLabel: 'Sztab', via: Via.server),
      ),
      PickupVM(
        orderId: 105,
        product: Product.fuel,
        qty: 2,
        vehicleName: 'K1',
        to: _ref(4),
        state: PickupState.reserved,
        info: InfoVM(at: _ago(const Duration(minutes: 9)), authorLabel: 'Sztab', via: Via.nearby),
      ),
      PickupVM(
        orderId: 104,
        product: Product.meds,
        qty: 3,
        vehicleName: 'K3',
        to: _ref(3),
        state: PickupState.reserved,
        info: InfoVM(at: _ago(const Duration(minutes: 1)), authorLabel: 'Sztab', via: Via.server),
      ),
    ]);
  }

  NeedVM _need(
    String id,
    Product product, {
    required int qty,
    required int lastsMin,
    required NeedState state,
    required int ageMin,
    bool lifeThreat = false,
    int? orderId,
    String note = '',
    int? etaInMin,
  }) {
    const labels = [
      (NeedState.saved, 'Zapisane'),
      (NeedState.reachedHq, 'Dotarło do sztabu'),
      (NeedState.driverConfirmed, 'Kierowca potwierdził'),
      (NeedState.onTheWay, 'W drodze'),
      (NeedState.delivered, 'Dostarczone'),
    ];
    final reachedIdx = labels.indexWhere((l) => l.$1 == state);
    final steps = <NeedStepVM>[
      for (var i = 0; i < labels.length; i++)
        NeedStepVM(
          state: labels[i].$1,
          label: labels[i].$2,
          info: i <= reachedIdx
              ? InfoVM(
                  at: _ago(Duration(minutes: math.max(0, ageMin - i * 8))),
                  authorLabel: i == 0 ? 'Szpital Praski' : (i == 2 ? 'K3 · Marek Wójcik' : 'Sztab'),
                  via: i == 0 ? Via.local : (i == 1 ? Via.server : Via.nearby),
                )
              : null,
        ),
    ];
    return NeedVM(
      id: id,
      product: product,
      qty: qty,
      lastsMin: lastsMin,
      lifeThreat: lifeThreat,
      depletesAt: _in(Duration(minutes: lastsMin)),
      urgency: _urgencyFor(lastsMin, lifeThreat),
      state: state,
      orderId: orderId,
      note: note,
      steps: steps,
      eta: etaInMin == null ? null : _in(Duration(minutes: etaInMin)),
      etaAsOf: etaInMin == null ? null : _ago(const Duration(minutes: 7)),
      info: InfoVM(at: _ago(Duration(minutes: ageMin)), authorLabel: 'Szpital Praski', via: Via.local),
    );
  }

  static Urgency _urgencyFor(int lastsMin, bool lifeThreat) {
    if (lifeThreat || lastsMin <= 120) return Urgency.critical;
    if (lastsMin <= 360) return Urgency.high;
    if (lastsMin <= 1440) return Urgency.normal;
    return Urgency.low;
  }

  // ── wspólne ──

  @override
  Stream<Identity> get identity => _identityService.identity;
  @override
  Stream<SyncStatus> get syncStatus => _sync.stream;
  @override
  Stream<List<SiteVM>> get sites => _sites.stream;
  @override
  Stream<List<AnnouncementVM>> get announcements => _announcements.stream;
  @override
  Stream<List<ObstructionVM>> get obstructions => _obstructions.stream;
  @override
  Stream<GeoPoint?> get myPosition => _position.stream;

  // ── placówka ──

  @override
  Stream<SiteVM?> get mySite => _mySite.stream;
  @override
  Stream<List<NeedVM>> get myNeeds => _needs.stream;

  @override
  Future<void> setMyStatus(Availability avail, List<Product> lacking, String note, {int? freePlaces}) async {
    final updated = _site(
      _mySiteId,
      avail: avail,
      lacking: lacking,
      note: note,
      freePlaces: freePlaces,
      info: _local('Szpital Praski'),
    );
    _mySite.set(updated);
    _sites.set([for (final s in _sites.value) s.id == _mySiteId ? updated : s]);
    _bumpPending();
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
    final need = _need(
      'a1b2-${_nextNeedSeq++}',
      product,
      qty: qty,
      lastsMin: lastsMin,
      lifeThreat: lifeThreat,
      state: NeedState.saved,
      ageMin: 0,
      note: note,
    );
    _needs.set([need, ..._needs.value]);
    _bumpPending();
  }

  @override
  Future<void> confirmDelivery(int orderId, {required int qtyReceived, int lastsMin = 0}) async {
    _setNeedDelivered(orderId);
  }

  void _setNeedDelivered(int orderId) {
    _needs.set([
      for (final n in _needs.value)
        if (n.orderId == orderId)
          _need(
            n.id,
            n.product,
            qty: n.qty,
            lastsMin: n.lastsMin,
            lifeThreat: n.lifeThreat,
            state: NeedState.delivered,
            orderId: orderId,
            note: n.note,
            ageMin: 0,
          )
        else
          n,
    ]);
  }

  // ── kierowca ──

  @override
  Stream<List<QueueItemVM>> get queue => _queue.stream;
  @override
  Stream<List<ProposalVM>> get proposals => _proposals.stream;
  @override
  Stream<RouteVM?> get currentRoute => _route.stream;
  @override
  Stream<RerouteVM?> get rerouteProposal => _reroute.stream;

  @override
  Future<void> answerProposal(int proposalId, bool accept) async {
    final proposal = _proposals.value.where((p) => p.proposalId == proposalId).firstOrNull;
    if (proposal == null) return;
    _proposals.set([for (final p in _proposals.value) if (p.proposalId != proposalId) p]);

    if (proposal.kind == ProposalKind.add) {
      if (accept) {
        _queue.set([
          ..._queue.value,
          QueueItemVM(
            orderId: proposal.orderId,
            product: proposal.product,
            qty: proposal.qty,
            from: proposal.from,
            to: proposal.to,
            deadline: proposal.deadline,
            urgency: proposal.urgency,
            stage: QueueStage.confirmed,
            info: _local('K3 · Marek Wójcik'),
          ),
        ]);
      }
    } else {
      // CANCEL: „Usuń z kolejki” zdejmuje pozycję, „Zostaw” zdejmuje tylko prośbę.
      _queue.set([
        for (final q in _queue.value)
          if (q.orderId != proposal.orderId)
            q
          else if (!accept)
            QueueItemVM(
              orderId: q.orderId,
              product: q.product,
              qty: q.qty,
              from: q.from,
              to: q.to,
              deadline: q.deadline,
              urgency: q.urgency,
              stage: q.stage,
              contact: q.contact,
              info: q.info,
            ),
      ]);
      if (accept) {
        _pickups.set([for (final p in _pickups.value) if (p.orderId != proposal.orderId) p]);
      }
    }
    _bumpPending();
  }

  @override
  Future<void> progress(int orderId, Stage stage) async {
    final item = _queue.value.where((q) => q.orderId == orderId).firstOrNull;
    if (item == null) return;
    switch (stage) {
      case Stage.pickedUp:
        _queue.set([
          for (final q in _queue.value)
            if (q.orderId == orderId)
              QueueItemVM(
                orderId: q.orderId,
                product: q.product,
                qty: q.qty,
                from: q.from,
                to: q.to,
                deadline: q.deadline,
                urgency: q.urgency,
                stage: QueueStage.pickedUp,
                contact: q.contact,
                cancelProposalId: q.cancelProposalId,
                info: _local('K3 · Marek Wójcik'),
              )
            else
              q,
        ]);
        _pickups.set([
          for (final p in _pickups.value)
            if (p.orderId == orderId)
              PickupVM(
                orderId: p.orderId,
                product: p.product,
                qty: p.qty,
                vehicleName: p.vehicleName,
                to: p.to,
                state: PickupState.pickedUp,
                info: _local(p.vehicleName),
              )
            else
              p,
        ]);
        // Wydania nalicza aplikacja sama z potwierdzeń „Odebrano”.
        _stock.set([
          for (final s in _stock.value)
            if (s.product == item.product && item.from.id == _myWarehouseId)
              StockVM(
                product: s.product,
                qty: math.max(0, s.qty - item.qty),
                reserved: math.max(0, s.reserved - item.qty),
                available: math.max(0, s.qty - item.qty) - math.max(0, s.reserved - item.qty),
                info: s.info,
                reachedHqAt: s.reachedHqAt,
              )
            else
              s,
        ]);
      case Stage.delivered:
        _queue.set([for (final q in _queue.value) if (q.orderId != orderId) q]);
        _setNeedDelivered(orderId);
      case Stage.failed:
        _queue.set([for (final q in _queue.value) if (q.orderId != orderId) q]);
    }
    _bumpPending();
  }

  @override
  Future<void> reportObstruction({ObstructionKind kind = ObstructionKind.blocked, GeoPoint? at}) async {
    final pos = at ?? _position.value ?? _myPos;
    _obstructions.set([
      ..._obstructions.value,
      ObstructionVM(
        edgeId: _nextEdgeId++,
        kind: kind,
        pos: pos,
        credibility: 0.3,
        level: CredibilityLevel.unconfirmed,
        confirmations: 1,
        expiresAt: _in(const Duration(hours: 2)),
        blocksRouting: false,
        myVote: true,
        info: _local('K3 · Marek Wójcik'),
      ),
    ]);
    _bumpPending();
  }

  @override
  Future<void> voteObstruction(int edgeId, {required bool passable}) async {
    _obstructions.set([
      for (final o in _obstructions.value)
        if (o.edgeId == edgeId)
          ObstructionVM(
            edgeId: o.edgeId,
            kind: o.kind,
            pos: o.pos,
            line: o.line,
            credibility: o.credibility,
            level: o.level,
            confirmations: o.confirmations + (passable ? 0 : 1),
            denials: o.denials + (passable ? 1 : 0),
            expiresAt: o.expiresAt,
            blocksRouting: o.blocksRouting,
            myVote: !passable,
            info: o.info,
          )
        else
          o,
    ]);
    _bumpPending();
  }

  @override
  Future<void> answerReroute(bool accept) async {
    if (accept) _route.set(_newRoute);
    _reroute.set(null);
  }

  // ── magazynier ──

  @override
  Stream<List<StockVM>> get myStock => _stock.stream;
  @override
  Stream<List<PickupVM>> get pickups => _pickups.stream;

  @override
  Future<void> setStock(Product product, int qty) async {
    _stock.set([
      for (final s in _stock.value)
        if (s.product == product)
          StockVM(
            product: s.product,
            qty: qty,
            reserved: s.reserved,
            available: qty - s.reserved,
            info: _local('Magazynier W1 Odolany'),
            reachedHqAt: null, // stan idzie bezpośrednio na serwer; do czasu kontaktu „czeka”
          )
        else
          s,
    ]);
    _bumpPending();
  }

  // ── demo i diagnostyka ──

  @override
  Future<void> setSyncMode(SyncMode mode) async => _updateSync(mode: mode);

  @override
  Future<void> setServerCut(bool cut) async => _updateSync(serverCut: cut);

  @override
  Future<void> injectFake(FakeVariant variant) async {
    final reason = switch (variant) {
      FakeVariant.badSignature => 'nieważny podpis',
      FakeVariant.unknownAuthor => 'nieznany autor',
      FakeVariant.unauthorized => 'brak uprawnień',
    };
    final s = _sync.value;
    _updateSync(rejected: {...s.rejected, reason: (s.rejected[reason] ?? 0) + 1});
  }

  @override
  Future<void> setDriveSimulation(bool on) async {
    _driveSimulation = on;
    _updateSync();
  }

  @override
  Future<void> setServerAddress(String url) async {}

  @override
  Future<void> addManualLanPeer(String hostPort) async {}

  void _bumpPending() => _updateSync(pendingOut: _sync.value.pendingOut + 1);

  void _updateSync({SyncMode? mode, bool? serverCut, Map<String, int>? rejected, int? pendingOut}) {
    final s = _sync.value;
    _sync.set(SyncStatus(
      lastServerContact: s.lastServerContact,
      peersInRange: s.peersInRange,
      pendingOut: pendingOut ?? s.pendingOut,
      relayedCount: s.relayedCount,
      rejected: rejected ?? s.rejected,
      mode: mode ?? s.mode,
      serverCut: serverCut ?? s.serverCut,
      airplaneMode: s.airplaneMode,
      bluetoothOn: s.bluetoothOn,
      locationOn: s.locationOn,
      bytesIn: s.bytesIn,
      bytesOut: s.bytesOut,
      rawBytes: s.rawBytes,
      jsonEquivBytes: s.jsonEquivBytes,
      clockSkewMs: s.clockSkewMs,
      driveSimulation: _driveSimulation,
    ));
  }
}
