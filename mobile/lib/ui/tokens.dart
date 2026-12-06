// Tokeny wizualne SZTAFETY (docs/spec/07-mobile.md, sekcja 5).
// Jedyny motyw jest ciemny. Jeden akcent. Kolory znaczeniowe tylko dla stanu.

import 'package:flutter/animation.dart';
import 'package:flutter/painting.dart';

/// Paleta. Wartości wprost ze specyfikacji.
abstract final class SzColors {
  static const Color background = Color(0xFF0B0D10);
  static const Color surface = Color(0xFF161A1F);

  /// Drugi poziom powierzchni (jak `--color-surface-2` w panelu): poziom odcieniem zamiast ramki.
  static const Color surfaceRaised = Color(0xFF1D2229);
  static const Color border = Color(0xFF262C34);

  /// Ramka elementów interaktywnych: przyciski drugorzędne, pola.
  static const Color borderStrong = Color(0xFF3A434E);
  static const Color text = Color(0xFFF5F7FA);
  static const Color textSecondary = Color(0xFFA8B0BA);

  /// Informacja przestarzała: szary, nadal czytelny (min. 4,5:1 na tle i obu powierzchniach).
  static const Color textDim = Color(0xFF848D99);

  /// Jedyny akcent: trasa, dane w ruchu, element aktywny.
  static const Color accent = Color(0xFF4DA3FF);

  /// Tło zaznaczenia (akcent ok. 14% na powierzchni); akcent na nim 5,3:1, tekst 13:1.
  static const Color accentSubtle = Color(0xFF1E2D3E);

  /// Nieprzezroczysta w 88% płytka pod etykietami na mapie.
  static const Color scrim = Color(0xE00B0D10);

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

  /// Wysokość dolnej nawigacji.
  static const double navBar = 64;

  /// Średnica znacznika na mapie (cel dotyku nadal [touch]).
  static const double marker = 40;
  static const double border = 1;

  /// Ramka zaznaczenia (kafel, wybór) i pasek akcentu nad wybraną pozycją nawigacji.
  static const double borderSelected = 2;

  /// Kwadrat pod ikoną stanu (pasek łączności, baner odrzucenia).
  static const double iconTile = 32;
  static const double icon = 24;
  static const double iconSmall = 20;
  static const double iconLarge = 28;
}

/// Kolory podkładu mapy (styl SZTAFETY na kaflach Protomaps). Kontrasty w docs/plan-ui-mobile.md §2.1.
abstract final class SzMapColors {
  static const Color earth = Color(0xFF12161B);
  static const Color water = Color(0xFF16304A);

  /// Parki i lasy.
  static const Color green = Color(0xFF13201B);

  /// Zabudowa (od zoomu 14).
  static const Color building = Color(0xFF181D23);
  static const Color roadMinor = Color(0xFF262C34);
  static const Color roadMajor = Color(0xFF3A434E);
  static const Color roadHighway = Color(0xFF4C5765);

  /// Mosty: jaśniejsze, szersze (×1,5), z ciemnym obrysem — widać je nad Wisłą z daleka.
  static const Color bridge = Color(0xFF8D99A8);
  static const Color labelStreet = Color(0xFFA8B0BA);
  static const Color labelPlace = Color(0xFFC7CDD4);
  static const Color labelWater = Color(0xFF7FAAD3);

  /// Obwódka etykiet (1,5 px).
  static const Color labelHalo = Color(0xFF0B0D10);
}

/// Ruch: krótko, bez odbić i pętli. Jedyny wyjątek to rysowanie objazdu (widoczne na projektorze).
abstract final class SzMotion {
  /// Zaznaczenie, stan przycisku.
  static const Duration fast = Duration(milliseconds: 150);

  /// Zmiana stanu znacznika, kolor odliczania.
  static const Duration normal = Duration(milliseconds: 200);

  /// Potwierdzenie, gaśnięcie trasy, przestawienie listy.
  static const Duration slow = Duration(milliseconds: 250);

  /// Rysowanie objazdu na mapie.
  static const Duration routeDraw = Duration(milliseconds: 700);

  /// Podświetlenie zmiany (jak w panelu).
  static const Duration highlight = Duration(seconds: 2);
  static const Curve enter = Curves.easeOutCubic;
  static const Curve exit = Curves.easeInCubic;
}

/// Typografia: Inter (wbudowana), cyfry tabelaryczne we wszystkich stylach.
/// Treść min. 16 sp; etykiety pomocnicze 14 sp; liczby kluczowe 28–40 sp.
abstract final class SzText {
  static const String family = 'Inter';
  static const List<FontFeature> _tabular = [FontFeature.tabularFigures()];

  static const TextStyle display = TextStyle(
    fontFamily: family,
    fontSize: 40,
    fontWeight: FontWeight.w700,
    height: 1.15,
    color: SzColors.text,
    fontFeatures: _tabular,
  );

  /// Główne odliczanie, podsumowanie trasy.
  static const TextStyle numberLarge = TextStyle(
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

  /// Słowo stanu obok ikony stanu.
  static const TextStyle labelStrong = TextStyle(
    fontFamily: family,
    fontSize: 14,
    fontWeight: FontWeight.w600,
    height: 1.35,
    color: SzColors.text,
    fontFeatures: _tabular,
  );

  /// Nagłówek sekcji: wersaliki (tekst podaje wywołujący), treść ma dominować nad etykietą.
  static const TextStyle sectionLabel = TextStyle(
    fontFamily: family,
    fontSize: 14,
    fontWeight: FontWeight.w600,
    height: 1.35,
    letterSpacing: 0.6,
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
