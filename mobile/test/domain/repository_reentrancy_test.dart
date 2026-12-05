// Regresja z emulatora (5.12.2026): po kontakcie z serwerem zmienia się jednocześnie dziennik
// (projekcja czeka na przeliczenie, debounce) i stan łączności. Odświeżenie widoków wywołane
// stanem łączności trafiało na „brudną” projekcję, przeliczało ją w trakcie emisji i próbowało
// emitować ponownie: „Bad state: Cannot fire new event. Controller is already firing an event”.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/core/crypto.dart' show Keypair;
import 'package:sztafeta/domain/domain.dart';
import 'package:sztafeta/gen/sztafeta.pb.dart' as pb;

import 'support.dart';

Future<void> _pump() async {
  for (var i = 0; i < 4; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
}

void main() {
  test('stan łączności zmienia się, gdy projekcja czeka na przeliczenie: widoki dostają nowy stan bez wyjątku',
      () async {
    final fx = Fx();
    final kp = await Keypair.fromSeed(Uint8List(32)..[0] = 11);
    final node = openNode();
    final sync = FakeSync();
    final repo = LiveRepository(
      node: node,
      keys: StaticDeviceKey(kp),
      sync: sync,
      nowMs: () => t0,
      tick: null,
      // długi debounce: po zmianie dziennika projekcja zostaje „brudna” do końca testu
      debounce: const Duration(seconds: 30),
    );
    final sites = <List<SiteVM>>[];
    final obstructions = <List<ObstructionVM>>[];
    final subs = <StreamSubscription<dynamic>>[
      repo.sites.listen(sites.add),
      repo.obstructions.listen(obstructions.add),
    ];
    await _pump();
    expect(sites.last, isEmpty);

    await feed(node, [fx.site(1, pb.SiteKind.SHELTER, 'S', 52.0, 21.0, t0)]);
    sync.ctrl.add(const SyncStatus(peersInRange: 0, pendingOut: 1));
    await _pump();

    expect(sites.last, hasLength(1), reason: 'widok po zmianie łączności ma świeży stan dziennika');
    for (final s in subs) {
      await s.cancel();
    }
    await repo.dispose();
  });
}
