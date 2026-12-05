import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:fixnum/fixnum.dart';
import 'package:sztafeta/core/ranges.dart';
import 'package:sztafeta/gen/sztafeta.pb.dart' as pb;

Uint8List hex(String s) => authorFromHex(s);
String toHex(List<int> b) => byteKeyHex(b);

Have haveOf(List<dynamic> l) {
  final h = Have();
  for (final a in l.cast<Map<String, dynamic>>()) {
    final r = RangeSet.fromPairs([
      for (final p in (a['pairs'] as List)) ((p as List)[0] as int, p[1] as int),
    ]);
    for (final (lo, hi) in r.toPairs()) {
      for (var s = lo; s <= hi; s++) {
        h.insert(hex(a['author'] as String), s);
      }
    }
  }
  return h;
}

List<dynamic> pairsOf(Have h) => [
      for (final e in h.entries)
        {
          'author': toHex(e.key),
          'pairs': [
            for (final (l, hh) in e.value.toPairs()) [l, hh],
          ],
        },
    ];

void main() {
  final vec = jsonDecode(File('../testdata/vectors/sync_ranges.json').readAsStringSync()) as Map<String, dynamic>;

  test('wektor: wstawienia dają pary', () {
    for (final c in (vec['inserts'] as List).cast<Map<String, dynamic>>()) {
      final r = RangeSet();
      for (final s in (c['inserts'] as List).cast<int>()) {
        r.insert(s);
      }
      expect(
        [for (final (l, h) in r.toPairs()) [l, h]],
        c['pairs'],
        reason: c['name'] as String,
      );
    }
  });

  test('wektor: różnice Have', () {
    for (final c in (vec['diffs'] as List).cast<Map<String, dynamic>>()) {
      final a = haveOf(c['a'] as List);
      final b = haveOf(c['b'] as List);
      expect(jsonEncode(pairsOf(a.difference(b))), jsonEncode(c['a_minus_b']), reason: c['name'] as String);
      expect(jsonEncode(pairsOf(b.difference(a))), jsonEncode(c['b_minus_a']), reason: c['name'] as String);
    }
  });

  test('wektor: serializacja Have i have_hash zgodne z Rust', () {
    for (final c in (vec['have_hashes'] as List).cast<Map<String, dynamic>>()) {
      final h = haveOf(c['have'] as List);
      expect(toHex(h.toProto().writeToBuffer()), c['have_proto_hex'], reason: c['name'] as String);
      expect(toHex(h.hash()), c['have_hash_hex'], reason: c['name'] as String);
    }
  });

  test('losowa kolejność wstawiania daje te same pary', () {
    final a = RangeSet();
    for (final s in [5, 1, 3, 2, 9, 4, 10]) {
      a.insert(s);
    }
    expect(a.toPairs(), [(1, 5), (9, 10)]);
    expect(a.contains(3) && !a.contains(6) && a.contains(10) && !a.contains(11), isTrue);
  });

  test('Have z sieci: zła długość autora i nieparzysta końcówka są pomijane', () {
    final h = Have();
    h.insert(Uint8List(8), 1);
    final p = h.toProto();
    p.authors.add(pb.AuthorRanges(author: [1, 2, 3], ranges: [Int64(1), Int64(2)]));
    expect(Have.fromProto(p), h);
  });
}
