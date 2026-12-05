import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/transport/lan/framing.dart';

Uint8List _bytes(int n, int seed) => Uint8List.fromList(List.generate(n, (i) => (i * 7 + seed) & 0xff));

void main() {
  test('kodowanie: 4 bajty długości big endian + treść', () {
    final f = encodeFrame(Uint8List.fromList([9, 8, 7]));
    expect(f, [0, 0, 0, 3, 9, 8, 7]);
  });

  test('ramka pusta jest poprawna', () {
    final d = FrameDecoder();
    final out = d.add(encodeFrame(Uint8List(0)));
    expect(out.length, 1);
    expect(out.single, isEmpty);
  });

  test('skleja strumień pocięty na dowolnych granicach', () {
    final frames = [_bytes(1, 1), _bytes(1000, 2), _bytes(32 * 1024, 3), _bytes(5, 4)];
    final stream = BytesBuilder();
    for (final f in frames) {
      stream.add(encodeFrame(f));
    }
    final all = stream.toBytes();
    for (final step in [1, 2, 3, 5, 7, 4096, all.length]) {
      final d = FrameDecoder();
      final got = <Uint8List>[];
      for (var i = 0; i < all.length; i += step) {
        got.addAll(d.add(all.sublist(i, i + step > all.length ? all.length : i + step)));
      }
      expect(got.length, frames.length, reason: 'krok $step');
      for (var i = 0; i < frames.length; i++) {
        expect(got[i], frames[i], reason: 'krok $step, ramka $i');
      }
    }
  });

  test('kilka ramek w jednym kawałku', () {
    final d = FrameDecoder();
    final b = BytesBuilder()
      ..add(encodeFrame(_bytes(3, 1)))
      ..add(encodeFrame(_bytes(4, 2)));
    expect(d.add(b.toBytes()).length, 2);
  });

  test('ramka za duża: dekoder rzuca wyjątek po samym nagłówku', () {
    final d = FrameDecoder();
    final head = Uint8List(4);
    ByteData.view(head.buffer).setUint32(0, kLanMaxFrame + 1, Endian.big);
    expect(() => d.add(head), throwsA(isA<FrameTooLarge>()));
  });

  test('ramka za duża: kodowanie odmawia, dokładnie limit przechodzi', () {
    expect(() => encodeFrame(Uint8List(kLanMaxFrame + 1)), throwsA(isA<FrameTooLarge>()));
    expect(encodeFrame(Uint8List(kLanMaxFrame)).length, kLanMaxFrame + 4);
  });
}
