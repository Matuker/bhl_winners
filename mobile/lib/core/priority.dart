// Klasy priorytetu, zakresy, rodzaje, TTL (spec 03 §2, §6).
import '../gen/sztafeta.pb.dart';
import 'hlc.dart';

enum Scope { mesh, direct, server }

/// Numer pola oneof `EventBody.payload`; 0 gdy brak.
int kindOf(EventBody b) {
  switch (b.whichPayload()) {
    case EventBody_Payload.keyGrant:
      return 10;
    case EventBody_Payload.keyRevoked:
      return 11;
    case EventBody_Payload.siteUpsert:
      return 12;
    case EventBody_Payload.siteStatus:
      return 13;
    case EventBody_Payload.need:
      return 14;
    case EventBody_Payload.order:
      return 15;
    case EventBody_Payload.proposal:
      return 17;
    case EventBody_Payload.proposalAnswer:
      return 18;
    case EventBody_Payload.orderProgress:
      return 19;
    case EventBody_Payload.deliveryConfirmed:
      return 20;
    case EventBody_Payload.obstruction:
      return 21;
    case EventBody_Payload.chat:
      return 23;
    case EventBody_Payload.announcement:
      return 24;
    case EventBody_Payload.beacon:
      return 25;
    case EventBody_Payload.stockSet:
      return 40;
    case EventBody_Payload.offerIssued:
      return 41;
    case EventBody_Payload.offerAnswered:
      return 42;
    case EventBody_Payload.vehicleAvail:
      return 43;
    case EventBody_Payload.notSet:
      return 0;
  }
}

/// Klasa transmisji (0 najpierw); zakres „serwer” dostaje 9.
int classOf(EventBody b) {
  switch (b.whichPayload()) {
    case EventBody_Payload.keyGrant:
    case EventBody_Payload.keyRevoked:
      return 0;
    case EventBody_Payload.siteUpsert:
    case EventBody_Payload.siteStatus:
      return 3;
    case EventBody_Payload.need:
      return (b.need.lifeThreat || b.need.lastsMin <= 120) ? 0 : 1;
    case EventBody_Payload.order:
      return b.order.critical ? 0 : 1;
    case EventBody_Payload.proposal:
    case EventBody_Payload.proposalAnswer:
    case EventBody_Payload.orderProgress:
    case EventBody_Payload.deliveryConfirmed:
      return 1;
    case EventBody_Payload.obstruction:
      return 2;
    case EventBody_Payload.announcement:
      return b.announcement.alarm ? 0 : 3;
    case EventBody_Payload.chat:
      return 4;
    case EventBody_Payload.beacon:
      return 5;
    case EventBody_Payload.stockSet:
      return 1;
    case EventBody_Payload.offerIssued:
    case EventBody_Payload.offerAnswered:
    case EventBody_Payload.vehicleAvail:
    case EventBody_Payload.notSet:
      return 9;
  }
}

Scope scopeOf(EventBody b) {
  switch (b.whichPayload()) {
    case EventBody_Payload.stockSet:
      return Scope.direct;
    case EventBody_Payload.offerIssued:
    case EventBody_Payload.offerAnswered:
    case EventBody_Payload.vehicleAvail:
      return Scope.server;
    default:
      return Scope.mesh;
  }
}

/// Domyślny TTL w sekundach (0 = bez wygasania).
int defaultTtlS(EventBody b, {required bool demo}) {
  switch (b.whichPayload()) {
    case EventBody_Payload.obstruction:
      return demo ? 600 : 7200;
    case EventBody_Payload.announcement:
    case EventBody_Payload.chat:
      return 86400;
    case EventBody_Payload.beacon:
      return 600;
    default:
      return 0;
  }
}

/// `now >= wall_ms(hlc) + ttl*1000` oznacza wygaśnięcie; ttl 0 = nigdy.
bool isExpired(Hlc hlc, int ttlS, int nowMs) =>
    ttlS > 0 && nowMs >= hlc.wallMs + ttlS * 1000;
