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
Map<String, Object?> messageToMap(pb.GeneratedMessage m) {
  final tags = m.info_.fieldInfo.keys.toList()..sort();
  final out = <String, Object?>{};
  for (final tag in tags) {
    final fi = m.info_.fieldInfo[tag]!;
    final name = _snake(fi.name);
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
