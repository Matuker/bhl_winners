// @vitest-environment node
// Test integracyjny na PRAWDZIWYM serwerze (paczka W4): klient API i magazyn stanu kontra faktyczne odpowiedzi.
// Uruchomienie (serwer na 127.0.0.1:8090, patrz docs/stan/praca-panel.md):
//   SZ_SERVER=http://127.0.0.1:8090 npx vitest run src/api/live.integration.test.ts
// Opcjonalnie SZ_FEEDER=<ścieżka do sz-feeder> włącza kroki z urządzeniami (zgłoszenie potrzeby, przyjęcie propozycji).
// Bez SZ_SERVER cały plik jest pomijany, więc `npm test` nie potrzebuje serwera.
// Test kasuje stan serwera (demoReset) — wolno go kierować tylko na serwer demonstracyjny.
import { afterAll, beforeAll, describe, expect, it, vi } from 'vitest';
import { spawnSync } from 'node:child_process';
import { generateKeyPairSync } from 'node:crypto';
import type { Offer, Order, State, StockSource } from './types';

// Moduły panelu ładowane dopiero po przygotowaniu globali przeglądarki (window, localStorage), bo działamy w środowisku node:
// natywny WebSocket i fetch z Node rozmawiają z prawdziwym serwerem, bez atrap.
let api: typeof import('./commands');
let useStore: typeof import('../store/store').useStore;
let startLive: typeof import('../store/store').startLive;

const SZ = process.env.SZ_SERVER;
const FEEDER = process.env.SZ_FEEDER;
const live = (name: string, fn: () => void) => describe.skipIf(!SZ)(name, { timeout: 60000 }, fn);

// ───────────── mały walidator kształtu wg types.ts (pola spoza kontraktu też są błędem) ─────────────
// Opis kształtu: 'n'/'s'/'b' albo obiekt: {opt}, {nul}, {arr}, {tup}, {en} lub mapa pól.
// eslint-disable-next-line @typescript-eslint/no-explicit-any
type Sch = 'n' | 's' | 'b' | { [k: string]: any };

function check(v: unknown, sc: Sch, path: string, err: string[]): void {
  if (sc === 'n') { if (typeof v !== 'number' || !Number.isFinite(v)) err.push(`${path}: oczekiwano liczby, jest ${JSON.stringify(v)}`); return; }
  if (sc === 's') { if (typeof v !== 'string') err.push(`${path}: oczekiwano tekstu, jest ${JSON.stringify(v)}`); return; }
  if (sc === 'b') { if (typeof v !== 'boolean') err.push(`${path}: oczekiwano bool, jest ${JSON.stringify(v)}`); return; }
  if ('en' in sc) { if (!sc.en.includes(v as string)) err.push(`${path}: ${JSON.stringify(v)} spoza ${sc.en.join('|')}`); return; }
  if ('nul' in sc) { if (v !== null) check(v, sc.nul, path, err); return; }
  if ('arr' in sc) {
    if (!Array.isArray(v)) { err.push(`${path}: oczekiwano tablicy, jest ${JSON.stringify(v)?.slice(0, 40)}`); return; }
    v.forEach((x, i) => check(x, sc.arr, `${path}[${i}]`, err));
    return;
  }
  if ('tup' in sc) {
    if (!Array.isArray(v) || v.length !== sc.tup.length) { err.push(`${path}: oczekiwano krotki ${sc.tup.length}`); return; }
    (sc.tup as Sch[]).forEach((s, i) => check(v[i], s, `${path}[${i}]`, err));
    return;
  }
  if (v === null || typeof v !== 'object' || Array.isArray(v)) { err.push(`${path}: oczekiwano obiektu`); return; }
  const o = v as Record<string, unknown>;
  for (const [k, s] of Object.entries(sc) as [string, Sch][]) {
    if (typeof s === 'object' && 'opt' in s) {
      if (k in o) {
        if (o[k] === null) err.push(`${path}.${k}: pole opcjonalne ma null zamiast braku`);
        else check(o[k], s.opt, `${path}.${k}`, err);
      }
    } else if (!(k in o)) err.push(`${path}.${k}: brak pola`);
    else check(o[k], s, `${path}.${k}`, err);
  }
  for (const k of Object.keys(o)) if (!(k in sc)) err.push(`${path}.${k}: pole spoza kontraktu types.ts`);
}

const opt = (s: Sch): Sch => ({ opt: s });
const arr = (s: Sch): Sch => ({ arr: s });
const nul = (s: Sch): Sch => ({ nul: s });
const en = (...e: string[]): Sch => ({ en: e });
const latlon: Sch = { tup: ['n', 'n'] };
const product = en('water', 'food', 'meds', 'fuel', 'blankets', 'generator');
const urgency = en('critical', 'high', 'normal', 'low');
const info: Sch = { at_ms: 'n', author: 's', author_label: 's', via: en('local', 'server', 'nearby', 'lan', 'sim', 'http'), via_label: opt('s') };
const avail = en('open', 'limited', 'full', 'closed');

const STATE_SCHEMA: Sch = {
  rev: 'n', now_ms: 'n', scenario: { name: 's', bbox: { tup: ['n', 'n', 'n', 'n'] } },
  products: arr({ product, label: 's', unit_label: 's' }),
  sites: arr({ id: 'n', kind: en('hospital', 'aid_point', 'shelter', 'water_point', 'warehouse'), name: 's', lat: 'n', lon: 'n',
    contact: opt('s'), status: opt({ avail, lacking: arr(product), note: opt('s'), info }) }),
  needs: arr({ id: 's', site_id: 'n', product, qty: 'n', lasts_min: 'n', life_threat: 'b', depletes_at_ms: 'n', urgency,
    state: en('open', 'ordered', 'delivered', 'superseded'), order_id: opt('n'), note: opt('s'), info, bytes: 'n' }),
  orders: arr({ id: 'n', version: 'n', kind: en('delivery', 'transfer'), need_id: opt('s'), product, qty: 'n', from_site: opt('n'), to_site: 'n',
    deadline_ms: 'n', urgency, state: en('unassigned', 'offered', 'awaiting_driver', 'confirmed', 'picked_up', 'delivered', 'closed', 'cancelled'),
    vehicle_id: opt('n'), carrier_id: opt('n'), offer_id: opt('n'), why: opt('s'), eta_ms: opt('n'), waiting_since_ms: opt('n'),
    can_duplicate: 'b', duplicate_pending: 'b', history: arr({ at_ms: 'n', text: 's' }) }),
  offers: arr({ id: 'n', order_id: 'n', carrier_id: 'n', vehicle_id: 'n', from_site: 'n', issued_at_ms: 'n', expires_at_ms: 'n',
    state: en('pending', 'accepted', 'rejected', 'expired'), why: 's' }),
  carriers: arr({ id: 'n', name: 's' }),
  vehicles: arr({ id: 'n', carrier_id: 'n', name: 's', driver_name: 's', capacity: 'n', available: 'b',
    pos: opt({ lat: 'n', lon: 'n', info }), last_contact_ms: opt('n'), queue: arr('n'), pending: arr('n'), route: opt(arr(latlon)) }),
  stock: arr({ site_id: 'n', product, qty: 'n', reserved: 'n', available: 'n', info }),
  forecasts: arr({ subject: en('warehouse', 'facility'), site_id: 'n', product, depletes_at_ms: nul('n'), rate_per_h: 'n',
    series: arr(latlon), alert: en('none', 'warn', 'critical'), hint: opt('s') }),
  obstructions: arr({ edge_id: 'n', kind: en('blocked', 'flooded', 'bridge_out', 'accident', 'debris'), lat: 'n', lon: 'n', line: arr(latlon),
    credibility: 'n', level: en('unconfirmed', 'probable', 'confirmed'), confirmations: 'n', denials: 'n', expires_at_ms: 'n',
    blocks_routing: 'b', info }),
  plan: nul({ id: 'n', computed_at_ms: 'n', elapsed_ms: 'n', iterations: 'n', cost: 'n', trigger: 's',
    items: arr({ key: 's', order_id: opt('n'), need_id: opt('s'), product, qty: 'n', to_site: 'n', from_site: 'n', vehicle_id: 'n', carrier_id: 'n',
      eta_ms: 'n', late_min: 'n', why: 's', change: en('new', 'kept', 'moved'), frozen: 'b', approved: 'b' }),
    unassigned: arr({ key: 's', reason: 's' }),
    routes: arr({ vehicle_id: 'n', line: arr(latlon), stops: arr({ key: 's', kind: en('pickup', 'dropoff'), site_id: 'n', eta_ms: 'n' }) }) }),
  feed: arr({ id: 'n', at_ms: 'n', level: en('info', 'warn', 'alert'), text: 's', ref: opt('s') }),
  devices: arr({ device: 's', label: 's', kind: en('server', 'phone', 'sim'), last_seen_ms: 'n' }),
  stats: { events_total: 'n', bytes_in: 'n', bytes_out: 'n', raw_bytes: 'n', json_equiv_bytes: 'n',
    rejected: { malformed: 'n', unknown_author: 'n', bad_signature: 'n', revoked: 'n', unauthorized: 'n', wrong_scope: 'n', expired: 'n' } },
  enrollments: arr({ code: 's', label: 's', author: 's', requested_at_ms: 'n' }),
};
const HOP_SCHEMA: Sch = { from: 's', to: 's', from_label: 's', to_label: 's', transport: en('local', 'server', 'nearby', 'lan', 'sim', 'http'),
  bytes: 'n', raw_bytes: 'n', events: 'n', rejected: 'n', at_ms: 'n', sample: arr({ ref: 's', kind: 's', bytes: 'n' }) };
const SOURCE_SCHEMA: Sch = arr({ site_id: 'n', name: 's', available: 'n', travel_s: 'n', suggested: 'b' });

/** Kształt + znaczenie pól, na których polegają selektory i widoki (współrzędne [lat, lon], skale, ms). */
function shapeErrors(s: unknown): string[] {
  const err: string[] = [];
  check(s, STATE_SCHEMA, 'state', err);
  if (err.length) return err;
  const st = s as State;
  const [la0, lo0, la1, lo1] = st.scenario.bbox;
  const inBox = (p: [number, number], at: string) => {
    if (p[0] < la0 - 0.05 || p[0] > la1 + 0.05 || p[1] < lo0 - 0.05 || p[1] > lo1 + 0.05) err.push(`${at}: [${p}] poza mapą — zamieniona kolejność lat/lon?`);
  };
  st.sites.forEach((x) => inBox([x.lat, x.lon], `site ${x.id}`));
  st.obstructions.forEach((o) => {
    if (o.credibility < 0 || o.credibility > 1) err.push(`obstruction ${o.edge_id}: credibility ${o.credibility} poza 0..1`);
    if (o.expires_at_ms < 1e12) err.push(`obstruction ${o.edge_id}: expires_at_ms ${o.expires_at_ms} nie wygląda na ms`);
    o.line.forEach((p, i) => inBox(p, `obstruction ${o.edge_id}.line[${i}]`));
  });
  st.vehicles.forEach((v) => v.route?.forEach((p, i) => inBox(p, `vehicle ${v.id}.route[${i}]`)));
  st.plan?.routes.forEach((r) => r.line.forEach((p, i) => inBox(p, `plan.route ${r.vehicle_id}[${i}]`)));
  st.forecasts.forEach((f) => {
    if (f.series.some(([t]) => t < 1e12)) err.push(`forecast ${f.site_id}/${f.product}: czas w serii nie jest w ms`);
    if (f.depletes_at_ms === null && f.alert !== 'none') err.push(`forecast ${f.site_id}/${f.product}: alert bez terminu wyczerpania`);
  });
  if (st.now_ms < 1e12) err.push('now_ms nie wygląda na ms');
  return err;
}

// ───────────── pomocnicy ─────────────
const rawFetch = globalThis.fetch;
const get = async <T = State>(path = '/api/state'): Promise<T> => (await (await rawFetch(`${SZ}${path}`)).json()) as T;
const getState = () => get<State>();

async function waitFor<T>(f: () => Promise<T | undefined | false> | T | undefined | false, what: string, ms = 20000): Promise<T> {
  const t0 = Date.now();
  for (;;) {
    const r = await f();
    if (r) return r;
    if (Date.now() - t0 > ms) throw new Error(`Przekroczono czas (${ms} ms): ${what}`);
    await new Promise((r2) => setTimeout(r2, 150));
  }
}

function feeder(...args: string[]) {
  const r = spawnSync(FEEDER!, ['--server', new URL(SZ!).host, ...args], { encoding: 'utf8' });
  expect(r.status, `feeder ${args.join(' ')}: ${r.stderr}`).toBe(0);
}

async function newState(): Promise<State> {
  const s = await getState();
  expect(shapeErrors(s), 'kształt stanu').toEqual([]);
  return s;
}

/** Prawdziwy klucz publiczny Ed25519 (losowe 32 bajty nie zawsze są poprawnym punktem krzywej). */
const newPubkey = () => generateKeyPairSync('ed25519').publicKey.export({ format: 'der', type: 'spki' }).subarray(-32).toString('hex');

const ctx: { orderId?: number; offer?: Offer; carrier?: number; author?: string; code?: string } = {};
let stopLive: (() => void) | undefined;

live('panel na prawdziwym serwerze (W4)', () => {
  beforeAll(async () => {
    const url = new URL(SZ!);
    const mem = () => {
      const m = new Map<string, string>();
      return { getItem: (k: string) => m.get(k) ?? null, setItem: (k: string, v: string) => void m.set(k, v), removeItem: (k: string) => void m.delete(k), clear: () => m.clear() };
    };
    vi.stubGlobal('localStorage', mem());
    vi.stubGlobal('sessionStorage', mem());
    vi.stubGlobal('window', { location: { protocol: url.protocol, host: url.host, search: '' }, setTimeout, clearTimeout });
    // Klient używa ścieżek względnych (jak panel serwowany przez serwer) — kierujemy je na serwer testowy.
    vi.stubGlobal('fetch', (u: string | URL | Request, i?: RequestInit) =>
      rawFetch(typeof u === 'string' && u.startsWith('/') ? `${SZ}${u}` : u, i));
    api = await import('./commands');
    const store = await import('../store/store');
    useStore = store.useStore;
    startLive = store.startLive;
    useStore.setState({ mock: false, actor: 'hq' });
  });
  afterAll(() => { stopLive?.(); vi.unstubAllGlobals(); });

  it('GET /api/state: kształt zgodny z types.ts (stan początkowy)', async () => {
    expect(await api.demoReset()).toEqual({ ok: true });
    const s = await newState();
    expect(s.orders).toEqual([]);
    expect(s.products.length).toBeGreaterThan(0);
    expect(s.forecasts.every((f) => f.series.length === 0 || f.series.length === 12)).toBe(true);
  });

  it('magazyn: WebSocket /api/ws daje „online”, stan zgodny z typami i odświeżany po poleceniu', async () => {
    stopLive = startLive();
    await waitFor(() => useStore.getState().conn === 'online' && useStore.getState().state, 'połączenie WS i pierwszy stan');
    expect(shapeErrors(useStore.getState().state)).toEqual([]);
    const rev = useStore.getState().state!.rev;
    const events = useStore.getState().state!.stats.events_total;
    expect(await api.announce('Test W4: ogłoszenie', false)).toEqual({ ok: true });
    await waitFor(() => (useStore.getState().state?.rev ?? 0) > rev, 'nowy stan po poleceniu');
    expect(shapeErrors(useStore.getState().state)).toEqual([]);
    expect(useStore.getState().state!.stats.events_total).toBe(events + 1);
    // zegar panelu zgodny z zegarem serwera (ta sama maszyna)
    expect(Math.abs(useStore.getState().clockOffset)).toBeLessThan(5000);
  });

  it('recomputePlan, createOrder (ze wskazanego magazynu), podpowiedź planu, approvePlan', async () => {
    expect(await api.recomputePlan()).toEqual({ ok: true });
    const r = await api.createOrder({ to_site: 1, product: 'water', qty: 3, deadline_min: 600, critical: false, from_site: 10 });
    expect(r.ok).toBe(true);
    const s = await waitFor(async () => {
      const x = await getState();
      return x.orders.length === 1 && x.plan?.items.some((i) => i.order_id === x.orders[0].id) ? x : undefined;
    }, 'zlecenie i jego pozycja w planie');
    expect(shapeErrors(s)).toEqual([]);
    const o: Order = s.orders[0];
    ctx.orderId = o.id;
    expect(o.state).toBe('unassigned');
    expect(o.from_site).toBe(10);
    const item = s.plan!.items.find((i) => i.order_id === o.id)!;
    expect(item.key).toBe(`order:${o.id}`);
    expect(item.approved).toBe(false);
    // Zatwierdzenie nieistniejącej pozycji: błąd z komunikatem, nie sukces.
    const bad = await api.approvePlan({ keys: ['order:99999'] });
    expect(bad).toMatchObject({ ok: false, error: 'nie_zatwierdzono' });
    if (!bad.ok) expect(bad.message).toMatch(/\S/);
    expect(await api.approvePlan({ keys: [item.key] })).toMatchObject({ ok: true });
    const s2 = await waitFor(async () => {
      const x = await getState();
      return x.orders[0].state === 'offered' && x.offers.some((f) => f.order_id === o.id && f.state === 'pending') ? x : undefined;
    }, 'oferta dla firmy po zatwierdzeniu');
    expect(shapeErrors(s2)).toEqual([]);
    ctx.offer = s2.offers.find((f) => f.order_id === o.id && f.state === 'pending')!;
    ctx.carrier = ctx.offer.carrier_id;
    expect(ctx.offer.expires_at_ms).toBeGreaterThan(s2.now_ms);
  });

  it('answerOffer: cudza oferta i sztab dostają błąd, odmowa firmy przekazuje ofertę dalej, akceptacja daje „awaiting_driver”', async () => {
    const { offer, carrier, orderId } = ctx;
    const other = (carrier! % 3) + 1;
    useStore.setState({ actor: `carrier:${other}` });
    expect(await api.answerOffer(offer!.id, true)).toMatchObject({ ok: false, error: 'cudza_oferta' });
    useStore.setState({ actor: 'hq' });
    expect(await api.answerOffer(offer!.id, true)).toMatchObject({ ok: false, error: 'cudza_oferta' });

    useStore.setState({ actor: `carrier:${carrier!}` });
    expect(await api.answerOffer(offer!.id, false)).toEqual({ ok: true });
    // Ta sama oferta drugi raz: powtórzona odmowa jest bez skutku, ale zmiana decyzji to błąd.
    expect(await api.answerOffer(offer!.id, true)).toMatchObject({ ok: false, error: 'oferta_rozstrzygnieta' });
    const s = await waitFor(async () => {
      const x = await getState();
      return x.offers.find((f) => f.order_id === orderId && f.state === 'pending' && f.carrier_id !== carrier) ? x : undefined;
    }, 'nowa oferta dla innej firmy po odmowie');
    expect(shapeErrors(s)).toEqual([]);
    expect(s.offers.find((f) => f.id === offer!.id)!.state).toBe('rejected');
    const next = s.offers.find((f) => f.order_id === orderId && f.state === 'pending')!;
    useStore.setState({ actor: `carrier:${next.carrier_id}` });
    expect(await api.answerOffer(next.id, true)).toEqual({ ok: true });
    const s2 = await waitFor(async () => {
      const x = await getState();
      return x.orders[0].state === 'awaiting_driver' ? x : undefined;
    }, 'zlecenie czeka na kierowcę');
    expect(shapeErrors(s2)).toEqual([]);
    expect(s2.orders[0].carrier_id).toBe(next.carrier_id);
    expect(s2.orders[0].waiting_since_ms).toBeTypeOf('number');
    ctx.offer = next;
    useStore.setState({ actor: 'hq' });
  });

  it.skipIf(!FEEDER)('urządzenia (feeder): kierowca przyjmuje, odbiera; placówka potwierdza — stan zlecenia', async () => {
    const o = (await getState()).orders[0];
    feeder('accept', String(o.vehicle_id), String(o.id));
    const s = await waitFor(async () => {
      const x = await getState();
      return x.orders[0].state === 'confirmed' ? x : undefined;
    }, 'zlecenie potwierdzone przez kierowcę');
    expect(shapeErrors(s)).toEqual([]);
    feeder('progress', String(o.vehicle_id), String(o.id), 'picked');
    await waitFor(async () => (await getState()).orders[0].state === 'picked_up', 'odebrane');
    feeder('progress', String(o.vehicle_id), String(o.id), 'delivered');
    await waitFor(async () => ['delivered', 'closed'].includes((await getState()).orders[0].state), 'dostarczone');
    expect(shapeErrors(await getState())).toEqual([]);
  });

  it.skipIf(!FEEDER)('potrzeba zgłoszona przez feeder → podpowiedź planu → „Zatwierdź” → stan potrzeby', async () => {
    await api.demoReset();
    feeder('need', '1', 'meds', '4', '90', '1', 'Test W4');
    const s = await waitFor(async () => {
      const x = await getState();
      return x.needs.length === 1 && x.plan?.items.some((i) => i.need_id === x.needs[0].id) ? x : undefined;
    }, 'potrzeba i podpowiedź planu');
    expect(shapeErrors(s)).toEqual([]);
    const n = s.needs[0];
    expect(n.state).toBe('open');
    expect(n.urgency).toBe('critical');
    expect(n.depletes_at_ms).toBeGreaterThan(s.now_ms);
    const item = s.plan!.items.find((i) => i.need_id === n.id)!;
    expect(item.key).toBe(`need:${n.id}`);
    expect(await api.approvePlan({ all: true })).toMatchObject({ ok: true });
    const s2 = await waitFor(async () => {
      const x = await getState();
      return x.needs[0].state === 'ordered' && x.orders.length === 1 ? x : undefined;
    }, 'potrzeba zamówiona');
    expect(s2.orders[0].need_id).toBe(n.id);
    expect(shapeErrors(s2)).toEqual([]);
  });

  it.skipIf(!FEEDER)('przeskoki mesh (feeder) docierają do magazynu jako „hop” zgodne z typem Hop', async () => {
    const n0 = useStore.getState().hops.length;
    feeder('mesh', '1', '1');
    await waitFor(() => useStore.getState().hops.length > n0, 'wiadomości hop w magazynie');
    const err: string[] = [];
    useStore.getState().hops.slice(n0).forEach((h, i) => check(h, HOP_SCHEMA, `hop[${i}]`, err));
    expect(err).toEqual([]);
  });

  it('cancelOrder (idempotentne), duplicateOrder za wcześnie → błąd z komunikatem', async () => {
    await api.demoReset();
    const r = await api.createOrder({ to_site: 2, product: 'food', qty: 1, deadline_min: 300, critical: true });
    expect(r.ok).toBe(true);
    const o = (await waitFor(async () => (await getState()).orders[0], 'zlecenie')) as Order;
    expect(o.urgency).toBe('critical');
    const d = await api.duplicateOrder(o.id);
    expect(d).toMatchObject({ ok: false, error: 'za_wczesnie' });
    expect(await api.cancelOrder(o.id)).toEqual({ ok: true });
    expect(await api.cancelOrder(o.id)).toEqual({ ok: true });
    expect((await waitFor(async () => (await getState()).orders[0].state === 'cancelled' && (await getState()), 'anulowane')).orders[0].can_duplicate).toBe(false);
    expect(await api.cancelOrder(99999)).toMatchObject({ ok: false });
    expect(await api.createOrder({ to_site: 1, product: 'water', qty: 0, deadline_min: 60, critical: false })).toMatchObject({ ok: false, error: 'zle_dane' });
    expect(shapeErrors(await getState())).toEqual([]);
  });

  it('setVehicleAvailability: tylko własna firma; setSiteStatus; setStock', async () => {
    const s0 = await getState();
    const v = s0.vehicles[0];
    useStore.setState({ actor: `carrier:${v.carrier_id}` });
    expect(await api.setVehicleAvailability(v.id, false)).toEqual({ ok: true });
    await waitFor(async () => (await getState()).vehicles.find((x) => x.id === v.id)!.available === false, 'pojazd niedostępny');
    expect(await api.setVehicleAvailability(v.id, true)).toEqual({ ok: true });
    useStore.setState({ actor: `carrier:${(v.carrier_id % 3) + 1}` });
    expect(await api.setVehicleAvailability(v.id, false)).toMatchObject({ ok: false });
    useStore.setState({ actor: 'hq' });
    expect(await api.setVehicleAvailability(v.id, true)).toEqual({ ok: true }); // sztab też może (spec: firma albo sztab)

    expect(await api.setSiteStatus(1, { avail: 'limited', lacking: ['water', 'meds'], note: 'Test W4' })).toEqual({ ok: true });
    const s = await waitFor(async () => {
      const x = await getState();
      return x.sites.find((y) => y.id === 1)?.status ? x : undefined;
    }, 'status placówki');
    const st = s.sites.find((y) => y.id === 1)!.status!;
    expect(st).toMatchObject({ avail: 'limited', lacking: ['water', 'meds'], note: 'Test W4' });
    expect(shapeErrors(s)).toEqual([]);
    expect(await api.setSiteStatus(1, { avail: 'open', lacking: [], note: '' })).toEqual({ ok: true });
    expect(await api.setSiteStatus(1, { avail: 'open', lacking: [], note: 'x'.repeat(81) })).toMatchObject({ ok: false });

    expect(await api.setStock(10, 'water', 33)).toEqual({ ok: true });
    const s2 = await waitFor(async () => {
      const x = await getState();
      return x.stock.find((r) => r.site_id === 10 && r.product === 'water')?.qty === 33 ? x : undefined;
    }, 'stan magazynu');
    expect(shapeErrors(s2)).toEqual([]);
    expect(await api.setStock(1, 'water', 5)).toMatchObject({ ok: false }); // placówka nie jest magazynem
    expect(await api.setStock(10, 'water', 40)).toEqual({ ok: true });
  });

  it('reportObstruction: utrudnienie w stanie (credibility 0..1, [lat, lon]); złe współrzędne → błąd', async () => {
    const r = await api.reportObstruction({ lat: 52.24, lon: 21.03, kind: 'flooded', passable: false });
    expect(r).toMatchObject({ ok: true });
    const s = await waitFor(async () => {
      const x = await getState();
      return x.obstructions.length ? x : undefined;
    }, 'utrudnienie w stanie');
    expect(shapeErrors(s)).toEqual([]);
    const o = s.obstructions[0];
    expect(o.kind).toBe('flooded');
    expect(o.credibility).toBeGreaterThan(0);
    expect(o.blocks_routing).toBe(true);
    expect(o.line.length).toBeGreaterThan(0);
    const bad = await api.reportObstruction({ lat: 1000, lon: 21, kind: 'blocked', passable: false });
    expect(bad).toMatchObject({ ok: false, error: 'zle_dane' });
    if (!bad.ok) expect(bad.message).toMatch(/współrzędne/i);
    expect(await api.reportObstruction({ lat: Number.NaN, lon: 21, kind: 'blocked', passable: false })).toMatchObject({ ok: false });
  });

  it('announce: zwykłe i alarmowe trafiają do dziennika zdarzeń (w stanie nie ma po nich śladu poza licznikiem)', async () => {
    const n0 = (await getState()).stats.events_total;
    expect(await api.announce('Test W4 alarm', true)).toEqual({ ok: true });
    expect(await api.announce('Test W4 zwykłe', false)).toEqual({ ok: true });
    const s = await waitFor(async () => {
      const x = await getState();
      return x.stats.events_total >= n0 + 2 ? x : undefined;
    }, 'licznik zdarzeń');
    expect(shapeErrors(s)).toEqual([]);
    expect(await api.announce('', false)).toMatchObject({ ok: false });
  });

  it('stockSources: kształt StockSource[], sztab dostaje listę, firma 403', async () => {
    const r = await api.stockSources({ product: 'water', to_site: 1, qty: 2 });
    expect(r.ok).toBe(true);
    if (!r.ok) return;
    const err: string[] = [];
    check(r.data, SOURCE_SCHEMA, 'sources', err);
    expect(err).toEqual([]);
    const list = r.data as StockSource[];
    expect(list.length).toBeGreaterThan(0);
    expect(list.filter((x) => x.suggested)).toHaveLength(1);
    expect(list[0].suggested).toBe(true);
    useStore.setState({ actor: 'carrier:1' });
    const f = await api.stockSources({ product: 'water', to_site: 1, qty: 2 });
    expect(f).toMatchObject({ ok: false, error: 'tylko_sztab' });
    useStore.setState({ actor: 'hq' });
    expect(await api.stockSources({ product: 'water', to_site: 999, qty: 1 })).toMatchObject({ ok: false });
    // „Zleć przewóz” z podpowiedzianego magazynu
    const o = await api.createOrder({ to_site: 1, product: 'water', qty: 2, deadline_min: 240, critical: false, from_site: list[0].site_id });
    expect(o).toMatchObject({ ok: true });
  });

  it('prośba urządzenia: rola (grant), unieważnienie klucza (revoke), odrzucenie (reject), nieznany kod', async () => {
    const enroll = async (label: string) => {
      const res = await rawFetch(`${SZ}/v1/enroll`, { method: 'POST', headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ pubkey: newPubkey(), label }) });
      expect(res.status).toBe(200);
      return ((await res.json()) as { code: string }).code;
    };
    const code = await enroll('Test W4 magazyn');
    const s = await waitFor(async () => {
      const x = await getState();
      return x.enrollments.find((e) => e.code === code) ? x : undefined;
    }, 'prośba w stanie');
    expect(shapeErrors(s)).toEqual([]);
    const req = s.enrollments.find((e) => e.code === code)!;
    expect(req.author).toMatch(/^[0-9a-f]{16}$/);

    expect(await api.grantEnrollment(code, { role: 'wladca', subject_id: 1, name: 'x' })).toMatchObject({ ok: false });
    expect(await api.grantEnrollment(code, { role: 'warehouse', subject_id: 10, name: 'Magazyn W1' })).toMatchObject({ ok: true });
    await waitFor(async () => !(await getState()).enrollments.some((e) => e.code === code), 'prośba znika po nadaniu roli');
    // Unieważnienie: format author = 16 znaków hex, jak w prośbie (nie `dev-wh-11` z danych wzorcowych).
    expect(await api.revokeKey(req.author)).toMatchObject({ ok: true });
    expect(await api.revokeKey('dev-wh-11')).toMatchObject({ ok: false });
    expect(await api.revokeKey('0000000000000000')).toMatchObject({ ok: false, error: 'nieznany_autor' });

    const code2 = await enroll('Test W4 odrzucony');
    await waitFor(async () => (await getState()).enrollments.some((e) => e.code === code2), 'druga prośba');
    expect(await api.rejectEnrollment(code2)).toEqual({ ok: true });
    expect(await api.rejectEnrollment(code2)).toMatchObject({ ok: false, error: 'brak_prosby' });
    expect(await api.grantEnrollment('NIE-MA', { role: 'driver', subject_id: 1, name: 'x' })).toMatchObject({ ok: false, error: 'brak_prosby' });
    // Kod ze znakami specjalnymi nie psuje ścieżki.
    expect(await api.rejectEnrollment('A/B ?')).toMatchObject({ ok: false });
  });

  it('injectFake: trzy warianty podrabianych zdarzeń zwiększają liczniki odrzuceń i trafiają do dziennika magazynu', async () => {
    const before = (await getState()).stats.rejected;
    const log0 = useStore.getState().rejectedLog.length;
    for (const v of ['bad_sig', 'unknown_author', 'unauthorized'] as const) {
      expect(await api.injectFake(v)).toMatchObject({ ok: true });
    }
    const s = await waitFor(async () => {
      const x = await getState();
      return x.stats.rejected.bad_signature > before.bad_signature ? x : undefined;
    }, 'liczniki odrzuceń');
    expect(s.stats.rejected.unknown_author).toBeGreaterThan(before.unknown_author);
    expect(s.stats.rejected.unauthorized).toBeGreaterThan(before.unauthorized);
    await waitFor(() => useStore.getState().rejectedLog.length >= log0 + 3, 'wiadomości „rejected” w magazynie');
    const reasons = useStore.getState().rejectedLog.slice(log0).map((r) => r.reason);
    expect(reasons).toEqual(expect.arrayContaining(['bad_signature', 'unknown_author', 'unauthorized']));
    expect(await api.injectFake('nieznany' as 'bad_sig')).toMatchObject({ ok: false });
  });

  it('firma nie wydaje poleceń sztabu (403 z komunikatem)', async () => {
    useStore.setState({ actor: 'carrier:1' });
    for (const r of [await api.recomputePlan(), await api.approvePlan({ all: true }), await api.announce('x', false), await api.demoReset()]) {
      expect(r.ok).toBe(false);
      if (!r.ok) expect(r.message).toMatch(/\S/);
    }
    useStore.setState({ actor: 'hq' });
  });

  it('stan końcowy po całym scenariuszu nadal zgodny z typami', async () => {
    await newState();
    expect(shapeErrors(useStore.getState().state)).toEqual([]);
  });
});
