// Pozycja z GPS (wtyczka `geolocator` jest w pubspec). Uprawnień nie prosimy tutaj: robi to ekran
// uprawnień (jedno dotknięcie, spec 07 §6). Bez uprawnienia albo bez usług lokalizacji strumień jest pusty.

import 'dart:async';

import 'package:geolocator/geolocator.dart';

import '../contracts/models.dart';

/// Strumień pozycji z filtrem odległości [filterM] (m). Błędy wtyczki kończą strumień bez wyjątku.
Stream<GeoPoint> geolocatorPositions({int filterM = 25}) async* {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) return;
    final perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return;
    final last = await Geolocator.getLastKnownPosition();
    if (last != null) yield GeoPoint(last.latitude, last.longitude);
    yield* Geolocator.getPositionStream(
      locationSettings: LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: filterM),
    ).map((p) => GeoPoint(p.latitude, p.longitude));
  } catch (_) {
    // brak wtyczki na tej platformie albo odmowa: pozycji po prostu nie ma
  }
}
