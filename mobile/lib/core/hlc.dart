// Zegar hybrydowy: 48 bitów ms + 16 bitów licznika (spec 03 §4).
import 'package:fixnum/fixnum.dart';

/// Znacznik HLC (fixed64 w protobuf).
class Hlc implements Comparable<Hlc> {
  const Hlc(this.value);

  /// Z części czasowej i licznika.
  factory Hlc.of(int wallMs, int counter) =>
      Hlc((Int64(wallMs & 0xFFFFFFFFFFFF) << 16) | Int64(counter & 0xFFFF));

  final Int64 value;

  int get wallMs => value.shiftRightUnsigned(16).toInt();
  int get counter => (value & Int64(0xFFFF)).toInt();

  @override
  int compareTo(Hlc other) {
    // porównanie bez znaku
    final a = value, b = other.value;
    if (a.isNegative != b.isNegative) return a.isNegative ? 1 : -1;
    return a.compareTo(b);
  }

  @override
  bool operator ==(Object other) => other is Hlc && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => 'Hlc($wallMs/$counter)';
}

/// Największe dopuszczalne wyprzedzenie zdalnego znacznika (5 min).
const int hlcMaxAheadMs = 5 * 60 * 1000;

class HlcClock {
  Int64 _last = Int64.ZERO;

  /// Nadanie: `max(ostatni + 1, czas_ścienny_ms << 16)`.
  Hlc now(int wallMs) {
    final wall = Int64(wallMs & 0xFFFFFFFFFFFF) << 16;
    final next = _last + 1;
    _last = next > wall ? next : wall;
    return Hlc(_last);
  }

  /// Odbiór: pomija znacznik wyprzedzający `wallMs` o więcej niż 5 minut.
  void observe(Hlc remote, int wallMs) {
    if (remote.wallMs <= wallMs + hlcMaxAheadMs) {
      if (remote.value > _last) _last = remote.value;
    }
  }
}
