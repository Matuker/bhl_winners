import { vi } from 'vitest';
import type { State } from '../api/types';
import mockState from '../mocks/state.json';
import { applyState, useStore } from '../store/store';

/** Świeża kopia stanu wzorcowego (testy mogą ją swobodnie zmieniać). */
export function freshState(): State {
  return structuredClone(mockState) as unknown as State;
}

/** Podmienia `fetch`; zwraca atrapę z zapisem wywołań. */
export function mockFetch(impl?: (url: string, init?: RequestInit) => Response | Promise<Response>) {
  const fn = vi.fn(async (url: string | URL | Request, init?: RequestInit) =>
    impl ? impl(String(url), init) : new Response(JSON.stringify({ ok: true }), { status: 200 }));
  vi.stubGlobal('fetch', fn);
  return fn;
}

export const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });

/** Ustawia magazyn tak, jakby panel był połączony i miał dany stan. */
export function setOnline(state: State = freshState(), opts: { actor?: 'hq' | `carrier:${number}`; shiftClock?: boolean } = {}) {
  useStore.setState({ mock: false, conn: 'online', actor: opts.actor ?? 'hq', hops: [], rejectedLog: [] });
  applyState(state);
  // Zegar panelu = czas stanu (odliczania deterministyczne).
  useStore.setState({ clockOffset: state.now_ms - Date.now() });
}

/** Wywołanie fetch → [url, init] z nagłówkami jako zwykły obiekt. */
export function lastCall(fn: ReturnType<typeof mockFetch>) {
  const [url, init] = fn.mock.calls[fn.mock.calls.length - 1] as [string, RequestInit];
  return {
    url,
    method: init.method,
    headers: init.headers as Record<string, string>,
    body: init.body === undefined ? undefined : JSON.parse(String(init.body)),
  };
}
