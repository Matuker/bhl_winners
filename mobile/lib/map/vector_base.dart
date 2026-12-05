// Podkład A: kafle wektorowe z PMTiles wbudowanego w aplikację (docs/spec/06, sekcja 6).
// Plik z zasobów jest kopiowany do katalogu danych aplikacji przy pierwszym uruchomieniu.
// Żadnych żądań sieciowych: źródło to plik lokalny, styl `ProtomapsThemes.dark` jest w pakiecie.

import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:vector_map_tiles_pmtiles/vector_map_tiles_pmtiles.dart';

/// Ścieżka zasobu z kaflami.
const String pmtilesAsset = 'assets/map/warszawa.pmtiles';

/// Dostęp do wbudowanego pliku PMTiles.
abstract final class VectorBaseSource {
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
}
