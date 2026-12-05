// Kompresja `Batch`: raw DEFLATE (poziom 9, bez nagłówka zlib), opcjonalnie ze wspólnym
// słownikiem, wybór najmniejszego wariantu (spec 03 §9). Lustro `sz-sync/compress.rs`.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../gen/sztafeta.pb.dart';
import 'dict_v1.dart';

/// Limit rozmiaru `Batch.data` po kompresji (spec 03 §5).
const int maxBatchBytes = 16 * 1024;

/// Zabezpieczenie przed bombą kompresyjną: tyle najwyżej wolno rozpakować.
const int maxInflatedBytes = 4 * 1024 * 1024;

/// Wariant DEFLATE_DICT = format ZLIB (RFC 1950, 0x78 + bit FDICT) ze słownikiem wstępnym, poziom 9
/// (decyzja człowieka; dart:io ignoruje słownik w trybie raw). DEFLATE bez słownika zostaje surowy.
const bool dictSupported = true;

/// Wersja słownika ogłaszana w `Hello.dict` (0 = nie znam słownika).
const int advertisedDictVersion = dictSupported ? dictVersion : 0;

/// DEFLATE poziom 9: bez słownika raw, ze słownikiem format zlib (wariant DEFLATE_DICT).
Uint8List deflateRaw(List<int> data, {Uint8List? dict}) {
  final enc = ZLibEncoder(raw: dict == null, level: 9, dictionary: dict);
  return Uint8List.fromList(enc.convert(data));
}

/// Odwrotność [deflateRaw]; ten sam słownik po obu stronach. Wynik ograniczony do
/// [maxInflatedBytes]; uszkodzone lub obcięte dane dają [FormatException].
Uint8List inflateRaw(List<int> data, {Uint8List? dict}) {
  final out = BytesBuilder(copy: false);
  final sink = _LimitSink(out);
  try {
    final conv = ZLibDecoder(raw: dict == null, dictionary: dict).startChunkedConversion(sink);
    conv.add(data);
    conv.close();
  } on FormatException {
    rethrow;
  } on FileSystemException catch (e) {
    throw FormatException('dane DEFLATE uszkodzone lub obcięte: ${e.message}');
  } on ArgumentError catch (e) {
    throw FormatException('dane DEFLATE uszkodzone lub obcięte: $e');
  }
  return out.takeBytes();
}

class _LimitSink extends ByteConversionSinkBase {
  _LimitSink(this._out);
  final BytesBuilder _out;

  @override
  void add(List<int> chunk) {
    _out.add(chunk);
    if (_out.length > maxInflatedBytes) {
      throw const FormatException('rozpakowane dane przekraczają limit');
    }
  }

  @override
  void close() {}
}

/// Zserializowany `EventList` (bajty przed kompresją).
Uint8List eventListBytes(Iterable<SignedEvent> events) =>
    EventList(events: events).writeToBuffer();

/// Koszt zdarzenia w `EventList` na przewodzie (treść + znacznik + długość).
int wireCost(SignedEvent ev) {
  final n = ev.writeToBuffer().length;
  return n + 1 + _varintLen(n);
}

int _varintLen(int n) {
  var l = 1;
  while (n >= 0x80) {
    n >>= 7;
    l++;
  }
  return l;
}

/// Buduje `Batch` z gotowego `EventList`: wybiera NAJMNIEJSZY z wariantów RAW / DEFLATE /
/// DEFLATE_DICT (ten ostatni tylko gdy rozmówca zna słownik: `peerDict >= dictVersion`).
/// Przy remisie wygrywa prostszy wariant (RAW, potem DEFLATE) — jak w Rust.
Batch encodeList(Uint8List list, int peerDict) {
  var bestLen = list.length;
  Batch? best;
  final z = deflateRaw(list);
  if (z.length < bestLen) {
    bestLen = z.length;
    best = Batch(data: z, codec: Codec.DEFLATE, dict: 0);
  }
  if (dictSupported && peerDict >= dictVersion) {
    final zd = deflateRaw(list, dict: dictV1);
    if (zd.length < bestLen) {
      best = Batch(data: zd, codec: Codec.DEFLATE_DICT, dict: dictVersion);
    }
  }
  return best ?? Batch(data: list, codec: Codec.RAW, dict: 0);
}

/// Paczka ze zdarzeń; `peerDict` = `Hello.dict` rozmówcy (0 = nie zna słownika).
/// Nie dzieli na części: wynik może przekroczyć [maxBatchBytes] (zob. [packFirst]).
Batch encodeBatch(List<SignedEvent> events, int peerDict) =>
    encodeList(eventListBytes(events), peerDict);

/// Wariant wymuszony (wektory zgodności, pomiary).
Batch encodeBatchWith(List<SignedEvent> events, Codec codec, int dict) {
  final list = eventListBytes(events);
  switch (codec) {
    case Codec.RAW:
      return Batch(data: list, codec: Codec.RAW, dict: 0);
    case Codec.DEFLATE:
      return Batch(data: deflateRaw(list), codec: Codec.DEFLATE, dict: 0);
    case Codec.DEFLATE_DICT:
      final d = dictFor(dict);
      if (d == null) throw FormatException('nieznana wersja słownika $dict');
      return Batch(data: deflateRaw(list, dict: d), codec: Codec.DEFLATE_DICT, dict: dict);
  }
  throw FormatException('nieznany kodek $codec');
}

/// Bajty `EventList` po rozpakowaniu paczki.
Uint8List batchListBytes(Batch b) {
  switch (b.codec) {
    case Codec.RAW:
      return Uint8List.fromList(b.data);
    case Codec.DEFLATE:
      return inflateRaw(b.data);
    case Codec.DEFLATE_DICT:
      final d = dictFor(b.dict);
      if (d == null) throw FormatException('nieznana wersja słownika ${b.dict}');
      return inflateRaw(b.data, dict: d);
  }
  throw FormatException('nieznany kodek ${b.codec}');
}

/// Wynik rozpakowania: zdarzenia i rozmiar `EventList` przed kompresją.
class DecodedBatch {
  const DecodedBatch(this.events, this.rawBytes);
  final List<SignedEvent> events;
  final int rawBytes;
}

/// Rozpakowuje paczkę. Błąd formatu → [FormatException].
DecodedBatch decodeBatchSized(Batch b) {
  final bytes = batchListBytes(b);
  try {
    return DecodedBatch(EventList.fromBuffer(bytes).events, bytes.length);
  } on FormatException {
    rethrow;
  } catch (e) {
    throw FormatException('uszkodzony EventList: $e');
  }
}

List<SignedEvent> decodeBatch(Batch b) => decodeBatchSized(b).events;

/// Pakuje początek listy w jedną paczkę ≤ [maxBatchBytes] po kompresji.
/// Zwraca paczkę i liczbę zużytych zdarzeń (co najmniej 1, gdy lista niepusta).
(Batch, int) packFirst(List<SignedEvent> events, int peerDict) {
  var n = 0;
  var raw = 0;
  for (final e in events) {
    final cost = wireCost(e);
    if (n > 0 && raw + cost > 64 * 1024) break;
    raw += cost;
    n++;
  }
  while (true) {
    final b = encodeBatch(events.sublist(0, n), peerDict);
    if (b.data.length <= maxBatchBytes || n <= 1) return (b, n);
    n = (n * (maxBatchBytes * 9 ~/ 10) ~/ b.data.length).clamp(1, n - 1);
  }
}

/// Dzieli listę na paczki ≤ [maxBatchBytes] po kompresji.
List<Batch> packAll(List<SignedEvent> events, int peerDict) {
  final out = <Batch>[];
  var rest = events;
  while (rest.isNotEmpty) {
    final (b, n) = packFirst(rest, peerDict);
    out.add(b);
    rest = rest.sublist(n);
  }
  return out;
}
