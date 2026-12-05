// KONTRAKT — zmienia wyłącznie orkiestrator (docs/spec/07-mobile.md, sekcja 3).
// Transport przenosi bajty i nic nie wie o zdarzeniach.

import 'dart:typed_data';

enum TransportKind { nearby, lan, loopback }

/// Stan radia potrzebny do paska łączności i banerów (tryb samolotowy, Bluetooth, lokalizacja).
class RadioState {
  final bool airplaneMode;
  final bool bluetoothOn;
  final bool locationOn;
  final bool permissionsGranted;
  const RadioState({
    this.airplaneMode = false,
    this.bluetoothOn = true,
    this.locationOn = true,
    this.permissionsGranted = true,
  });
}

/// Jedno połączenie z sąsiadem. Jedna ramka protokołu = jeden element strumienia.
abstract class PeerLink {
  String get peerId; // identyfikator nadany przez transport
  TransportKind get kind;
  Stream<Uint8List> get frames; // kończy się, gdy połączenie padnie
  Future<void> send(Uint8List frame); // do 32 KB
  Future<void> close();
}

abstract class MeshTransport {
  TransportKind get kind;
  Stream<PeerLink> get links; // nowe połączenia, niezależnie od tego, kto zainicjował
  Stream<int> get peersInRange;
  Stream<RadioState> get radio;
  Future<void> start(); // rozgłaszanie + wykrywanie
  Future<void> stop();
}
