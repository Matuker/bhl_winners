// BackgroundNotifier: powiadomienia o zdarzeniach w tle i treść trwałego powiadomienia usługi.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/app/background_notifier.dart';
import 'package:sztafeta/contracts/app_repository.dart';
import 'package:sztafeta/contracts/models.dart';

/// Repozytorium ze strumieniami sterowanymi z testu (synchronicznymi: bez czekania na mikrozadania).
class _Repo implements AppRepository {
  final identityCtl = StreamController<Identity>.broadcast(sync: true);
  final statusCtl = StreamController<SyncStatus>.broadcast(sync: true);
  final announcementsCtl = StreamController<List<AnnouncementVM>>.broadcast(sync: true);
  final proposalsCtl = StreamController<List<ProposalVM>>.broadcast(sync: true);
  final rerouteCtl = StreamController<RerouteVM?>.broadcast(sync: true);
  final needsCtl = StreamController<List<NeedVM>>.broadcast(sync: true);
  final pickupsCtl = StreamController<List<PickupVM>>.broadcast(sync: true);

  @override
  Stream<Identity> get identity => identityCtl.stream;
  @override
  Stream<SyncStatus> get syncStatus => statusCtl.stream;
  @override
  Stream<List<AnnouncementVM>> get announcements => announcementsCtl.stream;
  @override
  Stream<List<ProposalVM>> get proposals => proposalsCtl.stream;
  @override
  Stream<RerouteVM?> get rerouteProposal => rerouteCtl.stream;
  @override
  Stream<List<NeedVM>> get myNeeds => needsCtl.stream;
  @override
  Stream<List<PickupVM>> get pickups => pickupsCtl.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

typedef _Note = ({int id, String title, String body, bool alarm});

class _Sink implements BackgroundSink {
  final List<_Note> notes = [];
  final List<int> cancelled = [];
  final List<String> statuses = [];

  @override
  void notify(int id, String title, String body, {bool alarm = false}) =>
      notes.add((id: id, title: title, body: body, alarm: alarm));

  @override
  void cancel(int id) => cancelled.add(id);

  @override
  void updateStatus(String text) => statuses.add(text);
}

final _t = DateTime(2026, 12, 6, 12);
final _info = InfoVM(at: _t, authorLabel: 'Sztab', via: Via.nearby);

AnnouncementVM _ann(String text, {bool alarm = false, int minute = 0}) => AnnouncementVM(
  text: text,
  alarm: alarm,
  info: InfoVM(
    at: _t.add(Duration(minutes: minute)),
    authorLabel: 'Sztab',
    via: Via.nearby,
  ),
);

const _hospital = SiteRef(id: 1, name: 'Szpital Praski', pos: GeoPoint(52.25, 21.03));
const _warehouse = SiteRef(id: 10, name: 'Magazyn Odolany', pos: GeoPoint(52.23, 20.94));

ProposalVM _proposal(int id, {ProposalKind kind = ProposalKind.add}) => ProposalVM(
  proposalId: id,
  kind: kind,
  orderId: id + 1000,
  product: Product.water,
  qty: 3,
  from: _warehouse,
  to: _hospital,
  deadline: _t.add(const Duration(hours: 2)),
  urgency: Urgency.high,
  info: _info,
);

NeedVM _need(String id, NeedState state) => NeedVM(
  id: id,
  product: Product.meds,
  qty: 2,
  lastsMin: 120,
  depletesAt: _t.add(const Duration(hours: 2)),
  urgency: Urgency.high,
  state: state,
  orderId: 7,
  info: _info,
);

PickupVM _pickup(int orderId) => PickupVM(
  orderId: orderId,
  product: Product.food,
  qty: 4,
  vehicleName: 'K3',
  to: _hospital,
  state: PickupState.reserved,
  info: _info,
);

RerouteVM _reroute(int edgeId, int minutes) {
  const route = RouteVM(line: [], seconds: 600, meters: 5000);

  return RerouteVM(
    addedMinutes: minutes,
    avoids: 'most Poniatowskiego',
    obstruction: ObstructionVM(
      edgeId: edgeId,
      kind: ObstructionKind.bridgeOut,
      pos: const GeoPoint(52.24, 21.04),
      credibility: 0.9,
      level: CredibilityLevel.confirmed,
      confirmations: 2,
      expiresAt: _t.add(const Duration(hours: 1)),
      blocksRouting: true,
      info: _info,
    ),
    newRoute: route,
    oldRoute: route,
  );
}

void main() {
  late _Repo repo;
  late _Sink sink;
  late BackgroundNotifier notifier;

  setUp(() {
    repo = _Repo();
    sink = _Sink();
    notifier = BackgroundNotifier(repository: repo, sink: sink, foreground: false, statusThrottle: Duration.zero)
      ..start();
  });

  tearDown(() => notifier.dispose());

  group('komunikaty sztabu', () {
    test('stan początkowy nie daje powiadomień', () {
      repo.identityCtl.add(Identity.resident);
      repo.announcementsCtl.add([_ann('Woda pitna w punkcie przy Placu Defilad')]);

      expect(sink.notes, isEmpty);
    });

    test('nowy komunikat i alarm dają powiadomienia, powtórka nie', () {
      repo.identityCtl.add(Identity.resident);
      final first = _ann('Stary komunikat');
      repo.announcementsCtl.add([first]);

      final alarm = _ann('Ewakuacja Saskiej Kępy', alarm: true, minute: 5);
      repo.announcementsCtl.add([first, alarm]);
      repo.announcementsCtl.add([first, alarm]);
      repo.announcementsCtl.add([alarm, first]);

      expect(sink.notes, hasLength(1));
      expect(sink.notes.single.title, 'Alarm sztabu');
      expect(sink.notes.single.body, 'Ewakuacja Saskiej Kępy');
      expect(sink.notes.single.alarm, isTrue);
      expect(sink.notes.single.id, kFirstEventNotificationId);

      repo.announcementsCtl.add([first, alarm, _ann('Punkt wydawania żywności otwarty', minute: 9)]);

      expect(sink.notes, hasLength(2));
      expect(sink.notes.last.title, 'Komunikat sztabu');
      expect(sink.notes.last.alarm, isFalse);
      expect(sink.notes.last.id, isNot(kFirstEventNotificationId));
    });

    test('na pierwszym planie bez powiadomień, a widziane nie wracają po przejściu w tło', () {
      notifier.foreground = true;
      repo.identityCtl.add(Identity.resident);
      repo.announcementsCtl.add([]);
      final seen = _ann('Widziany na ekranie');
      repo.announcementsCtl.add([seen]);

      expect(sink.notes, isEmpty);

      notifier.foreground = false;
      repo.announcementsCtl.add([seen]);

      expect(sink.notes, isEmpty);

      repo.announcementsCtl.add([seen, _ann('Nowy w tle', minute: 1)]);

      expect(sink.notes.single.body, 'Nowy w tle');
    });
  });

  group('kierowca', () {
    test('nowa propozycja dostawy, anulowanie i rozstrzygnięcie', () {
      repo.identityCtl.add(const Identity(role: Role.driver, subjectId: 3));
      repo.proposalsCtl.add([_proposal(1)]);
      repo.rerouteCtl.add(null);

      expect(sink.notes, isEmpty);

      repo.proposalsCtl.add([_proposal(2), _proposal(1)]);

      expect(sink.notes.single.title, 'Nowa propozycja dostawy');
      expect(sink.notes.single.body, 'Woda × 3: Magazyn Odolany → Szpital Praski');

      repo.proposalsCtl.add([_proposal(3, kind: ProposalKind.cancel), _proposal(1)]);

      expect(sink.notes.last.title, 'Sztab prosi o anulowanie dostawy');
      expect(sink.notes.last.body, 'Woda × 3 → Szpital Praski');
      // Propozycja 2 rozstrzygnięta: jej powiadomienie znika; 1 nie była powiadamiana.
      expect(sink.cancelled, [sink.notes.first.id]);
    });

    test('nowy objazd raz na utrudnienie, znika po decyzji', () {
      repo.identityCtl.add(const Identity(role: Role.driver, subjectId: 3));
      repo.proposalsCtl.add([]);
      repo.rerouteCtl.add(null);
      repo.rerouteCtl.add(_reroute(42, 7));
      repo.rerouteCtl.add(_reroute(42, 8)); // to samo utrudnienie, nowa pozycja

      expect(sink.notes.single.title, 'Objazd: +7 min');
      expect(sink.notes.single.body, 'Omija: most Poniatowskiego');

      repo.rerouteCtl.add(null);

      expect(sink.cancelled, [sink.notes.single.id]);
    });

    test('objazd istniejący przy subskrypcji nie daje powiadomienia', () {
      repo.identityCtl.add(const Identity(role: Role.driver, subjectId: 3));
      repo.rerouteCtl.add(_reroute(42, 7));

      expect(sink.notes, isEmpty);
    });
  });

  test('placówka: zmiana etapu zgłoszenia', () {
    repo.identityCtl.add(const Identity(role: Role.facility, subjectId: 1));
    repo.needsCtl.add([_need('a-1', NeedState.saved), _need('a-2', NeedState.driverConfirmed)]);
    repo.needsCtl.add([_need('a-1', NeedState.saved), _need('a-2', NeedState.driverConfirmed)]);

    expect(sink.notes, isEmpty);

    repo.needsCtl.add([
      _need('a-1', NeedState.reachedHq),
      _need('a-2', NeedState.onTheWay),
      _need('a-3', NeedState.saved),
    ]);

    expect(sink.notes.map((n) => n.title), ['Zgłoszenie dotarło do sztabu', 'Zgłoszenie: w drodze']);
    expect(sink.notes.last.body, 'Leki × 2 — po dostawie potwierdź odbiór');

    repo.needsCtl.add([_need('a-2', NeedState.delivered)]);

    expect(sink.notes.last.title, 'Zgłoszenie: dostarczone');
    // To samo zgłoszenie: powiadomienie zastępuje poprzednie (ten sam identyfikator).
    expect(sink.notes.last.id, sink.notes[1].id);
  });

  test('magazynier: nowy odbiór do wydania', () {
    repo.identityCtl.add(const Identity(role: Role.warehouse, subjectId: 10));
    repo.pickupsCtl.add([_pickup(5)]);
    repo.pickupsCtl.add([_pickup(5), _pickup(6)]);

    expect(sink.notes.single.title, 'Nowy odbiór do wydania');
    expect(sink.notes.single.body, 'Żywność × 4 · K3 → Szpital Praski');
  });

  test('zmiana roli przełącza subskrypcje', () {
    repo.identityCtl.add(Identity.resident);

    expect(repo.proposalsCtl.hasListener, isFalse);

    repo.identityCtl.add(const Identity(role: Role.driver, subjectId: 3));

    expect(notifier.role, Role.driver);
    expect(repo.proposalsCtl.hasListener, isTrue);

    // Propozycja zastana przy nadaniu roli: tylko zapamiętana.
    repo.proposalsCtl.add([_proposal(1)]);
    repo.proposalsCtl.add([_proposal(2), _proposal(1)]);

    expect(sink.notes, hasLength(1));

    repo.identityCtl.add(const Identity(role: Role.facility, subjectId: 1));

    expect(repo.proposalsCtl.hasListener, isFalse);
    expect(repo.rerouteCtl.hasListener, isFalse);
    expect(repo.needsCtl.hasListener, isTrue);
    expect(repo.announcementsCtl.hasListener, isTrue);

    repo.needsCtl.add([_need('a-1', NeedState.saved)]);
    repo.needsCtl.add([_need('a-1', NeedState.reachedHq)]);

    expect(sink.notes.last.title, 'Zgłoszenie dotarło do sztabu');
  });

  group('trwałe powiadomienie', () {
    test('treść tylko przy zmianie tekstu', () {
      final now = DateTime.now();
      final status = SyncStatus(
        peersInRange: 2,
        serverAddress: 'http://10.0.0.1:8080',
        lastServerContact: now,
        mode: SyncMode.demo,
      );
      repo.statusCtl.add(status);
      repo.statusCtl.add(status);
      repo.statusCtl.add(
        SyncStatus(peersInRange: 2, serverAddress: 'http://10.0.0.1:8080', lastServerContact: now, bytesIn: 10),
      );
      repo.statusCtl.add(const SyncStatus(peersInRange: 3, serverAddress: 'http://10.0.0.1:8080'));

      expect(sink.statuses, ['W pobliżu: 2 · Serwer: połączono', 'W pobliżu: 3 · Serwer: brak sieci']);
      expect(notifier.statusText, 'W pobliżu: 3 · Serwer: brak sieci');
    });

    test('ograniczenie częstotliwości wysyła na końcu najnowszy tekst', () async {
      final s = _Sink();
      final n = BackgroundNotifier(repository: repo, sink: s, statusThrottle: const Duration(milliseconds: 100))
        ..start();
      addTearDown(n.dispose);
      repo.statusCtl.add(const SyncStatus(peersInRange: 1));
      repo.statusCtl.add(const SyncStatus(peersInRange: 2));
      repo.statusCtl.add(const SyncStatus(peersInRange: 3));

      expect(s.statuses, ['W pobliżu: 1 · Serwer: nie ustawiono']);

      await Future<void>.delayed(const Duration(milliseconds: 250));

      expect(s.statuses, ['W pobliżu: 1 · Serwer: nie ustawiono', 'W pobliżu: 3 · Serwer: nie ustawiono']);
    });

    test('syncStatusText', () {
      final now = DateTime(2026, 12, 6, 12);
      const server = 'http://10.0.0.1:8080';

      expect(
        syncStatusText(const SyncStatus(bluetoothOn: false, serverAddress: server), now),
        startsWith('Bluetooth wyłączony'),
      );
      expect(syncStatusText(const SyncStatus(locationOn: false), now), 'Lokalizacja wyłączona · Serwer: nie ustawiono');
      expect(
        syncStatusText(const SyncStatus(serverAddress: server, serverCut: true), now),
        'W pobliżu: 0 · Serwer: odcięty',
      );
      expect(
        syncStatusText(
          SyncStatus(
            serverAddress: server,
            lastServerContact: now.subtract(const Duration(seconds: 50)),
            pendingOut: 4,
          ),
          now,
        ),
        'W pobliżu: 0 · Serwer: połączono · Do wysłania: 4',
      );
      // Tryb demo: kontakt co 3 s, więc 50 s ciszy to brak sieci.
      expect(
        syncStatusText(
          SyncStatus(
            serverAddress: server,
            mode: SyncMode.demo,
            lastServerContact: now.subtract(const Duration(seconds: 50)),
          ),
          now,
        ),
        'W pobliżu: 0 · Serwer: brak sieci',
      );
    });
  });
}
