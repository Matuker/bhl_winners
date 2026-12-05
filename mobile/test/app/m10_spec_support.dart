// Pomoce testów M10 pisanych ze specyfikacji (recenzent): telefon z kilkoma transportami,
// serwer nagrywający żądania (w tym raporty przeskoków) i duże zdarzenia.
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sztafeta/app/settings_store.dart';
import 'package:sztafeta/app/sync_engine.dart';
import 'package:sztafeta/contracts/models.dart' show SyncMode;
import 'package:sztafeta/contracts/peer_link.dart';
import 'package:sztafeta/core/crypto.dart';
import 'package:sztafeta/core/node.dart';
import 'package:sztafeta/core/store.dart' show Via;
import 'package:sztafeta/core/trust.dart' show Origin;
import 'package:sztafeta/domain/domain.dart' show StaticDeviceKey;
import 'package:sztafeta/gen/sztafeta.pb.dart' as pb;

import 'support.dart';

export 'support.dart';

/// Telefon na dowolnej liczbie transportów.
Future<Phone> multiPhone(
  Real real,
  Keypair key,
  int deviceByte,
  List<MeshTransport> transports, {
  SyncMode mode = SyncMode.demo,
  String serverUrl = '',
  http.Client? client,
  KeyValueStore? settings,
}) async {
  final n = observableNode(real, deviceByte);
  for (final g in real.grantEvents) {
    await n.ingest(g, Via.nearby, Origin.mesh, t0);
  }
  final engine = SyncEngine(
    node: n,
    keys: StaticDeviceKey(key),
    transports: transports,
    serverUrl: serverUrl,
    httpClient: client,
    mode: mode,
    settings: settings,
    nowMs: () => t0,
    statusEvery: const Duration(milliseconds: 5),
  );
  return Phone(n, engine, key, null);
}

/// Serwer jak [FakeServer], który dodatkowo zapamiętuje każde żądanie `/v1/sync`.
class RecordingServer {
  RecordingServer(this.node);
  final Node node;
  final List<pb.SyncRequest> requests = [];
  final List<String> paths = [];
  final List<Map<String, dynamic>> enrollments = [];

  /// Raporty przeskoków ze wszystkich żądań, w kolejności nadejścia.
  List<pb.HopReport> get hops => [for (final r in requests) ...r.hops];

  late final MockClient client = MockClient((req) async {
    paths.add('${req.method} ${req.url.path}');
    switch (req.url.path) {
      case '/v1/sync':
        final r = pb.SyncRequest.fromBuffer(req.bodyBytes);
        requests.add(r);
        final resp = await serverHandle(node, r, t0);
        return http.Response.bytes(resp.writeToBuffer(), 200);
      case '/v1/bootstrap':
        return http.Response(jsonEncode({'server_ms': t0 + 250}), 200);
      case '/v1/enroll':
        final m = jsonDecode(req.body) as Map<String, dynamic>;
        enrollments.add(m);
        return http.Response(jsonEncode({'code': '7F3A-91C2'}), 200);
    }
    return http.Response('nie ma', 404);
  });
}

/// Tekst nieulegający kompresji (losowy base64), [n] znaków.
String randomText(int n, {int seed = 1}) {
  final r = Random(seed);
  final bytes = List<int>.generate(n, (_) => r.nextInt(256));
  return base64Encode(bytes).substring(0, n);
}

Uint8List dev(int b) => Uint8List.fromList(List.filled(8, b));
