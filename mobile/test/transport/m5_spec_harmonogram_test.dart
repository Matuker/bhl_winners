// M5 z perspektywy specyfikacji (07 §4 „Synchronizacja i energia”, 10-testy M4/M5/M10):
// tryby energii, okna mesh, kontakt z serwerem, natychmiastowe okno po zdarzeniu klasy 0/1,
// odporność na błędy transportów i serwera (brak serwera nie jest błędem, mesh działa dalej).

// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/contracts/peer_link.dart';
import 'package:sztafeta/transport/scheduler/sync_scheduler.dart';

class _T implements MeshTransport {
  _T({this.failStart = false});
  final bool failStart;
  int starts = 0, stops = 0;
  @override
  TransportKind get kind => TransportKind.loopback;
  @override
  Stream<PeerLink> get links => const Stream.empty();
  @override
  Stream<int> get peersInRange => const Stream.empty();
  @override
  Stream<RadioState> get radio => const Stream.empty();
  @override
  Future<void> start() async {
    starts++;
    if (failStart) throw StateError('radio niedostępne');
  }

  @override
  Future<void> stop() async => stops++;
}

void main() {
  test('profile trybów zgodne z tabelą 07 §4', () {
    expect(kSyncProfiles[SyncMode.demo]!.meshAlways, isTrue);
    expect(kSyncProfiles[SyncMode.demo]!.serverEvery, const Duration(seconds: 3));
    final n = kSyncProfiles[SyncMode.normal]!;
    expect((n.meshWindow, n.meshEvery, n.serverEvery),
        (const Duration(seconds: 15), const Duration(seconds: 60), const Duration(seconds: 30)));
    final s = kSyncProfiles[SyncMode.saver]!;
    expect((s.meshWindow, s.meshEvery, s.serverEvery),
        (const Duration(seconds: 10), const Duration(minutes: 5), const Duration(minutes: 2)));
  });

  test('brak serwera nie jest błędem: błędy kontaktu nie przerywają harmonogramu, okna mesh działają dalej', () {
    fakeAsync((fa) {
      final errors = <Object>[];
      var calls = 0;
      final t = _T();
      final s = SyncScheduler(
        mode: SyncMode.normal,
        transports: [t],
        onError: errors.add,
        onServerTick: () async {
          calls++;
          throw Exception('serwer nieosiągalny');
        },
      );
      s.start();
      fa.elapse(const Duration(seconds: 125));
      expect(calls, 5, reason: 't = 0, 30, 60, 90, 120');
      expect(errors, hasLength(5));
      expect(t.starts, 3, reason: 'okna mesh otwierają się mimo błędów serwera (0, 60, 120 s)');
      s.stop();
      fa.flushMicrotasks();
    });
  });

  test('transport, który nie wstaje, nie blokuje pozostałych ani okna', () {
    fakeAsync((fa) {
      final errors = <Object>[];
      final bad = _T(failStart: true), good = _T();
      final s = SyncScheduler(
        mode: SyncMode.demo,
        transports: [bad, good],
        onError: errors.add,
        onServerTick: () async {},
      );
      s.start();
      fa.flushMicrotasks();
      expect(good.starts, 1);
      expect(s.meshOpen, isTrue);
      expect(errors, hasLength(1));
      s.stop();
      fa.flushMicrotasks();
      expect(good.stops, 1);
    });
  });

  test('kilka kick w trakcie trwającego kontaktu daje jeden powtórny, nie lawinę', () {
    fakeAsync((fa) {
      var calls = 0;
      final s = SyncScheduler(
        mode: SyncMode.saver,
        onServerTick: () async {
          calls++;
          await Future<void>.delayed(const Duration(seconds: 5));
        },
      );
      s.start();
      fa.elapse(const Duration(seconds: 1));
      expect(calls, 1);
      for (var i = 0; i < 5; i++) {
        s.kick(priorityClass: 0);
      }
      fa.elapse(const Duration(seconds: 5)); // koniec pierwszego -> jeden powtórny
      expect(calls, 2);
      fa.elapse(const Duration(seconds: 6)); // koniec powtórnego, nic więcej
      expect(calls, 2);
      s.stop();
      fa.flushMicrotasks();
    });
  });

  test('kick przed start i po stop nic nie robi', () {
    fakeAsync((fa) {
      var calls = 0;
      final t = _T();
      final s = SyncScheduler(mode: SyncMode.saver, transports: [t], onServerTick: () async => calls++);
      s.kick(priorityClass: 0);
      fa.flushMicrotasks();
      expect((calls, t.starts, s.meshOpen), (0, 0, false));
      s.start();
      fa.flushMicrotasks();
      s.stop();
      fa.flushMicrotasks();
      final before = calls;
      s.kick(priorityClass: 0);
      fa.elapse(const Duration(minutes: 10));
      expect(calls, before);
      expect(s.meshOpen, isFalse);
    });
  });

  test('zdarzenie klasy 0 w trybie normalnym, gdy okno jest zamknięte: okno i serwer od razu, bez czekania na 60 s', () {
    fakeAsync((fa) {
      var calls = 0;
      final s = SyncScheduler(mode: SyncMode.normal, onServerTick: () async => calls++);
      s.start();
      fa.elapse(const Duration(seconds: 40));
      expect(s.meshOpen, isFalse);
      final before = calls;
      s.kick(priorityClass: 0);
      fa.flushMicrotasks();
      expect(s.meshOpen, isTrue);
      expect(calls, before + 1);
      fa.elapse(const Duration(seconds: 16));
      expect(s.meshOpen, isFalse, reason: 'okno po kick nadal trwa 15 s');
      s.stop();
      fa.flushMicrotasks();
    });
  });

  test('przejście oszczędny -> demo: mesh otwiera się natychmiast i zostaje otwarty', () {
    fakeAsync((fa) {
      final s = SyncScheduler(mode: SyncMode.saver, onServerTick: () async {});
      s.start();
      fa.elapse(const Duration(seconds: 30));
      expect(s.meshOpen, isFalse);
      s.setMode(SyncMode.demo);
      fa.flushMicrotasks();
      expect(s.meshOpen, isTrue);
      fa.elapse(const Duration(minutes: 10));
      expect(s.meshOpen, isTrue);
      s.stop();
      fa.flushMicrotasks();
    });
  });

  test('ponowny start po stop: harmonogram działa od nowa (okno i serwer od razu)', () {
    fakeAsync((fa) {
      var calls = 0;
      final t = _T();
      final s = SyncScheduler(mode: SyncMode.normal, transports: [t], onServerTick: () async => calls++);
      s.start();
      fa.elapse(const Duration(seconds: 20));
      s.stop();
      fa.flushMicrotasks();
      final before = calls;
      s.start();
      fa.flushMicrotasks();
      expect(s.meshOpen, isTrue);
      expect(calls, before + 1);
      expect(t.starts, 2);
      s.stop();
      fa.flushMicrotasks();
    });
  });
}
