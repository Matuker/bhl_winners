// Powiadomienia w tle: z widoków repozytorium wybiera zdarzenia warte powiadomienia (tylko gdy aplikacja
// nie jest na pierwszym planie) i składa treść trwałego powiadomienia usługi synchronizacji.
// Logika nie zna kanału platformy: decyzje trafiają do [BackgroundSink] (testy podstawiają atrapę,
// na Androidzie `BackgroundService` z app/background_service.dart).

import 'dart:async';

import '../contracts/app_repository.dart';
import '../contracts/models.dart';
import '../domain/world.dart' show productLabels;
import '../transport/scheduler/sync_scheduler.dart' as sch;

/// Pierwszy identyfikator powiadomień o zdarzeniach (1 to trwałe powiadomienie usługi).
const int kFirstEventNotificationId = 100;

/// Odbiorca decyzji [BackgroundNotifier].
abstract interface class BackgroundSink {
  /// Nowa treść trwałego powiadomienia usługi.
  void updateStatus(String text);

  /// Powiadomienie o zdarzeniu; ten sam [id] zastępuje poprzednie.
  void notify(int id, String title, String body, {bool alarm = false});

  /// Usuwa nieaktualne powiadomienie (np. propozycja już rozstrzygnięta).
  void cancel(int id);
}

/// Treść trwałego powiadomienia, np. „W pobliżu: 2 · Serwer: brak sieci”.
String syncStatusText(SyncStatus s, DateTime now) {
  final mesh = !s.bluetoothOn
      ? 'Bluetooth wyłączony'
      : (!s.locationOn ? 'Lokalizacja wyłączona' : 'W pobliżu: ${s.peersInRange}');

  return [mesh, _serverText(s, now), if (s.pendingOut > 0) 'Do wysłania: ${s.pendingOut}'].join(' · ');
}

String _serverText(SyncStatus s, DateTime now) {
  if (s.serverAddress.isEmpty) return 'Serwer: nie ustawiono';
  if (s.serverCut) return 'Serwer: odcięty';
  final last = s.lastServerContact;
  final fresh = last != null && now.difference(last) <= _serverFreshness(s.mode);

  return fresh ? 'Serwer: połączono' : 'Serwer: brak sieci';
}

/// Kontakt uznajemy za aktualny przez dwa okresy kontaktu z serwerem w danym trybie (+10 s zapasu).
Duration _serverFreshness(SyncMode mode) {
  final profile = sch.kSyncProfiles[sch.SyncMode.values.byName(mode.name)];
  final every = profile?.serverEvery ?? const Duration(seconds: 30);

  return every * 2 + const Duration(seconds: 10);
}

String _goods(Product product, int qty) => '${productLabels[product] ?? product.name} × $qty';

/// Klucze widziane w jednej subskrypcji. Pierwsza emisja tylko zasila zbiór (bez powiadomień
/// o stanie początkowym); klucz raz widziany nie daje drugiego powiadomienia.
class _Seen {
  final Set<String> _all = {};
  Set<String> _current = {};
  bool _seeded = false;

  ({Set<String> fresh, Set<String> gone}) update(Iterable<String> keys) {
    final now = keys.toSet();
    final gone = _current.difference(now);
    final fresh = _seeded ? now.difference(_all) : <String>{};
    _all.addAll(now);
    _current = now;
    _seeded = true;

    return (fresh: fresh, gone: gone);
  }
}

/// Decyduje, o czym powiadomić użytkownika, gdy aplikacja nie jest na pierwszym planie.
///
/// Subskrybuje strumienie [AppRepository] zależnie od roli (rola z [AppRepository.identity]; po nowym
/// nadaniu subskrypcje się przełączają):
/// - wszyscy: nowy komunikat sztabu (alarm osobnym kanałem);
/// - kierowca: nowa propozycja dostawy albo anulowania, nowa propozycja objazdu;
/// - placówka: zmiana etapu własnego zgłoszenia;
/// - magazynier: nowy odbiór do wydania.
///
/// Pierwsza emisja każdej subskrypcji tylko zapamiętuje stan. Na pierwszym planie zdarzenia są
/// zapamiętywane bez powiadomień (nie wrócą po przejściu w tło). Treść trwałego powiadomienia idzie
/// do [BackgroundSink.updateStatus] tylko przy zmianie tekstu i nie częściej niż co [statusThrottle].
class BackgroundNotifier {
  BackgroundNotifier({
    required AppRepository repository,
    required BackgroundSink sink,
    this.foreground = true,
    this.statusThrottle = const Duration(seconds: 2),
    DateTime Function()? now,
  }) : _repository = repository,
       _sink = sink,
       _now = now ?? DateTime.now;

  final AppRepository _repository;
  final BackgroundSink _sink;
  final DateTime Function() _now;

  /// Najkrótszy odstęp między zmianami treści trwałego powiadomienia.
  final Duration statusThrottle;

  /// Aplikacja na pierwszym planie (`AppLifecycleState.resumed`): bez powiadomień o zdarzeniach.
  bool foreground;

  final List<StreamSubscription<Object?>> _subs = [];
  final List<StreamSubscription<Object?>> _roleSubs = [];
  final Map<String, int> _ids = {};
  final Set<String> _posted = {};
  int _nextId = kFirstEventNotificationId;
  Role? _role;
  bool _started = false;
  bool _disposed = false;

  String? _statusText;
  String? _pendingStatus;
  DateTime? _statusSentAt;
  Timer? _statusTimer;

  /// Rola, dla której działają subskrypcje (`null` przed pierwszą emisją tożsamości).
  Role? get role => _role;

  /// Ostatnio wysłana treść trwałego powiadomienia.
  String? get statusText => _statusText;

  /// Zaczyna słuchać repozytorium. Idempotentne.
  void start() {
    if (_started || _disposed) return;
    _started = true;
    final announcements = _Seen();
    _subs
      ..add(_repository.identity.listen(_onIdentity))
      ..add(_repository.announcements.listen((list) => _onAnnouncements(list, announcements)))
      ..add(_repository.syncStatus.listen(_onStatus));
  }

  /// Kończy subskrypcje i zegar. Idempotentne.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _statusTimer?.cancel();
    _statusTimer = null;
    final subs = [..._subs, ..._roleSubs];
    _subs.clear();
    _roleSubs.clear();
    await Future.wait(subs.map((s) => s.cancel()));
  }

  // ───────────────────────── rola ─────────────────────────

  void _onIdentity(Identity identity) {
    if (_disposed || identity.role == _role) return;
    _role = identity.role;
    final old = List.of(_roleSubs);
    _roleSubs.clear();
    for (final s in old) {
      unawaited(s.cancel());
    }

    switch (identity.role) {
      case Role.driver:
        final proposals = _Seen();
        final reroutes = _Seen();
        _roleSubs
          ..add(_repository.proposals.listen((list) => _onProposals(list, proposals)))
          ..add(_repository.rerouteProposal.listen((r) => _onReroute(r, reroutes)));
      case Role.facility:
        final stages = <String, NeedState>{};
        _roleSubs.add(_repository.myNeeds.listen((list) => _onNeeds(list, stages)));
      case Role.warehouse:
        final pickups = _Seen();
        _roleSubs.add(_repository.pickups.listen((list) => _onPickups(list, pickups)));
      case Role.resident:
        break; // tylko komunikaty sztabu, wspólne dla wszystkich ról
    }
  }

  // ───────────────────────── zdarzenia ─────────────────────────

  static String _announcementKey(AnnouncementVM a) => '${a.info.at.millisecondsSinceEpoch}|${a.text}';

  void _onAnnouncements(List<AnnouncementVM> list, _Seen seen) {
    final fresh = seen.update(list.map(_announcementKey)).fresh;
    for (final a in list.where((a) => fresh.contains(_announcementKey(a)))) {
      _notify(
        'announcement:${_announcementKey(a)}',
        a.alarm ? 'Alarm sztabu' : 'Komunikat sztabu',
        a.text,
        alarm: a.alarm,
      );
    }
  }

  void _onProposals(List<ProposalVM> list, _Seen seen) {
    final diff = seen.update(list.map((p) => '${p.proposalId}'));
    for (final p in list.where((p) => diff.fresh.contains('${p.proposalId}'))) {
      final goods = _goods(p.product, p.qty);
      if (p.kind == ProposalKind.cancel) {
        _notify('proposal:${p.proposalId}', 'Sztab prosi o anulowanie dostawy', '$goods → ${p.to.name}');
      } else {
        final route = p.from.name.isEmpty ? p.to.name : '${p.from.name} → ${p.to.name}';
        _notify('proposal:${p.proposalId}', 'Nowa propozycja dostawy', '$goods: $route');
      }
    }
    for (final key in diff.gone) {
      _cancel('proposal:$key');
    }
  }

  void _onReroute(RerouteVM? r, _Seen seen) {
    final diff = seen.update([if (r != null) '${r.obstruction.edgeId}']);
    if (r != null && diff.fresh.isNotEmpty) {
      final title = r.addedMinutes > 0 ? 'Objazd: +${r.addedMinutes} min' : 'Objazd';
      final body = r.avoids.isEmpty ? 'Utrudnienie na trasie. Zdecyduj w aplikacji.' : 'Omija: ${r.avoids}';
      _notify('reroute:${r.obstruction.edgeId}', title, body);
    }
    for (final key in diff.gone) {
      _cancel('reroute:$key');
    }
  }

  void _onNeeds(List<NeedVM> list, Map<String, NeedState> stages) {
    for (final n in list) {
      final previous = stages[n.id];
      stages[n.id] = n.state;
      // Nowe zgłoszenie (także przy pierwszej emisji) zapisała sama placówka: bez powiadomienia.
      if (previous == null || previous == n.state) continue;
      final title = switch (n.state) {
        NeedState.reachedHq => 'Zgłoszenie dotarło do sztabu',
        NeedState.driverConfirmed => 'Kierowca przyjął zgłoszenie',
        NeedState.onTheWay => 'Zgłoszenie: w drodze',
        NeedState.delivered => 'Zgłoszenie: dostarczone',
        NeedState.saved || NeedState.superseded => null,
      };
      if (title == null) continue;
      final goods = _goods(n.product, n.qty);
      final body = n.state == NeedState.onTheWay ? '$goods — po dostawie potwierdź odbiór' : goods;
      _notify('need:${n.id}', title, body);
    }
  }

  void _onPickups(List<PickupVM> list, _Seen seen) {
    final fresh = seen.update(list.map((p) => '${p.orderId}')).fresh;
    for (final p in list.where((p) => fresh.contains('${p.orderId}'))) {
      _notify(
        'pickup:${p.orderId}',
        'Nowy odbiór do wydania',
        '${_goods(p.product, p.qty)} · ${p.vehicleName} → ${p.to.name}',
      );
    }
  }

  int _idOf(String group) => _ids.putIfAbsent(group, () => _nextId++);

  void _notify(String group, String title, String body, {bool alarm = false}) {
    if (_disposed || foreground) return;
    _posted.add(group);
    _sink.notify(_idOf(group), title, body, alarm: alarm);
  }

  void _cancel(String group) {
    final id = _ids[group];
    if (_disposed || id == null || !_posted.remove(group)) return;
    _sink.cancel(id);
  }

  // ───────────────────────── trwałe powiadomienie ─────────────────────────

  void _onStatus(SyncStatus s) {
    if (_disposed) return;
    final text = syncStatusText(s, _now());
    if (text == _statusText && _statusTimer == null) return;
    _pendingStatus = text;
    if (_statusTimer != null) return; // zegar wyśle najnowszy tekst

    final sentAt = _statusSentAt;
    final wait = sentAt == null ? Duration.zero : statusThrottle - _now().difference(sentAt);
    if (wait <= Duration.zero) {
      _sendStatus();
      return;
    }
    _statusTimer = Timer(wait, () {
      _statusTimer = null;
      _sendStatus();
    });
  }

  void _sendStatus() {
    final text = _pendingStatus;
    _pendingStatus = null;
    if (_disposed || text == null || text == _statusText) return;
    _statusText = text;
    _statusSentAt = _now();
    _sink.updateStatus(text);
  }
}
