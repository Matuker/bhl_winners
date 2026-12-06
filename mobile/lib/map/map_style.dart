// Styl podkładu wektorowego SZTAFETY (docs/plan-ui-mobile.md §3.2) na kaflach Protomaps v4.
// Filtry warstw przepisane z motywu Protomaps „dark” (licencja CC0), kolory z `SzMapColors`.
// Etykiety: Inter (zasób aplikacji) i prosty `coalesce` nazw po polsku — złożonych wyrażeń
// `text-field` z motywów Protomaps czytnik stylu nie rysuje. Bez glifów, sprite'ów i adresów:
// wszystko offline.

import 'dart:ui' show Brightness, Color;

import 'package:vector_map_tiles_pmtiles/vector_map_tiles_pmtiles.dart';

import '../ui/tokens.dart';

/// Identyfikator stylu. Wchodzi do klucza pamięci podręcznej kafli na dysku (30 dni), więc
/// każda zmiana warstw wymaga nowej wersji — inaczej telefon pokaże kafle w starym stylu.
const String sztafetaMapThemeId = 'sztafeta-v1';

/// Identyfikator stylu jasnego (osobny klucz kafli w pamięci podręcznej, żeby style się nie mieszały).
const String sztafetaMapThemeLightId = 'sztafeta-light-v1';

/// Motywy podkładu wektorowego (`Theme` z vector_tile_renderer) wg jasności, budowane raz przy pierwszym
/// użyciu. Kolory są wpisywane do stylu przy budowie (`_hex`), więc każdy motyw powstaje z własnej palety,
/// niezależnie od bieżącej. Typ jest wywnioskowany: pakiet vector_tile_renderer nie jest bezpośrednią
/// zależnością aplikacji.
final sztafetaMapThemes = {
  Brightness.dark: SzTheme.runWith(
    Brightness.dark,
    () => _protomaps.build(sztafetaMapLayers()).copyWith(id: sztafetaMapThemeId),
  ),
  Brightness.light: SzTheme.runWith(
    Brightness.light,
    () => _protomaps.build(sztafetaMapLayers()).copyWith(id: sztafetaMapThemeLightId),
  ),
};

const _protomaps = ProtomapsThemes(
  glyphs: '',
  sources: {
    _source: {'type': 'vector'},
  },
);

const String _source = 'protomaps';

/// Rozmiary etykiet (D10): ulice 13 sp; główne ulice, dzielnice i woda 14 sp.
const double _labelStreet = 13;
const double _labelMajor = 14;
const double _labelHaloWidth = 1.5;
const double _districtLetterSpacing = 1;
const double _districtMaxWidth = 8;

/// Progi zoomu gęstości etykiet i zabudowy (§3.2).
const double _zoomDistricts = 11;
const double _zoomWaterLabels = 12;
const double _zoomMajorLabels = 13;
const double _zoomBuildings = 14;
const double _zoomQuarters = 14;
const double _zoomMinorLabels = 15;
const double _zoomMinorRoads = 12;
const double _zoomWaterLines = 12;

/// Mosty: szersze o połowę i z ciemnym obrysem po obu stronach.
const double _bridgeWidthFactor = 1.5;
const double _bridgeCasing = 1.5;

/// Grubości linii (px) w punktach zoomu: [zoom, szerokość, zoom, szerokość, ...].
const List<double> _widthMinor = [12, 0.5, 14, 1.5, 15, 2.5, 18, 11];
const List<double> _widthLink = [13, 0, 13.5, 1, 18, 11];
const List<double> _widthMajor = [10, 0.8, 12, 1.6, 15, 3.5, 18, 13];
const List<double> _widthHighway = [10, 1.2, 12, 2, 15, 5, 18, 15];
const List<double> _widthWaterLine = [12, 0.5, 18, 4];

/// Warstwy stylu SZTAFETY w kolejności rysowania. Kolejność etykiet = priorytet
/// (czytnik stylu przyjmuje pierwszą etykietę, która się mieści).
List<Map<String, Object>> sztafetaMapLayers() => [
  {
    'id': 'background',
    'type': 'background',
    'paint': {'background-color': _hex(SzColors.background)},
  },
  {
    'id': 'earth',
    'type': 'fill',
    'source': _source,
    'source-layer': 'earth',
    'filter': _polygon,
    'paint': {'fill-color': _hex(SzMapColors.earth)},
  },
  {
    'id': 'landuse_green',
    'type': 'fill',
    'source': _source,
    'source-layer': 'landuse',
    'filter': [
      'in',
      'kind',
      'park',
      'forest',
      'wood',
      'nature_reserve',
      'protected_area',
      'national_park',
      'cemetery',
      'golf_course',
      'allotments',
      'garden',
      'grass',
      'grassland',
      'meadow',
      'scrub',
      'recreation_ground',
      'village_green',
      'playground',
    ],
    'paint': {'fill-color': _hex(SzMapColors.green)},
  },
  {
    'id': 'water',
    'type': 'fill',
    'source': _source,
    'source-layer': 'water',
    'filter': _polygon,
    'paint': {'fill-color': _hex(SzMapColors.water)},
  },
  {
    'id': 'water_lines',
    'type': 'line',
    'source': _source,
    'source-layer': 'water',
    'minzoom': _zoomWaterLines,
    'filter': ['in', 'kind', 'river', 'canal', 'stream'],
    'paint': {'line-color': _hex(SzMapColors.water), 'line-width': _interpolate(_widthWaterLine)},
  },
  {
    'id': 'buildings',
    'type': 'fill',
    'source': _source,
    'source-layer': 'buildings',
    'minzoom': _zoomBuildings,
    'paint': {'fill-color': _hex(SzMapColors.building)},
  },
  _road(
    'roads_tunnels',
    [
      'all',
      ['has', 'is_tunnel'],
      ['in', 'kind', 'highway', 'major_road', 'minor_road'],
    ],
    SzMapColors.roadMinor,
    _widthMinor,
  ),
  _road(
    'roads_minor',
    [
      'all',
      ..._surface,
      ['==', 'kind', 'minor_road'],
    ],
    SzMapColors.roadMinor,
    _widthMinor,
    minzoom: _zoomMinorRoads,
  ),
  _road(
    'roads_link',
    [
      'all',
      ..._surface,
      ['has', 'is_link'],
    ],
    SzMapColors.roadMajor,
    _widthLink,
  ),
  _road(
    'roads_major',
    [
      'all',
      ..._surface,
      ['!has', 'is_link'],
      ['==', 'kind', 'major_road'],
    ],
    SzMapColors.roadMajor,
    _widthMajor,
  ),
  _road(
    'roads_highway',
    [
      'all',
      ..._surface,
      ['!has', 'is_link'],
      ['==', 'kind', 'highway'],
    ],
    SzMapColors.roadHighway,
    _widthHighway,
  ),
  // Mosty: obrys pod spodem, potem jasna jezdnia ×1,5 (widać je nad Wisłą z daleka).
  _road(
    'roads_bridges_minor_casing',
    _bridgeMinor,
    SzColors.background,
    _scaled(_widthMinor, _bridgeWidthFactor, plus: 2 * _bridgeCasing),
  ),
  _road(
    'roads_bridges_major_casing',
    _bridgeMajor,
    SzColors.background,
    _scaled(_widthMajor, _bridgeWidthFactor, plus: 2 * _bridgeCasing),
  ),
  _road('roads_bridges_minor', _bridgeMinor, SzMapColors.bridge, _scaled(_widthMinor, _bridgeWidthFactor)),
  _road('roads_bridges_major', _bridgeMajor, SzMapColors.bridge, _scaled(_widthMajor, _bridgeWidthFactor)),
  // Etykiety od najważniejszej: Wisła, dzielnice, główne ulice, osiedla, pozostałe ulice, jeziora.
  _label(
    'water_label_rivers',
    'water',
    ['in', 'kind', 'river', 'canal'],
    SzMapColors.labelWater,
    _labelMajor,
    minzoom: _zoomWaterLabels,
    alongLine: true,
  ),
  _label(
    'places_districts',
    'places',
    [
      'all',
      ['==', 'kind', 'neighbourhood'],
      ['==', 'kind_detail', 'suburb'],
    ],
    SzMapColors.labelPlace,
    _labelMajor,
    minzoom: _zoomDistricts,
    uppercase: true,
  ),
  _label(
    'roads_labels_major',
    'roads',
    ['in', 'kind', 'highway', 'major_road'],
    SzMapColors.labelStreet,
    _labelMajor,
    minzoom: _zoomMajorLabels,
    alongLine: true,
  ),
  _label(
    'places_quarters',
    'places',
    ['==', 'kind', 'macrohood'],
    SzMapColors.labelPlace,
    _labelStreet,
    minzoom: _zoomQuarters,
  ),
  _label(
    'roads_labels_minor',
    'roads',
    ['==', 'kind', 'minor_road'],
    SzMapColors.labelStreet,
    _labelStreet,
    minzoom: _zoomMinorLabels,
    alongLine: true,
  ),
  _label(
    'water_label_lakes',
    'water',
    [
      'all',
      _polygon,
      ['in', 'kind', 'lake', 'water'],
    ],
    SzMapColors.labelWater,
    _labelStreet,
    minzoom: _zoomMinorLabels,
  ),
];

const List<Object> _polygon = [
  '==',
  ['geometry-type'],
  'Polygon',
];

/// Jezdnie na poziomie terenu (bez tuneli i mostów).
const List<Object> _surface = [
  ['!has', 'is_tunnel'],
  ['!has', 'is_bridge'],
];

const List<Object> _bridgeMinor = [
  'all',
  ['has', 'is_bridge'],
  ['==', 'kind', 'minor_road'],
];

const List<Object> _bridgeMajor = [
  'all',
  ['has', 'is_bridge'],
  ['in', 'kind', 'major_road', 'highway'],
];

Map<String, Object> _road(String id, List<Object> filter, Color color, List<double> widths, {double? minzoom}) => {
  'id': id,
  'type': 'line',
  'source': _source,
  'source-layer': 'roads',
  'minzoom': ?minzoom,
  'filter': filter,
  'layout': {'line-cap': 'round', 'line-join': 'round'},
  'paint': {'line-color': _hex(color), 'line-width': _interpolate(widths)},
};

Map<String, Object> _label(
  String id,
  String sourceLayer,
  List<Object> filter,
  Color color,
  double size, {
  required double minzoom,
  bool alongLine = false,
  bool uppercase = false,
}) => {
  'id': id,
  'type': 'symbol',
  'source': _source,
  'source-layer': sourceLayer,
  'minzoom': minzoom,
  'filter': filter,
  'layout': {
    if (alongLine) 'symbol-placement': 'line',
    'text-font': [SzText.family],
    'text-field': [
      'coalesce',
      ['get', 'name:pl'],
      ['get', 'name'],
    ],
    'text-size': size,
    if (uppercase) ...{
      'text-transform': 'uppercase',
      'text-letter-spacing': _districtLetterSpacing,
      'text-max-width': _districtMaxWidth,
    },
  },
  'paint': {
    'text-color': _hex(color),
    'text-halo-color': _hex(SzMapColors.labelHalo),
    'text-halo-width': _labelHaloWidth,
  },
};

/// Interpolacja wykładnicza grubości po zoomie (jak w motywach Protomaps).
List<Object> _interpolate(List<double> stops) => [
  'interpolate',
  ['exponential', 1.6],
  ['zoom'],
  ...stops,
];

/// Skaluje szerokości (co druga wartość) o [factor] i dodaje [plus] tam, gdzie linia jest widoczna.
List<double> _scaled(List<double> stops, double factor, {double plus = 0}) => [
  for (var i = 0; i < stops.length; i++)
    if (i.isEven) stops[i] else if (stops[i] > 0) stops[i] * factor + plus else 0,
];

/// Kolor w zapisie stylu: `#rrggbb` (krycie tokenów mapy zawsze pełne).
String _hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
