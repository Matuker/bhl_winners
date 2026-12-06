// Zdanie z kodów `Why` (spec 04 §6, spec 03 §2). Telefon składa je z lokalnych szablonów
// i nazw znanych z nadań kluczy; lustro `why_sentence` z `server/crates/domain/src/why.rs`.
import '../gen/sztafeta.pb.dart' as pb;
import 'world.dart' show Names;

/// Zdanie dla przydziału pojazdu [vehicleId]. Pusty napis = brak kodu (albo nieznany kod).
String whySentence(pb.Why w, int vehicleId, Names n) {
  final veh = n.vehicle(vehicleId);
  final carrier = n.vehicleWithCarrier(vehicleId);
  String s;
  if (w.code == pb.WhyCode.WHY_UNSPECIFIED) return '';
  if (w.code == pb.WhyCode.FASTEST) {
    s = '$carrier: dostawa o ${w.deltaMin} min szybciej niż ${n.vehicle(w.altVehicleId)}, wolne ${w.freeUnits} j.ł.';
    if (w.critical) s += ', zlecenie krytyczne';
  } else if (w.code == pb.WhyCode.ONLY_CAPACITY) {
    s = '$veh: jedyny pojazd z wolną pojemnością ${w.freeUnits} j.ł.';
  } else if (w.code == pb.WhyCode.AFTER_REFUSAL) {
    s = '$carrier: ${n.carrier(w.refusedCarrierId)} odmówił; zaakceptowane trasy bez zmian';
  } else if (w.code == pb.WhyCode.AFTER_EXPIRY) {
    s = '$carrier: ${n.carrier(w.refusedCarrierId)} nie odpowiedział w terminie; zaakceptowane trasy bez zmian';
  } else if (w.code == pb.WhyCode.UNCHANGED) {
    s = '$veh: bez zmian względem poprzedniego planu';
  } else if (w.code == pb.WhyCode.ONLY_AVAILABLE) {
    s = '$veh: jedyny dostępny pojazd';
  } else {
    return '';
  }
  if (w.farSource && w.sourceSite != 0) s += '; towar z ${n.site(w.sourceSite)}';
  return s;
}
