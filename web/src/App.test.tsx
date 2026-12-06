// Powłoka panelu wg docs/spec/08-panel-web.md §1 i nagłówek: trzy widoki pod jednym adresem, baner utraty serwera.
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { screen, within } from '@testing-library/react';
import { useStore } from './store/store';
import { freshState, mockFetch, setOnline } from './test/helpers';
import { renderApp } from './test/render';

beforeEach(() => {
  mockFetch();
  vi.spyOn(HTMLElement.prototype, 'clientWidth', 'get').mockReturnValue(1920);
  vi.spyOn(HTMLElement.prototype, 'clientHeight', 'get').mockReturnValue(700);
  setOnline(freshState(), { actor: 'carrier:2' });
});

describe('panel: trasy i nawigacja', () => {
  it('/ to Sztab, /spedytor to Spedytor, /topologia to Topologia', () => {
    const a = renderApp('/');
    expect(screen.getByText('Podpowiedź planu')).toBeInTheDocument();
    a.unmount();
    const b = renderApp('/spedytor');
    expect(screen.getByRole('heading', { name: 'SpedPol' })).toBeInTheDocument();
    b.unmount();
    renderApp('/topologia');
    expect(screen.getByText('Ostatnie przeskoki')).toBeInTheDocument();
  });

  it('nagłówek ma linki do widoków (bez Wzornika) i scenariusz, stanowisko, status połączenia', () => {
    renderApp('/');
    const nav = screen.getByRole('navigation');
    for (const n of ['Sztab', 'Spedytor', 'Topologia', 'Strefa']) expect(within(nav).getByRole('link', { name: n })).toBeInTheDocument();
    expect(within(nav).queryByRole('link', { name: 'Wzornik' })).not.toBeInTheDocument();
    expect(screen.getByText(freshState().scenario.name)).toBeInTheDocument();
    expect(screen.getByText('Stanowisko: Sztab')).toBeInTheDocument();
    expect(screen.getByText('Połączono')).toBeInTheDocument();
  });

  it('stanowisko idzie za widokiem: Sztab wysyła jako hq, Spedytor jako wybrana firma', () => {
    const a = renderApp('/spedytor');
    expect(screen.getByText('Stanowisko: SpedPol')).toBeInTheDocument();
    expect(useStore.getState().actor).toBe('carrier:2');
    a.unmount();
    renderApp('/');
    expect(screen.getByText('Stanowisko: Sztab')).toBeInTheDocument();
    expect(useStore.getState().actor).toBe('hq');
  });

  it('w trybie ?mock=1 linki zachowują ?mock=1, a baner mówi, że polecenia nie są wysyłane', () => {
    useStore.setState({ mock: true, conn: 'mock' });
    renderApp('/?mock=1');
    expect(screen.getByRole('link', { name: 'Spedytor' })).toHaveAttribute('href', '/spedytor?mock=1');
    expect(screen.getByText(/Tryb danych wzorcowych/)).toBeInTheDocument();
  });

  it('/wzornik działa po adresie, choć nie ma go w nawigacji', () => {
    renderApp('/wzornik');
    expect(screen.getByText('Tokeny: kolory')).toBeInTheDocument();
    expect(within(screen.getByRole('navigation')).queryByRole('link', { name: 'Wzornik' })).not.toBeInTheDocument();
  });

  it('nieznana ścieżka pokazuje widok sztabu', () => {
    renderApp('/nie-ma-takiej');
    expect(screen.getByText('Podpowiedź planu')).toBeInTheDocument();
  });
});

describe('panel: utrata serwera (spec 08 §1)', () => {
  it('baner „Brak połączenia z serwerem — dane sprzed N min”, polecenia wyłączone, stan widoczny', () => {
    useStore.setState({ conn: 'offline', receivedAt: Date.now() - 3 * 60_000 });
    renderApp('/');
    const banner = screen.getByRole('alert');
    expect(banner).toHaveTextContent(/Brak połączenia z serwerem — dane sprzed 3 min/);
    expect(screen.getByRole('button', { name: /^Zleć przewóz/ })).toBeDisabled();
    expect(screen.getByText('Podpowiedź planu')).toBeInTheDocument();
  });

  it('ostatni stan z localStorage: brak pustego ekranu po odświeżeniu', async () => {
    const s = freshState();
    localStorage.setItem('sztafeta.state', JSON.stringify({ state: s, received_at: Date.now() - 120_000 }));
    useStore.setState({ state: null, conn: 'connecting', receivedAt: null });
    vi.stubGlobal('WebSocket', class { onopen = null; onclose = null; onmessage = null; onerror = null; close() {} });
    const { startLive } = await import('./store/store');
    const stop = startLive();
    renderApp('/');
    expect(screen.getByRole('button', { name: /Szpital Praski/ })).toBeInTheDocument();
    expect(screen.getByRole('alert')).toHaveTextContent(/dane sprzed 2 min/);
    stop();
  });

  it('przed pierwszym stanem i bez zapisu: „Łączenie z serwerem…”', () => {
    useStore.setState({ state: null, conn: 'connecting', receivedAt: null });
    renderApp('/');
    expect(screen.getByRole('alert')).toHaveTextContent('Łączenie z serwerem…');
  });
});
