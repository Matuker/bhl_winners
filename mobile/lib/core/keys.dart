// Klucze demo (spec 03 §3): ziarno = SHA-256("sztafeta-demo/<fraza>/<rola>/<subject_id>").
import 'dart:convert';
import 'dart:typed_data';

import '../gen/sztafeta.pbenum.dart';
import 'crypto.dart';

/// Nazwa roli w ziarnie klucza demo.
String roleName(Role role) {
  if (role == Role.HQ) return 'hq';
  if (role == Role.DISPATCHER) return 'dispatcher';
  if (role == Role.DRIVER) return 'driver';
  if (role == Role.FACILITY) return 'facility';
  if (role == Role.WAREHOUSE) return 'warehouse';
  return 'unspecified';
}

/// Ziarno klucza demo. Sztab: rola HQ, `subjectId` 0.
Future<Uint8List> demoSeed(String demoSeed, Role role, int subjectId) async {
  final s = 'sztafeta-demo/$demoSeed/${roleName(role)}/$subjectId';
  return sha256Sync(utf8.encode(s));
}
