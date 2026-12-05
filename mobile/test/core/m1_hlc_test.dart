// M1: zegar hybrydowy, wygasanie, kody odrzuceń.
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/core/hlc.dart';
import 'package:sztafeta/core/priority.dart';
import 'package:sztafeta/core/trust.dart';

void main() {
  test('HLC: now() jest rosnące, także przy tym samym czasie ściennym', () {
    final c = HlcClock();
    final a = c.now(1000);
    final b = c.now(1000);
    expect(a.wallMs, 1000);
    expect(b.value, a.value + 1);
    expect(c.now(999).value, b.value + 1);
    expect(c.now(2000).wallMs, 2000);
  });

  test('HLC: observe przyjmuje zdalny znacznik, ale nie dalej niż 5 min w przód', () {
    final c = HlcClock();
    c.now(1000);
    c.observe(Hlc.of(1000 + 60000, 7), 1000);
    expect(c.now(1000).wallMs, 61000);
    final c2 = HlcClock();
    c2.now(1000);
    c2.observe(Hlc.of(1000 + 300001, 0), 1000);
    expect(c2.now(1000).wallMs, 1000);
    c2.observe(Hlc.of(1000 + 300000, 0), 1000);
    expect(c2.now(1000).wallMs, 301000);
  });

  test('Hlc: wallMs i counter', () {
    final h = Hlc(Int64(1780000100000) << 16 | Int64(100));
    expect(h.wallMs, 1780000100000);
    expect(h.counter, 100);
  });

  test('isExpired: granica now >= hlc_ms + ttl*1000', () {
    final h = Hlc.of(1000000, 0);
    expect(isExpired(h, 600, 1000000 + 599999), isFalse);
    expect(isExpired(h, 600, 1000000 + 600000), isTrue);
    expect(isExpired(h, 0, 1 << 50), isFalse);
  });

  test('Reject.code jak w Rust', () {
    expect(Reject.values.map((r) => r.code).toList(), [
      'malformed',
      'unknown_author',
      'bad_signature',
      'revoked',
      'unauthorized',
      'wrong_scope',
      'expired',
    ]);
  });
}
