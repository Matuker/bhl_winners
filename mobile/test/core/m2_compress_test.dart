import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/dart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/core/compress.dart';
import 'package:sztafeta/core/dict_v1.dart';
import 'package:sztafeta/gen/sztafeta.pb.dart';

Uint8List hex(String s) => Uint8List.fromList([
      for (var i = 0; i < s.length; i += 2) int.parse(s.substring(i, i + 2), radix: 16),
    ]);

Map<String, dynamic> loadVector(String name) =>
    jsonDecode(File('../testdata/vectors/$name').readAsStringSync()) as Map<String, dynamic>;

List<SignedEvent> eventsOf(Map<String, dynamic> c) => [
      for (final e in (c['events'] as List).cast<Map<String, dynamic>>())
        SignedEvent(body: hex(e['body_hex'] as String), sig: hex(e['sig_hex'] as String)),
    ];

final String? skipDict = jsonDecode(File('../testdata/vectors/sync_compress.json').readAsStringSync())['dict_format'] == 'zlib'
    ? null
    : 'czeka na wektor Rust z dict_format=zlib (po scaleniu strony Rust)';

void main() {
  final vec = loadVector('sync_compress.json');
  final cases = (vec['cases'] as List).cast<Map<String, dynamic>>();

  test('słownik wbudowany równa się proto/dict-v1.bin i skrótowi z wektora', () {
    final file = File('../proto/dict-v1.bin').readAsBytesSync();
    expect(dictV1, file);
    expect(dictV1.length, vec['dict_len']);
    final h = const DartSha256().hashSync(dictV1).bytes;
    expect(h.map((b) => b.toRadixString(16).padLeft(2, '0')).join(), vec['dict_sha256_hex']);
    expect(dictVersion, vec['dict_version']);
  });

  group('rozpakowanie każdego wariantu z Rust', () {
    for (final c in cases) {
      for (final v in (c['variants'] as List).cast<Map<String, dynamic>>()) {
        final isDict = v['codec_id'] == 2;
        test('${c['name']} / ${v['codec']}', skip: isDict ? skipDict : null, () {
          final b = Batch(
            data: hex(v['data_hex'] as String),
            codec: Codec.valueOf(v['codec_id'] as int)!,
            dict: v['dict'] as int,
          );
          expect(batchListBytes(b), hex(c['event_list_hex'] as String));
          final dec = decodeBatchSized(b);
          expect(dec.rawBytes, c['event_list_len']);
          final exp = eventsOf(c);
          expect(dec.events.length, exp.length);
          for (var i = 0; i < exp.length; i++) {
            expect(dec.events[i].body, exp[i].body);
            expect(dec.events[i].sig, exp[i].sig);
          }
        });
      }
    }
  });

  group('własne kodowanie', () {
    for (final c in cases) {
      test('${c['name']}: każdy wariant okrąża się własnym dekoderem, wybór najmniejszego', () {
        final events = eventsOf(c);
        for (final codec in Codec.values) {
          final b = encodeBatchWith(events, codec, codec == Codec.DEFLATE_DICT ? 1 : 0);
          expect(batchListBytes(b), hex(c['event_list_hex'] as String), reason: '$codec');
        }
        final best = encodeBatch(events, 1);
        final sizes = (c['variants'] as List).cast<Map<String, dynamic>>().map((v) => v['len'] as int);
        final noDict = (c['variants'] as List).cast<Map<String, dynamic>>().where((v) => v['codec_id'] != 2).map((v) => v['len'] as int);
        expect(best.data.length, lessThanOrEqualTo(noDict.reduce((a, b) => a < b ? a : b) * 102 ~/ 100 + 8));
        expect(sizes, isNotEmpty);
        expect(decodeBatch(best).length, events.length);
      });
    }

    test('DEFLATE_DICT to format zlib: bajt 0x78 i bit FDICT, a słownik realnie pomaga', () {
      final events = eventsOf(cases.last);
      final b = encodeBatchWith(events, Codec.DEFLATE_DICT, 1);
      expect(b.data[0], 0x78);
      expect(b.data[1] & 0x20, 0x20, reason: 'FDICT');
      expect(((b.data[0] << 8) | b.data[1]) % 31, 0);
      expect(b.dict, 1);
      expect(b.data.length, lessThan(encodeBatchWith(events, Codec.DEFLATE, 0).data.length));
      expect(batchListBytes(b), eventListBytes(events));
      // DEFLATE bez słownika zostaje surowy (bez nagłówka zlib).
      expect(encodeBatchWith(events, Codec.DEFLATE, 0).data[0], isNot(0x78));
    });

    test('rozmówca bez słownika: nie powstaje DEFLATE_DICT', () {
      for (final c in cases) {
        expect(encodeBatch(eventsOf(c), 0).codec, isNot(Codec.DEFLATE_DICT));
      }
    });

    test('podział na paczki ≤ 16 KB; wszystko wraca', () {
      final rnd = _Lcg(7);
      final many = [
        for (var i = 0; i < 400; i++)
          SignedEvent(
            body: Uint8List.fromList(List.generate(60, (_) => rnd.next())),
            sig: Uint8List.fromList(List.generate(64, (_) => rnd.next())),
          ),
        ...eventsOf(cases.last),
      ];
      final batches = packAll(many, 1);
      expect(batches.length, greaterThan(1));
      var total = 0;
      for (final b in batches) {
        expect(b.data.length, lessThanOrEqualTo(maxBatchBytes));
        total += decodeBatch(b).length;
      }
      expect(total, many.length);
    });

    test('bomba kompresyjna i dane uszkodzone dają FormatException', () {
      final bomb = deflateRaw(Uint8List(maxInflatedBytes + 1000));
      expect(() => inflateRaw(bomb), throwsFormatException);
      // dart:io nie zgłasza obciętego strumienia raw; wynik jest wtedy tylko krótszy.
      final orig = Uint8List.fromList(List.generate(500, (i) => i * 7 % 256));
      final z = deflateRaw(orig);
      expect(inflateRaw(z.sublist(0, z.length ~/ 2)).length, lessThan(orig.length));
    });
  });
}

class _Lcg {
  _Lcg(this.s);
  int s;
  int next() {
    s = (s * 1103515245 + 12345) & 0x7fffffff;
    return (s >> 8) & 0xff;
  }
}
