// Styl podkładu mapy: dwa motywy z osobnymi identyfikatorami (klucz kafli w pamięci podręcznej).
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/map/map.dart';
import 'package:sztafeta/ui/tokens.dart';

void main() {
  tearDown(() => SzTheme.apply(Brightness.dark));

  test('ciemny zachowuje dotychczasowy identyfikator, jasny ma własny', () {
    expect(sztafetaMapThemes[Brightness.dark]!.id, 'sztafeta-v1');
    expect(sztafetaMapThemes[Brightness.light]!.id, 'sztafeta-light-v1');
    expect(sztafetaMapThemeId, isNot(sztafetaMapThemeLightId));
  });

  test('kolory stylu są wpisane z właściwej palety, niezależnie od bieżącej', () {
    SzTheme.apply(Brightness.light);
    final dark = SzTheme.runWith(Brightness.dark, sztafetaMapLayers).first['paint']! as Map;
    final light = SzTheme.runWith(Brightness.light, sztafetaMapLayers).first['paint']! as Map;
    expect(dark['background-color'], '#0b0d10');
    expect(light['background-color'], '#f4f5f7');
    expect(SzTheme.brightness, Brightness.light, reason: 'bieżąca paleta nietknięta');
  });
}
