import { act, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { AppShell } from './AppShell';
import { applyTheme, getTheme, setTheme, THEME_COLOR, THEME_KEY } from './theme';

const media = (light: boolean) => vi.stubGlobal('matchMedia', (q: string) => ({
  matches: light && q.includes('light'), media: q, addEventListener() {}, removeEventListener() {},
}));

beforeEach(() => {
  document.head.insertAdjacentHTML('beforeend', '<meta name="theme-color" content="#0b0d10">');
  delete document.documentElement.dataset.theme;
});
afterEach(() => {
  vi.unstubAllGlobals();
  document.head.querySelector('meta[name="theme-color"]')?.remove();
});

describe('motyw', () => {
  it('bez zapisu domyślnie z ustawienia systemu', () => {
    media(true);
    expect(getTheme()).toBe('light');
    media(false);
    expect(getTheme()).toBe('dark');
  });

  it('zapisany wybór wygrywa z ustawieniem systemu', () => {
    media(true);
    localStorage.setItem(THEME_KEY, 'dark');
    expect(getTheme()).toBe('dark');
    localStorage.setItem(THEME_KEY, 'bzdura');
    expect(getTheme()).toBe('light');
  });

  it('setTheme zapisuje wybór, ustawia data-theme i kolor paska przeglądarki', () => {
    media(false);
    setTheme('light');
    expect(localStorage.getItem(THEME_KEY)).toBe('light');
    expect(document.documentElement.dataset.theme).toBe('light');
    expect(document.querySelector('meta[name="theme-color"]')?.getAttribute('content')).toBe(THEME_COLOR.light);
    setTheme('dark');
    expect(document.querySelector('meta[name="theme-color"]')?.getAttribute('content')).toBe(THEME_COLOR.dark);
  });

  it('applyTheme nie zapisuje wyboru (to domyślny motyw systemu)', () => {
    applyTheme('light');
    expect(document.documentElement.dataset.theme).toBe('light');
    expect(localStorage.getItem(THEME_KEY)).toBeNull();
  });

  it('przycisk w nagłówku przełącza motyw i zmienia swój opis', () => {
    media(false);
    applyTheme(getTheme());
    render(<AppShell name="Test"><div /></AppShell>);
    fireEvent.click(screen.getByRole('button', { name: 'Tryb jasny' }));
    expect(document.documentElement.dataset.theme).toBe('light');
    expect(localStorage.getItem(THEME_KEY)).toBe('light');
    act(() => {});
    fireEvent.click(screen.getByRole('button', { name: 'Tryb ciemny' }));
    expect(document.documentElement.dataset.theme).toBe('dark');
    expect(screen.getByRole('button', { name: 'Tryb jasny' })).toBeInTheDocument();
  });
});
