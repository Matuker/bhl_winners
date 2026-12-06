// Tokeny kolorów: rozwiązują się wg bieżącej palety, a `==` działa ze zwykłym `Color`.
import 'dart:ui';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sztafeta/ui/tokens.dart';

/// Porównanie po stronie tokena (`SzColor == Color`), tak jak robi to kod aplikacji i `expect(token, ...)`.
void expectColor(Color token, int argb) {
  expect(token == Color(argb), isTrue, reason: '$token != 0x${argb.toRadixString(16)}');
  expect(token.toARGB32(), argb);
}

void main() {
  tearDown(() => SzTheme.apply(Brightness.dark));

  test('bez ustawienia motywu obowiązuje paleta ciemna', () {
    expect(SzTheme.brightness, Brightness.dark);
    expectColor(SzColors.background, 0xFF0B0D10);
    expectColor(SzColors.critical, 0xFFFF5A4F);
    expectColor(SzMapColors.earth, 0xFF12161B);
  });

  test('równość z Color i hashCode zgadzają się ze zwykłym kolorem', () {
    const plain = Color(0xFFFF5A4F);
    expect(SzColors.critical == plain, isTrue);
    expect(SzColors.critical.hashCode, plain.hashCode);
    expect(SzColors.critical == const Color(0xFFFF5A50), isFalse);
    expect(SzColors.critical == SzColors.warning, isFalse);
    expect(SzColors.critical == SzColors.critical, isTrue);
    // Dopasowanie `expect(rzeczywisty, token)` (token po lewej stronie ==) też przechodzi.
    expect(plain, SzColors.critical);
  });

  test('po zmianie motywu te same stałe dają kolory jasnej palety', () {
    SzTheme.apply(Brightness.light);
    expectColor(SzColors.background, 0xFFF4F5F7);
    expectColor(SzColors.surface, 0xFFFFFFFF);
    expectColor(SzColors.surfaceRaised, 0xFFEEF0F3);
    expectColor(SzColors.border, 0xFFD5D9DF);
    expectColor(SzColors.text, 0xFF14171A);
    expectColor(SzColors.textSecondary, 0xFF565E69);
    expectColor(SzColors.accent, 0xFF0A5FBF);
    expectColor(SzColors.critical, 0xFFC62828);
    expectColor(SzColors.warning, 0xFF8A5A00);
    expectColor(SzColors.positive, 0xFF1A7A3A);
    expectColor(SzColors.primaryButton, 0xFF14171A);
    expectColor(SzColors.onPrimaryButton, 0xFFFFFFFF);
    expect(SzColors.critical == const Color(0xFFFF5A4F), isFalse);

    SzTheme.apply(Brightness.dark);
    expectColor(SzColors.text, 0xFFF5F7FA);
  });

  test('wszystkie odczyty i pochodne kolory idą do bieżącej palety', () {
    const c = SzColors.accent;
    for (final b in Brightness.values) {
      SzTheme.apply(b);
      final real = SzTheme.palette.accent;
      expect(c.toARGB32(), real.toARGB32());
      expect((c.a, c.r, c.g, c.b), (real.a, real.r, real.g, real.b));
      expect(c.colorSpace, real.colorSpace);
      expect(c.computeLuminance(), real.computeLuminance());
      expect(c.withValues(alpha: 0.5), real.withValues(alpha: 0.5));
      expect(c.withAlpha(10), real.withAlpha(10));
    }
  });

  test('scrim zachowuje przezroczystość w obu paletach', () {
    expect(SzColors.scrim.a, closeTo(0xE0 / 255, 0.01));
    SzTheme.apply(Brightness.light);
    expectColor(SzColors.scrim, 0xE0F4F5F7);
  });

  test('styl z const kolorem czyta paletę w chwili użycia', () {
    const style = TextStyle(color: SzColors.text);
    expectColor(style.color!, 0xFFF5F7FA);
    SzTheme.apply(Brightness.light);
    expectColor(style.color!, 0xFF14171A);
  });

  test('runWith podstawia paletę tylko na czas wywołania', () {
    final inside = SzTheme.runWith(Brightness.light, () => SzColors.background.toARGB32());
    expect(inside, 0xFFF4F5F7);
    expect(SzTheme.brightness, Brightness.dark);
    expectColor(SzColors.background, 0xFF0B0D10);
  });

  test('każdy token ma wartość w obu paletach', () {
    for (final t in SzToken.values) {
      expect(SzPalette.dark.of(t), isA<Color>(), reason: t.name);
      expect(SzPalette.light.of(t), isA<Color>(), reason: t.name);
    }
  });
}
