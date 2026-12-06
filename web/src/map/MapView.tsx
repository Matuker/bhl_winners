import { useEffect, useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import * as maplibregl from 'maplibre-gl';
import type { GeoJSONSource, Map as MlMap, StyleSpecification } from 'maplibre-gl';
import type { Feature, FeatureCollection } from 'geojson';
import { Protocol } from 'pmtiles';
import 'maplibre-gl/dist/maplibre-gl.css';
import { MapPinOff } from 'lucide-react';
import type { Id, Obstruction, Site, Vehicle } from '../api/types';
import { Icon } from '../ui/Icon';
import { useTheme, type Theme } from '../shell/theme';
import { buildBlankStyle, buildStyle } from './style';
import { FitAreaControl } from './controls';
import { MAX_ZOOM, MIN_ZOOM, resolveTileSource, TILE_CANDIDATES, type TileSource } from './tiles';
import { EstimateMarker, ObstructionMarker, SiteMarker, SpotMarker, VehicleMarker } from './markers';
import { circleRing, type VehicleEstimate } from './estimate';

/** Linie w kontrakcie to pary [lat, lon]; MapLibre chce [lon, lat]. Jedyne miejsce konwersji. */
const toLngLat = (line: [number, number][]): [number, number][] => line.map(([lat, lon]) => [lon, lat]);

export type MapRoute = { id: string; line: [number, number][]; kind: 'current' | 'proposal' };

/** Szacowana pozycja pojazdu ze starym kontaktem (patrz estimate.ts). */
export type MapEstimate = { vehicle: Vehicle; estimate: VehicleEstimate };

export type MapViewProps = {
  sites?: Site[];
  vehicles?: Vehicle[];
  routes?: MapRoute[];
  obstructions?: Obstruction[];
  estimates?: MapEstimate[];
  /** [lat_min, lon_min, lat_max, lon_max] */
  bbox?: [number, number, number, number];
  selectedSiteId?: Id | null;
  onSiteClick?: (site: Site) => void;
  onMapClick?: (lat: number, lon: number) => void;
  onObstructionClick?: (o: Obstruction) => void;
  /** Znacznik klikniętego miejsca (np. miejsce zgłaszanego utrudnienia). */
  spot?: { lat: number; lon: number } | null;
  className?: string;
};

/** Przybliżony prostokąt etykiety punktu w pikselach ekranu (ikona 28 px + nazwa 11 px). */
function labelBox(name: string, x: number, y: number) {
  const w = 28 + 6 + name.length * 6.4 + 12;
  return { x0: x - 14, x1: x - 14 + w, y0: y - 15, y1: y + 15 };
}

let protocolAdded = false;
function ensureProtocol() {
  if (protocolAdded) return;
  maplibregl.addProtocol('pmtiles', new Protocol().tile);
  protocolAdded = true;
}

/** Wybór archiwum kafli: 'checking' (trwa sondowanie), źródło albo 'missing' (sam styl bez kafli). */
type TilesState = 'checking' | 'missing' | TileSource;

/** MapLibre nie czyta zmiennych CSS, więc kolor tokenu odczytujemy z arkusza stylów. */
const token = (name: string) => getComputedStyle(document.documentElement).getPropertyValue(name).trim();

type Entry = { el: HTMLDivElement; marker: maplibregl.Marker };

const lineCollection = (features: Feature[]): FeatureCollection => ({ type: 'FeatureCollection', features });

export function MapView({ sites = [], vehicles = [], routes = [], obstructions = [], estimates = [], bbox, selectedSiteId, onSiteClick, onMapClick, onObstructionClick, spot, className = '' }: MapViewProps) {
  const box = useRef<HTMLDivElement>(null);
  const mapRef = useRef<MlMap | null>(null);
  const entries = useRef(new Map<string, Entry>());
  const [theme] = useTheme();
  const themeRef = useRef(theme);
  themeRef.current = theme;
  const [tiles, setTiles] = useState<TilesState>('checking');
  const [styleVer, setStyleVer] = useState(0);
  const bboxRef = useRef(bbox);
  bboxRef.current = bbox;
  const [ready, setReady] = useState(false);
  const [ver, setVer] = useState(0);
  const [zoom, setZoom] = useState(12);
  const [view, setView] = useState(0);
  const styleForRef = useRef<((t: Theme) => StyleSpecification) | null>(null);
  const appliedTheme = useRef<Theme>(theme);
  const cb = useRef({ onSiteClick, onMapClick, onObstructionClick, sites, obstructions });
  cb.current = { onSiteClick, onMapClick, onObstructionClick, sites, obstructions };

  useEffect(() => {
    let alive = true;
    void resolveTileSource().then((src) => alive && setTiles(src ?? 'missing'));
    return () => { alive = false; };
  }, []);

  // Mapa powstaje raz, po sprawdzeniu dostępności kafli.
  useEffect(() => {
    if (tiles === 'checking' || !box.current) return;
    ensureProtocol();
    const origin = window.location.origin;
    const source = tiles === 'missing' ? null : tiles;
    const limits = source?.limits ?? null;
    const startTheme = themeRef.current;
    const styleFor = (t: Theme): StyleSpecification => (source
      ? buildStyle(origin, t, { path: source.path, maxzoom: limits?.sourceMaxZoom })
      : buildBlankStyle(origin, t));
    const area = (): [[number, number], [number, number]] => {
      const b = bboxRef.current;
      return b ? [[b[1], b[0]], [b[3], b[2]]] : [[20.94, 52.185], [21.09, 52.275]];
    };
    const map = new maplibregl.Map({
      container: box.current,
      style: styleFor(startTheme),
      bounds: area(),
      fitBoundsOptions: { padding: 24 },
      // Granice kamery wynikają z wczytanego archiwum, nie ze scenariusza; start nadal obejmuje obszar operacyjny.
      minZoom: limits?.minZoom ?? MIN_ZOOM,
      maxZoom: MAX_ZOOM,
      maxBounds: limits?.maxBounds,
      attributionControl: { compact: true },
    });
    mapRef.current = map;
    styleForRef.current = styleFor;
    appliedTheme.current = startTheme;
    map.addControl(new maplibregl.ScaleControl({ unit: 'metric' }), 'bottom-left');
    map.addControl(new maplibregl.NavigationControl({ showCompass: false }), 'bottom-right');
    map.addControl(new FitAreaControl(() => map.fitBounds(area(), { padding: 48 })), 'bottom-right');
    const fit = () => map.fitBounds(area(), { padding: 48, animate: false });
    const ro = new ResizeObserver(() => map.resize());
    ro.observe(box.current);
    // Warstwy własne dodajemy po każdym wczytaniu stylu (pierwszym i po zmianie motywu).
    map.on('style.load', () => {
      const empty = lineCollection([]);
      map.addSource('routes', { type: 'geojson', data: empty });
      map.addSource('obstructions', { type: 'geojson', data: empty });
      map.addSource('estimates', { type: 'geojson', data: empty });
      map.addLayer({ id: 'obstructions-line', type: 'line', source: 'obstructions',
        paint: { 'line-color': ['get', 'color'], 'line-width': 4 } });
      map.addLayer({ id: 'routes-current', type: 'line', source: 'routes', filter: ['==', ['get', 'kind'], 'current'],
        layout: { 'line-cap': 'round', 'line-join': 'round' }, paint: { 'line-color': token('--color-primary'), 'line-width': 4 } });
      map.addLayer({ id: 'routes-proposal', type: 'line', source: 'routes', filter: ['==', ['get', 'kind'], 'proposal'],
        layout: { 'line-join': 'round' }, paint: { 'line-color': token('--color-accent'), 'line-width': 3, 'line-dasharray': [2, 2] } });
      map.addLayer({ id: 'estimates-path', type: 'line', source: 'estimates', filter: ['==', ['get', 'kind'], 'path'],
        layout: { 'line-join': 'round' }, paint: { 'line-color': token('--color-muted'), 'line-width': 3, 'line-dasharray': [1.5, 1.5] } });
      map.addLayer({ id: 'estimates-circle', type: 'line', source: 'estimates', filter: ['==', ['get', 'kind'], 'circle'],
        paint: { 'line-color': token('--color-muted'), 'line-width': 1 } });
      setStyleVer((v) => v + 1);
    });
    map.on('load', () => {
      map.resize();
      fit();
      setReady(true);
    });
    map.on('zoom', () => setZoom(map.getZoom()));
    map.on('moveend', () => setView((v) => v + 1));
    map.on('click', (e) => cb.current.onMapClick?.(e.lngLat.lat, e.lngLat.lng));
    const ents = entries.current;
    return () => {
      ents.forEach((en) => en.marker.remove());
      ents.clear();
      ro.disconnect();
      map.remove();
      mapRef.current = null;
      styleForRef.current = null;
      setReady(false);
    };
    // bbox celowo tylko przy tworzeniu mapy
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [tiles]);

  // Zmiana motywu: nowy styl podkładu; warstwy własne wracają na 'style.load', dane dosyła efekt niżej (styleVer).
  useEffect(() => {
    const map = mapRef.current;
    if (!map || appliedTheme.current === theme) return;
    appliedTheme.current = theme;
    map.setStyle(styleForRef.current!(theme), { diff: false });
  }, [theme, tiles]);

  // Warstwy liniowe.
  useEffect(() => {
    const map = mapRef.current;
    if (!map || !ready) return;
    (map.getSource('routes') as GeoJSONSource | undefined)?.setData(lineCollection(routes.map((r) => ({
      type: 'Feature', properties: { kind: r.kind, id: r.id }, geometry: { type: 'LineString', coordinates: toLngLat(r.line) },
    }))));
    (map.getSource('obstructions') as GeoJSONSource | undefined)?.setData(lineCollection(obstructions.map((o) => ({
      type: 'Feature',
      properties: { color: o.blocks_routing ? token('--color-critical') : token('--color-warn') },
      geometry: { type: 'LineString', coordinates: toLngLat(o.line) },
    }))));
  }, [ready, styleVer, routes, obstructions]);

  // Szacunki pozycji: odcinek przebyty (linia przerywana) i okrąg niepewności (cienka linia).
  useEffect(() => {
    const map = mapRef.current;
    if (!map || !ready) return;
    const feats: Feature[] = [];
    for (const { vehicle, estimate: e } of estimates) {
      feats.push({ type: 'Feature', properties: { kind: 'path', id: vehicle.id }, geometry: { type: 'LineString', coordinates: toLngLat(e.traveled) } });
      feats.push({ type: 'Feature', properties: { kind: 'circle', id: vehicle.id }, geometry: { type: 'LineString', coordinates: circleRing(e.point, e.radiusM) } });
    }
    (map.getSource('estimates') as GeoJSONSource | undefined)?.setData(lineCollection(feats));
  }, [ready, styleVer, estimates]);

  // Znaczniki (DOM + portale Reacta).
  useEffect(() => {
    const map = mapRef.current;
    if (!map || !ready) return;
    const want = new Map<string, { lat: number; lon: number; anchor: 'left' | 'center'; onClick?: () => void }>();
    for (const s of sites) want.set(`s${s.id}`, { lat: s.lat, lon: s.lon, anchor: 'left', onClick: () => {
      const cur = cb.current.sites.find((x) => x.id === s.id);
      if (cur) cb.current.onSiteClick?.(cur);
    } });
    for (const v of vehicles) if (v.pos) want.set(`v${v.id}`, { lat: v.pos.lat, lon: v.pos.lon, anchor: 'center' });
    for (const { vehicle, estimate } of estimates) want.set(`e${vehicle.id}`, { lat: estimate.point[0], lon: estimate.point[1], anchor: 'center' });
    for (const o of obstructions) want.set(`o${o.edge_id}`, { lat: o.lat, lon: o.lon, anchor: 'left', onClick: cb.current.onObstructionClick ? () => {
      const cur = cb.current.obstructions.find((x) => x.edge_id === o.edge_id);
      if (cur) cb.current.onObstructionClick?.(cur);
    } : undefined });
    if (spot) want.set('spot', { lat: spot.lat, lon: spot.lon, anchor: 'center' });
    let changed = false;
    for (const [key, en] of entries.current) {
      if (!want.has(key)) { en.marker.remove(); entries.current.delete(key); changed = true; }
    }
    for (const [key, w] of want) {
      const have = entries.current.get(key);
      if (have) { have.marker.setLngLat([w.lon, w.lat]); continue; }
      const el = document.createElement('div');
      el.addEventListener('click', (ev) => { ev.stopPropagation(); w.onClick?.(); });
      el.style.cursor = w.onClick ? 'pointer' : 'default';
      const marker = new maplibregl.Marker({ element: el, anchor: w.anchor === 'left' ? 'left' : 'center', offset: w.anchor === 'left' ? [-14, 0] : [0, 0] })
        .setLngLat([w.lon, w.lat]).addTo(map);
      entries.current.set(key, { el, marker });
      changed = true;
    }
    if (changed) setVer((v) => v + 1);
  }, [ready, sites, vehicles, obstructions, estimates, spot]);

  // Centrowanie na wybranym punkcie (bez zmiany przybliżenia, chyba że mapa jest oddalona).
  useEffect(() => {
    const map = mapRef.current;
    if (!map || !ready || selectedSiteId == null) return;
    const s = cb.current.sites.find((x) => x.id === selectedSiteId);
    if (s) map.easeTo({ center: [s.lon, s.lat], zoom: Math.max(map.getZoom(), 13), duration: 400 });
  }, [ready, selectedSiteId]);

  // Ukrywanie nachodzących na siebie etykiet punktów: ważniejsze (wybrany, szpital, magazyn) wygrywają.
  const hidden = new Set<Id>();
  const map0 = mapRef.current;
  if (map0 && ready) {
    void view;
    const rank = (s: Site) => (s.id === selectedSiteId ? 0 : s.kind === 'hospital' ? 1 : s.kind === 'warehouse' ? 2 : 3);
    const placed: { x0: number; x1: number; y0: number; y1: number }[] = [];
    for (const s of [...sites].sort((a, b) => rank(a) - rank(b) || a.id - b.id)) {
      const p = map0.project([s.lon, s.lat]);
      const b = labelBox(s.name, p.x, p.y);
      const clash = placed.some((o) => b.x0 < o.x1 && b.x1 > o.x0 && b.y0 < o.y1 && b.y1 > o.y0);
      if (clash && s.id !== selectedSiteId) hidden.add(s.id);
      else placed.push(b);
    }
  }

  void ver;
  const portals: React.ReactNode[] = [];
  for (const s of sites) {
    const en = entries.current.get(`s${s.id}`);
    if (en) portals.push(createPortal(<SiteMarker site={s} selected={s.id === selectedSiteId} zoom={zoom} hideLabel={hidden.has(s.id)} />, en.el, `s${s.id}`));
  }
  for (const v of vehicles) {
    const en = entries.current.get(`v${v.id}`);
    if (en) portals.push(createPortal(<VehicleMarker vehicle={v} zoom={zoom} />, en.el, `v${v.id}`));
  }
  for (const { vehicle } of estimates) {
    const en = entries.current.get(`e${vehicle.id}`);
    if (en) portals.push(createPortal(<EstimateMarker vehicle={vehicle} />, en.el, `e${vehicle.id}`));
  }
  for (const o of obstructions) {
    const en = entries.current.get(`o${o.edge_id}`);
    if (en) portals.push(createPortal(<ObstructionMarker o={o} zoom={zoom} />, en.el, `o${o.edge_id}`));
  }

  const spotEn = entries.current.get('spot');
  if (spot && spotEn) portals.push(createPortal(<SpotMarker />, spotEn.el, 'spot'));

  return (
    <div className={`overflow-hidden rounded-lg border border-line bg-bg ${className || "relative"}`}>
      <div className="absolute inset-0"><div ref={box} className="h-full w-full" /></div>
      {portals}
      {tiles === 'missing' && (
        <div className="absolute top-3 left-3 z-10 flex max-w-sm items-start gap-2 rounded-md border border-warn/60 bg-surface px-3 py-2 text-[13px]">
          <Icon icon={MapPinOff} size={16} className="mt-0.5 shrink-0 text-warn" />
          <div>
            <div className="font-medium text-warn">Brak kafli mapy</div>
            <div className="text-muted">
              Brak pliku <span className="text-text">{TILE_CANDIDATES[0]}</span> i <span className="text-text">{TILE_CANDIDATES[1]}</span>. Warstwy rysowane są na jednolitym tle bez podkładu.
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
