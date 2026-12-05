// Ramkowanie strumienia TCP: 4 bajty długości (big endian) + treść.
// Jedna ramka = jedna wiadomość protokołu (docs/spec/03, sekcja 5).

import 'dart:typed_data';

/// Limit ramki w transporcie LAN. Większa ramka oznacza zerwanie połączenia.
const int kLanMaxFrame = 64 * 1024;

class FrameTooLarge implements Exception {
  FrameTooLarge(this.length);
  final int length;
  @override
  String toString() => 'Ramka $length B przekracza limit $kLanMaxFrame B';
}

Uint8List encodeFrame(Uint8List body, {int maxFrame = kLanMaxFrame}) {
  if (body.length > maxFrame) throw FrameTooLarge(body.length);
  final out = Uint8List(4 + body.length);
  ByteData.view(out.buffer).setUint32(0, body.length, Endian.big);
  out.setRange(4, out.length, body);
  return out;
}

/// Skleja kawałki strumienia w ramki, na dowolnych granicach.
class FrameDecoder {
  FrameDecoder({this.maxFrame = kLanMaxFrame});

  final int maxFrame;
  Uint8List _rest = Uint8List(0);

  /// Dodaje kawałek strumienia; zwraca ukończone ramki. Rzuca [FrameTooLarge].
  List<Uint8List> add(List<int> chunk) {
    final out = <Uint8List>[];
    if (chunk.isEmpty) return out;
    final data = Uint8List(_rest.length + chunk.length)
      ..setRange(0, _rest.length, _rest)
      ..setRange(_rest.length, _rest.length + chunk.length, chunk);
    var pos = 0;
    while (data.length - pos >= 4) {
      final need = ByteData.sublistView(data, pos, pos + 4).getUint32(0, Endian.big);
      if (need > maxFrame) throw FrameTooLarge(need);
      if (data.length - pos - 4 < need) break;
      out.add(Uint8List.fromList(Uint8List.sublistView(data, pos + 4, pos + 4 + need)));
      pos += 4 + need;
    }
    _rest = Uint8List.fromList(Uint8List.sublistView(data, pos));
    return out;
  }
}
