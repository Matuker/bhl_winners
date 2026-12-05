// Logika listy punktów mieszkańca: widoczność, filtry, odległość, kolejność.
// Czyste funkcje, bez Riverpoda, żeby dało się je testować osobno.

import 'dart:math' as math;

import '../../contracts/models.dart';

/// Rodzaje punktów, które mieszkaniec może filtrować (07 §6). Magazynów nie ma.
const residentKinds = <SiteKind>[
  SiteKind.waterPoint,
  SiteKind.hospital,
  SiteKind.shelter,
  SiteKind.aidPoint,
];

/// Nazwa filtra.
String residentFilterLabel(SiteKind k) => switch (k) {
      SiteKind.waterPoint => 'Woda',
      SiteKind.hospital => 'Szpital',
      SiteKind.shelter => 'Schronienie',
      SiteKind.aidPoint => 'Punkt pomocy',
      SiteKind.warehouse => 'Magazyn',
    };

/// Punkt z odległością, jaką mamy do pokazania (z kontraktu albo policzoną z pozycji).
class ResidentSite {
  const ResidentSite(this.site, this.distanceM);
  final SiteVM site;
  final double? distanceM;
}

/// Odległość w linii prostej (haversine), w metrach.
double distanceBetween(GeoPoint a, GeoPoint b) {
  const r = 6371000.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(b.lat - a.lat);
  final dLon = rad(b.lon - a.lon);
  final h = math.pow(math.sin(dLat / 2), 2) +
      math.cos(rad(a.lat)) * math.cos(rad(b.lat)) * math.pow(math.sin(dLon / 2), 2);
  return 2 * r * math.asin(math.sqrt(h.toDouble()));
}

/// Odległość: z kontraktu; gdy jej brak, a pozycja znana, liczona lokalnie.
double? effectiveDistance(SiteVM s, GeoPoint? me) =>
    s.distanceM ?? (me == null ? null : distanceBetween(me, s.pos));

/// Punkty widoczne dla mieszkańca: bez magazynów, z filtrem rodzaju
/// (pusty zbiór filtrów = wszystkie rodzaje), posortowane.
/// Najbliższe pierwsze; punkty bez odległości na końcu, alfabetycznie.
/// Gdy nie ma żadnej odległości: całość alfabetycznie.
List<ResidentSite> visibleSites(List<SiteVM> all, GeoPoint? me, Set<SiteKind> filter) {
  final list = [
    for (final s in all)
      if (s.kind != SiteKind.warehouse && (filter.isEmpty || filter.contains(s.kind)))
        ResidentSite(s, effectiveDistance(s, me)),
  ];
  int byName(ResidentSite a, ResidentSite b) =>
      a.site.name.toLowerCase().compareTo(b.site.name.toLowerCase());
  list.sort((a, b) {
    final da = a.distanceM;
    final db = b.distanceM;
    if (da != null && db != null) {
      final c = da.compareTo(db);
      return c != 0 ? c : byName(a, b);
    }
    if (da != null) return -1;
    if (db != null) return 1;
    return byName(a, b);
  });
  return list;
}

/// Czy lista jest posortowana odległością (przynajmniej jeden punkt ma odległość).
bool sortedByDistance(List<ResidentSite> sites) => sites.any((s) => s.distanceM != null);

/// „850 m”, „2,4 km”.
String formatDistance(double m) {
  if (m < 1000) return '${m < 100 ? m.round() : (m / 10).round() * 10} m';
  return '${(m / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';
}
