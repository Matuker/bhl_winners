import { create } from 'zustand';
import type { Hop, State, WsMsg } from '../api/types';
import mockState from '../mocks/state.json';
import mockHops from '../mocks/hops.json';

export type ConnStatus = 'connecting' | 'online' | 'offline' | 'mock';
export type Actor = 'hq' | `carrier:${number}`;

const LS_STATE = 'sztafeta.state';
const LS_ACTOR = 'sztafeta.actor';
const SS_MOCK = 'sztafeta.mock';
const MAX_HOPS = 200;

type Persisted = { state: State; received_at: number };

function readMockFlag(): boolean {
  try {
    const q = new URLSearchParams(window.location.search).get('mock');
    if (q === '1') sessionStorage.setItem(SS_MOCK, '1');
    if (q === '0') sessionStorage.removeItem(SS_MOCK);
    return sessionStorage.getItem(SS_MOCK) === '1';
  } catch {
    return false;
  }
}

function loadPersisted(): Persisted | null {
  try {
    const raw = localStorage.getItem(LS_STATE);
    return raw ? (JSON.parse(raw) as Persisted) : null;
  } catch {
    return null;
  }
}

function loadCarrier(): Actor | null {
  const v = localStorage.getItem(LS_ACTOR);
  return v !== null && /^carrier:\d+$/.test(v) ? (v as Actor) : null;
}

/** Stanowisko wynika z adresu: /spedytor to wybrana firma, każdy inny widok to sztab. */
export function isDispatcherPath(pathname: string): boolean {
  return pathname === '/spedytor' || pathname.startsWith('/spedytor/');
}

function initialActor(): Actor | null {
  return isDispatcherPath(window.location.pathname) ? loadCarrier() : 'hq';
}

type Store = {
  state: State | null;
  hops: Hop[];
  conn: ConnStatus;
  mock: boolean;
  /** Czas (zegar przeglądarki) ostatniego odebranego stanu. */
  receivedAt: number | null;
  /** serwer.now_ms − Date.now() w chwili odbioru stanu. */
  clockOffset: number;
  actor: Actor | null;
  /** Ostatnio wybrana firma (stanowisko spedytora), pamiętana także poza widokiem /spedytor. */
  lastCarrier: Actor | null;
  rejectedLog: { reason: string; via: string; at_ms: number }[];
  setActor: (a: Actor) => void;
  /** Ustawia stanowisko według ścieżki widoku (bez zapisu do localStorage). */
  syncActorToPath: (pathname: string) => void;
  clearHops: () => void;
};

export const useStore = create<Store>((set) => ({
  state: null,
  hops: [],
  conn: 'connecting',
  mock: false,
  receivedAt: null,
  clockOffset: 0,
  actor: initialActor(),
  lastCarrier: loadCarrier(),
  rejectedLog: [],
  setActor: (a) => {
    if (a === 'hq') {
      set({ actor: a });
      return;
    }
    localStorage.setItem(LS_ACTOR, a);
    set({ actor: a, lastCarrier: a });
  },
  syncActorToPath: (pathname) =>
    set((s) => {
      const carrier = s.actor !== null && s.actor !== 'hq' ? s.actor : s.lastCarrier;
      const actor = isDispatcherPath(pathname) ? carrier : 'hq';
      return actor === s.actor && carrier === s.lastCarrier ? s : { actor, lastCarrier: carrier };
    }),
  clearHops: () => set({ hops: [], rejectedLog: [] }),
}));

/** Czas serwera „teraz” (ms), skorygowany o zegar przeglądarki. */
export function now(): number {
  return Date.now() + useStore.getState().clockOffset;
}

export function applyState(state: State) {
  const received = Date.now();
  useStore.setState({ state, receivedAt: received, clockOffset: state.now_ms - received });
  try {
    localStorage.setItem(LS_STATE, JSON.stringify({ state, received_at: received } satisfies Persisted));
  } catch {
    /* pamięć pełna: pomijamy, panel działa dalej */
  }
}

function pushHop(hop: Hop) {
  useStore.setState((s) => ({ hops: [...s.hops, hop].slice(-MAX_HOPS) }));
}

export function handleMsg(msg: WsMsg) {
  if (msg.t === 'state') applyState(msg.state);
  else if (msg.t === 'hop') pushHop(msg.hop);
  else if (msg.t === 'rejected')
    useStore.setState((s) => ({
      rejectedLog: [...s.rejectedLog, { reason: msg.reason, via: msg.via, at_ms: msg.at_ms }].slice(-MAX_HOPS),
    }));
}

let started = false;

/** Uruchamia magazyn: tryb wzorcowy albo połączenie WebSocket z automatycznym wznawianiem. */
export function startStore(): void {
  if (started) return;
  started = true;
  const mock = readMockFlag();
  useStore.setState({ mock });
  if (mock) startMock();
  else startLive();
}

function startMock() {
  const base = mockState as unknown as State;
  const hops = mockHops as unknown as Hop[];
  useStore.setState({ conn: 'mock' });
  // Stan wzorcowy „dzieje się teraz”: czas serwera = czas wzorcowy + upływ czasu przeglądarki.
  const t0 = Date.now();
  const tick = () => applyState({ ...base, now_ms: base.now_ms + (Date.now() - t0) });
  tick();
  setInterval(tick, 5000);
  if (hops.length === 0) return;
  let i = 0;
  setInterval(() => {
    const h = hops[i % hops.length];
    i += 1;
    pushHop({ ...h, at_ms: now() });
  }, 900);
}

/** Połączenie WebSocket z wznawianiem (odstęp rośnie od 1 s do 8 s). Zwraca funkcję zatrzymującą. */
export function startLive(): () => void {
  const cached = loadPersisted();
  if (cached) {
    // Ostatni znany stan: odświeżenie strony nie daje pustego ekranu. Zegar liczony od czasu odbioru.
    useStore.setState({
      state: cached.state,
      receivedAt: cached.received_at,
      clockOffset: cached.state.now_ms - cached.received_at,
    });
  }
  let delay = 1000;
  let stopped = false;
  let current: WebSocket | null = null;
  let timer: number | undefined;
  const connect = () => {
    if (stopped) return;
    const proto = window.location.protocol === 'https:' ? 'wss' : 'ws';
    const sock = new WebSocket(`${proto}://${window.location.host}/api/ws`);
    current = sock;
    sock.onopen = () => {
      delay = 1000;
      useStore.setState({ conn: 'online' });
    };
    sock.onmessage = (ev) => {
      try {
        handleMsg(JSON.parse(String(ev.data)) as WsMsg);
      } catch {
        /* wiadomość uszkodzona: pomijamy */
      }
    };
    // Wznowienie planuje się raz na gniazdo, z `onclose` albo z `onerror`: nie każde środowisko (np. Node/undici)
    // zgłasza `close` po nieudanym połączeniu, a bez tego panel zostałby „offline” na zawsze.
    let retryScheduled = false;
    const retry = () => {
      if (current === sock) current = null;
      if (stopped || retryScheduled) return;
      retryScheduled = true;
      useStore.setState({ conn: 'offline' });
      timer = window.setTimeout(connect, delay);
      delay = Math.min(delay * 1.7, 8000);
    };
    sock.onclose = retry;
    sock.onerror = () => {
      retry();
      try {
        sock.close();
      } catch {
        /* gniazdo i tak jest uszkodzone */
      }
    };
  };
  connect();
  return () => {
    stopped = true;
    window.clearTimeout(timer);
    current?.close();
  };
}
