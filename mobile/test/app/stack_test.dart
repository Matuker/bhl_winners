// M10: stos produkcyjny na dysku (SQLite + plik ustawień): restart odtwarza klucz, dziennik i zaufanie;
// pozycja z symulacji jazdy i sygnał pozycji kierowcy.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/app/app_stack.dart';
import 'package:sztafeta/app/position.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/core/store.dart' as st;
import 'package:sztafeta/core/trust.dart';
import 'package:sztafeta/gen/sztafeta.pb.dart' as pb;

import 'support.dart';

void main() {
  late Real real;
  setUp(() async {
    real = await Real.create();
    await real.hqNode();
  });

  test('restart: ten sam klucz, dziennik i zaufanie (rola kierowcy wraca z dziennika)', () async {
    final dir = Directory.systemTemp.createTempSync('sztafeta_stack_');
    addTearDown(() => dir.deleteSync(recursive: true));

    final s1 = await AppStack.open(dir: dir, startEngine: false, repositoryTick: null);
    await s1.identity.activateDemo(s1.identity.demoIdentities.firstWhere((d) => d.role == Role.driver && d.subjectId == 1));
    for (final g in real.grantEvents) {
      await s1.node.ingest(g, st.Via.server, Origin.mesh, t0);
    }
    expect(s1.identity.current.role, Role.driver);
    await s1.node.emit(s1.identity.keypair, (b) => b.chat = pb.ChatMessage(text: 'przed restartem'), DateTime.now().millisecondsSinceEpoch);
    final author = s1.identity.keypair.authorId;
    final pub = s1.identity.keypair.publicKey;
    final dev = s1.node.device;
    await s1.dispose();

    final s2 = await AppStack.open(dir: dir, startEngine: false, repositoryTick: null);
    addTearDown(s2.dispose);
    expect(s2.identity.keypair.publicKey, pub);
    expect(s2.node.device, dev, reason: 'identyfikator urządzenia jest trwały');
    expect(s2.identity.current.role, Role.driver, reason: 'rola z nadania w dzienniku');
    expect(s2.node.store.have().contains(author, 1), isTrue);
    // zaufanie odtworzone z dziennika: kierowca może znów pisać
    final again = await s2.node.emit(s2.identity.keypair, (b) => b.chat = pb.ChatMessage(text: 'po restarcie'), DateTime.now().millisecondsSinceEpoch);
    expect(again.seq, 2);
    expect(s2.repository, isNotNull);
  });

  test('adres serwera i tryb przeżywają restart', () async {
    final dir = Directory.systemTemp.createTempSync('sztafeta_stack_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final s1 = await AppStack.open(dir: dir, startEngine: false, repositoryTick: null);
    await s1.repository.setServerAddress('10.0.2.2:8080');
    await s1.repository.setSyncMode(SyncMode.saver);
    await s1.dispose();
    final s2 = await AppStack.open(dir: dir, startEngine: false, repositoryTick: null);
    addTearDown(s2.dispose);
    final status = await s2.repository.syncStatus.first;
    expect(status.serverAddress, 'http://10.0.2.2:8080');
    expect(status.mode, SyncMode.saver);
  });

  test('symulacja jazdy: pozycja posuwa się po trasie ×20 i zatrzymuje na jej końcu', () {
    const line = [GeoPoint(52.2300, 21.0000), GeoPoint(52.2300, 21.0100), GeoPoint(52.2400, 21.0100)];
    final hub = PositionHub(start: line.first);
    hub.attachRoute(Stream.value(const RouteVM(line: line, seconds: 600, meters: 2000)));
    addTearDown(hub.dispose);
    expect(hub.current, isNull);
    final seen = <GeoPoint?>[];
    hub.changes.listen(seen.add);
    hub.setSimulation(true);
    expect(hub.current, line.first);
    hub.step(const Duration(seconds: 1)); // trasa jeszcze nie dotarła (strumień asynchroniczny)
    return Future<void>.delayed(Duration.zero, () {
      hub.step(const Duration(seconds: 1));
      final p1 = hub.current!;
      // 30 km/h × 20 = ok. 167 m na sekundę, wzdłuż równoleżnika
      expect(p1.lat, closeTo(52.2300, 1e-9));
      expect(p1.lon, greaterThan(21.0000));
      expect((p1.lon - 21.0000) * 111320 * 0.6115, closeTo(166.7, 8));
      for (var i = 0; i < 40; i++) {
        hub.step(const Duration(seconds: 1));
      }
      expect(hub.current!.lat, closeTo(52.2400, 1e-6));
      expect(hub.current!.lon, closeTo(21.0100, 1e-6));
      hub.setSimulation(false);
      expect(hub.current, isNull, reason: 'bez GPS po wyłączeniu symulacji nie ma pozycji');
    });
  });

  test('GPS: pozycja ze strumienia; symulacja ją przesłania', () async {
    final hub = PositionHub();
    addTearDown(hub.dispose);
    final gps = Stream<GeoPoint>.fromIterable(const [GeoPoint(52.1, 21.0)]);
    hub.useGps(gps);
    await Future<void>.delayed(Duration.zero);
    expect(hub.current!.lat, 52.1);
    hub.setSimulation(true);
    expect(hub.current!.lat, 52.1, reason: 'symulacja startuje z pozycji GPS');
  });

  test('kierowca z pozycją nadaje PositionBeacon, mieszkaniec nie', () async {
    final s = await AppStack.open(startEngine: false, repositoryTick: null);
    addTearDown(s.dispose);
    await s.sync.setDriveSimulation(true); // pozycja startowa
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(s.node.store.have().isEmpty, isTrue, reason: 'mieszkaniec nie nadaje');

    await s.identity.activateDemo(s.identity.demoIdentities.firstWhere((d) => d.role == Role.driver && d.subjectId == 1));
    for (final g in real.grantEvents) {
      await s.node.ingest(g, st.Via.server, Origin.mesh, t0);
    }
    expect(s.identity.current.role, Role.driver);
    await s.sync.setDriveSimulation(false);
    await s.sync.setDriveSimulation(true);
    s.position.step(const Duration(seconds: 1));
    await waitFor(() => s.node.store.have().rangesOf(s.identity.keypair.authorId) != null, what: 'beacon w dzienniku');
    var beacons = 0;
    s.node.store.replay((e) {
      if (e.kind == 25) beacons++;
    });
    expect(beacons, 1);
  });
}
