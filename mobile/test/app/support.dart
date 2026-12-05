// Pomoce testów M10: telefony (ObservableNode + SyncEngine) na transporcie w pamięci,
// atrapa serwera zgodna z /v1/sync (po stronie testu) i oczekiwanie na stan.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sztafeta/app/settings_store.dart';
import 'package:sztafeta/app/sync_engine.dart';
import 'package:sztafeta/contracts/models.dart' show SyncMode;
import 'package:sztafeta/core/crypto.dart';
import 'package:sztafeta/core/node.dart';
import 'package:sztafeta/core/store.dart';
import 'package:sztafeta/core/trust.dart';
import 'package:sztafeta/domain/domain.dart';
import 'package:sztafeta/gen/sztafeta.pb.dart' as pb;
import 'package:sztafeta/transport/loopback/loopback_transport.dart';

import '../core/m2_real.dart';
import '../core/m2_support.dart' show t0;

export '../core/m2_real.dart';
export '../core/m2_support.dart' show t0;

/// Telefon: węzeł z nadaniami kluczy i silnik synchronizacji na jednym transporcie.
class Phone {
  Phone(this.node, this.engine, this.key, this.transport);
  final ObservableNode node;
  final SyncEngine engine;
  final Keypair key;
  final LoopbackTransport? transport;

  bool has(Uint8List author, int seq) => node.store.have().contains(author, seq);
}

ObservableNode observableNode(Real real, int deviceByte) => ObservableNode(
      verifier: TrustVerifier(Trust(real.hq.publicKey)),
      store: EventStore.openInMemory(),
      device: Uint8List.fromList(List.filled(8, deviceByte)),
      label: 'T$deviceByte',
    );

/// Węzeł z własnym weryfikatorem (np. [ResettableVerifier]).
ObservableNode observableNodeWith(Verifier verifier, {int deviceByte = 7}) => ObservableNode(
      verifier: verifier,
      store: EventStore.openInMemory(),
      device: Uint8List.fromList(List.filled(8, deviceByte)),
      label: 'T$deviceByte',
    );

/// Telefon z nadaniami (przyjętymi jak z meshu), jeszcze niewystartowany.
Future<Phone> phone(
  Real real,
  Keypair key,
  int deviceByte, {
  LoopbackTransport? transport,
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
    transports: [if (transport != null) transport],
    serverUrl: serverUrl,
    httpClient: client,
    mode: mode,
    settings: settings,
    nowMs: () => t0,
    statusEvery: const Duration(milliseconds: 5),
  );
  return Phone(n, engine, key, transport);
}

/// Atrapa serwera: `POST /v1/sync` obsługuje `serverHandle` (jak `handle_sync`), `GET /v1/bootstrap`
/// i `POST /v1/enroll` zwracają stałe odpowiedzi.
class FakeServer {
  FakeServer(this.node);
  final Node node;
  int syncRequests = 0;
  final List<Map<String, dynamic>> enrollments = [];

  late final MockClient client = MockClient((req) async {
    switch (req.url.path) {
      case '/v1/sync':
        syncRequests++;
        final r = pb.SyncRequest.fromBuffer(req.bodyBytes);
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

/// Czeka (w czasie rzeczywistym), aż [cond] będzie prawdziwe.
Future<void> waitFor(bool Function() cond, {Duration timeout = const Duration(seconds: 10), String what = 'warunek'}) async {
  final end = DateTime.now().add(timeout);
  while (!cond()) {
    if (DateTime.now().isAfter(end)) throw TimeoutException('Nie doczekano: $what');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}
