import { PMTiles } from 'pmtiles';

/** Archiwa kafli, od najszerszego: cały obszar Warszawy, potem sam obszar scenariusza. */
export const REGION_TILES_PATH = '/data/tiles/region.pmtiles';
export const WARSZAWA_TILES_PATH = '/data/tiles/warszawa.pmtiles';
export const TILE_CANDIDATES: readonly string[] = [REGION_TILES_PATH, WARSZAWA_TILES_PATH];

/** Najmniejsze przybliżenie, od którego pozwalamy oddalać mapę (pasuje do archiwów z zoomem 0-14). */
export const MIN_ZOOM = 8;
/** Największe przybliżenie: powyżej `maxzoom` archiwum MapLibre rozciąga ostatni poziom kafli. */
export const MAX_ZOOM = 18;
/** Margines poza granicami archiwum (ułamek jego rozmiaru). */
export const BOUNDS_PAD = 0.05;

/** Czy pod adresem leży prawdziwe archiwum (a nie index.html z podmiany SPA). */
export async function probeTiles(path: string): Promise<boolean> {
  try {
    const r = await fetch(path, { headers: { Range: 'bytes=0-1' } });
    if (!(r.status === 200 || r.status === 206)) return false;
    return !(r.headers.get('content-type') ?? '').includes('text/html');
  } catch {
    return false;
  }
}

/** Pierwszy dostępny kandydat z listy (kolejność = pierwszeństwo) albo null: wtedy styl bez kafli. */
export async function pickTileSource(
  probe: (path: string) => Promise<boolean> = probeTiles,
  candidates: readonly string[] = TILE_CANDIDATES,
): Promise<string | null> {
  for (const path of candidates) if (await probe(path)) return path;
  return null;
}

export type ArchiveHeader = { minLon: number; minLat: number; maxLon: number; maxLat: number; maxZoom: number };

export type CameraLimits = {
  /** [[lon_min, lat_min], [lon_max, lat_max]] z marginesem. */
  maxBounds: [[number, number], [number, number]];
  minZoom: number;
  /** Maksymalne przybliżenie kamery (overzoom ponad archiwum). */
  maxZoom: number;
  /** Zoom źródła wektorowego: MapLibre nie prosi o kafle głębsze niż ma archiwum. */
  sourceMaxZoom: number;
};

/** Granice kamery wynikają z wczytanego archiwum, nie ze scenariusza. */
export function cameraLimits(h: ArchiveHeader): CameraLimits {
  const dLon = (h.maxLon - h.minLon) * BOUNDS_PAD;
  const dLat = (h.maxLat - h.minLat) * BOUNDS_PAD;
  return {
    maxBounds: [[h.minLon - dLon, h.minLat - dLat], [h.maxLon + dLon, h.maxLat + dLat]],
    minZoom: MIN_ZOOM,
    maxZoom: MAX_ZOOM,
    sourceMaxZoom: Math.min(h.maxZoom, MAX_ZOOM),
  };
}

export type TileSource = { path: string; limits: CameraLimits | null };

/** Wybiera archiwum i czyta jego nagłówek. Gdy nagłówka nie da się odczytać, mapa działa bez ograniczeń kamery. */
export async function resolveTileSource(
  probe: (path: string) => Promise<boolean> = probeTiles,
  readHeader: (path: string) => Promise<ArchiveHeader> = async (path) => {
    return new PMTiles(`${window.location.origin}${path}`).getHeader();
  },
): Promise<TileSource | null> {
  const path = await pickTileSource(probe);
  if (!path) return null;
  try {
    return { path, limits: cameraLimits(await readHeader(path)) };
  } catch {
    return { path, limits: null };
  }
}
