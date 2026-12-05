// M10 ze specyfikacji (recenzent): start aplikacji (MockRepository → LiveRepository), restart ze stanem
// z magazynu, offline, sygnał pozycji kierowcy w trybach energii i ekran aktywacji bez serwera.
// Źródła: docs/spec/07 §4, §6, §7, §8; docs/spec/10 „M10”.
import 'dart:async';
import 'dart:io';

import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sztafeta/app/app_stack.dart';
import 'package:sztafeta/app/beacon_emitter.dart';
import 'package:sztafeta/app/boot.dart';
import 'package:sztafeta/app/device_identity.dart';
import 'package:sztafeta/app/providers.dart';
import 'package:sztafeta/app/settings_store.dart';
import 'package:sztafeta/contracts/identity_service.dart';
import 'package:sztafeta/contracts/models.dart' hide Via;
import 'package:sztafeta/core/node.dart' show Node;
import 'package:sztafeta/core/store.dart' as st;
import 'package:sztafeta/core/trust.dart' show Origin;
import 'package:sztafeta/domain/domain.dart';
import 'package:sztafeta/features/activation/activation_screen.dart';
import 'package:sztafeta/ui/big_action_button.dart';
import 'package:sztafeta/gen/sztafeta.pb.dart' as pb;
import 'package:sztafeta/mock/mock_repository.dart';

import '../test_fonts.dart';
import 'm10_spec_support.dart';

/// Usługa tożsamości, której prośba o rolę kończy się błędem sieci (brak serwera).
class _OfflineIdentity implements IdentityService {
  @override
  Stream<Identity> get identity => Stream.value(Identity.resident);
  @override
  String get deviceCode => 'AAAA-BBBB';
  @override
  Future<String> requestEnrollment(String label) async => throw StateError('Brak połączenia z serwerem');
  @override
  List<DemoIdentity> get demoIdentities => const [];
  @override
  Future<void> activateDemo(DemoIdentity who) async {}
  @override
  Future<void> resetDevice() async {}
}

class _Pos implements PositionSource {
  GeoPoint? _p;
  final StreamController<GeoPoint?> _c = StreamController<GeoPoint?>.broadcast(sync: true);
  @override
  GeoPoint? get current => _p;
  @override
  Stream<GeoPoint?> get changes => _c.stream;
  void moveTo(GeoPoint p) {
    _p = p;
    _c.add(p);
  }
}

void main() {
  late Real real;
  late Node hqn;

  setUpAll(loadInterForTests);

  setUp(() async {
    real = await Real.create();
    hqn = await real.hqNode();
  });

  group('start: MockRepository → LiveRepository', () {
    test('bez MOCK start daje stos produkcyjny z prawdziwą tożsamością, mieszkaniec bez nadanej roli', () async {
      final boot = await bootApp(
          inMemory: true, loadGraph: false, useGps: false, repositoryTick: null, transports: (d, l) => const []);
      addTearDown(boot.dispose);
      final c = ProviderContainer(overrides: boot.overrides);
      addTearDown(c.dispose);
      expect(c.read(appRepositoryProvider), isA<LiveRepository>());
      expect(c.read(identityServiceProvider), isA<DeviceIdentityService>());
      expect(c.read(identityServiceProvider), isNot(isA<MockIdentityService>()));
      final id = await c.read(identityServiceProvider).identity.first;
      expect(id.role, Role.resident);
      expect(id.deviceCode, matches(RegExp(r'^[0-9A-F]{4}-[0-9A-F]{4}$')));
    });

    test('MOCK=true: MockRepository, brak stosu, dispose bezpieczny; bez roli startowej mieszkaniec', () async {
      final boot = await bootApp(mock: true);
      final c = ProviderContainer(overrides: boot.overrides);
      addTearDown(c.dispose);
      expect(c.read(appRepositoryProvider), isA<MockRepository>());
      expect(c.read(appStackProvider), isNull);
      expect((await c.read(identityServiceProvider).identity.first).role, Role.resident);
      await boot.dispose();
      await boot.dispose();
    });

    test('start offline (bez serwera, bez transportów, silnik uruchomiony): bez wyjątków i bez zawieszenia', () async {
      final boot = await bootApp(
          inMemory: true, loadGraph: false, useGps: false, repositoryTick: null, transports: (d, l) => const []);
      final stack = boot.stack!;
      final status = await stack.repository.syncStatus.first;
      expect(status.lastServerContact, isNull);
      expect(status.peersInRange, 0);
      expect(status.serverAddress, isEmpty);
      await boot.dispose();
    });

    testWidgets('ekran aktywacji: prośba o rolę bez serwera nie kończy się nieobsłużonym wyjątkiem', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [identityServiceProvider.overrideWithValue(_OfflineIdentity())],
        child: const MaterialApp(home: ActivationScreen()),
      ));
      await tester.pump();
      await tester.tap(find.text('Poproś o rolę'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull, reason: 'ActivationScreen powinien złapać błąd i pokazać komunikat');
      expect(find.text('Czeka na sztab'), findsNothing, reason: 'nieudana prośba nie jest „wysłana”');
      // przycisk nie zostaje zablokowany po błędzie
      // przycisk ekranu to BigActionButton z lib/ui (Material + InkWell), nie ElevatedButton
      expect(tester.widget<BigActionButton>(find.byType(BigActionButton).first).onPressed, isNotNull);
    });
  });

  group('restart: stan z magazynu', () {
    test('zdarzenie zapisane offline wychodzi na serwer po restarcie i dostaje potwierdzenie; nic się nie gubi', () async {
      final dir = Directory.systemTemp.createTempSync('sztafeta_restart_');
      addTearDown(() => dir.deleteSync(recursive: true));
      int now() => t0;

      // 1. Offline: aktywacja, nadania, trzy zdarzenia lokalne.
      final s1 = await AppStack.open(dir: dir, startEngine: false, repositoryTick: null, nowMs: now);
      await s1.identity.activateDemo(s1.identity.demoIdentities.firstWhere((x) => x.role == Role.facility && x.subjectId == 1));
      for (final g in real.grantEvents) {
        await s1.node.ingest(g, st.Via.server, Origin.mesh, t0);
      }
      final need = await s1.node.emit(s1.identity.keypair,
          (b) => b.need = pb.NeedReported(siteId: 1, product: pb.Product.WATER, qty: 5, lastsMin: 30), t0);
      final chat = await s1.node.emit(s1.identity.keypair, (b) => b.chat = pb.ChatMessage(text: 'offline'), t0);
      await s1.dispose();

      // 2. Restart z dostępnym serwerem.
      final server = RecordingServer(hqn);
      final s2 = await AppStack.open(
        dir: dir,
        repositoryTick: null,
        nowMs: now,
        serverUrl: 'http://serwer.test',
        httpClient: server.client,
      );
      addTearDown(s2.dispose);
      await waitFor(
        () => server.node.store.have().contains(need.author, need.seq) && server.node.store.have().contains(chat.author, chat.seq),
        what: 'zdarzenia z dziennika na serwerze po restarcie',
      );
      await waitFor(() => s2.sync.serverAckAt(need.author, need.seq) != null, what: 'potwierdzenie serwera po restarcie');

      // 3. Kolejny restart: serwer już to ma, a potwierdzenie wraca po pierwszym kontakcie.
      await s2.dispose();
      final s3 = await AppStack.open(
        dir: dir,
        repositoryTick: null,
        nowMs: now,
        serverUrl: 'http://serwer.test',
        httpClient: server.client,
      );
      addTearDown(s3.dispose);
      await waitFor(() => s3.sync.serverAckAt(need.author, need.seq) != null, what: 'potwierdzenie po drugim restarcie');
      expect(s3.node.store.have().contains(need.author, need.seq), isTrue);
    });

    test('uszkodzony plik ustawień nie kasuje po cichu tożsamości urządzenia, gdy dziennik ją zna', () async {
      final dir = Directory.systemTemp.createTempSync('sztafeta_corrupt_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final s1 = await AppStack.open(dir: dir, startEngine: false, repositoryTick: null, nowMs: () => t0);
      await s1.identity.activateDemo(s1.identity.demoIdentities.firstWhere((x) => x.role == Role.driver && x.subjectId == 1));
      final pub = s1.identity.keypair.publicKey;
      await s1.dispose();
      File('${dir.path}${Platform.pathSeparator}settings.json').writeAsStringSync('{"key.seed": "ab'); // ucięty zapis
      final s2 = await AppStack.open(dir: dir, startEngine: false, repositoryTick: null, nowMs: () => t0);
      addTearDown(s2.dispose);
      expect(s2.identity.keypair.publicKey, pub, reason: 'klucz należy odtworzyć albo zgłosić błąd, nie tworzyć cicho nowego');
    });

    test('dispose stosu w trakcie żądania do serwera nie zostawia nieobsłużonych wyjątków', () async {
      final gate = Completer<void>();
      final server = RecordingServer(hqn);
      final client = MockClient((req) async {
        await gate.future;
        return server.client.send(http.Request(req.method, req.url)..bodyBytes = req.bodyBytes).then(http.Response.fromStream);
      });
      final s = await AppStack.open(
          repositoryTick: null, nowMs: () => t0, serverUrl: 'http://serwer.test', httpClient: client);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await s.dispose(); // zamyka magazyn, a żądanie jeszcze wisi
      gate.complete();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
  });

  group('sygnał pozycji kierowcy (tryby energii)', () {
    Future<({DeviceIdentityService svc, ObservableNode node, int Function() beacons})> driverSetup(Role role, int subject) async {
      final verifier = ResettableVerifier(real.hq.publicKey);
      final node = observableNodeWith(verifier);
      final svc = await DeviceIdentityService.open(node: node, kv: MemoryKeyValueStore(), verifier: verifier, nowMs: () => t0);
      await svc.activateDemo(svc.demoIdentities.firstWhere((x) => x.role == role && x.subjectId == subject));
      for (final g in real.grantEvents) {
        await node.ingest(g, st.Via.server, Origin.mesh, t0);
      }
      addTearDown(svc.dispose);
      int beacons() {
        var n = 0;
        node.store.replay((e) {
          if (e.kind == 25) n++;
        });
        return n;
      }

      return (svc: svc, node: node, beacons: beacons);
    }

    // 0,001° szerokości ≈ 111 m.
    GeoPoint north(double meters) => GeoPoint(52.2300 + meters / 111320.0, 21.0);

    test('tryb normalny: ruch o 30 m po 30 s wystarcza, ruch o 10 m nie', () async {
      final d = await driverSetup(Role.driver, 1);
      final pos = _Pos();
      var now = t0;
      final em = BeaconEmitter(
          node: d.node, keys: d.svc, identity: d.svc, position: pos, mode: () => SyncMode.normal, nowMs: () => now);
      addTearDown(em.dispose);
      pos.moveTo(north(0));
      await waitFor(() => d.beacons() == 1, what: 'pierwszy sygnał');
      now += 60000;
      pos.moveTo(north(10));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(d.beacons(), 1, reason: 'filtr 25 m w trybie normalnym');
      pos.moveTo(north(30));
      await waitFor(() => d.beacons() == 2, what: 'drugi sygnał po ruchu 30 m');
    });

    test('tryb oszczędny: filtr 100 m — ruch o 50 m po 3 minutach nie wysyła sygnału, 150 m tak', () async {
      final d = await driverSetup(Role.driver, 1);
      final pos = _Pos();
      var now = t0;
      final em = BeaconEmitter(
          node: d.node, keys: d.svc, identity: d.svc, position: pos, mode: () => SyncMode.saver, nowMs: () => now);
      addTearDown(em.dispose);
      pos.moveTo(north(0));
      await waitFor(() => d.beacons() == 1, what: 'pierwszy sygnał');
      now += 3 * 60000;
      pos.moveTo(north(50));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(d.beacons(), 1, reason: 'spec 07 §4: oszczędny = filtr 100 m');
      pos.moveTo(north(150));
      await waitFor(() => d.beacons() == 2, what: 'sygnał po ruchu 150 m');
    });

    test('tylko kierowca nadaje sygnał pozycji; placówka i mieszkaniec nie', () async {
      final f = await driverSetup(Role.facility, 1);
      final posF = _Pos();
      final emF = BeaconEmitter(
          node: f.node, keys: f.svc, identity: f.svc, position: posF, mode: () => SyncMode.demo, nowMs: () => t0);
      addTearDown(emF.dispose);
      posF.moveTo(north(0));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(f.beacons(), 0);
    });

    test('po KeyRevoked kierowca przestaje nadawać sygnał pozycji', () async {
      final d = await driverSetup(Role.driver, 1);
      final pos = _Pos();
      var now = t0;
      final em = BeaconEmitter(
          node: d.node, keys: d.svc, identity: d.svc, position: pos, mode: () => SyncMode.demo, nowMs: () => now);
      addTearDown(em.dispose);
      pos.moveTo(north(0));
      await waitFor(() => d.beacons() == 1, what: 'sygnał przed unieważnieniem');
      final rev = await hqn.emit(
        real.hq,
        (b) => b.keyRevoked = pb.KeyRevoked(author: real.driver.authorId, lastValidSeq: Int64(1)),
        t0 + 1000,
      );
      await d.node.ingest(rev.raw, st.Via.server, Origin.mesh, t0 + 1000);
      expect(d.svc.current.role, Role.resident);
      now += 600000;
      pos.moveTo(north(500));
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(d.beacons(), 1);
    });
  });
}
