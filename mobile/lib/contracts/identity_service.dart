// KONTRAKT — zmienia wyłącznie orkiestrator (docs/spec/07-mobile.md, sekcja 3; docs/spec/05-serwer-api.md, sekcja 9).
// Skąd aplikacja wie, kim jest. Roli się nie wybiera: nadaje ją sztab.

import 'models.dart';

abstract class IdentityService {
  /// Bieżąca tożsamość. Zmienia się, gdy dotrze KeyGrant albo KeyRevoked.
  Stream<Identity> get identity;

  /// Kod tego urządzenia (skrót klucza publicznego), np. "7F3A-91C2".
  String get deviceCode;

  /// POST /v1/enroll — prośba o nadanie roli. Zwraca kod do pokazania sztabowi.
  Future<String> requestEnrollment(String label);

  /// Tylko build demo: tożsamości ze scenariusza i aktywacja kluczem wyprowadzonym z frazy.
  List<DemoIdentity> get demoIdentities;
  Future<void> activateDemo(DemoIdentity who);

  /// Tylko build demo: kasuje klucz i lokalny dziennik.
  Future<void> resetDevice();
}
