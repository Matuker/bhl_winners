// Zakresy „co mam”: `RangeSet`, `Have`, skrót stanu (spec 03 §5). Lustro `sz-sync/ranges.rs`.
import 'dart:collection';
import 'dart:typed_data';

import 'package:cryptography/dart.dart';
import 'package:fixnum/fixnum.dart';

import '../gen/sztafeta.pb.dart' as pb;

/// Zapis szesnastkowy bajtów (klucz autora w mapach; kolejność tekstowa = kolejność bajtów).
String byteKeyHex(List<int> b) {
  final sb = StringBuffer();
  for (final x in b) {
    sb.write(x.toRadixString(16).padLeft(2, '0'));
  }
  return sb.toString();
}

Uint8List authorFromHex(String s) => Uint8List.fromList([
      for (var i = 0; i < s.length; i += 2) int.parse(s.substring(i, i + 2), radix: 16),
    ]);

/// Zbiór numerów `seq` jako zakresy domknięte, rosnąco, rozłączne i niesąsiadujące.
class RangeSet {
  RangeSet();

  final List<int> _lo = [];
  final List<int> _hi = [];

  /// Pierwszy indeks, dla którego `pred` jest fałszem (`pred` monotoniczne).
  int _partition(bool Function(int i) pred) {
    var a = 0;
    var b = _lo.length;
    while (a < b) {
      final m = (a + b) >> 1;
      if (pred(m)) {
        a = m + 1;
      } else {
        b = m;
      }
    }
    return a;
  }

  void insert(int seq) => insertRange(seq, seq);

  /// Wstawia `[lo, hi]` włącznie i skleja sąsiadów. `lo > hi` jest ignorowane.
  void insertRange(int lo, int hi) {
    if (lo > hi) return;
    final start = _partition((i) => _hi[i] < lo - 1);
    var newLo = lo;
    var newHi = hi;
    var end = start;
    while (end < _lo.length && _lo[end] - 1 <= hi) {
      if (_lo[end] < newLo) newLo = _lo[end];
      if (_hi[end] > newHi) newHi = _hi[end];
      end++;
    }
    _lo.replaceRange(start, end, [newLo]);
    _hi.replaceRange(start, end, [newHi]);
  }

  bool contains(int seq) {
    final i = _partition((i) => _hi[i] < seq);
    return i < _lo.length && _lo[i] <= seq;
  }

  /// Pary `[od, do]` włącznie, rosnąco.
  List<(int, int)> toPairs() => [for (var i = 0; i < _lo.length; i++) (_lo[i], _hi[i])];

  /// Normalizuje dowolne pary (kolejność, nakładanie, styk). Pary z `od > do` są pomijane.
  static RangeSet fromPairs(Iterable<(int, int)> pairs) {
    final r = RangeSet();
    for (final (lo, hi) in pairs) {
      r.insertRange(lo, hi);
    }
    return r;
  }

  bool get isEmpty => _lo.isEmpty;

  /// Największy numer w zbiorze.
  int? get max => _hi.isEmpty ? null : _hi.last;

  /// Liczba numerów w zbiorze.
  int get length {
    var n = 0;
    for (var i = 0; i < _lo.length; i++) {
      n += _hi[i] - _lo[i] + 1;
    }
    return n;
  }

  RangeSet clone() {
    final r = RangeSet();
    r._lo.addAll(_lo);
    r._hi.addAll(_hi);
    return r;
  }

  void union(RangeSet other) {
    for (var i = 0; i < other._lo.length; i++) {
      insertRange(other._lo[i], other._hi[i]);
    }
  }

  /// Numery z `this`, których nie ma w `other`.
  RangeSet difference(RangeSet other) {
    final out = RangeSet();
    for (var k = 0; k < _lo.length; k++) {
      final l = _lo[k];
      final h = _hi[k];
      var cur = l;
      var done = false;
      var i = other._partition((j) => other._hi[j] < l);
      for (; i < other._lo.length; i++) {
        final ol = other._lo[i];
        final oh = other._hi[i];
        if (ol > h) break;
        if (ol > cur) {
          out._lo.add(cur);
          out._hi.add(ol - 1);
        }
        if (oh >= h) {
          done = true;
          break;
        }
        cur = oh + 1;
      }
      if (!done) {
        out._lo.add(cur);
        out._hi.add(h);
      }
    }
    return out;
  }

  @override
  bool operator ==(Object other) {
    if (other is! RangeSet || other._lo.length != _lo.length) return false;
    for (var i = 0; i < _lo.length; i++) {
      if (_lo[i] != other._lo[i] || _hi[i] != other._hi[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll([..._lo, ..._hi]);

  @override
  String toString() => toPairs().toString();
}

bool _bytesEq(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// „Co mam”: zakresy `seq` na autora (autorzy rosnąco według bajtów).
class Have {
  Have();

  final SplayTreeMap<String, RangeSet> _m = SplayTreeMap();

  /// Autorzy rosnąco.
  Iterable<MapEntry<Uint8List, RangeSet>> get entries =>
      _m.entries.map((e) => MapEntry(authorFromHex(e.key), e.value));

  RangeSet? rangesOf(List<int> author) => _m[byteKeyHex(author)];

  pb.Have toProto() => pb.Have(
        authors: [
          for (final e in _m.entries)
            if (!e.value.isEmpty)
              pb.AuthorRanges(
                author: authorFromHex(e.key),
                ranges: [
                  for (final (l, h) in e.value.toPairs()) ...[Int64(l), Int64(h)],
                ],
              ),
        ],
      );

  /// Dane z sieci są niezaufane: autorzy o złej długości i nieparzyste końcówki są pomijane.
  static Have fromProto(pb.Have p) {
    final h = Have();
    for (final a in p.authors) {
      if (a.author.length != 8) continue;
      final pairs = <(int, int)>[];
      for (var i = 0; i + 1 < a.ranges.length; i += 2) {
        pairs.add((a.ranges[i].toInt(), a.ranges[i + 1].toInt()));
      }
      final r = RangeSet.fromPairs(pairs);
      if (!r.isEmpty) {
        h._m.putIfAbsent(byteKeyHex(a.author), RangeSet.new).union(r);
      }
    }
    return h;
  }

  /// `SHA-256(zserializowany Have)[0..8]`.
  Uint8List hash() {
    final d = const DartSha256().hashSync(toProto().writeToBuffer()).bytes;
    return Uint8List.fromList(d.sublist(0, 8));
  }

  void insert(List<int> author, int seq) => _m.putIfAbsent(byteKeyHex(author), RangeSet.new).insert(seq);

  bool contains(List<int> author, int seq) => _m[byteKeyHex(author)]?.contains(seq) ?? false;

  void union(Have other) {
    for (final e in other._m.entries) {
      _m.putIfAbsent(e.key, RangeSet.new).union(e.value);
    }
  }

  /// Numery, które ma `this`, a nie ma [other].
  Have difference(Have other) {
    final out = Have();
    for (final e in _m.entries) {
      final o = other._m[e.key];
      final d = o == null ? e.value.clone() : e.value.difference(o);
      if (!d.isEmpty) out._m[e.key] = d;
    }
    return out;
  }

  bool get isEmpty => _m.values.every((r) => r.isEmpty);

  Have clone() {
    final h = Have();
    for (final e in _m.entries) {
      h._m[e.key] = e.value.clone();
    }
    return h;
  }

  /// Czy skrót tego stanu równa się [hash8].
  bool hashEquals(List<int> hash8) => _bytesEq(hash(), hash8);

  @override
  bool operator ==(Object other) {
    if (other is! Have) return false;
    final a = _m.entries.where((e) => !e.value.isEmpty).toList();
    final b = other._m.entries.where((e) => !e.value.isEmpty).toList();
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].key != b[i].key || a[i].value != b[i].value) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(_m.keys);

  @override
  String toString() => _m.toString();
}

/// `(autor, seq)` zdarzenia z jego bajtów (dekoduje tylko `EventBody`, bez weryfikacji podpisu).
({Uint8List author, int seq})? eventKeyOf(pb.SignedEvent ev) {
  try {
    final b = pb.EventBody.fromBuffer(ev.body);
    if (b.author.length != 8) return null;
    return (author: Uint8List.fromList(b.author), seq: b.seq.toInt());
  } catch (_) {
    return null;
  }
}

/// Równość bajtów (pomocniczo dla sesji).
bool bytesEqual(List<int> a, List<int> b) => _bytesEq(a, b);
