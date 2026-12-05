import type { Id, Product, StockSource } from './types';
import { useStore } from '../store/store';

export type CommandResult = { ok: true } | { ok: false; error: string; message: string };

function actorHeader(): string {
  return useStore.getState().actor ?? 'hq';
}

async function send(method: 'POST' | 'GET', path: string, body?: unknown): Promise<Response | CommandResult> {
  if (useStore.getState().mock) {
    // Tryb wzorcowy: brak serwera, polecenia nie mają skutku (jawnie, nie po cichu).
    console.info('[tryb wzorcowy] polecenie pominięte:', method, path, body);
    return { ok: true };
  }
  try {
    return await fetch(path, {
      method,
      headers: { 'X-Actor': actorHeader(), ...(body !== undefined ? { 'Content-Type': 'application/json' } : {}) },
      body: body !== undefined ? JSON.stringify(body) : undefined,
    });
  } catch {
    return { ok: false, error: 'network', message: 'Brak połączenia z serwerem' };
  }
}

async function command(path: string, body?: unknown): Promise<CommandResult> {
  const r = await send('POST', path, body);
  if (!(r instanceof Response)) return r;
  try {
    const j = (await r.json()) as CommandResult;
    if (j && typeof j === 'object' && 'ok' in j) return j;
  } catch {
    /* ciało nie jest JSON-em */
  }
  return r.ok
    ? { ok: true }
    : { ok: false, error: `http_${r.status}`, message: `Serwer odpowiedział błędem ${r.status}` };
}

export const recomputePlan = () => command('/api/plan/recompute');
/** Pozycja zatwierdzona przez serwer (klucz pozycji planu; serwer dodaje też identyfikatory zlecenia i oferty). */
export type ApprovedItem = { key: string };
/** Pozycja odrzucona przy zatwierdzaniu, z powodem po polsku. */
export type RefusedItem = { key: string; reason: string };
/** Wynik zatwierdzenia: sukces niesie listy zatwierdzonych i odrzuconych (część pozycji może być odrzucona). */
export type ApproveResult =
  | { ok: true; approved: ApprovedItem[]; refused: RefusedItem[] }
  | { ok: false; error: string; message: string };

/**
 * Zatwierdzenie podpowiedzi planu. Serwer przy częściowym powodzeniu odpowiada 200 z listą `refused`
 * (np. pojazd wyłączony po policzeniu planu) — to sukces z odrzuconymi pozycjami, nie błąd.
 * Gdy wszystkie pozycje odrzucone, serwer odpowiada 409 `nie_zatwierdzono` — to zostaje błędem.
 */
export async function approvePlan(sel: { keys: string[] } | { all: true }): Promise<ApproveResult> {
  const r = await command('/api/plan/approve', sel);
  if (!r.ok) return r;
  const raw = r as { approved?: unknown; refused?: unknown };
  const approved = (Array.isArray(raw.approved) ? raw.approved : [])
    .filter((x): x is ApprovedItem => typeof (x as ApprovedItem | null)?.key === 'string');
  const refused = (Array.isArray(raw.refused) ? raw.refused : [])
    .map((x) => x as { key?: unknown; reason?: unknown })
    .filter((x) => typeof x.key === 'string')
    .map((x) => ({ key: x.key as string, reason: typeof x.reason === 'string' ? x.reason : '' }));
  return { ok: true, approved, refused };
}
export const createOrder = (o: {
  to_site: Id; product: Product; qty: number; deadline_min: number; critical: boolean; from_site?: Id;
}) => command('/api/orders', o);
export const grantEnrollment = (code: string, g: { role: string; subject_id: number; name: string }) =>
  command(`/api/enrollments/${encodeURIComponent(code)}/grant`, g);
export const rejectEnrollment = (code: string) => command(`/api/enrollments/${encodeURIComponent(code)}/reject`);
export const cancelOrder = (id: Id) => command(`/api/orders/${id}/cancel`);
export const duplicateOrder = (id: Id) => command(`/api/orders/${id}/duplicate`);
export const answerOffer = (id: Id, accept: boolean) => command(`/api/offers/${id}/answer`, { accept });
export const setVehicleAvailability = (id: Id, available: boolean) =>
  command(`/api/vehicles/${id}/availability`, { available });
export const setSiteStatus = (id: Id, s: { avail: 'open' | 'limited' | 'full' | 'closed'; lacking: Product[]; note: string }) =>
  command(`/api/sites/${id}/status`, s);
export const setStock = (site_id: Id, product: Product, qty: number) => command('/api/stock', { site_id, product, qty });
export const reportObstruction = (o: {
  lat: number; lon: number; kind: 'blocked' | 'flooded' | 'bridge_out' | 'accident' | 'debris'; passable: boolean;
}) => command('/api/obstructions', o);
export const revokeKey = (author: string) => command('/api/keys/revoke', { author });
export const announce = (text: string, alarm: boolean) => command('/api/announcements', { text, alarm });
export const demoReset = () => command('/api/demo/reset');
export const injectFake = (variant: 'bad_sig' | 'unknown_author' | 'unauthorized') =>
  command('/api/demo/inject-fake', { variant });

function isStockSource(x: unknown): x is StockSource {
  const o = x as Record<string, unknown> | null;
  return typeof o === 'object' && o !== null && Number.isFinite(o.site_id) && typeof o.name === 'string' &&
    Number.isFinite(o.available) && Number.isFinite(o.travel_s) && typeof o.suggested === 'boolean';
}

/** „Gdzie jest towar” (`GET /api/stock/sources`, tylko sztab): magazyny z dostępnym towarem, posortowane czasem dojazdu. */
export async function stockSources(q: { product: Product; to_site: Id; qty: number }):
  Promise<{ ok: true; data: StockSource[] } | { ok: false; error: string; message: string }> {
  const r = await send('GET', `/api/stock/sources?product=${encodeURIComponent(q.product)}&to_site=${q.to_site}&qty=${q.qty}`);
  if (!(r instanceof Response)) return r.ok ? { ok: true, data: [] } : r;
  try {
    const j: unknown = await r.json();
    if (r.ok) {
      if (!Array.isArray(j) || !j.every(isStockSource))
        return { ok: false, error: 'zly_ksztalt', message: 'Serwer zwrócił nieoczekiwany kształt listy magazynów' };
      return { ok: true, data: j };
    }
    const e = j as { error?: string; message?: string };
    return { ok: false, error: e.error ?? `http_${r.status}`, message: e.message ?? 'Błąd serwera' };
  } catch {
    return { ok: false, error: `http_${r.status}`, message: 'Nieczytelna odpowiedź serwera' };
  }
}
