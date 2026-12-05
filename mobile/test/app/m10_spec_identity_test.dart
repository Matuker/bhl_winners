// M10 ze specyfikacji (recenzent): IdentityService — aktywacja demo, prośba o rolę (/v1/enroll),
// KeyGrant i KeyRevoked z meshu i z serwera, reset, restart. Źródła: docs/spec/07 §3, §6; docs/spec/05 §9.
import 'dart:io';

import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sztafeta/app/app_stack.dart';
import 'package:sztafeta/app/demo_scenario.dart';
import 'package:sztafeta/app/device_identity.dart';
import 'package:sztafeta/app/settings_store.dart';
import 'package:sztafeta/app/sync_engine.dart';
import 'package:sztafeta/contracts/models.dart' hide Via;
import 'package:sztafeta/core/crypto.dart';
import 'package:sztafeta/core/keys.dart';
import 'package:sztafeta/core/node.dart';
import 'package:sztafeta/domain/domain.dart' show ObservableNode;
import 'package:sztafeta/core/store.dart' as st;
import 'package:sztafeta/core/trust.dart' show Origin;
import 'package:sztafeta/gen/sztafeta.pb.dart' as pb;
import 'package:sztafeta/gen/sztafeta.pbenum.dart' as pbe;
import 'package:sztafeta/transport/loopback/loopback_transport.dart';

import 'm10_spec_support.dart';

pbe.Role _pbRole(Role r) => switch (r) {
      Role.driver => pbe.Role.DRIVER,
      Role.facility => pbe.Role.FACILITY,
      Role.warehouse => pbe.Role.WAREHOUSE,
      Role.resident => throw ArgumentError('mieszkaniec'),
    };

void main() {
  late Real real;
  late Node hqn;

  setUp(() async {
    real = await Real.create();
    hqn = await real.hqNode();
  });

  /// Telefon-mieszkaniec z usługą tożsamości i silnikiem na jednym węźle.
  Future<({ObservableNode node, DeviceIdentityService svc, SyncEngine engine, ResettableVerifier verifier})> device(
    int deviceByte, {
    List<LoopbackTransportRef> transports = const [],
    http.Client? client,
    KeyValueStore? kv,
  }) async {
    final verifier = ResettableVerifier(real.hq.publicKey);
    final node = observableNodeWith(verifier, deviceByte: deviceByte);
    final svc = await DeviceIdentityService.open(node: node, kv: kv ?? MemoryKeyValueStore(), verifier: verifier, nowMs: () => t0);
    final engine = SyncEngine(
      node: node,
      keys: svc,
      transports: [for (final t in transports) t.transport],
      serverUrl: client == null ? '' : 'http://serwer.test',
      httpClient: client,
      nowMs: () => t0,
      statusEvery: const Duration(milliseconds: 5),
    );
    addTearDown(() async {
      await engine.dispose();
      await svc.dispose();
    });
    return (node: node, svc: svc, engine: engine, verifier: verifier);
  }

  group('aktywacja demo', () {
    test('każda tożsamość ze scenariusza daje klucz wyprowadzony z frazy (rola, podmiot) i zmienia kod urządzenia', () async {
      final d = await device(1);
      final codes = <String>{d.svc.deviceCode};
      for (final who in d.svc.demoIdentities) {
        await d.svc.activateDemo(who);
        final expected = await Keypair.fromSeed(await demoSeed(kDemoPhrase, _pbRole(who.role), who.subjectId));
        expect(d.svc.keypair.publicKey, expected.publicKey, reason: '${who.role} ${who.subjectId}');
        expect(d.svc.deviceCode, deviceCodeOf(expected.publicKey));
        codes.add(d.svc.deviceCode);
      }
      expect(codes.length, d.svc.demoIdentities.length + 1, reason: 'kody są różne dla różnych tożsamości');
    });

    test('mieszkaniec to nie tożsamość demo: aktywacja rzuca ArgumentError, klucz bez zmian', () async {
      final d = await device(1);
      final before = d.svc.keypair.publicKey;
      await expectLater(
        d.svc.activateDemo(const DemoIdentity(role: Role.resident, subjectId: 0, name: 'x')),
        throwsArgumentError,
      );
      expect(d.svc.keypair.publicKey, before);
    });

    test('aktywacja demo zastępuje rejestrację: po wyborze tożsamości urządzenie ma jej rolę', () async {
      // Spec 07 §6: „Aktywacja demo … zastępuje rejestrację przy przygotowaniu telefonów do pokazu”.
      // Telefon odizolowany (bez serwera i sąsiadów) nie ma skąd wziąć KeyGrant, więc zostaje mieszkańcem.
      final d = await device(1);
      await d.svc.activateDemo(d.svc.demoIdentities.firstWhere((x) => x.role == Role.driver && x.subjectId == 1));
      expect(d.svc.current.role, Role.driver);
    });

    test('rola pojawia się po nadaniu z meshu: KeyGrant dociera sesją od sąsiada', () async {
      final net = LoopbackTransport.pair();
      final a = await phone(real, real.facility, 1, transport: net.transports[0]); // zna nadania
      final b = await device(2, transports: [LoopbackTransportRef(net.transports[1])]);
      addTearDown(a.engine.dispose);
      await b.svc.activateDemo(b.svc.demoIdentities.firstWhere((x) => x.role == Role.driver && x.subjectId == 1));
      final seen = <Identity>[];
      final sub = b.svc.identity.listen(seen.add);
      addTearDown(sub.cancel);
      await a.engine.start();
      await b.engine.start();
      await waitFor(() => b.svc.current.role == Role.driver, what: 'rola kierowcy po nadaniu z meshu');
      expect(seen.last.role, Role.driver);
      expect(seen.last.subjectId, 1);
      expect(seen.last.grantedBy, 'sztab');
    });

    test('rola pojawia się po nadaniu z serwera, a KeyRevoked z serwera ją odbiera', () async {
      final server = RecordingServer(hqn);
      final b = await device(2, client: server.client);
      await b.svc.activateDemo(b.svc.demoIdentities.firstWhere((x) => x.role == Role.facility && x.subjectId == 1));
      await b.engine.start();
      await waitFor(() => b.svc.current.role == Role.facility, what: 'rola placówki z serwera');
      final rev = await hqn.emit(
        real.hq,
        (x) => x.keyRevoked = pb.KeyRevoked(author: real.facility.authorId, lastValidSeq: Int64.ZERO),
        t0 + 1000,
      );
      expect(rev.seq, greaterThan(0));
      await b.engine.syncNow();
      await waitFor(() => b.svc.current.role == Role.resident, what: 'powrót do mieszkańca po KeyRevoked');
    });

    test('KeyRevoked z last_valid_seq > 0 też odbiera rolę (zdarzenia sprzed unieważnienia zostają w dzienniku)', () async {
      final d = await device(1);
      await d.svc.activateDemo(d.svc.demoIdentities.firstWhere((x) => x.role == Role.driver && x.subjectId == 1));
      for (final g in real.grantEvents) {
        await d.node.ingest(g, st.Via.server, Origin.mesh, t0);
      }
      expect(d.svc.current.role, Role.driver);
      final chat = await real.chat(d.node, real.driver, 'przed unieważnieniem');
      final rev = await hqn.emit(
        real.hq,
        (x) => x.keyRevoked = pb.KeyRevoked(author: real.driver.authorId, lastValidSeq: Int64(chat.seq)),
        t0 + 1000,
      );
      await d.node.ingest(rev.raw, st.Via.server, Origin.mesh, t0 + 1000);
      expect(d.svc.current.role, Role.resident);
      expect(d.node.store.have().contains(chat.author, chat.seq), isTrue);
    });

    test('nadanie dla cudzego klucza nie zmienia tożsamości tego urządzenia i nie emituje', () async {
      final d = await device(1);
      final seen = <Identity>[];
      final sub = d.svc.identity.listen(seen.add);
      addTearDown(sub.cancel);
      await Future<void>.delayed(Duration.zero);
      final n0 = seen.length;
      // klucz urządzenia jest losowy; nadania z Real dotyczą innych kluczy
      for (final g in real.grantEvents) {
        await d.node.ingest(g, st.Via.server, Origin.mesh, t0);
      }
      await Future<void>.delayed(Duration.zero);
      expect(d.svc.current.role, Role.resident);
      expect(seen.length, n0, reason: 'brak zmiany = brak emisji');
    });
  });

  group('prośba o rolę (POST /v1/enroll)', () {
    test('silnik wysyła klucz publiczny bieżącego klucza (hex) i etykietę na adres z ustawień', () async {
      final server = RecordingServer(hqn);
      final d = await device(1, client: server.client);
      await d.svc.activateDemo(d.svc.demoIdentities.firstWhere((x) => x.role == Role.warehouse));
      final code = await DeviceIdentityService.open(
        node: d.node,
        kv: MemoryKeyValueStore(),
        enroll: (pub, label) => d.engine.enroll(pub, label),
        nowMs: () => t0,
      ).then((s) async {
        final c = await s.requestEnrollment('Telefon sztabowy');
        await s.dispose();
        return (c, hexOf(s.keypair.publicKey));
      });
      expect(code.$1, '7F3A-91C2');
      expect(server.enrollments.single['label'], 'Telefon sztabowy');
      expect(server.enrollments.single['pubkey'], code.$2);
      expect(server.paths, contains('POST /v1/enroll'));
    });

    test('„odetnij serwer” blokuje także prośbę o rolę: żadne żądanie HTTP nie wychodzi', () async {
      final server = RecordingServer(hqn);
      final d = await device(1, client: server.client);
      await d.engine.setServerCut(true);
      final svc = await DeviceIdentityService.open(
        node: d.node,
        kv: MemoryKeyValueStore(),
        enroll: (pub, label) => d.engine.enroll(pub, label),
        nowMs: () => t0,
      );
      addTearDown(svc.dispose);
      await expectLater(svc.requestEnrollment('x'), throwsA(isA<Exception>()));
      expect(server.paths, isEmpty);
    });

    test('serwer niedostępny albo odpowiada błędem: wyjątek jest Exception (do obsłużenia w UI), kod nie zapisuje się', () async {
      for (final handler in <Future<http.Response> Function(http.Request)>[
        (r) async => throw http.ClientException('brak sieci'),
        (r) async => http.Response('awaria', 503),
        (r) async => http.Response('<html>portal</html>', 200),
        (r) async => http.Response('{}', 200),
      ]) {
        final d = await device(1, client: MockClient(handler));
        final svc = await DeviceIdentityService.open(
          node: d.node,
          kv: MemoryKeyValueStore(),
          enroll: (pub, label) => d.engine.enroll(pub, label),
          nowMs: () => t0,
        );
        await expectLater(svc.requestEnrollment('x'), throwsA(isA<Exception>()),
            reason: 'wyjątek niebędący Exception (np. TypeError) umyka obsłudze „on Exception”');
        expect(svc.requestedCode, isNull);
        await svc.dispose();
      }
    });

    test('kod z udanej prośby przeżywa restart aplikacji, a zmiana klucza (aktywacja demo) go kasuje', () async {
      final kv = MemoryKeyValueStore();
      final verifier = ResettableVerifier(real.hq.publicKey);
      final node = observableNodeWith(verifier);
      final s1 = await DeviceIdentityService.open(node: node, kv: kv, enroll: (p, l) async => 'ABCD-0001', nowMs: () => t0);
      expect(await s1.requestEnrollment('x'), 'ABCD-0001');
      await s1.dispose();
      final s2 = await DeviceIdentityService.open(node: node, kv: kv, nowMs: () => t0);
      expect(s2.requestedCode, 'ABCD-0001');
      await s2.activateDemo(s2.demoIdentities.first);
      expect(s2.requestedCode, isNull);
      await s2.dispose();
    });
  });

  group('reset urządzenia', () {
    test('po restarcie aplikacji obowiązuje nowy klucz z resetu i pusty dziennik', () async {
      final dir = Directory.systemTemp.createTempSync('sztafeta_reset_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final s1 = await AppStack.open(dir: dir, startEngine: false, repositoryTick: null);
      await s1.identity.activateDemo(s1.identity.demoIdentities.firstWhere((x) => x.role == Role.driver && x.subjectId == 1));
      for (final g in real.grantEvents) {
        await s1.node.ingest(g, st.Via.server, Origin.mesh, t0);
      }
      await real.chat(s1.node, real.driver, 'sprzed resetu');
      await s1.identity.resetDevice();
      final fresh = s1.identity.keypair.publicKey;
      final dev = s1.node.device;
      await s1.dispose();

      final s2 = await AppStack.open(dir: dir, startEngine: false, repositoryTick: null);
      addTearDown(s2.dispose);
      expect(s2.identity.keypair.publicKey, fresh);
      expect(s2.identity.current.role, Role.resident);
      expect(s2.node.store.have().isEmpty, isTrue);
      expect(s2.node.device, dev, reason: 'identyfikator urządzenia przeżywa reset klucza');
    });

    test('reset przy działającym silniku i serwerze: bez wyjątków, świat wraca z serwera, rola mieszkańca', () async {
      final server = RecordingServer(hqn);
      await real.announce(hqn, 'Komunikat');
      final s = await AppStack.open(
        startEngine: true,
        repositoryTick: null,
        serverUrl: 'http://serwer.test',
        httpClient: server.client,
      );
      addTearDown(s.dispose);
      await waitFor(() => !s.node.store.have().isEmpty, what: 'pierwsza synchronizacja');
      await s.identity.activateDemo(s.identity.demoIdentities.firstWhere((x) => x.role == Role.driver && x.subjectId == 1));
      await waitFor(() => s.identity.current.role == Role.driver, what: 'rola kierowcy z serwera');
      await s.identity.resetDevice();
      expect(s.identity.current.role, Role.resident);
      expect(s.node.store.have().isEmpty, isTrue);
      await s.sync.syncNow();
      await waitFor(() => !s.node.store.have().isEmpty, what: 'świat wraca z serwera po resecie');
      expect(s.identity.current.role, Role.resident, reason: 'nowy klucz nie ma nadania');
    });

    test('LiveRepository.identity pokazuje kod bieżącego klucza po aktywacji demo i po resecie', () async {
      final s = await AppStack.open(startEngine: false, repositoryTick: null);
      addTearDown(s.dispose);
      expect((await s.repository.identity.first).deviceCode, s.identity.deviceCode);
      await s.identity.activateDemo(s.identity.demoIdentities.firstWhere((x) => x.role == Role.driver && x.subjectId == 1));
      expect((await s.repository.identity.first).deviceCode, s.identity.deviceCode,
          reason: 'kod urządzenia w repozytorium nie może pozostać kodem sprzed zmiany klucza');
      await s.identity.resetDevice();
      expect((await s.repository.identity.first).deviceCode, s.identity.deviceCode);
    });
  });
}

/// Opakowanie, żeby test nie importował typów transportu bezpośrednio.
class LoopbackTransportRef {
  LoopbackTransportRef(this.transport);
  final LoopbackTransport transport;
}
