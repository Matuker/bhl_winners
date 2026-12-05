import '@testing-library/jest-dom/vitest';
import { cleanup } from '@testing-library/react';
import { afterEach, vi } from 'vitest';
import { createElement } from 'react';

afterEach(() => {
  cleanup();
  // Test integracyjny na prawdziwym serwerze działa w środowisku node (bez DOM) — tam nie ma pamięci przeglądarki.
  if (typeof localStorage !== 'undefined') localStorage.clear();
  if (typeof sessionStorage !== 'undefined') sessionStorage.clear();
});

// jsdom nie ma ResizeObserver (używa go widok topologii).
class RO {
  observe() {}
  unobserve() {}
  disconnect() {}
}
globalThis.ResizeObserver ??= RO as unknown as typeof ResizeObserver;

// jsdom nie ma matchMedia (animacje listy sprawdzają prefers-reduced-motion).
if (typeof window !== 'undefined') window.matchMedia ??= ((query: string) => ({
  matches: false, media: query, onchange: null,
  addEventListener() {}, removeEventListener() {}, addListener() {}, removeListener() {}, dispatchEvent: () => false,
})) as unknown as typeof window.matchMedia;

// Mapa (MapLibre/WebGL) nie działa w jsdom: atrapa modułu. Testy nie sprawdzają rysowania,
// tylko to, co widok przekazuje mapie i jak reaguje na jej zdarzenia.
vi.mock('../map/MapView', () => ({
  MapView: (p: {
    sites?: { id: number; name: string }[]; vehicles?: unknown[]; routes?: unknown[]; obstructions?: unknown[];
    onSiteClick?: (s: { id: number; name: string }) => void; onMapClick?: (lat: number, lon: number) => void;
  }) =>
    createElement('div', {
      'data-testid': 'mapa',
      'data-sites': (p.sites ?? []).length,
      'data-vehicles': (p.vehicles ?? []).length,
      'data-routes': (p.routes ?? []).length,
      'data-obstructions': (p.obstructions ?? []).length,
    },
    createElement('button', { type: 'button', onClick: () => p.onMapClick?.(52.2, 21.0) }, 'atrapa: kliknięcie w mapę'),
    ...(p.sites ?? []).map((s) => createElement('button', { key: s.id, type: 'button', 'aria-label': `atrapa-punkt-${s.id}`, onClick: () => p.onSiteClick?.(s) }, '·'))),
}));
