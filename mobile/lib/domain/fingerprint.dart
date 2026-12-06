// Odcisk zawartości modeli widoków (kontrakt nie ma `==`): strumień emituje tylko przy zmianie odcisku.
import '../contracts/models.dart';

/// Tekstowy odcisk wartości widoku (listy, modele, `null`). Równe treści dają równe odciski.
String fingerprint(Object? v) {
  final b = StringBuffer();
  _w(b, v);
  return b.toString();
}

void _dt(StringBuffer b, DateTime? d) => b.write(d == null ? '-' : d.millisecondsSinceEpoch);

void _geo(StringBuffer b, GeoPoint? p) => b.write(p == null ? '-' : '${p.lat},${p.lon}');

void _info(StringBuffer b, InfoVM? i) {
  if (i == null) {
    b.write('-');
    return;
  }
  b.write('i(');
  _dt(b, i.at);
  b.write('|${i.authorLabel}|${i.via.index})');
}

void _ref(StringBuffer b, SiteRef r) {
  b.write('r(${r.id}|${r.name}|');
  _geo(b, r.pos);
  b.write(')');
}

void _w(StringBuffer b, Object? v) {
  switch (v) {
    case null:
      b.write('∅');
    case List<Object?> l:
      b.write('[');
      for (final e in l) {
        _w(b, e);
        b.write(';');
      }
      b.write(']');
    case Identity i:
      b.write('Id(${i.role.index}|${i.name}|${i.subjectId}|${i.grantedBy}|${i.orgName}|${i.deviceCode})');
    case SiteVM s:
      b.write('Site(${s.id}|${s.kind.index}|${s.name}|');
      _geo(b, s.pos);
      b.write('|${s.contact}|${s.avail?.index}|${s.lacking.map((p) => p.index).join(',')}|${s.note}|${s.freePlaces}|');
      _info(b, s.info);
      b.write('|${s.distanceM})');
    case AnnouncementVM a:
      b.write('Ann(${a.text}|${a.alarm}|');
      _info(b, a.info);
      b.write(')');
    case ObstructionVM o:
      b.write('Obs(${o.edgeId}|${o.kind.index}|');
      _geo(b, o.pos);
      b.write('|${o.line.map((p) => '${p.lat},${p.lon}').join('/')}|${o.credibility}|${o.level.index}|${o.confirmations}|${o.denials}|');
      _dt(b, o.expiresAt);
      b.write('|${o.blocksRouting}|${o.myVote}|');
      _info(b, o.info);
      b.write(')');
    case NeedVM n:
      b.write('Need(${n.id}|${n.product.index}|${n.qty}|${n.lastsMin}|${n.lifeThreat}|');
      _dt(b, n.depletesAt);
      b.write('|${n.urgency.index}|${n.state.index}|${n.orderId}|${n.note}|');
      _dt(b, n.eta);
      _dt(b, n.etaAsOf);
      for (final s in n.steps) {
        b.write('${s.state.index}:${s.label}:');
        _info(b, s.info);
        b.write(',');
      }
      b.write('|');
      _info(b, n.info);
      b.write(')');
    case QueueItemVM q:
      b.write('Q(${q.orderId}|${q.product.index}|${q.qty}|');
      _ref(b, q.from);
      _ref(b, q.to);
      _dt(b, q.deadline);
      b.write('|${q.urgency.index}|${q.stage.index}|${q.contact}|${q.cancelProposalId}|');
      for (final h in q.history) {
        b.write('${h.text}:');
        _info(b, h.info);
        b.write(',');
      }
      b.write('|');
      _info(b, q.info);
      b.write(')');
    case ProposalVM p:
      b.write('P(${p.proposalId}|${p.kind.index}|${p.orderId}|${p.product.index}|${p.qty}|');
      _ref(b, p.from);
      _ref(b, p.to);
      _dt(b, p.deadline);
      b.write('|${p.urgency.index}|${p.why}|');
      _info(b, p.info);
      b.write(')');
    case StockVM s:
      b.write('Stock(${s.product.index}|${s.qty}|${s.reserved}|${s.available}|');
      _info(b, s.info);
      b.write('|');
      _dt(b, s.reachedHqAt);
      b.write(')');
    case PickupVM p:
      b.write('Pick(${p.orderId}|${p.product.index}|${p.qty}|${p.vehicleName}|');
      _ref(b, p.to);
      b.write('|${p.state.index}|');
      _dt(b, p.eta);
      b.write('|');
      _info(b, p.info);
      b.write(')');
    case RouteVM r:
      b.write('Route(${r.seconds}|${r.meters}|${r.line.length}|${Object.hashAll([for (final p in r.line) ...[p.lat, p.lon]])})');
    case GeoPoint g:
      _geo(b, g);
    default:
      b.write('${v.runtimeType}#${identityHashCode(v)}');
  }
}
