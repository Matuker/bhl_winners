// Podkład A: kafle wektorowe z PMTiles wbudowanego w aplikację (docs/spec/06, sekcja 6).
// Plik z zasobów jest kopiowany do katalogu danych aplikacji przy pierwszym uruchomieniu.
// Żadnych żądań sieciowych: źródło to plik lokalny, styl SZTAFETY jest w kodzie (map_style.dart).

import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart';
import 'package:vector_map_tiles_pmtiles/vector_map_tiles_pmtiles.dart';

import '../ui/tokens.dart';
import 'map_style.dart';

/// Ścieżka zasobu z kaflami.
const String pmtilesAsset = 'assets/map/warszawa.pmtiles';

/// Dostęp do wbudowanego pliku PMTiles.
abstract final class VectorBaseSource {
  static Future<PmTilesVectorTileProvider>? _shared;
  static PmTilesVectorTileProvider? _opened;

  /// Dostawca otwarty wcześniej w tym procesie (kolejne wejście na mapę bez czekania).
  static PmTilesVectorTileProvider? get opened => _opened;

  /// Kopiuje zasób do katalogu danych aplikacji (jeśli go tam nie ma albo ma inny rozmiar)
  /// i zwraca ścieżkę pliku.
  static Future<String> ensureLocalCopy({String asset = pmtilesAsset, Directory? targetDir}) async {
    final dir = targetDir ?? await getApplicationSupportDirectory();
    final file = File(p.join(dir.path, p.basename(asset)));
    final data = await rootBundle.load(asset);
    if (!await file.exists() || await file.length() != data.lengthInBytes) {
      await dir.create(recursive: true);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), flush: true);
      await tmp.rename(file.path);
    }

    return file.path;
  }

  /// Dostawca kafli dla `VectorTileLayer`: kopiuje zasób przy pierwszym uruchomieniu i otwiera plik.
  static Future<PmTilesVectorTileProvider> openProvider({String asset = pmtilesAsset, Directory? targetDir}) async {
    final path = await ensureLocalCopy(asset: asset, targetDir: targetDir);

    return PmTilesVectorTileProvider.fromSource(path);
  }

  /// Jeden dostawca na proces: kopiowanie i otwarcie pliku tylko przy pierwszym wejściu na mapę.
  /// Po błędzie następne wejście próbuje od nowa.
  static Future<PmTilesVectorTileProvider> sharedProvider() => _shared ??= _openShared();

  static Future<PmTilesVectorTileProvider> _openShared() async {
    try {
      final provider = await openProvider();
      _opened = provider;

      return provider;
    } catch (error) {
      _shared = null;
      debugPrint('Podkład wektorowy niedostępny, zostaje schematyczny: $error');

      rethrow;
    }
  }
}

/// Podkład wektorowy w stylu SZTAFETY. Dopóki dostawca kafli się nie otworzy (pierwsze kopiowanie
/// pliku), albo gdy otwarcie się nie uda, rysuje [fallback] (podkład schematyczny), a nie puste tło.
class VectorBaseLayer extends StatelessWidget {
  const VectorBaseLayer({super.key, required this.provider, required this.fallback, this.initialProvider});

  /// Otwierany dostawca kafli.
  final Future<PmTilesVectorTileProvider> provider;

  /// Dostawca już otwarty (bez klatki zaślepki przy kolejnym wejściu na mapę).
  final PmTilesVectorTileProvider? initialProvider;

  /// Zaślepka na czas otwierania pliku i po błędzie.
  final Widget fallback;

  /// Wyrenderowane kafle trafiają na dysk: drugie wejście na mapę jest natychmiastowe.
  static const Duration fileCacheTtl = Duration(days: 30);

  /// Kafle mają zoom 0–14; powyżej skalujemy kafel z14.
  static const double maximumZoom = 18;

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<PmTilesVectorTileProvider>(future: provider, initialData: initialProvider, builder: _buildLayer);

  Widget _buildLayer(BuildContext context, AsyncSnapshot<PmTilesVectorTileProvider> snapshot) {
    final tiles = snapshot.data;
    if (tiles == null) return fallback;

    return VectorTileLayer(
      theme: sztafetaMapThemes[SzTheme.brightness]!,
      tileProviders: TileProviders({'protomaps': tiles}),
      fileCacheTtl: fileCacheTtl,
      maximumZoom: maximumZoom,
    );
  }
}
