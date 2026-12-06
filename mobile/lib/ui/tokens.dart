// Tokeny wizualne SZTAFETY (docs/spec/07-mobile.md, sekcja 5).
// Dwa motywy: ciemny (domyślny w kodzie) i jasny, wybierane w ustawieniach lub wg systemu.
// Jeden akcent. Kolory znaczeniowe tylko dla stanu.
//
// Stałe `SzColors.x` i `SzMapColors.x` zostają `static const Color`, więc wszędzie nadal
// działają w wyrażeniach `const`. Są to jednak obiekty [SzColor], które w chwili malowania
// czytają kolor z bieżącej palety ([SzTheme.palette]) — tak samo robi `CupertinoDynamicColor`.
// Skutek: po zmianie motywu widżety `const` nie przebudują się same, dlatego `SztafetaApp`
// montuje drzewo od nowa (klucz zależny od jasności).

import 'dart:ui' show Brightness, ColorSpace;

import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart' show Diagnosticable, DiagnosticLevel;
import 'package:flutter/painting.dart';

/// Nazwy kolorów palety (jedna na każdą stałą [SzColors] i [SzMapColors]).
enum SzToken {
  background,
  surface,
  surfaceRaised,
  border,
  borderStrong,
  text,
  textSecondary,
  textDim,
  accent,
  accentSubtle,
  scrim,
  critical,
  warning,
  positive,
  primaryButton,
  onPrimaryButton,
  earth,
  water,
  green,
  building,
  roadMinor,
  roadMajor,
  roadHighway,
  bridge,
  labelStreet,
  labelPlace,
  labelWater,
  labelHalo,
  schematicLand,
  schematicWater,
  schematicMajor,
  schematicMid,
  schematicMinor,
  schematicLocal,
}

/// Komplet kolorów jednego motywu.
class SzPalette {
  const SzPalette({
    required this.brightness,
    required this.background,
    required this.surface,
    required this.surfaceRaised,
    required this.border,
    required this.borderStrong,
    required this.text,
    required this.textSecondary,
    required this.textDim,
    required this.accent,
    required this.accentSubtle,
    required this.scrim,
    required this.critical,
    required this.warning,
    required this.positive,
    required this.primaryButton,
    required this.onPrimaryButton,
    required this.earth,
    required this.water,
    required this.green,
    required this.building,
    required this.roadMinor,
    required this.roadMajor,
    required this.roadHighway,
    required this.bridge,
    required this.labelStreet,
    required this.labelPlace,
    required this.labelWater,
    required this.labelHalo,
    required this.schematicLand,
    required this.schematicWater,
    required this.schematicMajor,
    required this.schematicMid,
    required this.schematicMinor,
    required this.schematicLocal,
  });

  final Brightness brightness;
  final Color background;
  final Color surface;
  final Color surfaceRaised;
  final Color border;
  final Color borderStrong;
  final Color text;
  final Color textSecondary;
  final Color textDim;
  final Color accent;
  final Color accentSubtle;
  final Color scrim;
  final Color critical;
  final Color warning;
  final Color positive;
  final Color primaryButton;
  final Color onPrimaryButton;
  final Color earth;
  final Color water;
  final Color green;
  final Color building;
  final Color roadMinor;
  final Color roadMajor;
  final Color roadHighway;
  final Color bridge;
  final Color labelStreet;
  final Color labelPlace;
  final Color labelWater;
  final Color labelHalo;
  final Color schematicLand;
  final Color schematicWater;
  final Color schematicMajor;
  final Color schematicMid;
  final Color schematicMinor;
  final Color schematicLocal;

  /// Ciemny: wartości wprost ze specyfikacji (docs/spec/07-mobile.md, sekcja 5).
  static const SzPalette dark = SzPalette(
    brightness: Brightness.dark,
    background: Color(0xFF0B0D10),
    surface: Color(0xFF161A1F),
    surfaceRaised: Color(0xFF1D2229),
    border: Color(0xFF262C34),
    borderStrong: Color(0xFF3A434E),
    text: Color(0xFFF5F7FA),
    textSecondary: Color(0xFFA8B0BA),
    textDim: Color(0xFF848D99),
    accent: Color(0xFF4DA3FF),
    accentSubtle: Color(0xFF1E2D3E),
    scrim: Color(0xE00B0D10),
    critical: Color(0xFFFF5A4F),
    warning: Color(0xFFFFB020),
    positive: Color(0xFF3DDC84),
    primaryButton: Color(0xFFF2F4F7),
    onPrimaryButton: Color(0xFF0B0D10),
    earth: Color(0xFF12161B),
    water: Color(0xFF16304A),
    green: Color(0xFF13201B),
    building: Color(0xFF181D23),
    roadMinor: Color(0xFF262C34),
    roadMajor: Color(0xFF3A434E),
    roadHighway: Color(0xFF4C5765),
    bridge: Color(0xFF8D99A8),
    labelStreet: Color(0xFFA8B0BA),
    labelPlace: Color(0xFFC7CDD4),
    labelWater: Color(0xFF7FAAD3),
    labelHalo: Color(0xFF0B0D10),
    schematicLand: Color(0xFF0F1216),
    schematicWater: Color(0xFF14202B),
    schematicMajor: Color(0xFF5A6572),
    schematicMid: Color(0xFF3F4853),
    schematicMinor: Color(0xFF2E353D),
    schematicLocal: Color(0xFF262C34),
  );

  /// Jasny: jak `:root[data-theme='light']` w panelu (web/src/styles.css); pozostałe kolory dobrane
  /// w tym samym duchu (płasko, neutralnie, jeden akcent). Kontrasty sprawdza test/ui/light_palette_test.dart.
  static const SzPalette light = SzPalette(
    brightness: Brightness.light,
    background: Color(0xFFF4F5F7),
    surface: Color(0xFFFFFFFF),
    surfaceRaised: Color(0xFFEEF0F3),
    border: Color(0xFFD5D9DF),
    borderStrong: Color(0xFF808994),
    text: Color(0xFF14171A),
    textSecondary: Color(0xFF565E69),
    textDim: Color(0xFF626A75),
    accent: Color(0xFF0A5FBF),
    accentSubtle: Color(0xFFDFEAF7),
    scrim: Color(0xE0F4F5F7),
    critical: Color(0xFFC62828),
    warning: Color(0xFF8A5A00),
    positive: Color(0xFF1A7A3A),
    primaryButton: Color(0xFF14171A),
    onPrimaryButton: Color(0xFFFFFFFF),
    earth: Color(0xFFEDEFF2),
    water: Color(0xFFC6DAEC),
    green: Color(0xFFDCE8DA),
    building: Color(0xFFE2E5E9),
    roadMinor: Color(0xFFD3D8DE),
    roadMajor: Color(0xFFBBC2CB),
    roadHighway: Color(0xFF9CA5B1),
    bridge: Color(0xFF4B5563),
    labelStreet: Color(0xFF4A525C),
    labelPlace: Color(0xFF14171A),
    labelWater: Color(0xFF2B5F93),
    labelHalo: Color(0xFFF4F5F7),
    schematicLand: Color(0xFFEBEDF0),
    schematicWater: Color(0xFFCADDEE),
    schematicMajor: Color(0xFF98A1AD),
    schematicMid: Color(0xFFB2B9C3),
    schematicMinor: Color(0xFFC8CDD4),
    schematicLocal: Color(0xFFD5D9DF),
  );

  Color of(SzToken t) => switch (t) {
    SzToken.background => background,
    SzToken.surface => surface,
    SzToken.surfaceRaised => surfaceRaised,
    SzToken.border => border,
    SzToken.borderStrong => borderStrong,
    SzToken.text => text,
    SzToken.textSecondary => textSecondary,
    SzToken.textDim => textDim,
    SzToken.accent => accent,
    SzToken.accentSubtle => accentSubtle,
    SzToken.scrim => scrim,
    SzToken.critical => critical,
    SzToken.warning => warning,
    SzToken.positive => positive,
    SzToken.primaryButton => primaryButton,
    SzToken.onPrimaryButton => onPrimaryButton,
    SzToken.earth => earth,
    SzToken.water => water,
    SzToken.green => green,
    SzToken.building => building,
    SzToken.roadMinor => roadMinor,
    SzToken.roadMajor => roadMajor,
    SzToken.roadHighway => roadHighway,
    SzToken.bridge => bridge,
    SzToken.labelStreet => labelStreet,
    SzToken.labelPlace => labelPlace,
    SzToken.labelWater => labelWater,
    SzToken.labelHalo => labelHalo,
    SzToken.schematicLand => schematicLand,
    SzToken.schematicWater => schematicWater,
    SzToken.schematicMajor => schematicMajor,
    SzToken.schematicMid => schematicMid,
    SzToken.schematicMinor => schematicMinor,
    SzToken.schematicLocal => schematicLocal,
  };
}

/// Bieżący motyw (stan globalny, bo tokeny są stałymi). Ustawia go `SztafetaApp`; bez tego
/// (testy, ekrany poza aplikacją) obowiązuje paleta ciemna.
abstract final class SzTheme {
  static SzPalette _palette = SzPalette.dark;

  static SzPalette get palette => _palette;
  static Brightness get brightness => _palette.brightness;

  static SzPalette paletteFor(Brightness b) => b == Brightness.light ? SzPalette.light : SzPalette.dark;

  /// Jedyne miejsce zmiany motywu. Samo nie przebudowuje interfejsu (patrz nagłówek pliku).
  static void apply(Brightness b) => _palette = paletteFor(b);

  /// Wykonuje [body] z tymczasowo ustawioną paletą (budowa stylu mapy dla motywu innego niż bieżący).
  static T runWith<T>(Brightness b, T Function() body) {
    final saved = _palette;
    _palette = paletteFor(b);
    try {
      return body();
    } finally {
      _palette = saved;
    }
  }
}

/// Kolor zależny od bieżącej palety. Wzorzec jak `CupertinoDynamicColor`: implementuje [Color]
/// i wszystkie odczyty deleguje do koloru z [SzTheme.palette]. Równość i `hashCode` liczone
/// z rozwiązanego koloru, więc `SzColors.critical == const Color(0xFFFF5A4F)` w ciemnym motywie.
class SzColor with Diagnosticable implements Color {
  const SzColor(this.token);

  final SzToken token;

  Color get resolved => SzTheme.palette.of(token);

  @override
  double get a => resolved.a;
  @override
  double get r => resolved.r;
  @override
  double get g => resolved.g;
  @override
  double get b => resolved.b;
  @override
  ColorSpace get colorSpace => resolved.colorSpace;

  @override
  // ignore: deprecated_member_use
  int get value => resolved.value;
  @override
  int toARGB32() => resolved.toARGB32();
  @override
  // ignore: deprecated_member_use
  int get alpha => resolved.alpha;
  @override
  // ignore: deprecated_member_use
  int get red => resolved.red;
  @override
  // ignore: deprecated_member_use
  int get green => resolved.green;
  @override
  // ignore: deprecated_member_use
  int get blue => resolved.blue;
  @override
  // ignore: deprecated_member_use
  double get opacity => resolved.opacity;

  @override
  double computeLuminance() => resolved.computeLuminance();
  @override
  Color withValues({double? alpha, double? red, double? green, double? blue, ColorSpace? colorSpace}) =>
      resolved.withValues(alpha: alpha, red: red, green: green, blue: blue, colorSpace: colorSpace);
  @override
  Color withAlpha(int a) => resolved.withAlpha(a);
  @override
  // ignore: deprecated_member_use
  Color withOpacity(double opacity) => resolved.withOpacity(opacity);
  @override
  // ignore: deprecated_member_use
  Color withRed(int r) => resolved.withRed(r);
  @override
  // ignore: deprecated_member_use
  Color withGreen(int g) => resolved.withGreen(g);
  @override
  // ignore: deprecated_member_use
  Color withBlue(int b) => resolved.withBlue(b);

  @override
  bool operator ==(Object other) => other is Color && other.toARGB32() == toARGB32();

  @override
  int get hashCode => resolved.hashCode;

  @override
  String toString({DiagnosticLevel minLevel = DiagnosticLevel.info}) => 'SzColor(${token.name}: $resolved)';
}

/// Paleta. Wartości ze specyfikacji (ciemna) i z jasnego trybu panelu (jasna), patrz [SzPalette].
/// Każda stała jest obiektem [SzColor]: koloru nie ustala przy kompilacji, tylko w chwili użycia
/// czyta go z bieżącej palety ([SzTheme]), więc `const TextStyle(color: SzColors.text)` działa w obu motywach.
abstract final class SzColors {
  static const Color background = SzColor(SzToken.background);
  static const Color surface = SzColor(SzToken.surface);

  /// Drugi poziom powierzchni (jak `--color-surface-2` w panelu): poziom odcieniem zamiast ramki.
  static const Color surfaceRaised = SzColor(SzToken.surfaceRaised);
  static const Color border = SzColor(SzToken.border);

  /// Ramka elementów interaktywnych: przyciski drugorzędne, pola.
  static const Color borderStrong = SzColor(SzToken.borderStrong);
  static const Color text = SzColor(SzToken.text);
  static const Color textSecondary = SzColor(SzToken.textSecondary);

  /// Informacja przestarzała: szary, nadal czytelny (min. 4,5:1 na tle i obu powierzchniach).
  static const Color textDim = SzColor(SzToken.textDim);

  /// Jedyny akcent: trasa, dane w ruchu, element aktywny.
  static const Color accent = SzColor(SzToken.accent);

  /// Tło zaznaczenia (akcent ok. 14% na powierzchni); akcent na nim min. 4,5:1, tekst min. 13:1.
  static const Color accentSubtle = SzColor(SzToken.accentSubtle);

  /// Nieprzezroczysta w 88% płytka pod etykietami na mapie.
  static const Color scrim = SzColor(SzToken.scrim);

  /// Kolory znaczeniowe: wyłącznie stan.
  static const Color critical = SzColor(SzToken.critical);
  static const Color warning = SzColor(SzToken.warning);
  static const Color positive = SzColor(SzToken.positive);

  /// Główny przycisk: kontrastowy do tła (jasny w ciemnym motywie, ciemny w jasnym).
  static const Color primaryButton = SzColor(SzToken.primaryButton);
  static const Color onPrimaryButton = SzColor(SzToken.onPrimaryButton);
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
/// Jak [SzColors]: wartość zależy od bieżącej palety.
abstract final class SzMapColors {
  static const Color earth = SzColor(SzToken.earth);
  static const Color water = SzColor(SzToken.water);

  /// Parki i lasy.
  static const Color green = SzColor(SzToken.green);

  /// Zabudowa (od zoomu 14).
  static const Color building = SzColor(SzToken.building);
  static const Color roadMinor = SzColor(SzToken.roadMinor);
  static const Color roadMajor = SzColor(SzToken.roadMajor);
  static const Color roadHighway = SzColor(SzToken.roadHighway);

  /// Mosty: wyraźnie kontrastowe wobec ziemi, szersze (×1,5), z obrysem w kolorze tła — widać je nad Wisłą z daleka.
  static const Color bridge = SzColor(SzToken.bridge);
  static const Color labelStreet = SzColor(SzToken.labelStreet);
  static const Color labelPlace = SzColor(SzToken.labelPlace);
  static const Color labelWater = SzColor(SzToken.labelWater);

  /// Obwódka etykiet (1,5 px).
  static const Color labelHalo = SzColor(SzToken.labelHalo);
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
