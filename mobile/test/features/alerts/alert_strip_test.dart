// Pasek powiadomień w powłoce i zakładka "Komunikaty" dla każdej roli.

import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/app/alert_strip.dart';
import 'package:sztafeta/app/providers.dart';
import 'package:sztafeta/app/role_destinations.dart';
import 'package:sztafeta/app/shell.dart';
import 'package:sztafeta/contracts/models.dart';
import 'package:sztafeta/ui/tokens.dart';

import '../support.dart';

class _Feed<T> {
  _Feed(this._value);
  T _value;
  final _c = StreamController<T>.broadcast();
  Stream<T> get stream async* {
    yield _value;
    yield* _c.stream;
  }

  void set(T v) {
    _value = v;
    _c.add(v);
  }
}

AnnouncementVM _ann(String text, {bool alarm = false, int minutesAgo = 5}) => AnnouncementVM(
  text: text,
  alarm: alarm,
  info: InfoVM(
    at: DateTime.now().subtract(Duration(minutes: minutesAgo)),
    authorLabel: 'Sztab',
    via: Via.server,
  ),
);

ObstructionVM _obs(int id) => ObstructionVM(
  edgeId: id,
  kind: ObstructionKind.flooded,
  pos: const GeoPoint(52.24, 21.03),
  credibility: 0.5,
  level: CredibilityLevel.probable,
  confirmations: 2,
  expiresAt: DateTime.now().add(const Duration(hours: 2)),
  blocksRouting: true,
  info: InfoVM(at: DateTime.now(), authorLabel: 'K5', via: Via.nearby),
);

RerouteVM _detour() => RerouteVM(
  addedMinutes: 4,
  avoids: 'most',
  obstruction: _obs(7),
  newRoute: const RouteVM(line: [GeoPoint(52.23, 21.0), GeoPoint(52.25, 21.05)], seconds: 600, meters: 5000),
  oldRoute: const RouteVM(line: [GeoPoint(52.23, 21.0), GeoPoint(52.25, 21.05)], seconds: 360, meters: 4000),
);

class _Rig {
  _Rig(this.role, {List<AnnouncementVM> ann = const [], RerouteVM? detour})
    : env = Env(),

      anns = _Feed(ann),
      obstr = _Feed(const <ObstructionVM>[]),
      reroute = _Feed<RerouteVM?>(detour);
  final Env env;
  final Role role;
  final _Feed<List<AnnouncementVM>> anns;
  final _Feed<List<ObstructionVM>> obstr;
  final _Feed<RerouteVM?> reroute;

  List<Override> get overrides => [
    announcementsProvider.overrideWith((ref) => anns.stream),
    obstructionsProvider.overrideWith((ref) => obstr.stream),
    rerouteProposalProvider.overrideWith((ref) => reroute.stream),
  ];
}

Future<void> _pump(WidgetTester tester, _Rig rig) async {
  final who = rig.env.identityService.demoIdentities.firstWhere((d) => d.role == rig.role);
  await rig.env.identityService.activateDemo(who);
  await pumpScreen(tester, const Shell(), rig.env, scaffold: false, height: 1400, extra: rig.overrides);
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(SzMotion.normal * 2);
}

/// Dwie klatki na strumienie i czas na wysunięcie lub schowanie paska.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump(SzMotion.normal * 2);
  await tester.pump();
}

/// Tekst w pasku powiadomienia (ekran zakładki może pokazywać te same treści).
Finder _inStrip(String text) => find.descendant(of: find.byType(AlertStrip), matching: find.textContaining(text));

void main() {
  testWidgets('kierowca: nowy alarm daje pasek i da się otworzyć listę komunikatów', (tester) async {
    final rig = _Rig(Role.driver);
    await _pump(tester, rig);
    expect(find.text('Alarm'), findsNothing);

    rig.anns.set([_ann('Most zamknięty', alarm: true)]);
    await _settle(tester);
    expect(find.textContaining('Most zamknięty'), findsOneWidget);
    expect(find.textContaining('Alarm'), findsOneWidget);

    await tester.tap(find.text('Pokaż'));
    await _settle(tester);
    expect(find.text('Komunikaty sztabu'), findsOneWidget);
    expect(find.text('Pokaż'), findsNothing);
  });

  test('magazyn ma zakładkę Komunikaty', () {
    expect(destinationsFor(Role.warehouse).map((d) => d.label), contains('Komunikaty'));
  });

  for (final role in [Role.facility, Role.driver]) {
    testWidgets('${role.name} ma zakładkę Komunikaty', (tester) async {
      final rig = _Rig(role);
      await _pump(tester, rig);
      await tester.tap(find.text('Komunikaty').last);
      await tester.pump();
      await tester.pump();
      expect(find.text('Komunikaty sztabu'), findsOneWidget);
    });
  }

  testWidgets('kierowca na Kolejce z czekającym objazdem: pasek przełącza na Mapę', (tester) async {
    final rig = _Rig(Role.driver, detour: _detour());
    await _pump(tester, rig);
    expect(find.text('Objazd czeka na decyzję'), findsOneWidget);

    await tester.tap(find.text('Pokaż'));
    await _settle(tester);
    expect(find.text('Objazd czeka na decyzję'), findsNothing);
    expect(find.text('Komunikaty sztabu'), findsNothing);
  });

  testWidgets('stan z chwili startu nie daje paska, poza alarmem', (tester) async {
    final rig = _Rig(Role.facility, ann: [_ann('Woda czynna')]);
    rig.obstr.set([_obs(1)]);
    await _pump(tester, rig);
    expect(_inStrip('Woda czynna'), findsNothing);
    expect(_inStrip('Utrudnienie'), findsNothing);
  });

  testWidgets('alarm obecny przy starcie od razu daje pasek', (tester) async {
    final alarmRig = _Rig(Role.facility, ann: [_ann('Woda czynna'), _ann('Ewakuacja', alarm: true)]);
    await _pump(tester, alarmRig);
    expect(_inStrip('Ewakuacja'), findsOneWidget);
    expect(_inStrip('Woda czynna'), findsNothing);
  });

  testWidgets('nowe utrudnienie daje pasek; odrzucenie ukrywa i nie wraca', (tester) async {
    final rig = _Rig(Role.facility);
    await _pump(tester, rig);
    rig.obstr.set([_obs(9)]);
    await _settle(tester);
    expect(find.textContaining('Utrudnienie: Zalana droga'), findsOneWidget);

    await tester.tap(find.byTooltip('Odrzuć'));
    await _settle(tester);
    expect(find.textContaining('Utrudnienie'), findsNothing);

    rig.obstr.set([_obs(9)]);
    await _settle(tester);
    expect(find.textContaining('Utrudnienie'), findsNothing);
  });
}
