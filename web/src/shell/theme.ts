import { useSyncExternalStore } from 'react';

export type Theme = 'dark' | 'light';

export const THEME_KEY = 'sztafeta.theme';
/** Kolory paska przeglądarki (meta theme-color): tło strony w każdym z motywów. */
export const THEME_COLOR: Record<Theme, string> = { dark: '#0b0d10', light: '#f4f5f7' };

const listeners = new Set<() => void>();

/** Zapisany wybór; gdy go nie ma, motyw systemu (prefers-color-scheme), a bez niego ciemny. */
export function getTheme(): Theme {
  try {
    const s = localStorage.getItem(THEME_KEY);
    if (s === 'light' || s === 'dark') return s;
  } catch { /* pamięć przeglądarki niedostępna */ }
  try {
    if (typeof matchMedia === 'function' && matchMedia('(prefers-color-scheme: light)').matches) return 'light';
  } catch { /* brak matchMedia */ }
  return 'dark';
}

/** Ustawia `data-theme` na <html> i kolor paska przeglądarki (bez zapisu wyboru). */
export function applyTheme(t: Theme): void {
  document.documentElement.dataset.theme = t;
  document.querySelector('meta[name="theme-color"]')?.setAttribute('content', THEME_COLOR[t]);
}

/** Zapisuje wybór, stosuje go i powiadamia subskrybentów (mapa, wzornik). */
export function setTheme(t: Theme): void {
  try { localStorage.setItem(THEME_KEY, t); } catch { /* ignorujemy */ }
  applyTheme(t);
  listeners.forEach((l) => l());
}

const subscribe = (cb: () => void) => {
  listeners.add(cb);
  return () => { listeners.delete(cb); };
};
const current = (): Theme => (document.documentElement.dataset.theme === 'light' ? 'light' : 'dark');

/** Bieżący motyw (z atrybutu <html>) i przełącznik. */
export function useTheme(): [Theme, (t: Theme) => void] {
  const t = useSyncExternalStore(subscribe, current, () => 'dark' as Theme);
  return [t, setTheme];
}
