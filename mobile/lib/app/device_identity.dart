// Tożsamość urządzenia (docs/spec/05 §9, 07 §6): trwały klucz, aktywacja demo, prośba o rolę
// (POST /v1/enroll), reakcja na KeyGrant i KeyRevoked, reset urządzenia.
// Rola nie jest wybierana: wynika wyłącznie z nadań w dzienniku zdarzeń (projekcja jak w LiveRepository).

import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import '../contracts/identity_service.dart';
import '../contracts/models.dart';
import '../core/crypto.dart';
import '../core/keys.dart';
import '../core/node.dart';
import '../core/store.dart' show StoredEvent;
import '../core/trust.dart';
import '../domain/domain.dart';
import '../domain/observable_node.dart' show NodeChange;
import '../gen/sztafeta.pb.dart' as pb;
import '../gen/sztafeta.pbenum.dart' as pbe;
import 'demo_scenario.dart';
import 'settings_store.dart';

/// `POST /v1/enroll`: klucz publiczny (hex) i etykieta → kod do pokazania sztabowi.
typedef EnrollFn = Future<String> Function(String pubkeyHex, String label);

/// [TrustVerifier], któremu da się wyzerować wiedzę o nadaniach (reset urządzenia).
class ResettableVerifier implements Verifier {
  ResettableVerifier(this.hqPubkey) : _inner = TrustVerifier(Trust(hqPubkey));

  final Uint8List hqPubkey;
  TrustVerifier _inner;

  /// Zapomina wszystkie nadania i unieważnienia (zostaje klucz sztabu).
  void reset() => _inner = TrustVerifier(Trust(hqPubkey));

  @override
  Future<Verified> verify(pb.SignedEvent ev, int nowMs, Origin origin) => _inner.verify(ev, nowMs, origin);

  @override
  void apply(Verified v) => _inner.apply(v);
}

/// Kod urządzenia: skrót klucza publicznego, `7F3A-91C2` (jak `code_of` na serwerze).
String deviceCodeOf(List<int> pubkey) {
  final h = hexOf(sha256Sync(pubkey).sublist(0, 4)).toUpperCase();
  return '${h.substring(0, 4)}-${h.substring(4)}';
}

pbe.Role? _pbRole(Role r) => switch (r) {
      Role.driver => pbe.Role.DRIVER,
      Role.facility => pbe.Role.FACILITY,
      Role.warehouse => pbe.Role.WAREHOUSE,
      Role.resident => null,
    };

bool _sameIdentity(Identity a, Identity b) =>
    a.role == b.role &&
    a.name == b.name &&
    a.subjectId == b.subjectId &&
    a.grantedBy == b.grantedBy &&
    a.orgName == b.orgName &&
    a.deviceCode == b.deviceCode;

class DeviceIdentityService implements IdentityService, DeviceKeySource {
  DeviceIdentityService._({
    required this.node,
    required KeyValueStore kv,
    required Keypair keypair,
    required this.demoPhrase,
    required ResettableVerifier? verifier,
    required EnrollFn? enroll,
    required void Function()? onReset,
    required this.vehicleCarrier,
    required int Function() nowMs,
  })  : _kv = kv,
        _kp = keypair,
        _verifier = verifier,
        _enroll = enroll,
        _onReset = onReset,
        _nowMs = nowMs {
    _identity = _compute();
    _sub = node.changes.listen((c) {
      // Nadania i unieważnienia (pola 10 i 11) zmieniają rolę; reszta jej nie dotyczy.
      if (c.kind == 10 || c.kind == 11) _refresh();
    });
  }

  /// Otwiera usługę: wczytuje trwały klucz (albo tworzy nowy, losowy) i liczy bieżącą tożsamość.
  static Future<DeviceIdentityService> open({
    required ObservableNode node,
    required KeyValueStore kv,
    String demoPhrase = kDemoPhrase,
    ResettableVerifier? verifier,
    EnrollFn? enroll,
    void Function()? onReset,
    Map<int, int> vehicleCarrier = kVehicleCarrier,
    int Function()? nowMs,
  }) async {
    final saved = kv.get(_kSeed);
    Uint8List seed;
    if (saved != null && saved.length == 64) {
      seed = hexToBytes(saved);
    } else {
      seed = _randomSeed();
      kv.set(_kSeed, hexOf(seed));
    }
    return DeviceIdentityService._(
      node: node,
      kv: kv,
      keypair: await Keypair.fromSeed(seed),
      demoPhrase: demoPhrase,
      verifier: verifier,
      enroll: enroll,
      onReset: onReset,
      vehicleCarrier: vehicleCarrier,
      nowMs: nowMs ?? (() => DateTime.now().millisecondsSinceEpoch),
    );
  }

  static const String _kSeed = 'key.seed';
  static const String _kEnrollCode = 'enroll.code';

  final ObservableNode node;
  final String demoPhrase;
  final Map<int, int> vehicleCarrier;
  final KeyValueStore _kv;
  final ResettableVerifier? _verifier;
  final EnrollFn? _enroll;
  final void Function()? _onReset;
  final int Function() _nowMs;

  Keypair _kp;
  late Identity _identity;
  StreamSubscription<NodeChange>? _sub;
  bool _disposed = false;
  final StreamController<Identity> _identities = StreamController<Identity>.broadcast(sync: true);
  final StreamController<void> _keyChanges = StreamController<void>.broadcast(sync: true);

  static Uint8List _randomSeed() {
    final r = Random.secure();
    return Uint8List.fromList(List<int>.generate(32, (_) => r.nextInt(256)));
  }

  // ───────────────────────── DeviceKeySource ─────────────────────────

  @override
  Keypair get keypair => _kp;

  @override
  Stream<void> get changes => _keyChanges.stream;

  // ───────────────────────── IdentityService ─────────────────────────

  @override
  Stream<Identity> get identity => Stream<Identity>.multi((c) {
        c.add(_identity);
        final sub = _identities.stream.listen(c.add);
        c.onCancel = sub.cancel;
      }, isBroadcast: true);

  /// Bieżąca tożsamość (to samo, co ostatnia wartość [identity]).
  Identity get current => _identity;

  @override
  String get deviceCode => deviceCodeOf(_kp.publicKey);

  /// Kod z ostatniej udanej prośby o rolę (`null` = nie proszono od ostatniego resetu).
  String? get requestedCode => _kv.get(_kEnrollCode);

  @override
  Future<String> requestEnrollment(String label) async {
    final enroll = _enroll;
    if (enroll == null) throw StateError('Brak połączenia z serwerem: ustaw adres serwera w ekranie łączności.');
    final code = await enroll(hexOf(_kp.publicKey), label);
    _kv.set(_kEnrollCode, code);
    return code;
  }

  @override
  List<DemoIdentity> get demoIdentities => kDemoIdentities;

  @override
  Future<void> activateDemo(DemoIdentity who) async {
    final role = _pbRole(who.role);
    if (role == null) throw ArgumentError('Aktywacja demo wymaga roli, nie mieszkańca');
    final seed = await demoSeed(demoPhrase, role, who.subjectId);
    _setKey(await Keypair.fromSeed(seed), hexSeed: hexOf(seed));
  }

  @override
  Future<void> resetDevice() async {
    _verifier?.reset();
    // Skasowanie dziennika: dla każdego autora usuwamy wszystko od seq 1.
    final authors = [for (final e in node.store.have().entries) e.key];
    for (final a in authors) {
      node.store.purgeAuthorAfter(a, 0);
    }
    _kv.remove(_kEnrollCode);
    final seed = _randomSeed();
    _setKey(await Keypair.fromSeed(seed), hexSeed: hexOf(seed));
    _onReset?.call(); // silnik zapomina potwierdzeń starych zdarzeń
  }

  void _setKey(Keypair kp, {required String hexSeed}) {
    if (_disposed) return;
    _kp = kp;
    _kv.set(_kSeed, hexSeed);
    _kv.remove(_kEnrollCode);
    _keyChanges.add(null);
    _refresh();
  }

  /// Zwalnia subskrypcje.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _sub?.cancel();
    await _identities.close();
    await _keyChanges.close();
  }

  // ───────────────────────── projekcja ─────────────────────────

  void _refresh() {
    if (_disposed) return;
    final next = _compute();
    if (_sameIdentity(next, _identity)) return;
    _identity = next;
    _identities.add(next);
  }

  /// Rola z nadań i unieważnień w dzienniku: ta sama projekcja co w `LiveRepository.identity`.
  Identity _compute() {
    final events = <StoredEvent>[];
    node.store.replay((e) {
      if (e.kind == 10 || e.kind == 11) events.add(e);
    });
    final w = World.build(events, nowMs: _nowMs(), viewerAuthor: hexOf(_kp.authorId), vehicleCarrier: vehicleCarrier);
    return identityView(w, _kp.authorId, deviceCode);
  }
}
