// Test integracyjny: kilka węzłów z prawdziwym zaufaniem (M1), zdarzenia przechodzą z jednego
// do drugiego przez `ingest`, widoki LiveRepository drugiego węzła aktualizują się.
import 'dart:typed_data';

import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/core/crypto.dart' show Keypair, hexOf;
import 'package:sztafeta/core/keys.dart';
import 'package:sztafeta/core/node.dart';
import 'package:sztafeta/core/store.dart' as st;
import 'package:sztafeta/core/trust.dart';
import 'package:sztafeta/domain/domain.dart';
import 'package:sztafeta/gen/sztafeta.pb.dart' as pb;

import 'support.dart';

Future<Keypair> demoKey(pb.Role role, int subject) async => Keypair.fromSeed(await demoSeed('sztafeta-bhl-2026', role, subject));

class Phone {
  Phone(this.node, this.repo, this.kp);
  final ObservableNode node;
  final LiveRepository repo;
  final Keypair kp;
}

Future<void> pump() async {
  for (var i = 0; i < 4; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
}

void main() {
  test('sztab → placówka → kierowca → magazynier: pełny obieg zdarzeń między czterema węzłami', () async {
    var now = t0;
    final hqKey = await demoKey(pb.Role.HQ, 0);
    final facKey = await demoKey(pb.Role.FACILITY, 1);
    final drvKey = await demoKey(pb.Role.DRIVER, 3);
    final whKey = await demoKey(pb.Role.WAREHOUSE, 10);
    final dispKey = await demoKey(pb.Role.DISPATCHER, 2);

    ObservableNode mkNode(int dev) => ObservableNode(
          verifier: TrustVerifier(Trust(hqKey.publicKey)),
          store: st.EventStore.openInMemory(),
          device: Uint8List.fromList(List.filled(8, dev)),
        );
    Phone phone(Keypair kp, int dev) {
      final n = mkNode(dev);
      final repo = LiveRepository(
        node: n,
        keys: StaticDeviceKey(kp),
        sync: FakeSync(),
        nowMs: () => now,
        tick: null,
        debounce: Duration.zero,
        vehicleCarrier: const {3: 2},
      );
      return Phone(n, repo, kp);
    }

    final hqn = mkNode(90);
    final fac = phone(facKey, 1);
    final drv = phone(drvKey, 2);
    final wh = phone(whKey, 3);
    final phones = [fac, drv, wh];
    var rejects = 0;

    /// Jedno przejście sesji mesh: `from` oddaje `to` to, czego brakuje (bez zakresu bezpośredniego).
    Future<void> send(Node from, Node to, {st.Via via = st.Via.nearby}) async {
      final evs = from.store.missingFor(to.store.have(), now, 0);
      for (final e in evs) {
        try {
          await to.ingest(e, via, Origin.mesh, now);
        } on RejectException {
          rejects++;
        }
      }
    }

    Future<void> everywhere(Node from, {st.Via via = st.Via.nearby}) async {
      for (final p in [hqn, ...phones.map((p) => p.node)]) {
        if (!identical(p, from)) await send(from, p, via: via);
      }
    }

    // ── taps na widoki ──
    final facNeeds = <List<NeedVM>>[];
    final facSub = fac.repo.myNeeds.listen(facNeeds.add);
    final drvProps = <List<ProposalVM>>[];
    final drvQueue = <List<QueueItemVM>>[];
    final drvSub1 = drv.repo.proposals.listen(drvProps.add);
    final drvSub2 = drv.repo.queue.listen(drvQueue.add);
    final whPick = <List<PickupVM>>[];
    final whStock = <List<StockVM>>[];
    final whSub1 = wh.repo.pickups.listen(whPick.add);
    final whSub2 = wh.repo.myStock.listen(whStock.add);
    final drvSites = <List<SiteVM>>[];
    final drvSub3 = drv.repo.sites.listen(drvSites.add);
    final drvIds = <Identity>[];
    final drvSub4 = drv.repo.identity.listen(drvIds.add);
    final facIds = <Identity>[];
    final facSub2 = fac.repo.identity.listen(facIds.add);
    await pump();
    expect(drvIds.last.role, Role.resident); // nikt jeszcze nic nie nadał
    expect(facIds.last.role, Role.resident);

    // ── 1. sztab nadaje role i wysyła punkty (przez serwer) ──
    await hqn.emit(hqKey, (b) => b.keyGrant = pb.KeyGrant(pubkey: facKey.publicKey, role: pb.Role.FACILITY, subjectId: 1, name: 'Szpital Praski'), now);
    await hqn.emit(hqKey, (b) => b.keyGrant = pb.KeyGrant(pubkey: drvKey.publicKey, role: pb.Role.DRIVER, subjectId: 3, name: 'K3 · Marek Wójcik'), now);
    await hqn.emit(hqKey, (b) => b.keyGrant = pb.KeyGrant(pubkey: whKey.publicKey, role: pb.Role.WAREHOUSE, subjectId: 10, name: 'Magazynier W1 Odolany'), now);
    await hqn.emit(hqKey, (b) => b.keyGrant = pb.KeyGrant(pubkey: dispKey.publicKey, role: pb.Role.DISPATCHER, subjectId: 2, name: 'SpedPol'), now);
    await hqn.emit(
        hqKey, (b) => b.siteUpsert = pb.SiteUpsert(siteId: 1, kind: pb.SiteKind.HOSPITAL, name: 'Szpital Praski', latE5: 5225190, lonE5: 2103260, contact: 'dyżurny 22 555 01 01'), now);
    await hqn.emit(
        hqKey, (b) => b.siteUpsert = pb.SiteUpsert(siteId: 10, kind: pb.SiteKind.WAREHOUSE_SITE, name: 'W1 Odolany', latE5: 5222150, lonE5: 2095600), now);
    await everywhere(hqn, via: st.Via.server);
    await pump();
    expect((drvIds.last.role, drvIds.last.name, drvIds.last.subjectId, drvIds.last.orgName), (Role.driver, 'K3 · Marek Wójcik', 3, 'SpedPol'));
    expect(facIds.last.role, Role.facility);
    expect(drvSites.last.map((s) => s.id), [1, 10]);
    expect(drvSites.last.first.info, isNull);

    // ── 2. placówka ustawia status; widzi go kierowca (z jej telefonu przez mesh) ──
    now += min1;
    await fac.repo.setMyStatus(Availability.limited, [Product.water], 'brakuje wody');
    await everywhere(fac.node);
    await pump();
    final s1 = drvSites.last.firstWhere((s) => s.id == 1);
    expect((s1.avail, s1.info!.authorLabel, s1.info!.via, s1.info!.at.millisecondsSinceEpoch), (Availability.limited, 'Szpital Praski', Via.nearby, now));

    // ── 3. magazynier zapisuje stan (zakres bezpośredni: nie wychodzi z jego telefonu) ──
    await wh.repo.setStock(Product.water, 40);
    await everywhere(wh.node);
    await pump();
    expect(whStock.last.single.qty, 40);
    expect(drv.node.store.have().rangesOf(wh.kp.authorId), isNull); // StockSet nie wszedł do paczki mesh

    // ── 4. placówka zgłasza potrzebę; sztab tworzy zlecenie i propozycję dla K3 ──
    now += min1;
    await fac.repo.reportNeed(product: Product.water, qty: 6, lastsMin: 90, lifeThreat: true, note: 'OIOM');
    await everywhere(fac.node);
    final need = facNeeds.last.single;
    expect(need.state, NeedState.saved);
    final needSeq = int.parse(need.id.split('-').last);
    now += min1;
    await hqn.emit(
        hqKey,
        (b) => b.order = pb.OrderSet(
              orderId: 1,
              version: 1,
              status: pb.OrderStatus.ACTIVE,
              needAuthor: facKey.authorId,
              needSeq: Int64(needSeq),
              product: pb.Product.WATER,
              qty: 6,
              fromSite: 10,
              toSite: 1,
              deadlineS: Int64((now + 90 * min1) ~/ 1000),
              critical: true,
            ),
        now);
    now += min1;
    await hqn.emit(
        hqKey,
        (b) => b.proposal = pb.Proposal(
              proposalId: 1,
              kind: pb.ProposalKind.ADD,
              orderId: 1,
              vehicleId: 3,
              position: 1,
              why: pb.Why(code: pb.WhyCode.ONLY_CAPACITY, freeUnits: 6),
            ),
        now);
    await everywhere(hqn, via: st.Via.server);
    await pump();
    expect(facNeeds.last.single.state, NeedState.reachedHq);
    expect(facNeeds.last.single.orderId, 1);
    final prop = drvProps.last.single;
    expect((prop.proposalId, prop.kind, prop.qty, prop.from.name, prop.to.name), (1, ProposalKind.add, 6, 'W1 Odolany', 'Szpital Praski'));
    expect(prop.why, 'K3: jedyny pojazd z wolną pojemnością 6 j.ł.');
    expect(prop.urgency, Urgency.critical);
    expect(prop.info.via, Via.server);
    expect(drvQueue.last, isEmpty); // propozycja nie jest kolejką
    expect(whPick.last.single.state, PickupState.reserved);
    expect(whStock.last.single.reserved, 6);
    expect(whStock.last.single.available, 34);

    // ── 5. kierowca przyjmuje: kolejka, oś zgłoszenia placówki i „Do wydania” magazyniera ──
    now += min1;
    await drv.repo.answerProposal(1, true);
    await pump();
    expect(drvQueue.last.single.orderId, 1);
    expect(drvProps.last, isEmpty);
    await everywhere(drv.node);
    await pump();
    expect(facNeeds.last.single.state, NeedState.driverConfirmed);
    expect(facNeeds.last.single.steps[2].info!.authorLabel, 'K3 · Marek Wójcik');
    expect(whPick.last.single.state, PickupState.enRoute);
    expect(whPick.last.single.vehicleName, 'K3');

    // ── 6. odebrano: stan magazynu maleje, placówka widzi „w drodze” ──
    now += min1;
    await drv.repo.progress(1, Stage.pickedUp);
    await everywhere(drv.node);
    await pump();
    expect(facNeeds.last.single.state, NeedState.onTheWay);
    expect(whPick.last.single.state, PickupState.pickedUp);
    expect((whStock.last.single.qty, whStock.last.single.reserved), (34, 0));
    expect(drvQueue.last.single.stage, QueueStage.pickedUp);

    // ── 7. dostarczono → pozycja znika z kolejki; placówka potwierdza odbiór ──
    now += min1;
    await drv.repo.progress(1, Stage.delivered);
    await everywhere(drv.node);
    await pump();
    expect(drvQueue.last, isEmpty);
    expect(facNeeds.last.single.state, NeedState.onTheWay); // czeka na potwierdzenie placówki
    now += min1;
    await fac.repo.confirmDelivery(1, qtyReceived: 6, lastsMin: 600);
    await everywhere(fac.node);
    await pump();
    expect(facNeeds.last.single.state, NeedState.delivered);
    expect(facNeeds.last.single.steps.every((s) => s.info != null), isTrue);
    expect(whPick.last, isEmpty);

    // ── 8. zbieżność: wszystkie telefony widzą te same zdarzenia mesh ──
    for (final p in phones) {
      await send(hqn, p.node);
    }
    final ref = hexOf(fac.node.store.meshHave().hash());
    for (final p in [drv, wh]) {
      expect(hexOf(p.node.store.meshHave().hash()), ref);
    }

    // ── 9. fałszywka: placówka nie może zgłosić utrudnienia (brak uprawnień) — odrzucona, widoki bez zmian ──
    await expectLater(
      fac.node.emit(facKey, (b) => b.obstruction = pb.ObstructionObs(edgeId: 5, kind: pb.ObstructionKind.BLOCKED), now),
      throwsA(isA<RejectException>()), // Trust odrzuca już przy zapisie lokalnym
    );
    expect(await drv.repo.obstructions.first, isEmpty);

    // ── 10. unieważnienie klucza kierowcy: rola znika, zapis niemożliwy ──
    final lastSeq = drv.node.store.have().rangesOf(drv.kp.authorId)!.max!;
    now += min1;
    await hqn.emit(hqKey, (b) => b.keyRevoked = pb.KeyRevoked(author: drvKey.authorId, lastValidSeq: Int64(lastSeq)), now);
    await send(hqn, drv.node);
    await pump();
    expect(drvIds.last.role, Role.resident);
    await expectLater(drv.repo.answerProposal(1, true), throwsA(isA<NotPermittedException>()));
    await expectLater(drv.repo.progress(1, Stage.delivered), throwsA(isA<NotPermittedException>()));
    expect(await drv.repo.queue.first, isEmpty);
    expect(rejects, 0);

    for (final s in [facSub, facSub2, drvSub1, drvSub2, drvSub3, drvSub4, whSub1, whSub2]) {
      await s.cancel();
    }
    for (final p in phones) {
      await p.repo.dispose();
    }
  });

  test('odrzucone zdarzenie (zły podpis) nie zmienia widoków drugiego węzła', () async {
    final hqKey = await demoKey(pb.Role.HQ, 0);
    final drvKey = await demoKey(pb.Role.DRIVER, 3);
    final a = ObservableNode(
        verifier: TrustVerifier(Trust(hqKey.publicKey)), store: st.EventStore.openInMemory(), device: Uint8List.fromList(List.filled(8, 1)));
    final b = ObservableNode(
        verifier: TrustVerifier(Trust(hqKey.publicKey)), store: st.EventStore.openInMemory(), device: Uint8List.fromList(List.filled(8, 2)));
    final repoB = LiveRepository(node: b, keys: StaticDeviceKey(drvKey), sync: FakeSync(), nowMs: () => t0, tick: null, debounce: Duration.zero);
    final ann = <List<AnnouncementVM>>[];
    final sub = repoB.announcements.listen(ann.add);
    await pump();
    final v = await a.emit(hqKey, (x) => x.announcement = pb.Announcement(text: 'Alarm', alarm: true), t0);
    // dobry podpis: dochodzi
    await b.ingest(v.raw, st.Via.lan, Origin.mesh, t0);
    await pump();
    expect(ann.last.single.text, 'Alarm');
    expect(ann.last.single.info.via, Via.lan);
    // zmieniony bajt: odrzucony, widok bez zmian
    final bad = pb.SignedEvent(body: Uint8List.fromList(v.raw.body), sig: Uint8List.fromList(v.raw.sig)..[0] ^= 1);
    final w = await a.emit(hqKey, (x) => x.announcement = pb.Announcement(text: 'Inny'), t0 + 1);
    final bad2 = pb.SignedEvent(body: w.raw.body, sig: bad.sig);
    await expectLater(b.ingest(bad2, st.Via.lan, Origin.mesh, t0 + 1), throwsA(isA<RejectException>()));
    await pump();
    expect(ann.last.map((e) => e.text), ['Alarm']);
    await sub.cancel();
    await repoB.dispose();
  });
}
