// Trzy osobne aplikacje panelu (docs/spec/08-panel-web.md §1): własny nagłówek i widok, bez nawigacji między nimi, baner utraty serwera.
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { fireEvent, screen } from '@testing-library/react';
import { useStore } from './store/store';
import { freshState, mockFetch, setOnline } from './test/helpers';
import { renderApp } from './test/render';

beforeEach(() => {
  mockFetch();
  localStorage.clear();
  vi.spyOn(HTMLElement.prototype, 'clientWidth', 'get').mockReturnValue(1920);
  vi.spyOn(HTMLElement.prototype, 'clientHeight', 'get').mockReturnValue(700);
  setOnline(freshState());
});

describe('panel: trzy aplikacje', () => {
  it('sztab: nazwa, widok sztabu, stanowisko hq, scenariusz i status połączenia', () => {
    renderApp('sztab');
    expect(screen.getByText('SZTAFETA')).toBeInTheDocument();
    expect(screen.getByText('Sztab centralny')).toBeInTheDocument();
    expect(screen.getByText('Podpowiedź planu')).toBeInTheDocument();
    expect(useStore.getState().actor).toBe('hq');
    expect(screen.getByText(freshState().scenario.name)).toBeInTheDocument();
    expect(screen.getByText('Połączono')).toBeInTheDocument();
  });

  it('spedycja: nazwa i wybrana firma; bez wyboru pokazuje ekran wyboru firmy', () => {
    renderApp('spedycja');
    expect(useStore.getState().actor).toBeNull();
    expect(screen.getByText('Spedycja')).toBeInTheDocument();
    expect(screen.getByText('Stanowisko demo')).toBeInTheDocument();
    fireEvent.click(screen.getByRole('button', { name: 'SpedPol' }));
    expect(screen.getByRole('heading', { name: 'SpedPol' })).toBeInTheDocument();
    expect(useStore.getState().actor).toBe('carrier:2');
  });

  it('spedycja: jedna firma jest wybierana automatycznie', () => {
    const st = freshState();
    st.carriers = st.carriers.filter((c) => c.id === 2);
    setOnline(st);
    renderApp('spedycja');
    expect(screen.getByRole('heading', { name: 'SpedPol' })).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: 'zmień firmę' })).toBeNull();
  });

  it('spedycja: zapamiętana firma z localStorage jest od razu stanowiskiem', () => {
    localStorage.setItem('sztafeta.actor', 'carrier:2');
    renderApp('spedycja');
    expect(useStore.getState().actor).toBe('carrier:2');
    expect(screen.getByRole('heading', { name: 'SpedPol' })).toBeInTheDocument();
  });

  it('topologia: nazwa, widok topologii, stanowisko hq, ukryty /wzornik po adresie', () => {
    const a = renderApp('topologia');
    expect(screen.getByText('Topologia sieci')).toBeInTheDocument();
    expect(screen.getByText('Ostatnie przeskoki')).toBeInTheDocument();
    expect(useStore.getState().actor).toBe('hq');
    a.unmount();
    renderApp('topologia', '/wzornik');
    expect(screen.getByText('Tokeny: kolory')).toBeInTheDocument();
  });

  it.each(['sztab', 'spedycja', 'topologia'] as const)('%s: bez nawigacji i linków do pozostałych aplikacji', (app) => {
    renderApp(app);
    expect(screen.queryByRole('navigation')).not.toBeInTheDocument();
    expect(screen.queryByRole('link')).not.toBeInTheDocument();
  });

  it('w trybie ?mock=1 baner mówi, że polecenia nie są wysyłane', () => {
    useStore.setState({ mock: true, conn: 'mock' });
    renderApp('sztab', '/?mock=1');
    expect(screen.getByText(/Tryb danych wzorcowych/)).toBeInTheDocument();
  });
});

describe('panel: utrata serwera (spec 08 §1)', () => {
  it('baner „Brak połączenia z serwerem — dane sprzed N min”, polecenia wyłączone, stan widoczny', () => {
    useStore.setState({ conn: 'offline', receivedAt: Date.now() - 3 * 60_000 });
    renderApp('sztab');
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
    renderApp('sztab');
    expect(screen.getByRole('button', { name: /Szpital Praski/ })).toBeInTheDocument();
    expect(screen.getByRole('alert')).toHaveTextContent(/dane sprzed 2 min/);
    stop();
  });

  it('przed pierwszym stanem i bez zapisu: „Łączenie z serwerem…”', () => {
    useStore.setState({ state: null, conn: 'connecting', receivedAt: null });
    renderApp('sztab');
    expect(screen.getByRole('alert')).toHaveTextContent('Łączenie z serwerem…');
  });
});
