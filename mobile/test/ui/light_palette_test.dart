// Kontrasty palet (WCAG 2.x: (L1 + 0,05) / (L2 + 0,05)). Jasna musi spełniać te same progi co ciemna
// (tekst i textDim min. 4,5:1 na tle i obu powierzchniach; akcent na accentSubtle min. 4,5:1).
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/ui/tokens.dart';

double contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  for (final (name, p) in [('ciemna', SzPalette.dark), ('jasna', SzPalette.light)]) {
    group('paleta $name', () {
      final grounds = {'tło': p.background, 'powierzchnia': p.surface, 'powierzchnia wyżej': p.surfaceRaised};

      for (final g in grounds.entries) {
        test('tekst i tekst drugorzędny na: ${g.key}', () {
          expect(contrast(p.text, g.value), greaterThanOrEqualTo(7));
          expect(contrast(p.textSecondary, g.value), greaterThanOrEqualTo(4.5));
        });

        test('textDim na: ${g.key} min. 4,5:1', () {
          expect(contrast(p.textDim, g.value), greaterThanOrEqualTo(4.5));
        });

        test('akcent i kolory znaczeniowe na: ${g.key} min. 4,5:1', () {
          for (final c in [p.accent, p.critical, p.warning, p.positive]) {
            expect(contrast(c, g.value), greaterThanOrEqualTo(4.5), reason: c.toARGB32().toRadixString(16));
          }
        });
      }

      test('textDim jest słabszy od textSecondary (hierarchia)', () {
        expect(contrast(p.textDim, p.surface), lessThan(contrast(p.textSecondary, p.surface)));
      });

      test('zaznaczenie: akcent na accentSubtle min. 4,5:1, tekst min. 7:1', () {
        expect(contrast(p.accent, p.accentSubtle), greaterThanOrEqualTo(4.5));
        expect(contrast(p.text, p.accentSubtle), greaterThanOrEqualTo(7));
      });

      test('główny przycisk: tekst na przycisku min. 7:1', () {
        expect(contrast(p.onPrimaryButton, p.primaryButton), greaterThanOrEqualTo(7));
      });

      test('ramka elementów interaktywnych min. 3:1 na powierzchni (WCAG 1.4.11)', () {
        // Ciemna paleta (ze specyfikacji) ma tu mniej; wymóg dotyczy nowej, jasnej.
        if (p.brightness == Brightness.light) {
          expect(contrast(p.borderStrong, p.surface), greaterThanOrEqualTo(3));
          expect(contrast(p.borderStrong, p.background), greaterThanOrEqualTo(3));
        }
        expect(contrast(p.border, p.surface), greaterThan(1.1));
      });

      test('mapa: etykiety czytelne na ziemi, etykieta wody na wodzie', () {
        expect(contrast(p.labelStreet, p.earth), greaterThanOrEqualTo(4.5));
        expect(contrast(p.labelPlace, p.earth), greaterThanOrEqualTo(4.5));
        expect(contrast(p.labelWater, p.water), greaterThanOrEqualTo(4.5));
        expect(contrast(p.labelHalo, p.labelPlace), greaterThanOrEqualTo(7));
      });

      test('mapa: trasa (akcent) i utrudnienia (krytyczny) wyraźne na ziemi i wodzie', () {
        expect(contrast(p.accent, p.earth), greaterThanOrEqualTo(4.5));
        expect(contrast(p.critical, p.earth), greaterThanOrEqualTo(4.5));
        expect(contrast(p.accent, p.water), greaterThanOrEqualTo(3));
      });

      test('mapa: hierarchia dróg i most wyraźnie odcinający się od ziemi', () {
        expect(contrast(p.roadMajor, p.earth), greaterThan(contrast(p.roadMinor, p.earth)));
        expect(contrast(p.roadHighway, p.earth), greaterThan(contrast(p.roadMajor, p.earth)));
        expect(contrast(p.bridge, p.earth), greaterThanOrEqualTo(3));
        expect(contrast(p.bridge, p.roadHighway), greaterThan(1.3));
      });
    });
  }

  test('jasna paleta ma wartości z jasnego trybu panelu', () {
    const p = SzPalette.light;
    expect(p.background.toARGB32(), 0xFFF4F5F7);
    expect(p.surface.toARGB32(), 0xFFFFFFFF);
    expect(p.surfaceRaised.toARGB32(), 0xFFEEF0F3);
    expect(p.border.toARGB32(), 0xFFD5D9DF);
    expect(p.text.toARGB32(), 0xFF14171A);
    expect(p.textSecondary.toARGB32(), 0xFF565E69);
    expect(p.accent.toARGB32(), 0xFF0A5FBF);
    expect(p.critical.toARGB32(), 0xFFC62828);
    expect(p.warning.toARGB32(), 0xFF8A5A00);
    expect(p.positive.toARGB32(), 0xFF1A7A3A);
    expect(p.primaryButton.toARGB32(), 0xFF14171A);
    expect(p.onPrimaryButton.toARGB32(), 0xFFFFFFFF);
  });
}
