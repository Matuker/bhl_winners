// Pomocnicze funkcje testów M1: wczytywanie wektorów i budowa ładunków z JSON.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fixnum/fixnum.dart';
import 'package:protobuf/protobuf.dart' as pb;
import 'package:sztafeta/core/crypto.dart';
import 'package:sztafeta/gen/sztafeta.pb.dart';

/// Wczytuje `testdata/vectors/<name>` (testy uruchamiamy z katalogu `mobile/`).
Map<String, dynamic> loadVector(String name) {
  final f = File('../testdata/vectors/$name');
  return jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
}

SignedEvent signedFromJson(Map<String, dynamic> j) => SignedEvent()
  ..body = hexToBytes(j['body_hex'] as String)
  ..sig = hexToBytes(j['sig_hex'] as String);

String _snake(String camel) => camel.replaceAllMapped(
      RegExp('[A-Z]'),
      (m) => '_${m[0]!.toLowerCase()}',
    );

/// Pola `optional` w proto3: brak klucza (albo null) w wektorze znaczy „nie ustawiono”, a nie błąd wektora.
const _optionalFields = {'free_places'};

/// Wypełnia wiadomość polami z JSON-a wektora (nazwy proto, enumy liczbowo, bytes jako hex).
void fillMessage(pb.GeneratedMessage m, Map<String, dynamic> j) {
  for (final entry in m.info_.fieldInfo.entries) {
    final tag = entry.key;
    final fi = entry.value;
    final name = _snake(fi.name);
    if (_optionalFields.contains(name) && j[name] == null) continue;
    if (!j.containsKey(name)) {
      throw StateError('brak pola $name w wektorze dla ${m.info_.qualifiedMessageName}');
    }
    final v = j[name];
    if (fi.isRepeated) {
      final list = m.getField(tag) as List;
      for (final e in (v as List)) {
        list.add(fi.valueOf != null ? fi.valueOf!(e as int)! : e);
      }
    } else if (fi.isGroupOrMessage) {
      if (v == null) continue;
      final sub = fi.subBuilder!();
      fillMessage(sub, v as Map<String, dynamic>);
      m.setField(tag, sub);
    } else if (fi.valueOf != null) {
      m.setField(tag, fi.valueOf!(v as int)!);
    } else {
      final def = m.getField(tag);
      if (def is Int64) {
        m.setField(tag, Int64(v as int));
      } else if (def is List<int>) {
        m.setField(tag, hexToBytes(v as String));
      } else {
        m.setField(tag, v);
      }
    }
  }
}

/// Ustawia ładunek `EventBody` wg nazwy pola oneof (`type` z wektora).
void setPayloadFromJson(EventBody b, String type, Map<String, dynamic> payload) {
  final tag = b.info_.fieldInfo.values.firstWhere((f) => _snake(f.name) == type).tagNumber;
  final fi = b.info_.fieldInfo[tag]!;
  final sub = fi.subBuilder!();
  fillMessage(sub, payload);
  b.setField(tag, sub);
}

Role roleByName(String n) => switch (n) {
      'hq' => Role.HQ,
      'dispatcher' => Role.DISPATCHER,
      'driver' => Role.DRIVER,
      'facility' => Role.FACILITY,
      'warehouse' => Role.WAREHOUSE,
      _ => throw ArgumentError(n),
    };

Uint8List u8(String hex) => hexToBytes(hex);
