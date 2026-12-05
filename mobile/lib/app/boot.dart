// Start aplikacji: wybiera między stosem produkcyjnym (węzeł + SQLite + silnik synchronizacji)
// a danymi wzorcowymi (`--dart-define=MOCK=true`) i zwraca nadpisania providerów dla `ProviderScope`.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../contracts/models.dart';
import '../contracts/peer_link.dart';
import '../core/crypto.dart' show hexOf;
import '../mock/mock_repository.dart';
import '../routing/road_graph.dart' show RoadGraph;
import '../transport/lan/lan_transport.dart';
import '../transport/nearby/nearby_transport.dart';
import 'app_stack.dart';
import 'gps_source.dart';
import 'providers.dart';

/// `--dart-define=MOCK=true`: dane wzorcowe zamiast węzła i synchronizacji.
const bool kMock = bool.fromEnvironment('MOCK');

/// `--dart-define=SERVER_URL=http://192.168.0.10:8080`: adres serwera przy pierwszym uruchomieniu
/// (potem obowiązuje zapamiętany z ekranu łączności).
const String kServerUrl = String.fromEnvironment('SERVER_URL');

/// Wynik startu: nadpisania providerów i stos do zamknięcia (`null` w trybie wzorcowym).
class AppBoot {
  const AppBoot(this.overrides, this.stack);
  final List<Override> overrides;
  final AppStack? stack;

  Future<void> dispose() async => stack?.dispose();
}

/// Mieszkaniec to ustawienie domyślne; [mockRole] ma znaczenie tylko w trybie wzorcowym.
///
/// [dir] `null` i [inMemory] `false`: katalog danych aplikacji (path_provider). [inMemory] = wszystko
/// w pamięci (testy). [transports] domyślnie: Nearby + LAN na Androidzie, LAN na pozostałych.
Future<AppBoot> bootApp({
  bool mock = kMock,
  Role? mockRole,
  bool inMemory = false,
  Directory? dir,
  TransportsFor? transports,
  RoadGraph? graph,
  bool loadGraph = true,
  String serverUrl = kServerUrl,
  http.Client? httpClient,
  bool startEngine = true,
  bool useGps = true,
  int Function()? nowMs,
  Duration? repositoryTick = const Duration(seconds: 30),
}) async {
  if (mock) {
    final identity = MockIdentityService.forRole(mockRole ?? Role.resident);
    final mockGraph = graph ?? (loadGraph ? await _loadGraph() : null);
    return AppBoot([
      identityServiceProvider.overrideWithValue(identity),
      roadGraphProvider.overrideWithValue(mockGraph),
    ], null);
  }
  final Directory? data = inMemory ? null : (dir ?? Directory(p.join((await getApplicationSupportDirectory()).path, 'sztafeta')));
  final stack = await AppStack.open(
    dir: data,
    graph: graph ?? (loadGraph ? await _loadGraph() : null),
    transports: transports ?? defaultTransports,
    serverUrl: serverUrl,
    httpClient: httpClient,
    startEngine: startEngine,
    gps: useGps && !kIsWeb && Platform.isAndroid ? geolocatorPositions : null,
    nowMs: nowMs,
    repositoryTick: repositoryTick,
  );
  return AppBoot([
    appStackProvider.overrideWithValue(stack),
    roadGraphProvider.overrideWithValue(stack.graph),
    identityServiceProvider.overrideWithValue(stack.identity),
    appRepositoryProvider.overrideWithValue(stack.repository),
  ], stack);
}

Future<RoadGraph?> _loadGraph() async {
  try {
    return await RoadGraph.loadAsset();
  } catch (_) {
    return null; // bez grafu nie ma trasy ani przyciągania utrudnień, reszta działa
  }
}

/// Nearby (tylko Android) i LAN (wszędzie, gdzie jest `dart:io`).
List<MeshTransport> defaultTransports(Uint8List device, String label) => [
      if (!kIsWeb && Platform.isAndroid) NearbyTransport(),
      LanTransport(deviceId: hexOf(device), label: label),
    ];
