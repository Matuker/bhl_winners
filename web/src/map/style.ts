import { layers, namedFlavor, type Flavor } from '@protomaps/basemaps';
import type { StyleSpecification } from 'maplibre-gl';

export const TILES_PATH = '/data/tiles/warszawa.pmtiles';
/** Czcionki i ikony map: wyłącznie z serwera panelu (zero adresów zewnętrznych). */
export const GLYPHS_PATH = '/data/map-assets/fonts/{fontstack}/{range}.pbf';
export const SPRITE_PATH = '/data/map-assets/sprites/v4/dark';

/** Ciemny styl w tokenach panelu (tło #0B0D10), bez żadnych dodatkowych kolorów akcentowych. */
const flavor: Flavor = {
  ...namedFlavor('dark'),
  background: '#0b0d10',
  earth: '#12161b',
  park_a: '#141a1a',
  park_b: '#141a1a',
  water: '#0e1a26',
};

function common(origin: string): Pick<StyleSpecification, 'version' | 'glyphs' | 'sprite'> {
  return { version: 8, glyphs: `${origin}${GLYPHS_PATH}`, sprite: `${origin}${SPRITE_PATH}` };
}

/** Pełny styl z kaflami PMTiles. */
export function buildStyle(origin: string): StyleSpecification {
  return {
    ...common(origin),
    sources: { protomaps: { type: 'vector', url: `pmtiles://${origin}${TILES_PATH}`, attribution: '© OpenStreetMap, Protomaps' } },
    layers: layers('protomaps', flavor, { lang: 'pl' }),
  };
}

/** Styl przejściowy: gdy pliku kafli nie ma, rysujemy same warstwy na ciemnym tle. */
export function buildBlankStyle(origin: string): StyleSpecification {
  return {
    version: 8,
    glyphs: `${origin}${GLYPHS_PATH}`,
    sources: {},
    layers: [{ id: 'background', type: 'background', paint: { 'background-color': '#0b0d10' } }],
  };
}
