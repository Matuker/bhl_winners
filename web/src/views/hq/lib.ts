import { useEffect, useLayoutEffect, useRef, useState } from 'react';
import type { Forecast, Id, Need, Product, State, StockSource } from '../../api/types';
import { createOrder, stockSources } from '../../api/commands';
import { useStore } from '../../store';
import { URGENCY_RANK } from '../../ui';
import { notify, run } from './notice';

export const productLabel = (s: State, p: Product) => s.products.find((x) => x.product === p)?.label ?? p;
export const unitLabel = (s: State, p: Product) => s.products.find((x) => x.product === p)?.unit_label ?? '';
export const siteName = (s: State, id: Id) => s.sites.find((x) => x.id === id)?.name ?? `punkt ${id}`;
export const carrierName = (s: State, id?: Id) => (id == null ? '' : (s.carriers.find((c) => c.id === id)?.name ?? `firma ${id}`));
export const vehicleName = (s: State, id?: Id) => (id == null ? '' : (s.vehicles.find((v) => v.id === id)?.name ?? `pojazd ${id}`));

/** Najpilniejsze pierwsze, potem najmniej czasu do wyczerpania. Zrealizowane na końcu, zastąpione ukryte. */
export function sortNeeds(needs: Need[]): Need[] {
  const done = (n: Need) => (n.state === 'delivered' ? 1 : 0);
  return needs
    .filter((n) => n.state !== 'superseded')
    .sort((a, b) =>
      done(a) - done(b) || URGENCY_RANK[a.urgency] - URGENCY_RANK[b.urgency] || a.depletes_at_ms - b.depletes_at_ms);
}

function haversineM(a: { lat: number; lon: number }, b: { lat: number; lon: number }) {
  const R = 6371000, rad = Math.PI / 180;
  const dLat = (b.lat - a.lat) * rad, dLon = (b.lon - a.lon) * rad;
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(a.lat * rad) * Math.cos(b.lat * rad) * Math.sin(dLon / 2) ** 2;
  return 2 * R * Math.asin(Math.sqrt(h));
}

/** Tryb wzorcowy: odpowiednik `GET /api/stock/sources` liczony ze stanu (linia prosta, ok. 30 km/h). */
export function localSources(s: State, q: { product: Product; to_site: Id; qty: number }): StockSource[] {
  const to = s.sites.find((x) => x.id === q.to_site);
  if (!to) return [];
  const list = s.stock
    .filter((r) => r.product === q.product && r.available > 0 && r.site_id !== q.to_site)
    .flatMap((r) => {
      const site = s.sites.find((x) => x.id === r.site_id);
      return site ? [{ site_id: r.site_id, name: site.name, available: r.available, travel_s: Math.round(haversineM(site, to) / 8.3) }] : [];
    })
    .sort((a, b) => a.travel_s - b.travel_s);
  const best = list.find((x) => x.available >= q.qty);
  return list.map((x) => ({ ...x, suggested: x === best }));
}

export type SourcesResult = { ok: true; sources: StockSource[] } | { ok: false; message: string };

/** Serwer w trybie żywym, w trybie wzorcowym liczenie lokalne. */
export async function loadSources(q: { product: Product; to_site: Id; qty: number }): Promise<SourcesResult> {
  const { mock, state } = useStore.getState();
  if (mock) return state ? { ok: true, sources: localSources(state, q) } : { ok: false, message: 'Brak stanu' };
  const r = await stockSources(q);
  if (!r.ok) return { ok: false, message: r.message };
  if (!Array.isArray(r.data)) return { ok: false, message: 'Serwer zwrócił nieoczekiwany kształt listy magazynów' };
  return { ok: true, sources: r.data as StockSource[] };
}

/** „Zleć przesunięcie” z alertu prognozy: jedno kliknięcie, źródło = podpowiedź z listy magazynów. */
export async function orderTransfer(f: Forecast, s: State): Promise<void> {
  const want = Math.max(1, Math.ceil(f.rate_per_h * 12));
  const r = await loadSources({ product: f.product, to_site: f.site_id, qty: want });
  if (!r.ok) return notify('error', r.message);
  const src = r.sources.find((x) => x.suggested) ?? r.sources[0];
  if (!src) return notify('error', `Brak magazynu z dostępnym towarem: ${productLabel(s, f.product)} dla ${siteName(s, f.site_id)}`);
  const qty = Math.min(want, src.available);
  await run(
    createOrder({ to_site: f.site_id, product: f.product, qty, deadline_min: 240, critical: f.alert === 'critical', from_site: src.site_id }),
    `Zlecono przesunięcie: ${productLabel(s, f.product)} ${qty} z ${src.name} do ${siteName(s, f.site_id)}`,
  );
}

/** Podświetla na 2 s elementy, których podpis zmienił się od poprzedniego renderu (nie przy pierwszym). */
export function useChangeFlash<T>(items: T[] | null, key: (t: T) => string, sig: (t: T) => string): Set<string> {
  const prev = useRef<Map<string, string> | null>(null);
  const [flash, setFlash] = useState<Set<string>>(new Set());
  const timer = useRef<number | undefined>(undefined);
  const k = useRef(key); const g = useRef(sig);
  k.current = key; g.current = sig;
  useEffect(() => {
    if (!items) { prev.current = null; return; }
    const next = new Map(items.map((t) => [k.current(t), g.current(t)]));
    const old = prev.current;
    prev.current = next;
    if (!old) return;
    const changed = new Set<string>();
    for (const [id, s] of next) if (old.get(id) !== s) changed.add(id);
    if (changed.size === 0) return;
    setFlash(changed);
    window.clearTimeout(timer.current);
    timer.current = window.setTimeout(() => setFlash(new Set()), 2000);
  }, [items]);
  useEffect(() => () => window.clearTimeout(timer.current), []);
  return flash;
}

/** Płynne przestawianie wierszy (FLIP, 200 ms): elementy `data-flip` w kontenerze z `position: relative`. */
export function useFlip<E extends HTMLElement>() {
  const ref = useRef<E | null>(null);
  const prev = useRef(new Map<string, number>());
  useLayoutEffect(() => {
    const el = ref.current;
    if (!el) return;
    const reduce = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    const next = new Map<string, number>();
    el.querySelectorAll<HTMLElement>('[data-flip]').forEach((c) => {
      const id = c.dataset.flip ?? '';
      const top = c.offsetTop;
      next.set(id, top);
      const old = prev.current.get(id);
      if (!reduce && old !== undefined && old !== top) {
        c.style.transition = 'none';
        c.style.transform = `translateY(${old - top}px)`;
        requestAnimationFrame(() => {
          c.style.transition = 'transform 200ms ease-out';
          c.style.transform = '';
        });
      }
    });
    prev.current = next;
  });
  return ref;
}

export const hhmm = (ms: number) => new Date(ms).toLocaleTimeString('pl-PL', { hour: '2-digit', minute: '2-digit' });
