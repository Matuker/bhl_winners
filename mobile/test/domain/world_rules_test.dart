// M3 — projekcja i reguły łączenia (spec 10 §2 „R3 / M3”) na czystej funkcji `World.build`.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/core/store.dart' as st;
import 'package:sztafeta/domain/domain.dart';
import 'package:sztafeta/gen/sztafeta.pb.dart' as pb;

import 'support.dart';

/// Pełna historia: wszystkie reguły łączenia naraz.
List<st.StoredEvent> story(Fx fx) {
  final e = <st.StoredEvent>[];
  for (final a in [k3, k5, k2, fac1, fac4, wh10, wh11, disp2]) {
    e.add(fx.grant(a, t0));
  }
  e.addAll([
    fx.site(1, pb.SiteKind.HOSPITAL, 'Szpital Praski', 52.2519, 21.0326, t0, contact: 'dyżurny 22 555 01 01'),
    fx.site(4, pb.SiteKind.AID_POINT, 'Punkt pomocy Plac Defilad', 52.2308, 21.0043, t0),
    fx.site(10, pb.SiteKind.WAREHOUSE_SITE, 'W1 Odolany', 52.2215, 20.9560, t0),
    fx.site(11, pb.SiteKind.WAREHOUSE_SITE, 'W2 Port Praski', 52.2505, 21.0250, t0),
    // status: sztab i placówka, wygrywa wyższe hlc
    fx.status(hq, 1, pb.Availability.CLOSED, t0 + 1 * min1),
    fx.status(fac1, 1, pb.Availability.LIMITED, t0 + 5 * min1, lacking: [pb.Product.WATER], note: 'brak wody'),
    fx.status(fac1, 1, pb.Availability.OPEN, t0 + 9 * min1),
    fx.status(fac4, 4, pb.Availability.OPEN, t0 + 2 * min1),
    // potrzeby (druga koryguje pierwszą)
    fx.need(fac1, t0 + 2 * min1, qty: 6, lasts: 90, life: true, note: 'OIOM'),
    fx.need(fac1, t0 + 3 * min1, product: pb.Product.MEDS, qty: 2, lasts: 300),
    fx.need(fac1, t0 + 4 * min1, product: pb.Product.MEDS, qty: 3, lasts: 300, supersedes: 2),
    // zlecenie 101: v1 z W1, v2 z W2; propozycja dla K3, przyjęta; odbiór, dostawa, potwierdzenie
    fx.order(101, 1, t0 + 6 * min1, needBy: fac1, needSeq: 1, from: 10),
    fx.order(101, 2, t0 + 7 * min1, needBy: fac1, needSeq: 1, from: 11),
    fx.proposal(201, pb.ProposalKind.ADD, 101, k3, t0 + 8 * min1,
        why: pb.Why(code: pb.WhyCode.ONLY_CAPACITY, freeUnits: 6)),
    fx.answer(k3, 201, true, t0 + 10 * min1),
    fx.answer(k5, 201, true, t0 + 10 * min1 + 1), // inny pojazd niż w propozycji: bez skutku
    fx.progress(k3, 101, pb.Stage.PICKED_UP, t0 + 20 * min1),
    fx.progress(k3, 101, pb.Stage.DELIVERED, t0 + 40 * min1),
    fx.progress(k3, 101, pb.Stage.PICKED_UP, t0 + 41 * min1), // spóźnione „odebrano”
    fx.confirm(fac1, 101, 6, t0 + 45 * min1, lasts: 600),
    // zlecenie 102: dwie akceptacje (K2 wcześniej), K5 dostaje CANCEL
    fx.order(102, 1, t0 + 6 * min1, product: pb.Product.FOOD, qty: 4, from: 10, to: 4),
    fx.proposal(202, pb.ProposalKind.ADD, 102, k2, t0 + 11 * min1),
    fx.proposal(203, pb.ProposalKind.ADD, 102, k5, t0 + 12 * min1, position: 2),
    fx.answer(k5, 203, true, t0 + 16 * min1),
    fx.answer(k2, 202, true, t0 + 14 * min1),
    fx.proposal(204, pb.ProposalKind.CANCEL, 102, k5, t0 + 17 * min1),
    // zlecenie 103: anulowane przez sztab po przyjęciu przez K3
    fx.order(103, 1, t0 + 6 * min1, product: pb.Product.BLANKETS, qty: 10, from: 11, to: 4),
    fx.proposal(205, pb.ProposalKind.ADD, 103, k3, t0 + 12 * min1, position: 2),
    fx.answer(k3, 205, true, t0 + 13 * min1),
    fx.order(103, 2, t0 + 30 * min1, product: pb.Product.BLANKETS, qty: 10, from: 11, to: 4, cancelled: true),
    fx.proposal(206, pb.ProposalKind.CANCEL, 103, k3, t0 + 31 * min1),
    // przesunięcie 104 do magazynu W2, dostarczone bez potwierdzenia placówki
    fx.order(104, 1, t0 + 6 * min1, product: pb.Product.FUEL, qty: 2, from: 10, to: 11),
    fx.proposal(207, pb.ProposalKind.ADD, 104, k5, t0 + 12 * min1, position: 3),
    fx.answer(k5, 207, true, t0 + 13 * min1),
    fx.progress(k5, 104, pb.Stage.PICKED_UP, t0 + 25 * min1),
    fx.progress(k5, 104, pb.Stage.DELIVERED, t0 + 35 * min1),
    // magazyn W1: wpis, potem wydania (101 z W2, 102 nie odebrane, 104 z W1)
    fx.stock(wh10, 10, pb.Product.WATER, 40, t0 + 1 * min1),
    fx.stock(wh10, 10, pb.Product.FUEL, 10, t0 + 1 * min1),
    // utrudnienia
    fx.obs(k3, 7, t0 + 20 * min1),
    fx.obs(k5, 7, t0 + 21 * min1),
    fx.obs(k2, 7, t0 + 22 * min1, passable: true),
    fx.obs(hq, 8, t0 + 23 * min1),
    fx.obs(k3, 9, t0 + 24 * min1),
    fx.obs(k3, 9, t0 + 26 * min1), // ten sam autor drugi raz: liczy się raz
    // komunikaty
    fx.announce('Most zamknięty', t0 + 30 * min1, alarm: true),
    fx.announce('Stare', t0 + 1 * min1, ttlS: 600),
    fx.beacon(k3, t0 + 50 * min1, 52.23, 21.0),
  ]);
  return e;
}

void main() {
  const now = t0 + 55 * min1;

  group('niezależność od kolejności', () {
    test('ten sam zbiór zdarzeń w 20 losowych permutacjach daje identyczny stan', () {
      final evs = story(Fx());
      final ref = dumpAll(build(evs, now));
      // sprawdzamy, że zrzut nie jest pusty i zawiera wszystkie rodzaje widoków
      for (final m in ['site 1', 'need ', 'queue 103', 'prop ', 'stock ', 'pickup ', 'obs 7', 'ann ']) {
        expect(ref, contains(m), reason: m);
      }
      for (var i = 0; i < 20; i++) {
        final sh = [...evs]..shuffle(Random(1000 + i));
        expect(dumpAll(build(sh, now)), ref, reason: 'permutacja $i');
      }
    });

    test('powtórzone zdarzenia (ten sam autor i seq) nie zmieniają stanu', () {
      final evs = story(Fx());
      final ref = dumpAll(build(evs, now));
      expect(dumpAll(build([...evs, ...evs.reversed], now)), ref);
    });

    test('permutacje także bez nadań i z odwołaniem klucza', () {
      final fx = Fx();
      final evs = [...story(fx), fx.revoke(k5, 1, t0 + 50 * min1)];
      final ref = dumpAll(build(evs, now));
      for (var i = 0; i < 20; i++) {
        expect(dumpAll(build([...evs]..shuffle(Random(i)), now)), ref);
      }
    });
  });

  group('zlecenia i punkty', () {
    test('wyższa version wygrywa niezależnie od kolejności dotarcia', () {
      final fx = Fx();
      final v1 = fx.order(101, 1, t0, from: 10);
      final v2 = fx.order(101, 2, t0 - min1, from: 11); // nawet z niższym hlc
      for (final evs in [
        [v1, v2],
        [v2, v1],
      ]) {
        final o = build(evs, now).orders[101]!;
        expect(o.version, 2);
        expect(o.fromSite, 11);
      }
    });

    test('status punktu: wygrywa najwyższe hlc, ten sam autor — najwyższy seq', () {
      final fx = Fx();
      final site = fx.site(1, pb.SiteKind.HOSPITAL, 'S', 52.2, 21.0, t0);
      final a = fx.make(hq, (b) => b.siteStatus = pb.SiteStatusSet(siteId: 1, avail: pb.Availability.CLOSED), t0 + 100);
      final b2 = fx.grant(fac1, t0);
      final c = fx.status(fac1, 1, pb.Availability.OPEN, t0 + 200);
      for (final evs in [
        [site, a, b2, c],
        [c, b2, a, site],
      ]) {
        expect(sitesView(build(evs, now), viewerOf(k3, now)).single.avail, Availability.open);
      }
      // ten sam autor: seq 2 z niższym hlc wygrywa z seq 1 z wyższym hlc
      final s1 = fx.make(fac1, (b) => b.siteStatus = pb.SiteStatusSet(siteId: 1, avail: pb.Availability.FULL), t0 + 900, seq: 10);
      final s2 = fx.make(fac1, (b) => b.siteStatus = pb.SiteStatusSet(siteId: 1, avail: pb.Availability.LIMITED), t0 + 300, seq: 11);
      for (final evs in [
        [site, b2, s1, s2],
        [s2, s1, b2, site],
      ]) {
        final v = sitesView(build(evs, now), viewerOf(k3, now)).single;
        expect(v.avail, Availability.limited);
        expect(v.info!.at.millisecondsSinceEpoch, t0 + 300);
        expect(v.info!.authorLabel, 'Szpital Praski');
      }
    });

    test('status punktu bez SiteUpsert jest pomijany, punkt bez statusu nie ma informacji', () {
      final fx = Fx();
      final evs = [
        fx.status(hq, 77, pb.Availability.OPEN, t0),
        fx.site(1, pb.SiteKind.SHELTER, 'S', 52.2, 21.0, t0),
      ];
      final s = sitesView(build(evs, now), viewerOf(k3, now));
      expect(s.map((e) => e.id), [1]);
      expect(s.single.avail, isNull);
      expect(s.single.info, isNull);
    });
  });

  group('potrzeby', () {
    test('duplikat nie tworzy drugiego wpisu, supersedes_seq zamyka poprzednią', () {
      final fx = Fx();
      final n1 = fx.need(fac1, t0, qty: 6);
      final n2 = fx.need(fac1, t0 + min1, qty: 8, supersedes: 1);
      final g = fx.grant(fac1, t0);
      final w = build([g, n1, n1, n2, n2], now);
      expect(w.needs.length, 2);
      final v = needsView(w, viewerOf(fac1, now), (_) => null);
      expect(v.map((n) => (n.id, n.state)).toSet(), {
        ('${fac1.ah}-1', NeedState.superseded),
        ('${fac1.ah}-2', NeedState.saved),
      });
    });

    test('lista potrzeb to wyłącznie potrzeby własnej placówki, sortowana po pilności', () {
      final fx = Fx();
      final evs = [
        fx.grant(fac1, t0),
        fx.grant(fac4, t0),
        fx.need(fac1, t0, qty: 1, lasts: 1000), // normalna
        fx.need(fac1, t0, qty: 1, lasts: 100), // krytyczna
        fx.need(fac1, t0, qty: 1, lasts: 300), // wysoka
        fx.need(fac4, t0, qty: 1, lasts: 10),
      ];
      final v = needsView(build(evs, t0), viewerOf(fac1, t0), (_) => null);
      expect(v.map((n) => n.urgency), [Urgency.critical, Urgency.high, Urgency.normal]);
    });

    test('pilność rośnie z upływem czasu bez żadnego zdarzenia', () {
      final fx = Fx();
      final evs = [fx.grant(fac1, t0), fx.need(fac1, t0, lasts: 400)];
      Urgency at(int ms) => needsView(build(evs, ms), viewerOf(fac1, ms), (_) => null).single.urgency;
      expect(at(t0), Urgency.normal); // 400 min
      expect(at(t0 + 100 * min1), Urgency.high); // 300 min
      expect(at(t0 + 290 * min1), Urgency.critical); // 110 min
    });

    test('kroki osi: zapisane → dotarło do sztabu → kierowca potwierdził → w drodze → dostarczone', () {
      final fx = Fx();
      final base = [
        fx.grant(fac1, t0),
        fx.grant(k3, t0),
        fx.site(1, pb.SiteKind.HOSPITAL, 'S', 52.2, 21.0, t0),
        fx.site(10, pb.SiteKind.WAREHOUSE_SITE, 'W', 52.2, 21.0, t0),
        fx.need(fac1, t0, qty: 6),
      ];
      NeedVM need(List<st.StoredEvent> more, {DateTime? ack}) {
        final w = build([...base, ...more], now);
        return needsView(w, viewerOf(fac1, now), (m) => ack).single;
      }

      final order = fx.order(1, 1, t0 + 2 * min1, needBy: fac1, needSeq: 1);
      final prop = fx.proposal(1, pb.ProposalKind.ADD, 1, k3, t0 + 3 * min1);
      final acc = fx.answer(k3, 1, true, t0 + 4 * min1);
      final pick = fx.progress(k3, 1, pb.Stage.PICKED_UP, t0 + 5 * min1);
      final del = fx.progress(k3, 1, pb.Stage.DELIVERED, t0 + 6 * min1);
      final conf = fx.confirm(fac1, 1, 6, t0 + 7 * min1);

      var n = need([]);
      expect(n.state, NeedState.saved);
      expect(n.steps.where((s) => s.info != null).map((s) => s.state), [NeedState.saved]);
      expect(n.steps.first.info!.via, Via.nearby);

      // potwierdzenie serwera daje krok „dotarło do sztabu”
      n = need([], ack: DateTime.fromMillisecondsSinceEpoch(t0 + 60000));
      expect(n.state, NeedState.reachedHq);
      expect(n.steps[1].info!.authorLabel, 'Sztab');
      expect(n.steps[1].info!.via, Via.server);

      n = need([order]);
      expect(n.state, NeedState.reachedHq);
      expect(n.orderId, 1);
      expect(n.steps[1].info!.at.millisecondsSinceEpoch, t0 + 2 * min1);
      n = need([order, prop]);
      expect(n.state, NeedState.reachedHq);
      n = need([order, prop, acc]);
      expect(n.state, NeedState.driverConfirmed);
      expect(n.steps[2].info!.authorLabel, k3.name);
      n = need([order, prop, acc, pick]);
      expect(n.state, NeedState.onTheWay);
      n = need([order, prop, acc, pick, del]); // dostarczone przez kierowcę, placówka jeszcze nie potwierdziła
      expect(n.state, NeedState.onTheWay);
      n = need([order, prop, acc, pick, del, conf]);
      expect(n.state, NeedState.delivered);
      expect(n.steps.every((s) => s.info != null), isTrue);
      expect(n.steps.last.info!.authorLabel, fac1.name);
    });
  });

  group('kolejka kierowcy', () {
    List<st.StoredEvent> base(Fx fx) => [
          fx.grant(k3, t0),
          fx.grant(k5, t0),
          fx.site(1, pb.SiteKind.HOSPITAL, 'Szpital Praski', 52.25, 21.03, t0, contact: 'dyżurny'),
          fx.site(10, pb.SiteKind.WAREHOUSE_SITE, 'W1', 52.22, 20.95, t0),
          fx.order(101, 1, t0 + min1, from: 10, to: 1),
        ];

    test('Proposal bez ProposalAnswer nie zmienia kolejki; trafia do proposals', () {
      final fx = Fx();
      final evs = [...base(fx), fx.proposal(1, pb.ProposalKind.ADD, 101, k3, t0 + 2 * min1)];
      final w = build(evs, now);
      expect(queueView(w, viewerOf(k3, now)), isEmpty);
      final p = proposalsView(w, viewerOf(k3, now)).single;
      expect((p.proposalId, p.kind, p.orderId), (1, ProposalKind.add, 101));
      expect(p.from.name, 'W1');
      expect(p.to.name, 'Szpital Praski');
      expect(proposalsView(w, viewerOf(k5, now)), isEmpty); // cudza propozycja
    });

    test('kolejka powstaje wyłącznie z przyjęcia przez kierowcę; odrzucenie nic nie dodaje', () {
      final fx = Fx();
      final prop = fx.proposal(1, pb.ProposalKind.ADD, 101, k3, t0 + 2 * min1);
      final evs = [...base(fx), prop];
      final acc = build([...evs, fx.answer(k3, 1, true, t0 + 3 * min1)], now, viewer: k3);
      final q = queueView(acc, viewerOf(k3, now)).single;
      expect(q.orderId, 101);
      expect(q.stage, QueueStage.confirmed);
      expect(q.contact, 'dyżurny');
      expect(q.history.map((h) => h.text), contains('Przyjąłeś propozycję')); // własna odpowiedź w 2. osobie
      expect(proposalsView(acc, viewerOf(k3, now)), isEmpty);

      final rej = build([...evs, fx.answer(k3, 1, false, t0 + 3 * min1)], now);
      expect(queueView(rej, viewerOf(k3, now)), isEmpty);
      expect(proposalsView(rej, viewerOf(k3, now)), isEmpty);
      expect(rej.orders[101]!.state, OrderState.unassigned);
    });

    test('OrderSet CANCELLED nie usuwa pozycji; usuwa ją dopiero przyjęta propozycja CANCEL', () {
      final fx = Fx();
      final evs = [
        ...base(fx),
        fx.proposal(1, pb.ProposalKind.ADD, 101, k3, t0 + 2 * min1),
        fx.answer(k3, 1, true, t0 + 3 * min1),
        fx.order(101, 2, t0 + 10 * min1, from: 10, to: 1, cancelled: true),
      ];
      var w = build(evs, now);
      expect(queueView(w, viewerOf(k3, now)).single.cancelProposalId, isNull);
      expect(w.orders[101]!.state, OrderState.confirmed);

      final cancel = fx.proposal(2, pb.ProposalKind.CANCEL, 101, k3, t0 + 11 * min1);
      w = build([...evs, cancel], now);
      expect(queueView(w, viewerOf(k3, now)).single.cancelProposalId, 2); // baner „Sztab prosi o anulowanie”
      final p = proposalsView(w, viewerOf(k3, now)).single;
      expect((p.kind, p.proposalId, p.why), (ProposalKind.cancel, 2, 'Sztab anulował zlecenie.'));

      // „Zostaw”: kolejka bez zmian, propozycja zamknięta
      w = build([...evs, cancel, fx.answer(k3, 2, false, t0 + 12 * min1)], now);
      expect(queueView(w, viewerOf(k3, now)).single.cancelProposalId, isNull);
      expect(proposalsView(w, viewerOf(k3, now)), isEmpty);

      // „Usuń z kolejki”
      w = build([...evs, cancel, fx.answer(k3, 2, true, t0 + 12 * min1)], now);
      expect(queueView(w, viewerOf(k3, now)), isEmpty);
      expect(w.orders[101]!.state, OrderState.cancelled);
    });

    test('propozycja ADD do zlecenia anulowanego przed przyjęciem znika z listy', () {
      final fx = Fx();
      final evs = [
        ...base(fx),
        fx.proposal(1, pb.ProposalKind.ADD, 101, k3, t0 + 2 * min1),
        fx.order(101, 2, t0 + 3 * min1, from: 10, to: 1, cancelled: true),
      ];
      expect(proposalsView(build(evs, now), viewerOf(k3, now)), isEmpty);
    });

    test('dwie akceptacje po zdublowaniu: wygrywa niższe hlc, przegrany ma propozycję anulowania', () {
      final fx = Fx();
      final evs = [
        ...base(fx),
        fx.proposal(1, pb.ProposalKind.ADD, 101, k3, t0 + 2 * min1),
        fx.proposal(2, pb.ProposalKind.ADD, 101, k5, t0 + 3 * min1),
        fx.answer(k5, 2, true, t0 + 6 * min1), // późniejsza, dotarła pierwsza
        fx.answer(k3, 1, true, t0 + 4 * min1),
        fx.proposal(3, pb.ProposalKind.CANCEL, 101, k5, t0 + 7 * min1),
      ];
      final w = build(evs, now);
      expect(w.orders[101]!.holders.map((h) => h.vehicle), [3, 5]);
      expect(w.orders[101]!.vehicle, 3);
      expect(queueView(w, viewerOf(k3, now)).single.cancelProposalId, isNull);
      final loser = queueView(w, viewerOf(k5, now)).single;
      expect(loser.cancelProposalId, 3);
      final p = proposalsView(w, viewerOf(k5, now)).single;
      expect(p.kind, ProposalKind.cancel);
      expect(p.why, 'Zlecenie przejął pojazd K3.');
      // przegrany przyjmuje anulowanie: kolejka K5 pusta, K3 zostaje
      final w2 = build([...evs, fx.answer(k5, 3, true, t0 + 8 * min1)], now);
      expect(queueView(w2, viewerOf(k5, now)), isEmpty);
      expect(queueView(w2, viewerOf(k3, now)), hasLength(1));
    });

    test('remis hlc rozstrzyga niższy autor', () {
      final fx = Fx();
      final evs = [
        ...base(fx),
        fx.proposal(1, pb.ProposalKind.ADD, 101, k3, t0 + 2 * min1),
        fx.proposal(2, pb.ProposalKind.ADD, 101, k5, t0 + 2 * min1),
        fx.answer(k3, 1, true, t0 + 5 * min1),
        fx.answer(k5, 2, true, t0 + 5 * min1),
      ];
      final w = build(evs, now);
      final lower = k3.ah.compareTo(k5.ah) < 0 ? 3 : 5;
      expect(w.orders[101]!.vehicle, lower);
    });

    test('postęp: etapy nie cofają się; dostarczone usuwa pozycję z kolejki', () {
      final fx = Fx();
      final head = [
        ...base(fx),
        fx.proposal(1, pb.ProposalKind.ADD, 101, k3, t0 + 2 * min1),
        fx.answer(k3, 1, true, t0 + 3 * min1),
      ];
      final pick = fx.progress(k3, 101, pb.Stage.PICKED_UP, t0 + 4 * min1);
      final del = fx.progress(k3, 101, pb.Stage.DELIVERED, t0 + 5 * min1);
      final late = fx.progress(k3, 101, pb.Stage.PICKED_UP, t0 + 6 * min1);
      var w = build([...head, pick], now);
      expect(queueView(w, viewerOf(k3, now)).single.stage, QueueStage.pickedUp);
      for (final evs in [
        [pick, del, late],
        [late, del, pick],
        [del, pick, late],
      ]) {
        w = build([...head, ...evs], now);
        expect(w.orders[101]!.stage, 2);
        expect(w.orders[101]!.state, OrderState.delivered);
        expect(queueView(w, viewerOf(k3, now)), isEmpty);
      }
      // sama dostawa (bez „odebrano”) też liczy się jako odbiór — etapy tylko rosną
      w = build([...head, del], now);
      expect(w.orders[101]!.state, OrderState.delivered);
    });

    test('postęp tylko od kierowcy, który przyjął zlecenie', () {
      final fx = Fx();
      final head = [
        ...base(fx),
        fx.proposal(1, pb.ProposalKind.ADD, 101, k3, t0 + 2 * min1),
        fx.answer(k3, 1, true, t0 + 3 * min1),
      ];
      final w = build([...head, fx.progress(k5, 101, pb.Stage.PICKED_UP, t0 + 4 * min1)], now);
      expect(w.orders[101]!.stage, 0);
      expect(queueView(w, viewerOf(k3, now)).single.stage, QueueStage.confirmed);
    });

    test('ProposalAnswer od kierowcy innego pojazdu niż w propozycji nie zmienia stanu', () {
      final fx = Fx();
      final evs = [
        ...base(fx),
        fx.proposal(1, pb.ProposalKind.ADD, 101, k3, t0 + 2 * min1),
        fx.answer(k5, 1, true, t0 + 3 * min1),
      ];
      final w = build(evs, now);
      expect(w.orders[101]!.state, OrderState.awaitingDriver);
      expect(queueView(w, viewerOf(k5, now)), isEmpty);
      expect(queueView(w, viewerOf(k3, now)), isEmpty);
      expect(proposalsView(w, viewerOf(k3, now)), hasLength(1));
      // odpowiedź od autora bez nadania kierowcy także nie liczy się
      final w2 = build([...evs, fx.answer(fac1, 1, true, t0 + 4 * min1)], now);
      expect(w2.orders[101]!.state, OrderState.awaitingDriver);
    });

    test('pozycje kolejki układa position z propozycji, potem czas przyjęcia', () {
      final fx = Fx();
      final evs = [
        ...base(fx),
        fx.order(102, 1, t0 + min1, from: 10, to: 1),
        fx.order(103, 1, t0 + min1, from: 10, to: 1),
        fx.proposal(1, pb.ProposalKind.ADD, 101, k3, t0 + 2 * min1, position: 2),
        fx.proposal(2, pb.ProposalKind.ADD, 102, k3, t0 + 2 * min1, position: 1),
        fx.proposal(3, pb.ProposalKind.ADD, 103, k3, t0 + 2 * min1, position: 2),
        fx.answer(k3, 1, true, t0 + 9 * min1),
        fx.answer(k3, 2, true, t0 + 8 * min1),
        fx.answer(k3, 3, true, t0 + 3 * min1),
      ];
      expect(queueView(build(evs, now), viewerOf(k3, now)).map((q) => q.orderId), [102, 103, 101]);
    });
  });

  group('ścieżka stanów zlecenia (rozdz. 04 §7, widoczna z telefonu)', () {
    test('unassigned → awaiting_driver → confirmed → picked_up → delivered → closed', () {
      final fx = Fx();
      final head = [
        fx.grant(k3, t0),
        fx.grant(fac1, t0),
        fx.site(1, pb.SiteKind.HOSPITAL, 'S', 52.2, 21.0, t0),
        fx.site(10, pb.SiteKind.WAREHOUSE_SITE, 'W', 52.2, 21.0, t0),
      ];
      final steps = [
        fx.order(1, 1, t0 + min1), // unassigned (oferty są w zakresie serwer: telefon ich nie widzi)
        fx.proposal(1, pb.ProposalKind.ADD, 1, k3, t0 + 2 * min1), // awaiting_driver
        fx.answer(k3, 1, true, t0 + 3 * min1), // confirmed
        fx.progress(k3, 1, pb.Stage.PICKED_UP, t0 + 4 * min1), // picked_up
        fx.progress(k3, 1, pb.Stage.DELIVERED, t0 + 5 * min1), // delivered
        fx.confirm(fac1, 1, 6, t0 + 6 * min1), // closed
      ];
      const expected = [
        OrderState.unassigned,
        OrderState.awaitingDriver,
        OrderState.confirmed,
        OrderState.pickedUp,
        OrderState.delivered,
        OrderState.closed,
      ];
      for (var i = 0; i < steps.length; i++) {
        final w = build([...head, ...steps.take(i + 1)], now);
        expect(w.orders[1]!.state, expected[i], reason: 'krok $i');
      }
    });

    test('odmowa kierowcy: zlecenie wraca do unassigned, nowa propozycja dla innego pojazdu', () {
      final fx = Fx();
      final head = [
        fx.grant(k3, t0),
        fx.grant(k5, t0),
        fx.site(1, pb.SiteKind.HOSPITAL, 'S', 52.2, 21.0, t0),
        fx.site(10, pb.SiteKind.WAREHOUSE_SITE, 'W', 52.2, 21.0, t0),
        fx.order(1, 1, t0 + min1),
        fx.proposal(1, pb.ProposalKind.ADD, 1, k3, t0 + 2 * min1),
        fx.answer(k3, 1, false, t0 + 3 * min1),
      ];
      var w = build(head, now);
      expect(w.orders[1]!.state, OrderState.unassigned);
      expect(proposalsView(w, viewerOf(k3, now)), isEmpty);
      w = build([...head, fx.proposal(2, pb.ProposalKind.ADD, 1, k5, t0 + 4 * min1)], now);
      expect(w.orders[1]!.state, OrderState.awaitingDriver);
      expect(proposalsView(w, viewerOf(k5, now)).single.proposalId, 2);
      expect(proposalsView(w, viewerOf(k3, now)), isEmpty);
    });

    test('odmowa spedytora (zakres serwer) niczego nie zmienia na telefonie: zlecenie czeka na ADD', () {
      final fx = Fx();
      final w = build([
        fx.grant(k3, t0),
        fx.site(1, pb.SiteKind.HOSPITAL, 'S', 52.2, 21.0, t0),
        fx.order(1, 1, t0 + min1, from: 10),
        fx.order(1, 2, t0 + 5 * min1, from: 11), // nowy przydział po odmowie
      ], now);
      expect(w.orders[1]!.state, OrderState.unassigned);
      expect(w.orders[1]!.fromSite, 11);
      expect(queueView(w, viewerOf(k3, now)), isEmpty);
    });

    test('wygasła propozycja ADD (CANCEL po niej bez odpowiedzi) nie czeka na decyzję', () {
      final fx = Fx();
      final w = build([
        fx.grant(k3, t0),
        fx.site(1, pb.SiteKind.HOSPITAL, 'S', 52.2, 21.0, t0),
        fx.order(1, 1, t0 + min1),
        fx.proposal(1, pb.ProposalKind.ADD, 1, k3, t0 + 2 * min1),
        fx.proposal(2, pb.ProposalKind.CANCEL, 1, k3, t0 + 3 * min1),
      ], now);
      expect(proposalsView(w, viewerOf(k3, now)), isEmpty);
      expect(w.orders[1]!.state, OrderState.unassigned);
    });
  });

  group('wyjaśnienie z kodów Why w propozycji', () {
    test('zdanie składane z nazw w nadaniach kluczy', () {
      final fx = Fx();
      final evs = [
        fx.grant(k3, t0),
        fx.grant(k5, t0),
        fx.grant(disp2, t0),
        fx.site(1, pb.SiteKind.HOSPITAL, 'Szpital Praski', 52.2, 21.0, t0),
        fx.site(11, pb.SiteKind.WAREHOUSE_SITE, 'W2', 52.2, 21.0, t0),
        fx.order(1, 1, t0 + min1, from: 11),
        fx.proposal(1, pb.ProposalKind.ADD, 1, k3, t0 + 2 * min1,
            why: pb.Why(code: pb.WhyCode.FASTEST, altVehicleId: 5, deltaMin: 12, freeUnits: 4, critical: true, farSource: true, sourceSite: 11)),
      ];
      final p = proposalsView(build(evs, now, vehicleCarrier: {3: 2, 5: 1}), viewerOf(k3, now)).single;
      expect(p.why, 'K3 (SpedPol): dostawa o 12 min szybciej niż K5, wolne 4 j.ł., zlecenie krytyczne; towar z W2');
      // bez tabeli pojazd -> przewoźnik zdanie jest krótsze, ale nadal poprawne
      final p2 = proposalsView(build(evs, now), viewerOf(k3, now)).single;
      expect(p2.why, startsWith('K3: dostawa o 12 min szybciej niż K5'));
    });

    test('każdy kod Why ma szablon z rozdz. 04 §6', () {
      final names = Names(
        {11: SiteRt(id: 11, kind: SiteKind.warehouse, name: 'W2', lat: 0, lon: 0, contact: '')},
        {3: 'K3', 5: 'K5'},
        {1: 'TransMaz', 2: 'SpedPol'},
        {3: 2, 5: 1},
      );
      String s(pb.Why w) => whySentence(w, 3, names);
      expect(s(pb.Why(code: pb.WhyCode.FASTEST, altVehicleId: 5, deltaMin: 12, freeUnits: 4, critical: true)),
          'K3 (SpedPol): dostawa o 12 min szybciej niż K5, wolne 4 j.ł., zlecenie krytyczne');
      expect(s(pb.Why(code: pb.WhyCode.FASTEST, altVehicleId: 5, deltaMin: 3, freeUnits: 1)),
          'K3 (SpedPol): dostawa o 3 min szybciej niż K5, wolne 1 j.ł.');
      expect(s(pb.Why(code: pb.WhyCode.ONLY_CAPACITY, freeUnits: 6)), 'K3: jedyny pojazd z wolną pojemnością 6 j.ł.');
      expect(s(pb.Why(code: pb.WhyCode.AFTER_REFUSAL, refusedCarrierId: 1)),
          'K3 (SpedPol): TransMaz odmówił; zaakceptowane trasy bez zmian');
      expect(s(pb.Why(code: pb.WhyCode.UNCHANGED)), 'K3: bez zmian względem poprzedniego planu');
      expect(s(pb.Why(code: pb.WhyCode.ONLY_AVAILABLE)), 'K3: jedyny dostępny pojazd');
      expect(s(pb.Why(code: pb.WhyCode.UNCHANGED, farSource: true, sourceSite: 11)),
          'K3: bez zmian względem poprzedniego planu; towar z W2');
      expect(s(pb.Why(code: pb.WhyCode.UNCHANGED, farSource: true)), 'K3: bez zmian względem poprzedniego planu'); // źródło 0
      expect(s(pb.Why()), '');
    });
  });

  group('utrudnienia: wiarygodność (spec 06 §4)', () {
    ObstructionVM only(List<st.StoredEvent> evs, {int at = t0 + 30 * min1, int edge = 7}) =>
        obstructionsView(build(evs, at), viewerOf(k3, at), null).singleWhere((o) => o.edgeId == edge);

    test('wartości z tabeli', () {
      final fx = Fx();
      final grants = [fx.grant(k1, t0), fx.grant(k2, t0), fx.grant(k3, t0), fx.grant(k4, t0)];
      final o1 = only([...grants, fx.obs(k1, 7, t0)]);
      expect((o1.credibility, o1.level, o1.blocksRouting, o1.confirmations), (0.5, CredibilityLevel.unconfirmed, true, 1));
      final o2 = only([...grants, fx.obs(k1, 7, t0), fx.obs(k2, 7, t0)]);
      expect((o2.credibility, o2.level, o2.blocksRouting), (0.75, CredibilityLevel.probable, true));
      final o3 = only([...grants, fx.obs(k1, 7, t0), fx.obs(k2, 7, t0), fx.obs(k3, 7, t0)]);
      expect((o3.credibility, o3.level), (0.875, CredibilityLevel.confirmed));
      final oh = only([...grants, fx.obs(hq, 7, t0)]);
      expect((oh.credibility, oh.level), (1.0, CredibilityLevel.confirmed));
      final oc = only([...grants, fx.obs(k1, 7, t0), fx.obs(k2, 7, t0), fx.obs(k3, 7, t0, passable: true)]);
      expect(oc.credibility, closeTo(0.375, 1e-12));
      expect((oc.level, oc.blocksRouting, oc.confirmations, oc.denials), (CredibilityLevel.unconfirmed, false, 2, 1));
    });

    test('ten sam autor dwa razy liczy się raz; ostatnia obserwacja autora (wg seq) rozstrzyga', () {
      final fx = Fx();
      final g = [fx.grant(k1, t0), fx.grant(k2, t0)];
      final o = only([...g, fx.obs(k1, 7, t0), fx.obs(k1, 7, t0 + min1)]);
      expect((o.credibility, o.confirmations), (0.5, 1));
      // K1 zmienia zdanie: „przejezdne” po „nieprzejezdne” — odcinek znika z listy (brak obserwacji blokujących)
      final evs = [...g, fx.obs(k1, 7, t0), fx.obs(k1, 7, t0 + min1, passable: true)];
      expect(obstructionsView(build(evs, t0 + 5 * min1), viewerOf(k3, t0), null), isEmpty);
      // moja ocena (myVote)
      final mine = fx.obs(k3, 7, t0 + min1, passable: true);
      final v = obstructionsView(build([...g, fx.grant(k3, t0), fx.obs(k1, 7, t0), fx.obs(k2, 7, t0), mine], t0 + 5 * min1),
              viewerOf(k3, t0 + 5 * min1), null)
          .single;
      expect(v.myVote, false); // zgłosiłem „przejezdne”
      final v2 = obstructionsView(build([...g, fx.obs(k1, 7, t0), fx.obs(k2, 7, t0)], t0 + 5 * min1), viewerOf(k3, t0), null).single;
      expect(v2.myVote, isNull);
      final v3 = obstructionsView(build([...g, fx.obs(k1, 7, t0), fx.obs(k2, 7, t0)], t0 + 5 * min1), viewerOf(k1, t0), null).single;
      expect(v3.myVote, true);
    });

    test('wygaśnięcie obserwacji obniża wynik; granica wygasa; po wszystkich odcinek znika', () {
      final fx = Fx();
      final evs = [
        fx.grant(k1, t0),
        fx.grant(k2, t0),
        fx.obs(k1, 7, t0, ttlS: 600),
        fx.obs(k2, 7, t0 + 5 * min1, ttlS: 7200),
      ];
      double c(int at) => only(evs, at: at).credibility;
      expect(c(t0 + 6 * min1), 0.75);
      expect(c(t0 + 9 * min1 + 59000), 0.75);
      expect(c(t0 + 10 * min1), 0.5); // K1 wygasło dokładnie teraz
      expect(only(evs, at: t0 + 10 * min1).expiresAt.millisecondsSinceEpoch, t0 + 5 * min1 + 7200 * 1000);
      expect(obstructionsView(build(evs, t0 + 5 * min1 + 7200 * 1000), viewerOf(k3, t0), null), isEmpty);
    });

    test('autor bez nadania to sztab (zaufanie 1.0); aktor bez uprawnień nie dokłada zaufania', () {
      final fx = Fx();
      final o = only([fx.obs(hq, 7, t0)]);
      expect(o.credibility, 1.0);
      final o2 = only([fx.grant(fac1, t0), fx.obs(fac1, 7, t0), fx.grant(k1, t0), fx.obs(k1, 7, t0)]);
      expect(o2.credibility, 0.5);
    });
  });

  group('wygasanie i unieważnienia', () {
    test('wygasłe zdarzenie nie wpływa na projekcję (komunikat 600 s)', () {
      final fx = Fx();
      final evs = [fx.announce('stary', t0, ttlS: 600), fx.announce('nowy', t0 + min1, ttlS: 0)];
      List<String> at(int ms) => announcementsView(build(evs, ms)).map((a) => a.text).toList();
      expect(at(t0 + 9 * min1), ['nowy', 'stary']); // najnowszy pierwszy
      expect(at(t0 + 10 * min1), ['nowy']);
    });

    test('KeyRevoked: zdarzenia autora o seq > last_valid_seq znikają, wcześniejsze zostają', () {
      final fx = Fx();
      final evs = [
        fx.grant(k3, t0),
        fx.obs(k3, 7, t0),
        fx.obs(k3, 8, t0 + 1),
        fx.obs(k3, 9, t0 + 2),
        fx.revoke(k3, 2, t0 + 3),
      ];
      final o = obstructionsView(build(evs, t0 + min1), viewerOf(k3, t0), null);
      expect(o.map((e) => e.edgeId), [7, 8]);
    });
  });

  group('magazyn własny: ostatni wpis − wydania', () {
    List<st.StoredEvent> head(Fx fx) => [
          fx.grant(k3, t0),
          fx.grant(wh10, t0),
          fx.grant(wh11, t0),
          fx.site(1, pb.SiteKind.HOSPITAL, 'S', 52.2, 21.0, t0),
          fx.site(10, pb.SiteKind.WAREHOUSE_SITE, 'W1', 52.2, 20.9, t0),
          fx.site(11, pb.SiteKind.WAREHOUSE_SITE, 'W2', 52.2, 21.0, t0),
          fx.order(1, 1, t0 + 2 * min1, qty: 6, from: 10, to: 1),
        ];

    StockVM? water(World w, Actor who) =>
        stockView(w, viewerOf(who, now), (_) => null).where((s) => s.product == Product.water).firstOrNull;

    test('stan = wpis − wydania; rezerwacja od propozycji do odbioru; dostępne = stan − zarezerwowane', () {
      final fx = Fx();
      final set = fx.stock(wh10, 10, pb.Product.WATER, 40, t0 + min1);
      final prop = fx.proposal(1, pb.ProposalKind.ADD, 1, k3, t0 + 3 * min1);
      final acc = fx.answer(k3, 1, true, t0 + 4 * min1);
      final pick = fx.progress(k3, 1, pb.Stage.PICKED_UP, t0 + 5 * min1);

      var s = water(build([...head(fx), set], now), wh10)!;
      expect((s.qty, s.reserved, s.available), (40, 0, 40));
      expect(s.info.authorLabel, wh10.name);
      s = water(build([...head(fx), set, prop], now), wh10)!;
      expect((s.qty, s.reserved, s.available), (40, 6, 34));
      s = water(build([...head(fx), set, prop, acc], now), wh10)!;
      expect((s.qty, s.reserved, s.available), (40, 6, 34));
      s = water(build([...head(fx), set, prop, acc, pick], now), wh10)!;
      expect((s.qty, s.reserved, s.available), (34, 0, 34)); // odbiór: stan maleje, rezerwacja znika
    });

    test('StockSet po wydaniach ustawia stan bezwzględny; wcześniejsze wydania nie są odejmowane drugi raz', () {
      final fx = Fx();
      final evs = [
        ...head(fx),
        fx.stock(wh10, 10, pb.Product.WATER, 40, t0 + min1),
        fx.proposal(1, pb.ProposalKind.ADD, 1, k3, t0 + 3 * min1),
        fx.answer(k3, 1, true, t0 + 4 * min1),
        fx.progress(k3, 1, pb.Stage.PICKED_UP, t0 + 5 * min1),
        fx.stock(wh10, 10, pb.Product.WATER, 30, t0 + 10 * min1), // inwentaryzacja po wydaniu
      ];
      expect(water(build(evs, now), wh10)!.qty, 30);
      // wpis starszy niż wydanie: wydanie się liczy
      final evs2 = [...evs.take(evs.length - 1), fx.stock(wh10, 10, pb.Product.WATER, 30, t0 + 4 * min1 + 1)];
      expect(water(build(evs2, now), wh10)!.qty, 24);
    });

    test('stan nie schodzi poniżej zera; wiersze tylko dla własnego magazynu i produktów z wpisem', () {
      final fx = Fx();
      final evs = [
        ...head(fx),
        fx.stock(wh10, 10, pb.Product.WATER, 2, t0 + min1),
        fx.stock(wh11, 11, pb.Product.WATER, 99, t0 + min1),
        fx.proposal(1, pb.ProposalKind.ADD, 1, k3, t0 + 3 * min1),
        fx.answer(k3, 1, true, t0 + 4 * min1),
        fx.progress(k3, 1, pb.Stage.PICKED_UP, t0 + 5 * min1),
      ];
      final w = build(evs, now);
      expect(water(w, wh10)!.qty, 0);
      expect(water(w, wh11)!.qty, 99);
      expect(stockView(w, viewerOf(wh10, now), (_) => null), hasLength(1));
      expect(stockView(w, viewerOf(k3, now), (_) => null), isEmpty);
    });

    test('przesunięcie: po „Dostarczono” stan magazynu docelowego rośnie, zlecenie zamyka się bez placówki', () {
      final fx = Fx();
      final evs = [
        ...head(fx),
        fx.order(2, 1, t0 + 2 * min1, product: pb.Product.FUEL, qty: 3, from: 10, to: 11),
        fx.stock(wh10, 10, pb.Product.FUEL, 10, t0 + min1),
        fx.stock(wh11, 11, pb.Product.FUEL, 5, t0 + min1),
        fx.proposal(2, pb.ProposalKind.ADD, 2, k3, t0 + 3 * min1),
        fx.answer(k3, 2, true, t0 + 4 * min1),
        fx.progress(k3, 2, pb.Stage.PICKED_UP, t0 + 5 * min1),
        fx.progress(k3, 2, pb.Stage.DELIVERED, t0 + 6 * min1),
      ];
      final w = build(evs, now);
      expect(w.orders[2]!.state, OrderState.closed);
      StockVM fuel(Actor a) => stockView(w, viewerOf(a, now), (_) => null).singleWhere((s) => s.product == Product.fuel);
      expect(fuel(wh10).qty, 7);
      expect(fuel(wh11).qty, 8);
    });

    test('Do wydania: stany zarezerwowane → w drodze po odbiór → odebrane', () {
      final fx = Fx();
      final h = head(fx);
      PickupVM? p(List<st.StoredEvent> more) =>
          pickupsView(build([...h, ...more], now), viewerOf(wh10, now), (_) => null).firstOrNull;
      expect(p([]), isNull); // zlecenie bez pojazdu
      final prop = fx.proposal(1, pb.ProposalKind.ADD, 1, k3, t0 + 3 * min1);
      final acc = fx.answer(k3, 1, true, t0 + 4 * min1);
      final pick = fx.progress(k3, 1, pb.Stage.PICKED_UP, t0 + 5 * min1);
      expect(p([prop])!.state, PickupState.reserved);
      final e = p([prop, acc])!;
      expect((e.state, e.vehicleName, e.to.name, e.qty), (PickupState.enRoute, 'K3', 'S', 6));
      expect(p([prop, acc, pick])!.state, PickupState.pickedUp);
      expect(pickupsView(build([...h, prop, acc], now), viewerOf(wh11, now), (_) => null), isEmpty); // cudzy magazyn
      expect(pickupsView(build([...h, prop, acc], now), viewerOf(k3, now), (_) => null), isEmpty);
    });
  });

  group('punkty i komunikaty dla widza', () {
    test('mieszkaniec nie widzi magazynów; odległość tylko ze znanej pozycji', () {
      final fx = Fx();
      final evs = [
        fx.site(1, pb.SiteKind.HOSPITAL, 'S', 52.25, 21.03, t0),
        fx.site(10, pb.SiteKind.WAREHOUSE_SITE, 'W1', 52.22, 20.95, t0),
      ];
      final w = build(evs, now);
      final resident = Viewer(role: Role.resident, subject: 0, author: hq.author, nowMs: now, pos: const GeoPoint(52.25, 21.0));
      final s = sitesView(w, resident);
      expect(s.map((e) => e.id), [1]);
      expect(s.single.distanceM, closeTo(2060, 60));
      expect(sitesView(w, viewerOf(k3, now)).map((e) => e.id), [1, 10]);
      expect(sitesView(w, viewerOf(k3, now)).first.distanceM, isNull);
    });

    test('komunikaty: alarm, wiek i źródło', () {
      final fx = Fx();
      final a = announcementsView(build([fx.announce('Most', t0, alarm: true)], t0 + min1)).single;
      expect((a.text, a.alarm, a.info.authorLabel, a.info.at.millisecondsSinceEpoch), ('Most', true, 'Sztab', t0));
    });
  });

  group('tożsamość z nadań', () {
    test('rola z KeyGrant; bez nadania i po KeyRevoked — mieszkaniec', () {
      final fx = Fx();
      final g = fx.grant(k3, t0);
      final id = identityView(build([g], now, vehicleCarrier: {3: 2}), k3.author, 'ABCD');
      expect((id.role, id.name, id.subjectId, id.grantedBy, id.deviceCode), (Role.driver, k3.name, 3, 'sztab', 'ABCD'));
      expect(identityView(build([], now), k3.author, 'ABCD').role, Role.resident);
      expect(identityView(build([g, fx.revoke(k3, 0, t0 + 1)], now), k3.author, 'ABCD').role, Role.resident);
      expect(identityView(build([fx.grant(disp2, t0)], now), disp2.author, '').role, Role.resident); // spedytor: bez widoków
      // nazwa przewoźnika z nadania spedytora
      final org = identityView(build([g, fx.grant(disp2, t0)], now, vehicleCarrier: {3: 2}), k3.author, '');
      expect(org.orgName, 'SpedPol');
    });

    test('dla tego samego klucza obowiązuje nadanie o najniższym seq (jak Trust)', () {
      final fx = Fx();
      final first = fx.make(hq, (b) => b.keyGrant = pb.KeyGrant(pubkey: k3.pubkey, role: pb.Role.DRIVER, subjectId: 3, name: 'K3'), t0, seq: 1);
      final later = fx.make(hq, (b) => b.keyGrant = pb.KeyGrant(pubkey: k3.pubkey, role: pb.Role.FACILITY, subjectId: 9, name: 'X'), t0 + 5, seq: 2);
      for (final evs in [
        [first, later],
        [later, first],
      ]) {
        expect(identityView(build(evs, now), k3.author, '').role, Role.driver);
      }
    });
  });

  group('pozycje pojazdów', () {
    test('ostatnia niewygasła pozycja na pojazd', () {
      final fx = Fx();
      final evs = [
        fx.grant(k3, t0),
        fx.beacon(k3, t0, 52.1, 21.0),
        fx.beacon(k3, t0 + min1, 52.2, 21.1),
      ];
      expect(build(evs, t0 + 2 * min1).beacons[3]!.lat, 52.2);
      expect(build(evs, t0 + 11 * min1 - 1).beacons[3]!.lat, 52.2); // drugi wygasa o t0+11min (granica wygasa)
      expect(build(evs, t0 + 11 * min1).beacons, isEmpty);
    });
  });
}
