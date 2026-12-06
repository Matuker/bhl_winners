import { describe, expect, it, vi } from 'vitest';
import { buildBlankStyle, buildStyle, MAP_BACKGROUND, spritePath } from './style';
import { cameraLimits, MAX_ZOOM, MIN_ZOOM, pickTileSource, REGION_TILES_PATH, resolveTileSource, WARSZAWA_TILES_PATH } from './tiles';

const bg = (s: ReturnType<typeof buildStyle>) => {
  const l = s.layers.find((x) => x.type === 'background');
  return l && 'paint' in l ? (l.paint as Record<string, unknown>)['background-color'] : undefined;
};

describe('styl mapy', () => {
  it('jasny i ciemny różnią się tłem i ścieżką sprite\'ów', () => {
    const d = buildStyle('http://x', 'dark');
    const l = buildStyle('http://x', 'light');
    expect(bg(d)).not.toEqual(bg(l));
    expect(bg(d)).toBe(MAP_BACKGROUND.dark);
    expect(bg(l)).toBe(MAP_BACKGROUND.light);
    expect(d.sprite).toBe('http://x/data/map-assets/sprites/v4/dark');
    expect(l.sprite).toBe('http://x/data/map-assets/sprites/v4/light');
    expect(spritePath('light')).toMatch(/\/light$/);
  });

  it('źródło wektorowe dostaje ścieżkę archiwum i maxzoom', () => {
    const s = buildStyle('http://x', 'light', { path: REGION_TILES_PATH, maxzoom: 13 });
    expect(s.sources.protomaps).toMatchObject({ url: `pmtiles://http://x${REGION_TILES_PATH}`, maxzoom: 13 });
  });

  it('styl bez kafli też ma tło zależne od motywu', () => {
    expect(bg(buildBlankStyle('http://x', 'light'))).toBe(MAP_BACKGROUND.light);
    expect(bg(buildBlankStyle('http://x', 'dark'))).toBe(MAP_BACKGROUND.dark);
  });
});

describe('wybór archiwum kafli', () => {
  it('region ma pierwszeństwo, potem warszawa, potem nic', async () => {
    const probe = vi.fn(async (p: string) => p !== 'nic');
    expect(await pickTileSource(probe)).toBe(REGION_TILES_PATH);
    expect(probe).toHaveBeenCalledTimes(1);
    expect(await pickTileSource(async (p) => p === WARSZAWA_TILES_PATH)).toBe(WARSZAWA_TILES_PATH);
    expect(await pickTileSource(async () => false)).toBeNull();
  });

  it('resolveTileSource: nagłówek daje granice kamery, błąd odczytu zostawia źródło bez granic', async () => {
    const h = { minLon: 20, minLat: 52, maxLon: 22, maxLat: 53, maxZoom: 13 };
    const ok = await resolveTileSource(async () => true, async () => h);
    expect(ok?.path).toBe(REGION_TILES_PATH);
    expect(ok?.limits?.sourceMaxZoom).toBe(13);
    const bad = await resolveTileSource(async (p) => p === WARSZAWA_TILES_PATH, async () => { throw new Error('x'); });
    expect(bad).toEqual({ path: WARSZAWA_TILES_PATH, limits: null });
    expect(await resolveTileSource(async () => false)).toBeNull();
  });
});

describe('granice kamery z nagłówka', () => {
  it('margines 5%, zoom źródła = maxZoom archiwum, przybliżenie do 18', () => {
    const c = cameraLimits({ minLon: 20, minLat: 52, maxLon: 22, maxLat: 53, maxZoom: 13 });
    expect(c.maxBounds[0][0]).toBeCloseTo(19.9);
    expect(c.maxBounds[0][1]).toBeCloseTo(51.95);
    expect(c.maxBounds[1][0]).toBeCloseTo(22.1);
    expect(c.maxBounds[1][1]).toBeCloseTo(53.05);
    expect(c.sourceMaxZoom).toBe(13);
    expect(c.maxZoom).toBe(MAX_ZOOM);
    expect(c.minZoom).toBe(MIN_ZOOM);
  });

  it('zoom źródła nie przekracza 18', () => {
    expect(cameraLimits({ minLon: 0, minLat: 0, maxLon: 1, maxLat: 1, maxZoom: 22 }).sourceMaxZoom).toBe(18);
  });
});
