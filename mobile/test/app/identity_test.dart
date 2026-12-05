// M10: IdentityService — trwały klucz, aktywacja demo, prośba o rolę, KeyGrant i KeyRevoked, reset.
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/app/device_identity.dart';
import 'package:sztafeta/app/settings_store.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/core/crypto.dart';
import 'package:sztafeta/core/node.dart';
import 'package:sztafeta/core/store.dart' as st;
import 'package:sztafeta/core/trust.dart';
import 'package:sztafeta/domain/domain.dart';
import 'package:sztafeta/gen/sztafeta.pb.dart' as pb;

import 'support.dart';

void main() {
  late Real real;
  late Node hqn;
  late DeviceIdentityService svc;
  late KeyValueStore kv;
  late ResettableVerifier verifier;
  final enrolled = <(String, String)>[];

  setUp(() async {
    real = await Real.create();
    hqn = await real.hqNode();
    kv = MemoryKeyValueStore();
    enrolled.clear();
  });

  Future<DeviceIdentityService> open(KeyValueStore store, {required ObservableNode n}) => DeviceIdentityService.open(
        node: n,
        kv: store,
        verifier: verifier,
        enroll: (pub, label) async {
          enrolled.add((pub, label));
          return deviceCodeOf(hexToBytes(pub));
        },
        nowMs: () => t0,
      );

  test('(d) aktywacja demo → prośba → KeyGrant zmienia Identity i rolę, KeyRevoked ją odbiera', () async {
    verifier = ResettableVerifier(real.hq.publicKey);
    final n = observableNodeWith(verifier);
    svc = await open(kv, n: n);
    final seen = <Identity>[];
    final sub = svc.identity.listen(seen.add);
    addTearDown(() async {
      await sub.cancel();
      await svc.dispose();
    });
    await Future<void>.delayed(Duration.zero);
    expect(seen.single.role, Role.resident);
    final code0 = svc.deviceCode;
    expect(code0, matches(RegExp(r'^[0-9A-F]{4}-[0-9A-F]{4}$')));

    // aktywacja demo: klucz z frazy scenariusza (kierowca 1); bez nadania nadal mieszkaniec
    final keyChanges = <void>[];
    final ksub = svc.changes.listen(keyChanges.add);
    await svc.activateDemo(svc.demoIdentities.firstWhere((d) => d.role == Role.driver && d.subjectId == 1));
    await ksub.cancel();
    expect(keyChanges, hasLength(1));
    expect(svc.keypair.publicKey, real.driver.publicKey);
    expect(svc.deviceCode, deviceCodeOf(real.driver.publicKey));
    expect(svc.current.role, Role.resident);

    // prośba o rolę: POST /v1/enroll z kluczem publicznym urządzenia
    final code = await svc.requestEnrollment('Telefon testowy');
    expect(code, svc.deviceCode);
    expect(enrolled.single, (hexOf(real.driver.publicKey), 'Telefon testowy'));
    expect(svc.requestedCode, code);

    // KeyGrant od sztabu (jak z serwera albo z meshu)
    for (final g in real.grantEvents) {
      await n.ingest(g, st.Via.server, Origin.mesh, t0);
    }
    await Future<void>.delayed(Duration.zero);
    expect(seen.last.role, Role.driver);
    expect(seen.last.subjectId, 1);
    expect(seen.last.name, 'Kierowca 1');
    expect(seen.last.grantedBy, 'sztab');
    expect(seen.last.deviceCode, svc.deviceCode);

    // KeyRevoked: urządzenie wraca do mieszkańca
    final rev = await hqn.emit(
      real.hq,
      (b) => b.keyRevoked = pb.KeyRevoked(author: real.driver.authorId, lastValidSeq: Int64.ZERO),
      t0 + 1000,
    );
    await n.ingest(rev.raw, st.Via.server, Origin.mesh, t0 + 1000);
    await Future<void>.delayed(Duration.zero);
    expect(seen.last.role, Role.resident);
    expect(seen.last.name, '');
  });

  test('klucz jest trwały: ponowne otwarcie na tych samych ustawieniach daje ten sam klucz', () async {
    verifier = ResettableVerifier(real.hq.publicKey);
    final n = observableNodeWith(verifier);
    final a = await open(kv, n: n);
    final pub = a.keypair.publicKey;
    expect(kv.get('key.seed'), hasLength(64));
    await a.dispose();
    final b = await open(kv, n: n);
    expect(b.keypair.publicKey, pub);
    await b.dispose();
    // inny magazyn = inne urządzenie = inny klucz
    final c = await open(MemoryKeyValueStore(), n: n);
    expect(c.keypair.publicKey, isNot(equals(pub)));
    await c.dispose();
  });

  test('reset urządzenia: nowy klucz, pusty dziennik, zapomniane nadania, rola mieszkańca', () async {
    verifier = ResettableVerifier(real.hq.publicKey);
    final n = observableNodeWith(verifier);
    svc = await open(kv, n: n);
    await svc.activateDemo(svc.demoIdentities.firstWhere((d) => d.role == Role.driver && d.subjectId == 1));
    for (final g in real.grantEvents) {
      await n.ingest(g, st.Via.server, Origin.mesh, t0);
    }
    await real.chat(n, real.driver, 'zapis');
    expect(svc.current.role, Role.driver);
    expect(n.store.have().isEmpty, isFalse);

    final before = svc.keypair.publicKey;
    await svc.resetDevice();
    expect(svc.keypair.publicKey, isNot(equals(before)));
    expect(svc.current.role, Role.resident);
    expect(n.store.have().isEmpty, isTrue);
    // wiedza o nadaniach też zniknęła: zdarzenie dawnego kierowcy jest teraz od nieznanego autora
    await expectLater(
      n.emit(real.driver, (b) => b.chat = pb.ChatMessage(text: 'po resecie'), t0),
      throwsA(isA<RejectException>()),
    );
    await svc.dispose();
  });

  test('prośba o rolę bez serwera zgłasza błąd zamiast udawać sukces', () async {
    verifier = ResettableVerifier(real.hq.publicKey);
    final s = await DeviceIdentityService.open(node: observableNodeWith(verifier), kv: kv, nowMs: () => t0);
    await expectLater(s.requestEnrollment('x'), throwsStateError);
    await s.dispose();
  });
}
