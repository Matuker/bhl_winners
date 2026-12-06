// Spec 10 §2 (Interfejs): „kolory tokenów sprawdzone automatycznie (≥ 7:1 dla tekstu podstawowego)”;
// spec 08 §2: ciemne tło, kontrast 7:1. Tokeny czytane z styles.css (źródło prawdy dla panelu).
// Te same progi obowiązują w trybie jasnym (`:root[data-theme='light']`).
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { describe, expect, it } from 'vitest';

const css = readFileSync(resolve(process.cwd(), 'src/styles.css'), 'utf8');
type Theme = 'dark' | 'light';

/** Treść bloku tokenów motywu: ciemny w `@theme { … }`, jasny w `:root[data-theme='light'] { … }`. */
const block = (theme: Theme): string => {
  const m = (theme === 'dark' ? /@theme\s*\{([^}]*)\}/ : /:root\[data-theme='light'\]\s*\{([^}]*)\}/).exec(css);
  if (!m) throw new Error(`brak bloku tokenów motywu ${theme}`);
  return m[1];
};
const token = (name: string, theme: Theme = 'dark'): string => {
  const m = new RegExp(`--color-${name}:\\s*(#[0-9a-fA-F]{6})`).exec(block(theme));
  if (!m) throw new Error(`brak tokenu --color-${name} (${theme})`);
  return m[1];
};

function luminance(hex: string): number {
  const c = [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16) / 255)
    .map((v) => (v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4)));
  return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2];
}
function ratio(a: string, b: string): number {
  const [hi, lo] = [luminance(a), luminance(b)].sort((x, y) => y - x);
  return (hi + 0.05) / (lo + 0.05);
}
const hue = (hex: string) => {
  const [r, g, b] = [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16) / 255);
  const mx = Math.max(r, g, b), d = mx - Math.min(r, g, b);
  const h = d === 0 ? 0 : mx === r ? ((g - b) / d) % 6 : mx === g ? (b - r) / d + 2 : (r - g) / d + 4;
  return (h * 60 + 360) % 360;
};

/** Akcenty pozostałych aplikacji (nadpisania `:root[data-app=…]` w styles.css), osobno dla motywu. */
const appAccent = (id: string, theme: Theme = 'dark'): string => {
  const sel = theme === 'dark' ? `data-app='${id}'\\]` : `data-app='${id}'\\]\\[data-theme='light'\\]`;
  const m = new RegExp(`${sel}\\s*\\{\\s*--color-accent:\\s*(#[0-9a-fA-F]{6})`).exec(css);
  if (!m) throw new Error(`brak akcentu aplikacji ${id} (${theme})`);
  return m[1];
};

const BACKGROUNDS = ['bg', 'surface', 'surface-2'] as const;

describe.each(['dark', 'light'] as const)('kontrast tokenów (WCAG), motyw %s', (theme) => {
  const t = (n: string) => token(n, theme);

  it.each(BACKGROUNDS)('tekst podstawowy na tle „%s” ≥ 7:1', (bg) => {
    expect(ratio(t('text'), t(bg))).toBeGreaterThanOrEqual(7);
  });

  it.each(BACKGROUNDS)('tekst przyćmiony (muted) na tle „%s” ≥ 4,5:1', (bg) => {
    expect(ratio(t('muted'), t(bg))).toBeGreaterThanOrEqual(4.5);
  });

  it.each(['accent', 'critical', 'warn', 'ok'])('kolor znaczeniowy „%s” (etykiety pomocnicze) na każdym tle ≥ 4,5:1', (c) => {
    for (const bg of BACKGROUNDS) expect(ratio(t(c), t(bg))).toBeGreaterThanOrEqual(4.5);
  });

  it.each(['spedycja', 'topologia'])('akcent aplikacji „%s” na każdym tle ≥ 4,5:1', (id) => {
    for (const bg of BACKGROUNDS) expect(ratio(appAccent(id, theme), t(bg))).toBeGreaterThanOrEqual(4.5);
  });

  it('akcenty aplikacji różnią się od siebie i od kolorów statusu (odcień w innej okolicy niż ok/warn/critical)', () => {
    const accents = [t('accent'), appAccent('spedycja', theme), appAccent('topologia', theme)];
    const status = ['ok', 'warn', 'critical'].map(t);
    for (const a of accents) for (const st of status) {
      const diff = Math.abs(hue(a) - hue(st));
      expect(Math.min(diff, 360 - diff)).toBeGreaterThanOrEqual(30);
    }
    expect(new Set(accents).size).toBe(3);
  });

  it('tekst przycisku głównego na jego tle ≥ 7:1', () => {
    expect(ratio(t('primary-text'), t('primary'))).toBeGreaterThanOrEqual(7);
  });

  it('linia (line) jest widoczna, ale subtelna: odróżnia się od powierzchni', () => {
    expect(ratio(t('line'), t('surface'))).toBeGreaterThanOrEqual(1.1);
  });
});

describe('tokeny trybu ciemnego mają wartości z spec 07 §5', () => {
  it('wartości bazowe', () => {
    expect(['bg', 'surface', 'text', 'muted'].map((x) => token(x).toLowerCase()))
      .toEqual(['#0b0d10', '#161a1f', '#f5f7fa', '#a8b0ba']);
    expect(['critical', 'warn', 'ok', 'accent', 'primary'].map((x) => token(x).toLowerCase()))
      .toEqual(['#ff5a4f', '#ffb020', '#3ddc84', '#4da3ff', '#f2f4f7']);
  });

  it('tryb jasny nadpisuje te same tokeny co ciemny', () => {
    const names = (b: string) => [...b.matchAll(/--color-([a-z0-9-]+):/g)].map((m) => m[1]);
    for (const n of names(block('light'))) expect(names(block('dark'))).toContain(n);
    expect(names(block('light')).sort()).toEqual(names(block('dark')).sort());
  });
});
