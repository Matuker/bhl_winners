// Kiedy kierowca może dotknąć „Odebrano” albo „Dostarczono”. Przy włączonej symulacji jazdy
// (×20, ekran Łączność) pojazd naprawdę jedzie po trasie, więc etap wolno zgłosić dopiero na
// miejscu: przy magazynie (odbiór) albo przy placówce (dostawa). Bez symulacji przycisk działa
// zawsze: pozycja z GPS telefonu w czasie pokazu nie ma związku z trasą zlecenia.

import '../../contracts/models.dart';
import 'driver_widgets.dart' show distanceMeters;

/// Kierowca jest na miejscu, gdy do punktu ma w linii prostej najwyżej tyle metrów.
const double kArrivalRadiusM = 100;

/// Koniec trasy (najbliższy punktowi węzeł drogi) liczy się jako miejsce z taką dokładnością.
const double kRouteEndRadiusM = 30;

/// Stan przycisku etapu: czy wolno go dotknąć, dokąd trzeba dojechać i ile zostało w linii
/// prostej (`null` bez pozycji albo gdy przycisk jest dostępny bez dojazdu).
typedef StageGate = ({bool open, SiteRef target, int? metersLeft});

/// Brama etapu dla bieżącego zadania [item]. [simulation] = włączona symulacja jazdy;
/// [route] to trasa do bieżącego celu (jej koniec leży przy punkcie, na drodze).
StageGate stageGate({
  required QueueItemVM item,
  required bool simulation,
  required GeoPoint? position,
  required RouteVM? route,
}) {
  final pickUp = item.stage == QueueStage.confirmed;
  final target = pickUp ? item.from : item.to;
  final other = pickUp ? item.to : item.from;
  // Punkt nieznany (zlecenie przyszło przed danymi punktu): nie ma do czego mierzyć.
  if (!simulation || target.id == 0) return (open: true, target: target, metersLeft: null);
  if (position == null) return (open: false, target: target, metersLeft: null);

  final direct = distanceMeters(position, target.pos);
  if (direct <= kArrivalRadiusM) return (open: true, target: target, metersLeft: 0);

  // Trasa kończy się na drodze obok punktu. Liczy się tylko trasa do bieżącego celu: tuż po
  // „Odebrano” przez chwilę obowiązuje jeszcze stara, do magazynu.
  final end = route == null || route.line.isEmpty ? null : route.line.last;
  final leadsToTarget = end != null && distanceMeters(end, target.pos) <= distanceMeters(end, other.pos);
  if (leadsToTarget && distanceMeters(position, end) <= kRouteEndRadiusM) {
    return (open: true, target: target, metersLeft: 0);
  }

  return (open: false, target: target, metersLeft: direct.round());
}
