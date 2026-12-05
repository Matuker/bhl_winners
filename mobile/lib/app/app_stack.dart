// Start aplikacji: składa węzeł (z trwałym magazynem SQLite), tożsamość, silnik synchronizacji,
// źródło pozycji i `LiveRepository`. Katalog `null` = wszystko w pamięci (testy).

import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../contracts/models.dart';
import '../contracts/peer_link.dart';
import '../core/crypto.dart';
import '../core/keys.dart';
import '../core/store.dart';
import '../domain/domain.dart';
import '../domain/reroute.dart';
import '../gen/sztafeta.pbenum.dart' as pbe;
import '../routing/road_graph.dart' show RoadGraph;
import 'beacon_emitter.dart';
import 'demo_scenario.dart';
import 'device_identity.dart';
import 'position.dart';
import 'settings_store.dart';
import 'sync_engine.dart';

/// Transporty dla danego urządzenia (`device` = 8 B, `label` = nazwa w `Hello`).
typedef TransportsFor = List<MeshTransport> Function(Uint8List device, String label);

class AppStack {
  AppStack._({
    required this.store,
    required this.node,
    required this.identity,
    required this.sync,
    required this.position,
    required this.repository,
    required this.graph,
    required this.reroute,
    required this.settings,
    required BeaconEmitter beacons,
  }) : _beacons = beacons;

  final EventStore store;
  final ObservableNode node;
  final DeviceIdentityService identity;
  final SyncEngine sync;
  final PositionHub position;
  final LiveRepository repository;

  /// Graf drogowy (podkład map ekranów); `null` = brak grafu.
  final RoadGraph? graph;

  /// Objazdy liczone lokalnie (M11); `null` bez grafu.
  final RerouteEngine? reroute;
  final KeyValueStore settings;

  /// Opis uszkodzonego pliku ustawień przy starcie (`null` = bez problemu); do pokazania w UI.
  String? get settingsProblem => settings is FileKeyValueStore ? (settings as FileKeyValueStore).loadProblem : null;
  final BeaconEmitter _beacons;
  bool _closed = false;

  /// Otwiera magazyn i ustawienia w [dir] (`null` = pamięć), odtwarza zaufanie z dziennika
  /// i (gdy [startEngine]) uruchamia silnik synchronizacji.
  static Future<AppStack> open({
    Directory? dir,
    String demoPhrase = kDemoPhrase,
    RoadGraph? graph,
    TransportsFor? transports,
    String serverUrl = '',
    http.Client? httpClient,
    SyncMode mode = SyncMode.demo,
    int Function()? nowMs,
    bool startEngine = true,
    Stream<GeoPoint> Function()? gps,
    Duration? repositoryTick = const Duration(seconds: 30),
  }) async {
    final KeyValueStore kv;
    final EventStore store;
    if (dir == null) {
      kv = MemoryKeyValueStore();
      store = EventStore.openInMemory();
    } else {
      await dir.create(recursive: true);
      kv = FileKeyValueStore('${dir.path}${Platform.pathSeparator}settings.json');
      store = EventStore.open('${dir.path}${Platform.pathSeparator}sztafeta.db');
    }

    // Identyfikator urządzenia (8 B) jest stały; nie zmienia go nawet reset klucza.
    var devHex = kv.get('device.id');
    if (devHex == null || devHex.length != 16) {
      final r = Random.secure();
      devHex = hexOf(List<int>.generate(8, (_) => r.nextInt(256)));
      kv.set('device.id', devHex);
    }
    final device = hexToBytes(devHex);
    final label = 'Telefon ${devHex.substring(0, 4).toUpperCase()}';

    final hqKey = await Keypair.fromSeed(await demoSeed(demoPhrase, pbe.Role.HQ, 0));
    final verifier = ResettableVerifier(hqKey.publicKey);
    final node = ObservableNode(verifier: verifier, store: store, device: device, label: label);
    // Zaufanie żyje w pamięci: po restarcie odtwarzamy je z nadań i unieważnień w dzienniku.
    store.replay((e) {
      if (e.kind == 10 || e.kind == 11) verifier.apply(e.verified);
    });

    final position = PositionHub();
    SyncEngine? engineRef;
    final identity = await DeviceIdentityService.open(
      node: node,
      kv: kv,
      demoPhrase: demoPhrase,
      verifier: verifier,
      enroll: (pub, lbl) => engineRef!.enroll(pub, lbl),
      onReset: () => engineRef?.forgetAcks(),
      nowMs: nowMs,
    );
    final engine = SyncEngine(
      node: node,
      keys: identity,
      transports: transports?.call(device, label) ?? const [],
      serverUrl: serverUrl,
      httpClient: httpClient,
      settings: kv,
      mode: mode,
      nowMs: nowMs,
      demoPhrase: demoPhrase,
      onDriveSimulation: position.setSimulation,
    );
    engineRef = engine;

    final repo = LiveRepository(
      node: node,
      keys: identity,
      sync: engine,
      position: position,
      graph: graph,
      deviceCodeSource: () => identity.deviceCode,
      vehicleCarrier: kVehicleCarrier,
      nowMs: nowMs,
      tick: repositoryTick,
    );
    position.attachRoute(repo.currentRoute);
    final reroute = graph == null ? null : RerouteEngine.forRepository(repo, graph, position);
    repo.reroute = reroute;
    if (gps != null) position.useGps(gps());
    final beacons = BeaconEmitter(
      node: node,
      keys: identity,
      identity: identity,
      position: position,
      mode: () => engine.mode,
      nowMs: nowMs,
    );

    final stack = AppStack._(
      store: store,
      node: node,
      identity: identity,
      sync: engine,
      position: position,
      repository: repo,
      graph: graph,
      reroute: reroute,
      settings: kv,
      beacons: beacons,
    );
    if (startEngine) await engine.start();
    return stack;
  }

  /// Zatrzymuje silnik i zamyka magazyn. Idempotentne.
  Future<void> dispose() async {
    if (_closed) return;
    _closed = true;
    await _beacons.dispose();
    await sync.dispose();
    await reroute?.dispose();
    await repository.dispose();
    await position.dispose();
    await identity.dispose();
    store.close();
  }
}
