// KONTRAKT — zmienia wyłącznie orkiestrator (docs/spec/07-mobile.md, sekcja 3).
// Modele widoków: jedyne typy danych, które widzą ekrany. Bez zależności od kodu proto.
//
// Dozwolone bez pytania: dodanie pola Z WARTOŚCIĄ DOMYŚLNĄ. Wszystko inne zgłoś orkiestratorowi.

/// Rola urządzenia. Nadaje ją sztab (KeyGrant); bez nadania urządzenie jest mieszkańcem.
enum Role { resident, driver, facility, warehouse }

enum Product { water, food, meds, fuel, blankets, generator }

enum SiteKind { hospital, aidPoint, shelter, waterPoint, warehouse }

enum Availability { open, limited, full, closed }

enum Urgency { critical, high, normal, low }

enum Stage { pickedUp, delivered, failed }

enum ObstructionKind { blocked, flooded, bridgeOut, accident, debris }

enum CredibilityLevel { unconfirmed, probable, confirmed }

/// Skąd informacja trafiła na to urządzenie.
enum Via { local, server, nearby, lan, sim }

enum SyncMode { demo, normal, saver }

enum FakeVariant { badSignature, unknownAuthor, unauthorized }

enum ProposalKind { add, cancel }

/// Etapy zgłoszenia widziane przez placówkę.
enum NeedState { saved, reachedHq, driverConfirmed, onTheWay, delivered, superseded }

enum QueueStage { confirmed, pickedUp }

enum PickupState { reserved, enRoute, pickedUp }

class GeoPoint {
  final double lat;
  final double lon;
  const GeoPoint(this.lat, this.lon);
}

/// Wiek i źródło — obowiązkowe przy każdej informacji pokazywanej użytkownikowi.
class InfoVM {
  final DateTime at;
  final String authorLabel;
  final Via via;
  const InfoVM({required this.at, required this.authorLabel, required this.via});
}

class Identity {
  final Role role;
  final String name; // np. "K3 · Marek Wójcik", "Szpital Praski"
  final int subjectId; // vehicleId (kierowca), siteId (placówka, magazynier); 0 dla mieszkańca
  final String grantedBy; // "sztab"; puste dla mieszkańca
  final String orgName; // np. nazwa przewoźnika; może być puste
  final String deviceCode; // kod urządzenia do rejestracji, np. "7F3A-91C2"
  const Identity({
    required this.role,
    this.name = '',
    this.subjectId = 0,
    this.grantedBy = '',
    this.orgName = '',
    this.deviceCode = '',
  });
  static const resident = Identity(role: Role.resident);
}

class DemoIdentity {
  final Role role;
  final int subjectId;
  final String name;
  const DemoIdentity({required this.role, required this.subjectId, required this.name});
}

class SiteRef {
  final int id;
  final String name;
  final GeoPoint pos;
  const SiteRef({required this.id, required this.name, required this.pos});
}

class SiteVM {
  final int id;
  final SiteKind kind;
  final String name;
  final GeoPoint pos;
  final String contact;
  final Availability? avail; // null = brak informacji
  final List<Product> lacking;
  final String note;
  final int? freePlaces; // liczba wolnych miejsc podana przez punkt; null = nie podano
  final InfoVM? info; // wiek i źródło statusu
  final double? distanceM; // od bieżącej pozycji, jeśli znana
  const SiteVM({
    required this.id,
    required this.kind,
    required this.name,
    required this.pos,
    this.contact = '',
    this.avail,
    this.lacking = const [],
    this.note = '',
    this.freePlaces,
    this.info,
    this.distanceM,
  });
}

class AnnouncementVM {
  final String text;
  final bool alarm;
  final InfoVM info;
  const AnnouncementVM({required this.text, required this.alarm, required this.info});
}

class ObstructionVM {
  final int edgeId;
  final ObstructionKind kind;
  final GeoPoint pos;
  final List<GeoPoint> line; // geometria odcinka
  final double credibility; // 0..1
  final CredibilityLevel level;
  final int confirmations;
  final int denials;
  final DateTime expiresAt;
  final bool blocksRouting;
  final bool? myVote; // true = zgłosiłem nieprzejezdne, false = przejezdne, null = nie oceniałem
  final InfoVM info;
  const ObstructionVM({
    required this.edgeId,
    required this.kind,
    required this.pos,
    this.line = const [],
    required this.credibility,
    required this.level,
    required this.confirmations,
    this.denials = 0,
    required this.expiresAt,
    required this.blocksRouting,
    this.myVote,
    required this.info,
  });
}

class NeedStepVM {
  final NeedState state;
  final String label;
  final InfoVM? info; // null = krok jeszcze nie nastąpił
  const NeedStepVM({required this.state, required this.label, this.info});
}

class NeedVM {
  final String id; // "<autor hex>-<seq>"
  final Product product;
  final int qty;
  final int lastsMin;
  final bool lifeThreat;
  final DateTime depletesAt;
  final Urgency urgency;
  final NeedState state;
  final int? orderId;
  final String note;
  final List<NeedStepVM> steps;
  final InfoVM info;
  final DateTime? eta; // szacowana godzina dostawy liczona na telefonie z grafu; null = nie da się oszacować
  final DateTime? etaAsOf; // z kiedy pochodzi pozycja pojazdu, na której oparto szacunek
  const NeedVM({
    required this.id,
    required this.product,
    required this.qty,
    required this.lastsMin,
    this.lifeThreat = false,
    required this.depletesAt,
    required this.urgency,
    required this.state,
    this.orderId,
    this.note = '',
    this.steps = const [],
    required this.info,
    this.eta,
    this.etaAsOf,
  });
}

/// Wpis historii zadania (np. "Sztab utworzył zlecenie", "Przyjąłeś propozycję").
class HistoryEntryVM {
  final String text;
  final InfoVM info;
  const HistoryEntryVM({required this.text, required this.info});
}

class QueueItemVM {
  final int orderId;
  final Product product;
  final int qty;
  final SiteRef from;
  final SiteRef to;
  final DateTime deadline;
  final Urgency urgency;
  final QueueStage stage;
  final String contact;
  final int? cancelProposalId; // != null: sztab prosi o anulowanie
  final List<HistoryEntryVM> history;
  final InfoVM info;
  const QueueItemVM({
    required this.orderId,
    required this.product,
    required this.qty,
    required this.from,
    required this.to,
    required this.deadline,
    required this.urgency,
    required this.stage,
    this.contact = '',
    this.cancelProposalId,
    this.history = const [],
    required this.info,
  });
}

class ProposalVM {
  final int proposalId;
  final ProposalKind kind;
  final int orderId;
  final Product product;
  final int qty;
  final SiteRef from;
  final SiteRef to;
  final DateTime deadline;
  final Urgency urgency;
  final String why; // zdanie złożone lokalnie z kodów Why
  final InfoVM info;
  const ProposalVM({
    required this.proposalId,
    required this.kind,
    required this.orderId,
    required this.product,
    required this.qty,
    required this.from,
    required this.to,
    required this.deadline,
    required this.urgency,
    this.why = '',
    required this.info,
  });
}

class RouteVM {
  final List<GeoPoint> line;
  final int seconds;
  final int meters;
  const RouteVM({required this.line, required this.seconds, required this.meters});
}

class RerouteVM {
  final int addedMinutes;
  final String avoids; // np. "most Poniatowskiego"
  final ObstructionVM obstruction;
  final RouteVM newRoute;
  final RouteVM oldRoute;
  const RerouteVM({
    required this.addedMinutes,
    required this.avoids,
    required this.obstruction,
    required this.newRoute,
    required this.oldRoute,
  });
}

class StockVM {
  final Product product;
  final int qty; // stan: ostatni wpis − wydania od tego czasu
  final int reserved;
  final int available;
  final InfoVM info; // ostatni wpis
  final DateTime? reachedHqAt; // null = czeka na łączność ze sztabem
  const StockVM({
    required this.product,
    required this.qty,
    this.reserved = 0,
    required this.available,
    required this.info,
    this.reachedHqAt,
  });
}

class PickupVM {
  final int orderId;
  final Product product;
  final int qty;
  final String vehicleName;
  final SiteRef to;
  final PickupState state;
  final DateTime? eta; // przewidywany przyjazd pojazdu po odbiór; null = nieznany
  final InfoVM info;
  const PickupVM({
    required this.orderId,
    required this.product,
    required this.qty,
    required this.vehicleName,
    required this.to,
    required this.state,
    this.eta,
    required this.info,
  });
}

class SyncStatus {
  final DateTime? lastServerContact;
  final int peersInRange;
  final int pendingOut; // zdarzenia czekające na wysłanie do serwera
  final int relayedCount; // przekazane cudze komunikaty
  final Map<String, int> rejected; // przyczyna → liczba
  final SyncMode mode;
  final bool serverCut; // przełącznik demo "odetnij serwer"
  final bool airplaneMode;
  final bool bluetoothOn;
  final bool locationOn;
  final int bytesIn; // na łączu
  final int bytesOut;
  final int rawBytes; // przed kompresją
  final int jsonEquivBytes;
  final int clockSkewMs; // różnica względem serwera, 0 = nieznana
  final int lastSessionBytes; // ostatnia sesja: na łączu
  final int lastSessionRawBytes; // ostatnia sesja: przed kompresją
  final int lastSessionJsonBytes; // ostatnia sesja: odpowiednik JSON
  final bool driveSimulation;
  final String serverAddress;
  const SyncStatus({
    this.lastServerContact,
    this.peersInRange = 0,
    this.pendingOut = 0,
    this.relayedCount = 0,
    this.rejected = const {},
    this.mode = SyncMode.normal,
    this.serverCut = false,
    this.airplaneMode = false,
    this.bluetoothOn = true,
    this.locationOn = true,
    this.bytesIn = 0,
    this.bytesOut = 0,
    this.rawBytes = 0,
    this.jsonEquivBytes = 0,
    this.clockSkewMs = 0,
    this.lastSessionBytes = 0,
    this.lastSessionRawBytes = 0,
    this.lastSessionJsonBytes = 0,
    this.driveSimulation = false,
    this.serverAddress = '',
  });
}
