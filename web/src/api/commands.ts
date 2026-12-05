import type { Id, Product } from './types';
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
export const approvePlan = (sel: { keys: string[] } | { all: true }) => command('/api/plan/approve', sel);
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

/**
 * „Gdzie jest towar”. Kształt odpowiedzi nie jest zdefiniowany w kontrakcie (types.ts) —
 * zwracamy surowy JSON; do uzupełnienia po prośbie o zmianę kontraktu.
 */
export async function stockSources(q: { product: Product; to_site: Id; qty: number }):
  Promise<{ ok: true; data: unknown } | { ok: false; error: string; message: string }> {
  const r = await send('GET', `/api/stock/sources?product=${q.product}&to_site=${q.to_site}&qty=${q.qty}`);
  if (!(r instanceof Response)) return r.ok ? { ok: true, data: null } : r;
  try {
    const j: unknown = await r.json();
    if (r.ok) return { ok: true, data: j };
    const e = j as { error?: string; message?: string };
    return { ok: false, error: e.error ?? `http_${r.status}`, message: e.message ?? 'Błąd serwera' };
  } catch {
    return { ok: false, error: `http_${r.status}`, message: 'Nieczytelna odpowiedź serwera' };
  }
}
