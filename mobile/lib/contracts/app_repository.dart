// KONTRAKT — zmienia wyłącznie orkiestrator (docs/spec/07-mobile.md, sekcja 3).
// Jedyne API, które widzą ekrany. Implementacje: MockRepository (dane wzorcowe), LiveRepository (projekcja).

import 'models.dart';

abstract class AppRepository {
  // ── wspólne ──
  Stream<Identity> get identity; // zmienia się po KeyGrant / KeyRevoked
  Stream<SyncStatus> get syncStatus;
  Stream<List<SiteVM>> get sites; // publiczne punkty ze statusem (bez magazynów dla mieszkańca)
  Stream<List<AnnouncementVM>> get announcements;
  Stream<List<ObstructionVM>> get obstructions;
  Stream<GeoPoint?> get myPosition;

  // ── placówka ──
  Stream<SiteVM?> get mySite;
  Stream<List<NeedVM>> get myNeeds;
  Future<void> setMyStatus(Availability avail, List<Product> lacking, String note, {int? freePlaces});
  Future<void> reportNeed({
    required Product product,
    required int qty,
    required int lastsMin,
    bool lifeThreat = false,
    int ratePerH = 0,
    String note = '',
  });
  Future<void> confirmDelivery(int orderId, {required int qtyReceived, int lastsMin = 0});

  // ── kierowca ──
  Stream<List<QueueItemVM>> get queue; // wyłącznie pozycje potwierdzone przez kierowcę
  Stream<List<ProposalVM>> get proposals; // ADD i CANCEL czekające na decyzję
  Stream<RouteVM?> get currentRoute; // trasa do bieżącego celu, liczona lokalnie
  Stream<RerouteVM?> get rerouteProposal; // propozycja objazdu, liczona lokalnie
  Future<void> answerProposal(int proposalId, bool accept);
  Future<void> progress(int orderId, Stage stage);
  Future<void> reportObstruction({ObstructionKind kind = ObstructionKind.blocked, GeoPoint? at});
  Future<void> voteObstruction(int edgeId, {required bool passable});
  Future<void> answerReroute(bool accept);

  // ── magazynier ──
  Stream<List<StockVM>> get myStock; // własny magazyn
  Stream<List<PickupVM>> get pickups; // zlecenia do wydania z mojego magazynu
  Future<void> setStock(Product product, int qty); // StockSet, zakres bezpośredni

  // ── demo i diagnostyka ──
  Future<void> setSyncMode(SyncMode mode);
  Future<void> setServerCut(bool cut);
  Future<void> injectFake(FakeVariant variant);
  Future<void> setDriveSimulation(bool on); // symulacja jazdy po trasie (×20); stan w SyncStatus.driveSimulation
  Future<void> setServerAddress(String url); // np. http://192.168.1.10:8080; stan w SyncStatus.serverAddress
  Future<void> addManualLanPeer(String hostPort); // np. 192.168.1.23:47500 — gdy sieć blokuje rozgłoszenia
}
