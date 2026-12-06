// Szacunek bieżącej pozycji pojazdu, który stracił kontakt. Czysta funkcja, bez zależności od sklepu i mapy.
// Dane: ostatnia znana pozycja (Vehicle.pos), linia trasy (Vehicle.route, [lat, lon]) i prędkość z planu
// (PlanDraft.routes[].stops[].eta_ms względem PlanDraft.computed_at_ms), a gdy planu brak — 30 km/h
// (stała z oszacowania czasów w sz-domain::forecast).

import type { PlanDraft, Vehicle } from '../api/types';

export type LatLon = [number, number];

export const FALLBACK_SPEED_KMH = 30;
const MIN_SPEED_KMH = 10;
const MAX_SPEED_KMH = 80;
/** Dalej od trasy niż tyle ostatnia pozycja nie jest uznana za leżącą na niej — brak szacunku. */
export const MAX_OFF_ROUTE_M = 1000;
export const MIN_RADIUS_M = 150;
export const MAX_RADIUS_M = 3000;
export const RADIUS_FRACTION = 0.2;

export type VehicleEstimate = {
  /** Szacowana pozycja na linii trasy. */
  point: LatLon;
  /** Odcinek trasy od ostatniej znanej pozycji do szacunku (do narysowania). */
  traveled: LatLon[];
  /** Przebyty dystans od ostatniej pozycji, m. */
  distanceM: number;
  radiusM: number;
  speedKmh: number;
  speedSource: 'plan' | 'fallback';
  /** Szacunek doszedł do końca trasy. */
  atEnd: boolean;
  /** Czas od ostatniej znanej pozycji, ms. */
  ageMs: number;
};

const M_PER_DEG = 111_320;

/** Rzut równoprostokątny na metry względem szerokości `lat0`. */
function xy(p: LatLon, lat0: number): [number, number] {
  return [p[1] * M_PER_DEG * Math.cos((lat0 * Math.PI) / 180), p[0] * M_PER_DEG];
}

function segLenM(a: LatLon, b: LatLon): number {
  const pa = xy(a, a[0]);
  const pb = xy(b, a[0]);
  return Math.hypot(pb[0] - pa[0], pb[1] - pa[1]);
}

export function lineLengthM(line: LatLon[]): number {
  let s = 0;
  for (let i = 1; i < line.length; i++) s += segLenM(line[i - 1], line[i]);
  return s;
}

/** Rzut punktu na łamaną: dystans wzdłuż linii od jej początku i odległość od linii. */
export function projectOnLine(line: LatLon[], p: LatLon): { alongM: number; offM: number } {
  let best = { alongM: 0, offM: Infinity };
  let acc = 0;
  for (let i = 1; i < line.length; i++) {
    const lat0 = line[i - 1][0];
    const a = xy(line[i - 1], lat0), b = xy(line[i], lat0), q = xy(p, lat0);
    const dx = b[0] - a[0], dy = b[1] - a[1];
    const len = Math.hypot(dx, dy);
    const t = len === 0 ? 0 : Math.max(0, Math.min(1, ((q[0] - a[0]) * dx + (q[1] - a[1]) * dy) / (len * len)));
    const off = Math.hypot(q[0] - (a[0] + t * dx), q[1] - (a[1] + t * dy));
    if (off < best.offM) best = { alongM: acc + t * len, offM: off };
    acc += len;
  }
  return best;
}

/** Fragment linii między dystansami `fromM` i `toM` od jej początku (punkty graniczne interpolowane). */
function sliceLine(line: LatLon[], fromM: number, toM: number): LatLon[] {
  const out: LatLon[] = [];
  let acc = 0;
  for (let i = 1; i < line.length; i++) {
    const a = line[i - 1], b = line[i];
    const len = segLenM(a, b);
    const at = (m: number): LatLon => {
      const t = len === 0 ? 0 : Math.max(0, Math.min(1, (m - acc) / len));
      return [a[0] + t * (b[0] - a[0]), a[1] + t * (b[1] - a[1])];
    };
    if (acc + len >= fromM && acc <= toM) {
      if (out.length === 0) out.push(at(fromM));
      out.push(at(Math.min(toM, acc + len)));
    }
    acc += len;
  }
  return out.length === 1 ? [out[0], out[0]] : out;
}

/** Prędkość wynikająca z planu: długość linii / (ETA ostatniego przystanku − chwila liczenia planu). */
export function planSpeedKmh(plan: PlanDraft | null | undefined, vehicleId: number, line: LatLon[]): number | null {
  const r = plan?.routes.find((x) => x.vehicle_id === vehicleId);
  if (!plan || !r || r.stops.length === 0) return null;
  const lastEta = Math.max(...r.stops.map((s) => s.eta_ms));
  const sec = (lastEta - plan.computed_at_ms) / 1000;
  const len = lineLengthM(r.line.length > 1 ? r.line : line);
  if (sec <= 0 || len <= 0) return null;
  // Plan nie rozdziela jazdy i postojów na przystankach, więc wynik jest ograniczony do rozsądnego przedziału.
  return Math.max(MIN_SPEED_KMH, Math.min(MAX_SPEED_KMH, (len / sec) * 3.6));
}

/**
 * Szacunek pozycji. Zwraca null, gdy brak pozycji, brak trasy albo ostatnia pozycja leży daleko od trasy.
 * Warunek „kontakt jest stary” sprawdza wołający (useVehicleEstimate).
 */
export function estimateVehicle(vehicle: Vehicle, plan: PlanDraft | null | undefined, nowMs: number): VehicleEstimate | null {
  const line = vehicle.route;
  if (!vehicle.pos || !line || line.length < 2) return null;
  const ageMs = Math.max(0, nowMs - vehicle.pos.info.at_ms);
  const proj = projectOnLine(line, [vehicle.pos.lat, vehicle.pos.lon]);
  if (proj.offM > MAX_OFF_ROUTE_M) return null;
  const planned = planSpeedKmh(plan, vehicle.id, line);
  const speedKmh = planned ?? FALLBACK_SPEED_KMH;
  const total = lineLengthM(line);
  const toM = Math.min(total, proj.alongM + (speedKmh / 3.6) * (ageMs / 1000));
  const traveled = sliceLine(line, proj.alongM, toM);
  const distanceM = Math.max(0, toM - proj.alongM);
  const radiusM = Math.min(MAX_RADIUS_M, Math.max(MIN_RADIUS_M, RADIUS_FRACTION * distanceM));
  return {
    point: traveled[traveled.length - 1], traveled, distanceM, radiusM, speedKmh,
    speedSource: planned == null ? 'fallback' : 'plan', atEnd: toM >= total - 1, ageMs,
  };
}

/** Pierścień przybliżający okrąg o promieniu `radiusM` wokół punktu, we współrzędnych [lon, lat] (GeoJSON). */
export function circleRing(center: LatLon, radiusM: number, steps = 48): [number, number][] {
  const k = Math.cos((center[0] * Math.PI) / 180);
  const ring: [number, number][] = [];
  for (let i = 0; i <= steps; i++) {
    const a = (i / steps) * 2 * Math.PI;
    ring.push([center[1] + (radiusM * Math.cos(a)) / (M_PER_DEG * k), center[0] + (radiusM * Math.sin(a)) / M_PER_DEG]);
  }
  return ring;
}

/** „1,2 km” / „350 m”. */
export function fmtDistance(m: number): string {
  return m >= 1000 ? `${(m / 1000).toFixed(1).replace('.', ',')} km` : `${Math.round(m / 10) * 10} m`;
}
