// Testy klienta API wg docs/spec/05-serwer-api.md §3: metoda, ścieżka, ciało, nagłówek X-Actor, błędy.
import { beforeEach, describe, expect, it, vi } from 'vitest';
import * as api from './commands';
import { useStore } from '../store/store';
import { json, lastCall, mockFetch } from '../test/helpers';

beforeEach(() => {
  useStore.setState({ mock: false, actor: null });
});

type Case = { name: string; call: () => Promise<unknown>; method: string; path: string; body?: unknown };

const cases: Case[] = [
  { name: 'recomputePlan', call: () => api.recomputePlan(), method: 'POST', path: '/api/plan/recompute' },
  { name: 'approvePlan (klucze)', call: () => api.approvePlan({ keys: ['P-1', 'P-2'] }), method: 'POST', path: '/api/plan/approve', body: { keys: ['P-1', 'P-2'] } },
  { name: 'approvePlan (wszystkie)', call: () => api.approvePlan({ all: true }), method: 'POST', path: '/api/plan/approve', body: { all: true } },
  {
    name: 'createOrder bez from_site',
    call: () => api.createOrder({ to_site: 1, product: 'water', qty: 2, deadline_min: 240, critical: false }),
    method: 'POST', path: '/api/orders', body: { to_site: 1, product: 'water', qty: 2, deadline_min: 240, critical: false },
  },
  {
    name: 'createOrder z from_site',
    call: () => api.createOrder({ to_site: 1, product: 'food', qty: 3, deadline_min: 60, critical: true, from_site: 10 }),
    method: 'POST', path: '/api/orders', body: { to_site: 1, product: 'food', qty: 3, deadline_min: 60, critical: true, from_site: 10 },
  },
  {
    name: 'grantEnrollment',
    call: () => api.grantEnrollment('K7-4M2', { role: 'warehouse', subject_id: 11, name: 'W2' }),
    method: 'POST', path: '/api/enrollments/K7-4M2/grant', body: { role: 'warehouse', subject_id: 11, name: 'W2' },
  },
  { name: 'rejectEnrollment', call: () => api.rejectEnrollment('K7-4M2'), method: 'POST', path: '/api/enrollments/K7-4M2/reject' },
  { name: 'cancelOrder', call: () => api.cancelOrder(7), method: 'POST', path: '/api/orders/7/cancel' },
  { name: 'duplicateOrder', call: () => api.duplicateOrder(7), method: 'POST', path: '/api/orders/7/duplicate' },
  { name: 'answerOffer (akceptacja)', call: () => api.answerOffer(5, true), method: 'POST', path: '/api/offers/5/answer', body: { accept: true } },
  { name: 'answerOffer (odmowa)', call: () => api.answerOffer(5, false), method: 'POST', path: '/api/offers/5/answer', body: { accept: false } },
  { name: 'setVehicleAvailability', call: () => api.setVehicleAvailability(3, false), method: 'POST', path: '/api/vehicles/3/availability', body: { available: false } },
  {
    name: 'setSiteStatus',
    call: () => api.setSiteStatus(4, { avail: 'limited', lacking: ['water', 'meds'], note: 'brak prądu' }),
    method: 'POST', path: '/api/sites/4/status', body: { avail: 'limited', lacking: ['water', 'meds'], note: 'brak prądu' },
  },
  { name: 'setStock', call: () => api.setStock(10, 'water', 12), method: 'POST', path: '/api/stock', body: { site_id: 10, product: 'water', qty: 12 } },
  {
    name: 'reportObstruction',
    call: () => api.reportObstruction({ lat: 52.2, lon: 21.0, kind: 'bridge_out', passable: false }),
    method: 'POST', path: '/api/obstructions', body: { lat: 52.2, lon: 21.0, kind: 'bridge_out', passable: false },
  },
  { name: 'revokeKey', call: () => api.revokeKey('dev-wh-11'), method: 'POST', path: '/api/keys/revoke', body: { author: 'dev-wh-11' } },
  { name: 'announce', call: () => api.announce('Uwaga: woda', true), method: 'POST', path: '/api/announcements', body: { text: 'Uwaga: woda', alarm: true } },
  { name: 'demoReset', call: () => api.demoReset(), method: 'POST', path: '/api/demo/reset' },
  { name: 'injectFake', call: () => api.injectFake('bad_sig'), method: 'POST', path: '/api/demo/inject-fake', body: { variant: 'bad_sig' } },
];

describe('klient API: polecenia (spec 05 §3)', () => {
  it.each(cases)('$name: metoda, ścieżka i ciało', async ({ call, method, path, body }) => {
    const f = mockFetch();
    const r = await call();
    expect(f).toHaveBeenCalledTimes(1);
    const c = lastCall(f);
    expect(c.method).toBe(method);
    expect(c.url).toBe(path);
    expect(c.body).toEqual(body);
    expect(r).toEqual({ ok: true });
  });

  it('polecenia bez ciała nie wysyłają ciała', async () => {
    const f = mockFetch();
    await api.recomputePlan();
    expect(lastCall(f).body).toBeUndefined();
  });

  it('kod w ścieżce jest kodowany (znaki specjalne)', async () => {
    const f = mockFetch();
    await api.rejectEnrollment('A/B ?');
    expect(lastCall(f).url).toBe('/api/enrollments/A%2FB%20%3F/reject');
  });

  it('X-Actor: domyślnie hq, po wyborze stanowiska wartość z magazynu', async () => {
    const f = mockFetch();
    await api.recomputePlan();
    expect(lastCall(f).headers['X-Actor']).toBe('hq');
    useStore.setState({ actor: 'carrier:2' });
    await api.answerOffer(1, true);
    expect(lastCall(f).headers['X-Actor']).toBe('carrier:2');
  });

  it('ciało JSON ma nagłówek Content-Type', async () => {
    const f = mockFetch();
    await api.cancelOrder(1);
    expect(lastCall(f).headers['Content-Type']).toBeUndefined();
    await api.setStock(1, 'water', 1);
    expect(lastCall(f).headers['Content-Type']).toBe('application/json');
  });
});

describe('klient API: błędy', () => {
  it('4xx z kodem i komunikatem serwera jest przekazywany bez zmian', async () => {
    mockFetch(() => json({ ok: false, error: 'forbidden', message: 'To nie jest Twoja oferta' }, 403));
    expect(await api.answerOffer(1, true)).toEqual({ ok: false, error: 'forbidden', message: 'To nie jest Twoja oferta' });
  });

  it('błąd HTTP bez JSON-a (np. 502 z proxy) daje czytelny błąd po polsku', async () => {
    mockFetch(() => new Response('<html>Bad gateway</html>', { status: 502 }));
    const r = await api.recomputePlan();
    expect(r.ok).toBe(false);
    if (!r.ok) {
      expect(r.error).toBe('http_502');
      expect(r.message).toMatch(/502/);
    }
  });

  it('błąd HTTP z JSON-em bez pola ok też jest błędem', async () => {
    mockFetch(() => json({ detail: 'x' }, 500));
    const r = await api.recomputePlan();
    expect(r.ok).toBe(false);
  });

  it('brak sieci (fetch rzuca) daje błąd „network” z komunikatem po polsku, bez wyjątku', async () => {
    vi.stubGlobal('fetch', vi.fn(async () => { throw new TypeError('Failed to fetch'); }));
    expect(await api.cancelOrder(1)).toEqual({ ok: false, error: 'network', message: 'Brak połączenia z serwerem' });
  });

  it('200 bez ciała JSON jest sukcesem', async () => {
    mockFetch(() => new Response('', { status: 200 }));
    expect(await api.recomputePlan()).toEqual({ ok: true });
  });
});

describe('klient API: tryb wzorcowy', () => {
  it('w trybie ?mock=1 polecenia nie wołają sieci i zwracają ok', async () => {
    useStore.setState({ mock: true });
    vi.spyOn(console, 'info').mockImplementation(() => undefined);
    const f = mockFetch();
    expect(await api.approvePlan({ all: true })).toEqual({ ok: true });
    expect(f).not.toHaveBeenCalled();
  });
});

describe('klient API: stockSources (GET /api/stock/sources)', () => {
  it('wysyła GET z product, to_site i qty w zapytaniu', async () => {
    const f = mockFetch(() => json([{ site_id: 10, name: 'W1', available: 5, travel_s: 600, suggested: true }]));
    const r = await api.stockSources({ product: 'water', to_site: 1, qty: 2 });
    const c = lastCall(f);
    expect(c.method).toBe('GET');
    expect(c.url).toBe('/api/stock/sources?product=water&to_site=1&qty=2');
    expect(c.headers['X-Actor']).toBe('hq');
    expect(r).toEqual({ ok: true, data: [{ site_id: 10, name: 'W1', available: 5, travel_s: 600, suggested: true }] });
  });

  it('błąd serwera: kod i komunikat z ciała', async () => {
    mockFetch(() => json({ ok: false, error: 'bad_request', message: 'Zła ilość' }, 400));
    expect(await api.stockSources({ product: 'water', to_site: 1, qty: 0 })).toEqual({ ok: false, error: 'bad_request', message: 'Zła ilość' });
  });

  it('brak sieci', async () => {
    vi.stubGlobal('fetch', vi.fn(async () => { throw new TypeError('x'); }));
    const r = await api.stockSources({ product: 'water', to_site: 1, qty: 1 });
    expect(r).toMatchObject({ ok: false, error: 'network' });
  });

  it('nieczytelna odpowiedź (nie JSON) to błąd, nie wyjątek', async () => {
    mockFetch(() => new Response('oops', { status: 200 }));
    const r = await api.stockSources({ product: 'water', to_site: 1, qty: 1 });
    expect(r.ok).toBe(false);
  });
});

describe('klient API: odpowiedzi prawdziwego serwera (W4)', () => {
  it('approvePlan: pełne powodzenie zwraca ok z listą zatwierdzonych', async () => {
    mockFetch(() => json({ ok: true, approved: [{ key: 'order:1', order_id: 1, offer_id: 1 }], already: [], refused: [] }));
    expect(await api.approvePlan({ all: true })).toMatchObject({ ok: true, approved: [{ key: 'order:1' }] });
  });

  it('approvePlan: częściowe odrzucenie (200 z refused) jest błędem z powodem, żeby użytkownik je zobaczył', async () => {
    mockFetch(() => json({
      ok: true, approved: [{ key: 'order:1', order_id: 1, offer_id: 1 }], already: [],
      refused: [{ key: 'order:2', reason: 'Pojazd K2 jest niedostępny; podpowiedź planu jest nieaktualna, przelicz plan.' }],
    }));
    const r = await api.approvePlan({ all: true });
    expect(r.ok).toBe(false);
    if (!r.ok) {
      expect(r.error).toBe('czesciowo_zatwierdzono');
      expect(r.message).toContain('niedostępny');
      expect(r.message).toMatch(/Zatwierdzono: 1/);
    }
  });

  it('approvePlan: wszystkie odrzucone to 409 nie_zatwierdzono z komunikatem serwera', async () => {
    mockFetch(() => json({ ok: false, error: 'nie_zatwierdzono', message: 'Nie ma zlecenia Z-999.' }, 409));
    expect(await api.approvePlan({ keys: ['order:999'] })).toEqual({ ok: false, error: 'nie_zatwierdzono', message: 'Nie ma zlecenia Z-999.' });
  });

  it('400 zle_dane (współrzędne utrudnienia) przekazuje komunikat serwera', async () => {
    mockFetch(() => json({ ok: false, error: 'zle_dane', message: 'Współrzędne muszą być liczbami skończonymi.' }, 400));
    expect(await api.reportObstruction({ lat: 1000, lon: 21, kind: 'blocked', passable: false }))
      .toEqual({ ok: false, error: 'zle_dane', message: 'Współrzędne muszą być liczbami skończonymi.' });
  });

  it('stockSources: 403 tylko_sztab (firma) to błąd z komunikatem', async () => {
    mockFetch(() => json({ ok: false, error: 'tylko_sztab', message: 'To polecenie może wydać tylko sztab.' }, 403));
    expect(await api.stockSources({ product: 'water', to_site: 1, qty: 1 })).toEqual({ ok: false, error: 'tylko_sztab', message: 'To polecenie może wydać tylko sztab.' });
  });

  it('stockSources: pusta lista to sukces z pustą tablicą', async () => {
    mockFetch(() => json([]));
    expect(await api.stockSources({ product: 'water', to_site: 1, qty: 99 })).toEqual({ ok: true, data: [] });
  });

  it('stockSources: kształt spoza kontraktu (brak pola, zły typ) to błąd, nie dane', async () => {
    mockFetch(() => json([{ site_id: 10, name: 'W1', available: 5, suggested: true }]));
    expect(await api.stockSources({ product: 'water', to_site: 1, qty: 1 })).toMatchObject({ ok: false, error: 'zly_ksztalt' });
    mockFetch(() => json({ nie: 'lista' }));
    expect(await api.stockSources({ product: 'water', to_site: 1, qty: 1 })).toMatchObject({ ok: false, error: 'zly_ksztalt' });
  });
});
