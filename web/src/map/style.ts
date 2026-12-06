import { layers, namedFlavor, type Flavor } from '@protomaps/basemaps';
import type { StyleSpecification } from 'maplibre-gl';
import type { Theme } from '../shell/theme';
import { WARSZAWA_TILES_PATH } from './tiles';

/** Archiwum domyślne (zgodność wsteczna); właściwą ścieżkę wybiera `resolveTileSource`. */
export const TILES_PATH = WARSZAWA_TILES_PATH;
/** Czcionki i ikony map: wyłącznie z serwera panelu (zero adresów zewnętrznych). */
export const GLYPHS_PATH = '/data/map-assets/fonts/{fontstack}/{range}.pbf';
/** Brak pliku sprite'ów nie psuje mapy: MapLibre tylko zgłasza brakujące ikony. */
export const spritePath = (theme: Theme): string => `/data/map-assets/sprites/v4/${theme}`;
export const SPRITE_PATH = spritePath('dark');

/** Tło podkładu w każdym motywie (zgodne z tokenem `--color-bg`). */
export const MAP_BACKGROUND: Record<Theme, string> = { dark: '#0b0d10', light: '#f4f5f7' };

/** Stonowane kolory podkładu w tokenach panelu: trasy i znaczniki mają się z niego wyróżniać. */
const flavors: Record<Theme, Flavor> = {
  dark: {
    ...namedFlavor('dark'),
    background: '#0b0d10',
    earth: '#12161b',
    park_a: '#141a1a',
    park_b: '#141a1a',
    water: '#0e1a26',
  },
  light: {
    ...namedFlavor('light'),
    background: '#f4f5f7',
    earth: '#eceef1',
    park_a: '#e1e8e1',
    park_b: '#e1e8e1',
    water: '#cddae6',
  },
};

export const flavorFor = (theme: Theme): Flavor => flavors[theme];

export type TileSourceInfo = { path: string; maxzoom?: number };

/** Pełny styl z kaflami PMTiles. */
export function buildStyle(origin: string, theme: Theme = 'dark', src: TileSourceInfo = { path: TILES_PATH }): StyleSpecification {
  return {
    version: 8,
    glyphs: `${origin}${GLYPHS_PATH}`,
    sprite: `${origin}${spritePath(theme)}`,
    sources: {
      protomaps: {
        type: 'vector',
        url: `pmtiles://${origin}${src.path}`,
        ...(src.maxzoom != null ? { maxzoom: src.maxzoom } : {}),
        attribution: '© OpenStreetMap, Protomaps',
      },
    },
    layers: layers('protomaps', flavors[theme], { lang: 'pl' }),
  };
}

/** Styl przejściowy: gdy pliku kafli nie ma, rysujemy same warstwy na jednolitym tle. */
export function buildBlankStyle(origin: string, theme: Theme = 'dark'): StyleSpecification {
  return {
    version: 8,
    glyphs: `${origin}${GLYPHS_PATH}`,
    sources: {},
    layers: [{ id: 'background', type: 'background', paint: { 'background-color': MAP_BACKGROUND[theme] } }],
  };
}
