// Polityka ponawiania połączeń Nearby (po teście na trzech telefonach, 5–6.12.2026):
// po nieudanej próbie telefony mają próbować ponownie szybko, bo na granicy zasięgu
// wykrycie bywa chwilowe, a długie przerwy wyglądały jak „nie mogą się znaleźć”.
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/transport/nearby/nearby_transport.dart';

void main() {
  test('pierwsza próba po wykryciu idzie od razu', () {
    expect(nearbyRetryBackoff(initial: true, fails: 0), Duration.zero);
    expect(nearbyRetryBackoff(initial: true, fails: 7), Duration.zero);
  });

  test('kolejne próby: 2 s, 4 s, 8 s i nigdy dłużej niż 8 s', () {
    expect(nearbyRetryBackoff(initial: false, fails: 0), const Duration(seconds: 2));
    expect(nearbyRetryBackoff(initial: false, fails: 1), const Duration(seconds: 4));
    expect(nearbyRetryBackoff(initial: false, fails: 2), const Duration(seconds: 8));
    for (final fails in [3, 4, 5, 20]) {
      expect(nearbyRetryBackoff(initial: false, fails: fails), const Duration(seconds: 8), reason: 'fails=$fails');
    }
  });

  test('limity czasu jednej próby są krótsze niż pół minuty', () {
    // zmierzone zestawienie połączenia po samym Bluetooth: ok. 6,5 s
    expect(kNearbyRequestTimeout, const Duration(seconds: 12));
    expect(kNearbyAcceptTimeout, const Duration(seconds: 10));
  });
}
