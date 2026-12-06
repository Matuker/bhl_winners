// Kodowanie i podpisywanie zdarzeń; odpowiednik JSON do licznika (spec 03 §1).
import 'dart:convert';

import 'package:fixnum/fixnum.dart';
import 'package:protobuf/protobuf.dart' as pb;

import '../gen/sztafeta.pb.dart';
import 'crypto.dart';
import 'hlc.dart';
import 'priority.dart';
import 'trust.dart';

/// Buduje i podpisuje zdarzenie. Podpis jest liczony nad dokładnie tymi bajtami, które trafiają do `body`.
Future<SignedEvent> signEvent(
  Keypair kp,
  int seq,
  Hlc hlc,
  int ttlS,
  void Function(EventBody) setPayload,
) async {
  final body = EventBody()
    ..author = kp.authorId
    ..seq = Int64(seq)
    ..hlc = hlc.value
    ..ttlS = ttlS;
  setPayload(body);
  _stripDefaults(body);
  final bytes = body.writeToBuffer();
  final sig = await kp.sign(bytes);
  return SignedEvent()
    ..body = bytes
    ..sig = sig;
}

/// Dart (generator protobuf 3.1) serializuje jawnie ustawione pola o wartości domyślnej,
/// a prost (Rust) je pomija. Zerujemy takie pola (rekurencyjnie), by bajty były identyczne.
/// Puste podwiadomości zostają: prost koduje `Some(default)` jako tag + długość 0.
void _stripDefaults(pb.GeneratedMessage m) {
  for (final entry in m.info_.fieldInfo.entries) {
    final tag = entry.key;
    final fi = entry.value;
    if (fi.isRepeated) continue;
    if (fi.isGroupOrMessage) {
      if (m.hasField(tag)) _stripDefaults(m.getField(tag) as pb.GeneratedMessage);
      continue;
    }
    // Uwaga: `hasField` jest fałszywe dla pustych bajtów, a pisarz i tak je emituje,
    // dlatego sprawdzamy wartość, nie obecność.
    final v = m.getField(tag);
    final isDefault = v == 0 ||
        v == '' ||
        v == false ||
        (v is Int64 && v == Int64.ZERO) ||
        (v is List<int> && v.isEmpty) ||
        (v is pb.ProtobufEnum && v.value == 0);
    if (isDefault) m.clearField(tag);
  }
}

String _snake(String camel) => camel.replaceAllMapped(
      RegExp('[A-Z]'),
      (m) => '_${m[0]!.toLowerCase()}',
    );

/// Nazwa pola oneof (jak w proto), np. `need`.
String kindName(EventBody b) => _snake(b.whichPayload().name);

/// Pola wiadomości jako mapa JSON: nazwy jak w proto (snake_case), enumy liczbowo,
/// `bytes` jako hex, podwiadomość jako mapa, brak podwiadomości jako null.
/// Pola `optional` w proto3 (jawna obecność): nieustawione nie trafiają do mapy JSON, tak jak w Rust.
const _explicitPresence = {'free_places'};

Map<String, Object?> messageToMap(pb.GeneratedMessage m) {
  final tags = m.info_.fieldInfo.keys.toList()..sort();
  final out = <String, Object?>{};
  for (final tag in tags) {
    final fi = m.info_.fieldInfo[tag]!;
    final name = _snake(fi.name);
    if (_explicitPresence.contains(name) && !m.hasField(tag)) continue;
    if (fi.isRepeated) {
      final list = m.getField(tag) as List;
      out[name] = list.map(_scalar).toList();
    } else if (fi.isGroupOrMessage) {
      out[name] = m.hasField(tag)
          ? messageToMap(m.getField(tag) as pb.GeneratedMessage)
          : null;
    } else {
      out[name] = _scalar(m.getField(tag));
    }
  }
  return out;
}

Object? _scalar(Object? v) {
  if (v is pb.ProtobufEnum) return v.value;
  if (v is Int64) return v.toInt();
  if (v is List<int>) return hexOf(v);
  return v;
}

/// Ładunek zdarzenia jako mapa JSON (jak `payload_to_json` w Rust).
Map<String, Object?> payloadToMap(EventBody b) {
  final tag = kindOf(b);
  return messageToMap(b.getField(tag) as pb.GeneratedMessage);
}

/// Długość (bajty UTF-8) zwartego JSON-a zdarzenia z podpisem — „odpowiednik JSON”.
/// Struktura jak w `json_equiv_len` (Rust): author, seq, hlc, ttl_s, type, payload, sig (base64).
int jsonEquivLen(Verified v) {
  final doc = <String, Object?>{
    'author': hexOf(v.author),
    'seq': v.seq,
    'hlc': v.hlc.value.toInt(),
    'ttl_s': v.ttlS,
    'type': kindName(v.body),
    'payload': payloadToMap(v.body),
    'sig': base64.encode(v.raw.sig),
  };
  return utf8.encode(jsonEncode(doc)).length;
}

/// Czy wszystkie pola tekstowe w bajtach wiadomości są poprawnym UTF-8
/// (`package:protobuf` dekoduje pobłażliwie, prost odrzuca). Skanuje otrzymane bajty.
bool utf8FieldsValid(List<int> bytes, pb.GeneratedMessage schema) {
  var i = 0;
  int varint() {
    var r = 0, shift = 0;
    while (true) {
      if (i >= bytes.length) throw const FormatException('ucięte');
      final b = bytes[i++];
      r |= (b & 0x7f) << shift;
      if (b & 0x80 == 0) return r;
      shift += 7;
      if (shift > 63) throw const FormatException('varint');
    }
  }

  try {
    while (i < bytes.length) {
      final key = varint();
      final tag = key >> 3;
      switch (key & 7) {
        case 0:
          varint();
        case 1:
          i += 8;
        case 5:
          i += 4;
        case 2:
          final len = varint();
          if (len < 0 || i + len > bytes.length) return true; // błąd zgłosi parser
          final fi = schema.info_.fieldInfo[tag];
          final slice = bytes.sublist(i, i + len);
          i += len;
          if (fi == null || fi.isRepeated) continue;
          if (fi.isGroupOrMessage) {
            if (!utf8FieldsValid(slice, fi.subBuilder!())) return false;
          } else if (schema.getField(tag) is String) {
            try {
              utf8.decode(slice);
            } on FormatException {
              return false;
            }
          }
        default:
          return true;
      }
    }
  } on FormatException {
    return true;
  }
  return true;
}
