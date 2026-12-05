// Tokeny wizualne SZTAFETY (docs/spec/07-mobile.md, sekcja 5).
// Jedyny motyw jest ciemny. Jeden akcent. Kolory znaczeniowe tylko dla stanu.

import 'package:flutter/painting.dart';

/// Paleta. Wartości wprost ze specyfikacji.
abstract final class SzColors {
  static const Color background = Color(0xFF0B0D10);
  static const Color surface = Color(0xFF161A1F);
  static const Color border = Color(0xFF262C34);
  static const Color text = Color(0xFFF5F7FA);
  static const Color textSecondary = Color(0xFFA8B0BA);

  /// Informacja przestarzała: szary, nadal czytelny (min. 4,5:1 na tle i powierzchni).
  static const Color textDim = Color(0xFF7B8490);

  /// Jedyny akcent: trasa, dane w ruchu, element aktywny.
  static const Color accent = Color(0xFF4DA3FF);

  /// Kolory znaczeniowe: wyłącznie stan.
  static const Color critical = Color(0xFFFF5A4F);
  static const Color warning = Color(0xFFFFB020);
  static const Color positive = Color(0xFF3DDC84);

  /// Główny przycisk: jasny, z ciemnym tekstem.
  static const Color primaryButton = Color(0xFFF2F4F7);
  static const Color onPrimaryButton = Color(0xFF0B0D10);
}

/// Siatka 4/8 px.
abstract final class SzSpace {
  static const double s4 = 4;
  static const double s8 = 8;
  static const double s12 = 12;
  static const double s16 = 16;
  static const double s24 = 24;
  static const double s32 = 32;
  static const double s48 = 48;
}

abstract final class SzRadius {
  static const double small = 6;
  static const double normal = 8;
  static final BorderRadius smallAll = BorderRadius.circular(small);
  static final BorderRadius normalAll = BorderRadius.circular(normal);
}

abstract final class SzSize {
  /// Minimalny cel dotyku.
  static const double touch = 56;

  /// Wysokość głównej akcji na dole ekranu.
  static const double bigAction = 64;
  static const double border = 1;
  static const double icon = 24;
}

/// Typografia: Inter (wbudowana), cyfry tabelaryczne we wszystkich stylach.
/// Treść min. 16 sp; etykiety pomocnicze 14 sp; liczby kluczowe 28–40 sp.
abstract final class SzText {
  static const String family = 'Inter';
  static const List<FontFeature> _tabular = [FontFeature.tabularFigures()];

  static const TextStyle display = TextStyle(
    fontFamily: family,
    fontSize: 36,
    fontWeight: FontWeight.w700,
    height: 1.15,
    color: SzColors.text,
    fontFeatures: _tabular,
  );
  static const TextStyle number = TextStyle(
    fontFamily: family,
    fontSize: 28,
    fontWeight: FontWeight.w700,
    height: 1.15,
    color: SzColors.text,
    fontFeatures: _tabular,
  );
  static const TextStyle headline = TextStyle(
    fontFamily: family,
    fontSize: 24,
    fontWeight: FontWeight.w600,
    height: 1.25,
    color: SzColors.text,
    fontFeatures: _tabular,
  );
  static const TextStyle title = TextStyle(
    fontFamily: family,
    fontSize: 20,
    fontWeight: FontWeight.w600,
    height: 1.3,
    color: SzColors.text,
    fontFeatures: _tabular,
  );
  static const TextStyle body = TextStyle(
    fontFamily: family,
    fontSize: 16,
    fontWeight: FontWeight.w400,
    height: 1.4,
    color: SzColors.text,
    fontFeatures: _tabular,
  );
  static const TextStyle bodyStrong = TextStyle(
    fontFamily: family,
    fontSize: 16,
    fontWeight: FontWeight.w600,
    height: 1.4,
    color: SzColors.text,
    fontFeatures: _tabular,
  );
  static const TextStyle label = TextStyle(
    fontFamily: family,
    fontSize: 14,
    fontWeight: FontWeight.w500,
    height: 1.35,
    color: SzColors.textSecondary,
    fontFeatures: _tabular,
  );
  static const TextStyle caption = TextStyle(
    fontFamily: family,
    fontSize: 14,
    fontWeight: FontWeight.w400,
    height: 1.35,
    color: SzColors.textSecondary,
    fontFeatures: _tabular,
  );
}
