// Interfejsy, przez które `LiveRepository` korzysta z elementów spoza paczki M3.
// Implementują je: silnik synchronizacji (M10), objazdy (M11), źródło pozycji i klucz urządzenia.
import 'dart:typed_data';

import '../contracts/models.dart';
import '../core/crypto.dart' show Keypair;

/// Silnik synchronizacji (M10): stan łączności i przełączniki demo/diagnostyki.
abstract class SyncControl {
  /// Stan łączności (kontrakt: `AppRepository.syncStatus`). Musi być strumieniem broadcast:
  /// słuchają go i `LiveRepository` (odświeżenie „dotarło do sztabu”), i ekrany.
  Stream<SyncStatus> get status;

  Future<void> setSyncMode(SyncMode mode);
  Future<void> setServerCut(bool cut);

  /// Wysyła fałszywkę do sąsiadów (zły podpis / nieznany autor / brak uprawnień).
  Future<void> injectFake(FakeVariant variant);
  Future<void> setDriveSimulation(bool on);
  Future<void> setServerAddress(String url);
  Future<void> addManualLanPeer(String hostPort);

  /// Chwila, w której serwer potwierdził zdarzenie `(author, seq)` (jego `Have` je zawiera);
  /// `null` = jeszcze nie. Daje „Stan dotarł do sztabu” magazyniera (zdarzenia `StockSet`
  /// idą wyłącznie na serwer, więc nic innego tego nie powie) i krok „dotarło do sztabu” placówki.
  DateTime? serverAckAt(Uint8List author, int seq);
}

/// Pozycja urządzenia (GPS albo symulacja jazdy).
abstract class PositionSource {
  GeoPoint? get current;

  /// Strumień broadcast; emituje po każdej zmianie pozycji ([current] jest już nowe).
  Stream<GeoPoint?> get changes;
}

/// Brak pozycji.
class NoPosition implements PositionSource {
  const NoPosition();
  @override
  GeoPoint? get current => null;
  @override
  Stream<GeoPoint?> get changes => const Stream.empty();
}

/// Propozycja objazdu liczona lokalnie (M11).
abstract class RerouteSource {
  Stream<RerouteVM?> get proposal;

  /// Bieżąca trasa kierowcy do celu (`null` = brak). Zmienia się dopiero po `answer(true)`; przed
  /// decyzją i po `answer(false)` zostaje dotychczasowa. Subskrypcja od razu dostaje stan aktualny.
  Stream<RouteVM?> get route;
  Future<void> answer(bool accept);
}

/// Klucz urządzenia. Zmienia się po aktywacji demo / resecie (wtedy [changes] emituje).
abstract class DeviceKeySource {
  Keypair get keypair;

  /// Strumień broadcast; emituje po zmianie [keypair].
  Stream<void> get changes;
}

/// Stały klucz (produkcyjnie po aktywacji; w testach).
class StaticDeviceKey implements DeviceKeySource {
  const StaticDeviceKey(this.keypair);
  @override
  final Keypair keypair;
  @override
  Stream<void> get changes => const Stream.empty();
}

/// Próba zapisu bez wymaganej roli (np. mieszkaniec chce zgłosić potrzebę).
class NotPermittedException implements Exception {
  const NotPermittedException(this.message);
  final String message;
  @override
  String toString() => 'NotPermittedException: $message';
}

/// Zgłoszenie utrudnienia niemożliwe: brak grafu drogowego albo pozycji (odcinek wybieramy po pozycji).
class ObstructionUnavailable implements Exception {
  const ObstructionUnavailable(this.message);
  final String message;
  @override
  String toString() => 'ObstructionUnavailable: $message';
}
