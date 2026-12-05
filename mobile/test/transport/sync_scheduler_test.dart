
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/contracts/peer_link.dart';
import 'package:sztafeta/transport/scheduler/sync_scheduler.dart';

class _T implements MeshTransport {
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
  Future<void> start() async => starts++;
  @override
  Future<void> stop() async => stops++;
}

class _Rig {
  _Rig(this.fa, SyncMode mode, {this.tickTime = Duration.zero}) {
    final clock = fa.getClock(DateTime(2026, 1, 1));
    s = SyncScheduler(
      mode: mode,
      transports: [t],
      now: () => clock.now(),
      onMeshWindow: windows.add,
      onServerTick: () async {
        ticks++;
        if (tickTime > Duration.zero) await Future<void>.delayed(tickTime);
      },
    );
  }
  final FakeAsync fa;
  final Duration tickTime;
  final t = _T();
  final windows = <bool>[];
  int ticks = 0;
  late final SyncScheduler s;
  void tick(Duration d) => fa.elapse(d);
}

void _run(String name, SyncMode mode, void Function(_Rig r) body, {Duration tickTime = Duration.zero}) {
  test(name, () {
    fakeAsync((fa) {
      final r = _Rig(fa, mode, tickTime: tickTime);
      body(r);
      r.s.stop();
      fa.flushMicrotasks();
    });
  });
}

void main() {
  _run('demo: mesh ciągle otwarty, serwer co 3 s', SyncMode.demo, (r) {
    r.s.start();
    r.tick(const Duration(seconds: 1));
    expect(r.s.meshOpen, isTrue);
    expect(r.ticks, 1); // pierwszy kontakt od razu
    r.tick(const Duration(seconds: 9));
    expect(r.ticks, 4); // 0, 3, 6, 9
    expect(r.s.meshOpen, isTrue);
    expect(r.windows, [true]);
    expect(r.t.starts, 1);
    expect(r.t.stops, 0);
  });

  _run('normalny: okno 15 s co 60 s, serwer co 30 s', SyncMode.normal, (r) {
    r.s.start();
    r.tick(const Duration(seconds: 1));
    expect(r.s.meshOpen, isTrue);
    r.tick(const Duration(seconds: 14)); // t=15
    expect(r.s.meshOpen, isFalse);
    r.tick(const Duration(seconds: 44)); // t=59
    expect(r.s.meshOpen, isFalse);
    r.tick(const Duration(seconds: 2)); // t=61
    expect(r.s.meshOpen, isTrue);
    r.tick(const Duration(seconds: 14)); // t=75
    expect(r.s.meshOpen, isFalse);
    expect(r.windows, [true, false, true, false]);
    expect(r.t.starts, 2);
    expect(r.t.stops, 2);
    expect(r.ticks, 3); // t=0, 30, 60
  });

  _run('oszczędny: okno 10 s co 5 min, serwer co 2 min', SyncMode.saver, (r) {
    r.s.start();
    r.tick(const Duration(seconds: 9));
    expect(r.s.meshOpen, isTrue);
    r.tick(const Duration(seconds: 2));
    expect(r.s.meshOpen, isFalse);
    r.tick(const Duration(seconds: 288)); // t=299
    expect(r.s.meshOpen, isFalse);
    r.tick(const Duration(seconds: 2)); // t=301
    expect(r.s.meshOpen, isTrue);
    expect(r.ticks, 3); // 0, 120, 240
    expect(r.s.state.nextServerAt, isNotNull);
  });

  _run('kick klasy 0 w trybie oszczędnym otwiera okno i kontaktuje serwer natychmiast', SyncMode.saver, (r) {
    r.s.start();
    r.tick(const Duration(seconds: 30));
    expect(r.s.meshOpen, isFalse);
    final before = r.ticks;
    r.s.kick(priorityClass: 0);
    r.fa.flushMicrotasks();
    expect(r.s.meshOpen, isTrue);
    expect(r.ticks, before + 1);
    r.tick(const Duration(seconds: 11));
    expect(r.s.meshOpen, isFalse); // okno z kick-a trwa 10 s
  });

  _run('kick klasy 1 działa, klasy 2 i 3 nie', SyncMode.saver, (r) {
    r.s.start();
    r.tick(const Duration(seconds: 30));
    final before = r.ticks;
    r.s.kick(priorityClass: 3);
    r.s.kick(priorityClass: 2);
    r.fa.flushMicrotasks();
    expect(r.s.meshOpen, isFalse);
    expect(r.ticks, before);
    r.s.kick(priorityClass: 1);
    r.fa.flushMicrotasks();
    expect(r.s.meshOpen, isTrue);
    expect(r.ticks, before + 1);
  });

  _run('onServerTick nie nakłada się; kick w trakcie zleca jeden powtórny', SyncMode.demo, (r) {
    r.s.start();
    r.tick(const Duration(milliseconds: 100));
    expect(r.ticks, 1);
    // tick trwa 5 s; okresowe wywołania co 3 s nie startują równolegle
    r.tick(const Duration(seconds: 3));
    expect(r.ticks, 1);
    r.s.kick(priorityClass: 0);
    r.tick(const Duration(seconds: 3)); // koniec pierwszego (5 s) -> powtórny od kick
    expect(r.ticks, 2);
  }, tickTime: const Duration(seconds: 5));

  _run('setMode przełącza profil natychmiast', SyncMode.demo, (r) {
    r.s.start();
    r.tick(const Duration(seconds: 1));
    r.s.setMode(SyncMode.saver);
    r.tick(const Duration(seconds: 11));
    expect(r.s.meshOpen, isFalse);
    expect(r.s.mode, SyncMode.saver);
  });

  _run('strumień stanu zgłasza tryb, okno i następny kontakt', SyncMode.normal, (r) {
    final states = <SchedulerState>[];
    r.s.stateStream.listen(states.add);
    r.s.start();
    r.fa.flushMicrotasks();
    final last = states.last;
    expect(last.mode, SyncMode.normal);
    expect(last.meshOpen, isTrue);
    expect(last.nextServerAt, DateTime(2026, 1, 1, 0, 0, 30));
    expect(last.nextMeshWindowAt, DateTime(2026, 1, 1, 0, 1, 0));
  });

  _run('stop zamyka okno i zatrzymuje transporty', SyncMode.demo, (r) {
    r.s.start();
    r.tick(const Duration(seconds: 1));
    r.s.stop();
    r.fa.flushMicrotasks();
    expect(r.t.stops, 1);
    final n = r.ticks;
    r.tick(const Duration(minutes: 1));
    expect(r.ticks, n);
  });
}

