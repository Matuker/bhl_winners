// Magazyn stanu wg docs/spec/08-panel-web.md §1: WebSocket, wznawianie, localStorage, zegar, tryb wzorcowy.
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import type { Hop, WsMsg } from '../api/types';
import { applyState, handleMsg, now, startLive, useStore } from './store';
import { freshState } from '../test/helpers';

class FakeWS {
  static all: FakeWS[] = [];
  url: string;
  onopen: (() => void) | null = null;
  onmessage: ((e: { data: string }) => void) | null = null;
  onclose: (() => void) | null = null;
  onerror: (() => void) | null = null;
  closed = false;
  constructor(url: string) { this.url = url; FakeWS.all.push(this); }
  close() { this.closed = true; this.onclose?.(); }
  open() { this.onopen?.(); }
  send(m: WsMsg | string) { this.onmessage?.({ data: typeof m === 'string' ? m : JSON.stringify(m) }); }
  drop() { this.onclose?.(); }
}

const hop = (n: number): Hop => ({
  from: 'a', to: 'b', from_label: 'A', to_label: 'B', transport: 'nearby', bytes: 100 + n, raw_bytes: 200, events: 1, rejected: 0, at_ms: n, sample: [],
});

beforeEach(() => {
  FakeWS.all = [];
  vi.stubGlobal('WebSocket', FakeWS);
  vi.useFakeTimers();
  useStore.setState({ state: null, hops: [], rejectedLog: [], conn: 'connecting', mock: false, receivedAt: null, clockOffset: 0 });
});
afterEach(() => { vi.useRealTimers(); });

describe('magazyn: wiadomości WebSocket', () => {
  it('łączy się z /api/ws na tym samym hoście', () => {
    const stop = startLive();
    expect(FakeWS.all).toHaveLength(1);
    expect(FakeWS.all[0].url).toMatch(/^wss?:\/\/[^/]+\/api\/ws$/);
    stop();
  });

  it('po otwarciu połączenia status to „online”', () => {
    const stop = startLive();
    FakeWS.all[0].open();
    expect(useStore.getState().conn).toBe('online');
    stop();
  });

  it('wiadomość „state” zastępuje stan i zapisuje go w localStorage', () => {
    const stop = startLive();
    FakeWS.all[0].open();
    const s = freshState();
    FakeWS.all[0].send({ t: 'state', state: s });
    expect(useStore.getState().state?.rev).toBe(s.rev);
    const saved = JSON.parse(localStorage.getItem('sztafeta.state') ?? 'null');
    expect(saved.state.rev).toBe(s.rev);
    stop();
  });

  it('wiadomość „hop” dopisuje przeskok; trzymane są tylko ostatnie przeskoki', () => {
    const stop = startLive();
    FakeWS.all[0].open();
    for (let i = 0; i < 300; i++) FakeWS.all[0].send({ t: 'hop', hop: hop(i) });
    const { hops } = useStore.getState();
    expect(hops.length).toBeLessThan(300);
    expect(hops.length).toBeGreaterThan(0);
    expect(hops[hops.length - 1].at_ms).toBe(299);
    stop();
  });

  it('wiadomość „rejected” trafia do dziennika odrzuceń', () => {
    const stop = startLive();
    FakeWS.all[0].open();
    FakeWS.all[0].send({ t: 'rejected', reason: 'bad_signature', via: 'nearby', at_ms: 5 });
    expect(useStore.getState().rejectedLog).toEqual([{ reason: 'bad_signature', via: 'nearby', at_ms: 5 }]);
    stop();
  });

  it('uszkodzona wiadomość jest pomijana, kolejne działają', () => {
    const stop = startLive();
    FakeWS.all[0].open();
    FakeWS.all[0].send('{nie json');
    FakeWS.all[0].send({ t: 'hop', hop: hop(1) });
    expect(useStore.getState().hops).toHaveLength(1);
    stop();
  });

  it('handleMsg ignoruje nieznany typ wiadomości', () => {
    handleMsg({ t: 'zzz' } as unknown as WsMsg);
    expect(useStore.getState().hops).toEqual([]);
  });
});

describe('magazyn: utrata serwera i wznawianie (spec 08 §1)', () => {
  it('zerwanie łącza daje „offline”, a ostatni stan zostaje', () => {
    const stop = startLive();
    FakeWS.all[0].open();
    FakeWS.all[0].send({ t: 'state', state: freshState() });
    FakeWS.all[0].drop();
    expect(useStore.getState().conn).toBe('offline');
    expect(useStore.getState().state).not.toBeNull();
    stop();
  });

  it('wznawia połączenie automatycznie, z rosnącym odstępem', () => {
    const stop = startLive();
    FakeWS.all[0].drop();
    expect(FakeWS.all).toHaveLength(1);
    vi.advanceTimersByTime(1000);
    expect(FakeWS.all).toHaveLength(2);
    FakeWS.all[1].drop();
    vi.advanceTimersByTime(1000);
    expect(FakeWS.all).toHaveLength(2); // drugi odstęp jest dłuższy niż 1 s
    vi.advanceTimersByTime(1000);
    expect(FakeWS.all).toHaveLength(3);
    stop();
  });

  it('błąd połączenia bez zdarzenia „close” (Node/undici) też uruchamia wznowienie, tylko raz', () => {
    const stop = startLive();
    const ws = FakeWS.all[0];
    ws.onerror?.();
    ws.onerror?.();
    expect(useStore.getState().conn).toBe('offline');
    vi.advanceTimersByTime(1000);
    expect(FakeWS.all).toHaveLength(2);
    ws.onclose?.(); // spóźnione „close” tego samego gniazda nie planuje drugiego wznowienia
    vi.advanceTimersByTime(20000);
    expect(FakeWS.all).toHaveLength(2);
    stop();
  });

  it('close() w obsłudze błędu, które samo zgłasza błąd, nie zapętla się', () => {
    const stop = startLive();
    const ws = FakeWS.all[0];
    ws.close = () => { ws.onerror?.(); };
    expect(() => ws.onerror?.()).not.toThrow();
    stop();
  });

  it('odstęp wznawiania nie przekracza ok. 8 s', () => {
    const stop = startLive();
    for (let i = 0; i < 12; i++) {
      FakeWS.all[FakeWS.all.length - 1].drop();
      vi.advanceTimersByTime(8000);
    }
    const n = FakeWS.all.length;
    FakeWS.all[n - 1].drop();
    vi.advanceTimersByTime(8000);
    expect(FakeWS.all).toHaveLength(n + 1);
    stop();
  });

  it('po ponownym połączeniu status wraca do „online”', () => {
    const stop = startLive();
    FakeWS.all[0].drop();
    vi.advanceTimersByTime(1000);
    FakeWS.all[1].open();
    expect(useStore.getState().conn).toBe('online');
    stop();
  });

  it('funkcja zatrzymująca kończy wznawianie', () => {
    const stop = startLive();
    FakeWS.all[0].drop();
    stop();
    vi.advanceTimersByTime(20000);
    expect(FakeWS.all).toHaveLength(1);
  });

  it('odświeżenie strony: ostatni stan z localStorage jest dostępny od razu', () => {
    const s = freshState();
    applyState(s);
    useStore.setState({ state: null });
    const stop = startLive();
    expect(useStore.getState().state?.rev).toBe(s.rev);
    stop();
  });

  it('uszkodzony localStorage nie przeszkadza w starcie', () => {
    localStorage.setItem('sztafeta.state', '{zepsute');
    const stop = startLive();
    expect(useStore.getState().state).toBeNull();
    stop();
  });
});

describe('magazyn: zegar', () => {
  it('now() = czas serwera skorygowany o zegar przeglądarki', () => {
    vi.setSystemTime(1_000_000);
    const s = freshState();
    s.now_ms = 5_000_000;
    applyState(s);
    expect(now()).toBe(5_000_000);
    vi.setSystemTime(1_002_000);
    expect(now()).toBe(5_002_000);
  });
});

describe('magazyn: tryb wzorcowy ?mock=1', () => {
  it('ładuje stan wzorcowy i ustawia status „mock”', async () => {
    vi.resetModules();
    window.history.replaceState({}, '', '/?mock=1');
    const m = await import('./store');
    const ws = vi.fn();
    vi.stubGlobal('WebSocket', ws);
    m.startStore();
    expect(m.useStore.getState().mock).toBe(true);
    expect(m.useStore.getState().conn).toBe('mock');
    expect(m.useStore.getState().state?.sites.length).toBeGreaterThan(0);
    expect(ws).not.toHaveBeenCalled();
    window.history.replaceState({}, '', '/');
  });

  it('bez ?mock=1 łączy się z serwerem', async () => {
    vi.resetModules();
    window.history.replaceState({}, '', '/');
    const m = await import('./store');
    m.startStore();
    expect(m.useStore.getState().mock).toBe(false);
    expect(FakeWS.all.length).toBe(1);
  });
});
