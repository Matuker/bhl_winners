// Widok spedytora wg docs/spec/08-panel-web.md §4 (oferty, flota, mapa).
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { act, fireEvent, screen, waitFor, within } from '@testing-library/react';
import { DispatcherView } from './DispatcherView';
import { useStore } from '../../store/store';
import type { Offer, State } from '../../api/types';
import { freshState, json, lastCall, mockFetch, setOnline } from '../../test/helpers';
import { renderAt } from '../../test/render';

let f: ReturnType<typeof mockFetch>;
beforeEach(() => {
  f = mockFetch();
  setOnline(freshState(), { actor: 'carrier:2' }); // SpedPol
});

const extraOffer = (s: State, o: Partial<Offer>): Offer => {
  const offer: Offer = { id: 10, order_id: 8, carrier_id: 2, vehicle_id: 4, from_site: 10, issued_at_ms: s.now_ms - 60_000,
    expires_at_ms: s.now_ms + 60_000, state: 'pending', why: 'K4 jest najbliżej', ...o };
  s.offers.push(offer);
  return offer;
};

describe('spedytor: stanowisko demo', () => {
  it('bez wybranej firmy pokazuje wybór firmy; wybór zapisuje stanowisko carrier:<id>', async () => {
    setOnline(freshState(), { actor: undefined });
    useStore.setState({ actor: null });
    renderAt(<DispatcherView />, '/spedytor');
    expect(screen.getByText('Stanowisko demo')).toBeInTheDocument();
    for (const n of ['TransMaz', 'SpedPol', 'Flota Miejska']) expect(screen.getByRole('button', { name: n })).toBeInTheDocument();
    fireEvent.click(screen.getByRole('button', { name: 'SpedPol' }));
    expect(useStore.getState().actor).toBe('carrier:2');
    expect(localStorage.getItem('sztafeta.actor')).toBe('carrier:2');
    expect(await screen.findByRole('heading', { name: 'SpedPol' })).toBeInTheDocument();
  });

  it('„zmień firmę” wraca do wyboru', () => {
    renderAt(<DispatcherView />, '/spedytor');
    fireEvent.click(screen.getByRole('button', { name: 'zmień firmę' }));
    expect(screen.getByRole('button', { name: 'Flota Miejska' })).toBeInTheDocument();
  });

  it('jedna firma w scenariuszu: wybierana automatycznie, bez wyboru i bez „zmień firmę”', async () => {
    const s = freshState();
    s.carriers = s.carriers.filter((c) => c.id === 2);
    setOnline(s, { actor: undefined });
    useStore.setState({ actor: null });
    localStorage.clear();
    renderAt(<DispatcherView />, '/spedytor');
    expect(await screen.findByRole('heading', { name: 'SpedPol' })).toBeInTheDocument();
    expect(screen.queryByText('Stanowisko demo', { selector: 'h2,h3' })).toBeNull();
    expect(screen.queryByRole('button', { name: 'zmień firmę' })).toBeNull();
    expect(useStore.getState().actor).toBe('carrier:2');
    expect(localStorage.getItem('sztafeta.actor')).toBeNull();
  });

  it('bez stanu: komunikat oczekiwania', () => {
    useStore.setState({ state: null });
    renderAt(<DispatcherView />, '/spedytor');
    expect(screen.getByText(/Oczekiwanie na dane/)).toBeInTheDocument();
  });
});

describe('spedytor: oferty', () => {
  it('karta oferty: zlecenie, trasa magazyn → placówka, pojazd, wyjaśnienie, termin, pasek odliczania', () => {
    renderAt(<DispatcherView />, '/spedytor');
    expect(screen.getByRole('heading', { name: 'SpedPol' })).toBeInTheDocument();
    expect(screen.getByText('Oferty (1)')).toBeInTheDocument();
    const card = screen.getByRole('article', { name: 'Oferta 1' });
    expect(card).toHaveTextContent('Z-1');
    expect(card).toHaveTextContent('Leki');
    expect(card).toHaveTextContent('zestaw');
    expect(card).toHaveTextContent('W1 Odolany');
    expect(card).toHaveTextContent('Szpital Dzieciątka Jezus');
    expect(card).toHaveTextContent('K3 · Marek Wójcik');
    expect(card).toHaveTextContent('K3 jest najbliżej W1 i mieści ładunek');
    expect(card).toHaveTextContent(/termin dostawy/);
    expect(within(card).getByText(/Krytyczn/)).toBeInTheDocument();
    expect(card.querySelector('.bg-accent, .bg-critical')).not.toBeNull(); // pasek odliczania
  });

  it('pokazuje tylko oferty tej firmy', () => {
    renderAt(<DispatcherView />, '/spedytor');
    expect(screen.queryByRole('article', { name: 'Oferta 2' })).toBeNull();
    expect(screen.queryByRole('article', { name: 'Oferta 3' })).toBeNull();
  });

  it('krytyczne oferty są na górze, nawet gdy inna wygasa wcześniej', () => {
    const s = freshState();
    extraOffer(s, { id: 10, expires_at_ms: s.now_ms + 20_000 });
    setOnline(s, { actor: 'carrier:2' });
    renderAt(<DispatcherView />, '/spedytor');
    const cards = screen.getAllByRole('article');
    expect(cards[0]).toHaveAccessibleName('Oferta 1');
    expect(cards[1]).toHaveAccessibleName('Oferta 10');
  });

  it('„Akceptuj” wysyła POST /api/offers/1/answer {accept:true} jako carrier:2 i pokazuje wynik', async () => {
    renderAt(<DispatcherView />, '/spedytor');
    const card = screen.getByRole('article', { name: 'Oferta 1' });
    fireEvent.click(within(card).getByRole('button', { name: 'Akceptuj' }));
    await waitFor(() => expect(f).toHaveBeenCalled());
    const c = lastCall(f);
    expect(c).toMatchObject({ url: '/api/offers/1/answer', method: 'POST', body: { accept: true } });
    expect(c.headers['X-Actor']).toBe('carrier:2');
    expect(await within(card).findByText(/Zaakceptowana/)).toBeInTheDocument();
    expect(within(card).queryByRole('button', { name: 'Akceptuj' })).toBeNull();
  });

  it('„Odrzuć” wysyła {accept:false}', async () => {
    renderAt(<DispatcherView />, '/spedytor');
    fireEvent.click(screen.getByRole('button', { name: 'Odrzuć' }));
    await waitFor(() => expect(f).toHaveBeenCalled());
    expect(lastCall(f)).toMatchObject({ url: '/api/offers/1/answer', body: { accept: false } });
    expect(await screen.findByText(/Odrzucona — przekazana dalej/)).toBeInTheDocument();
  });

  it('odmowa serwera (403) pokazuje komunikat i zostawia przyciski', async () => {
    f = mockFetch(() => json({ ok: false, error: 'forbidden', message: 'To nie jest Twoja oferta' }, 403));
    renderAt(<DispatcherView />, '/spedytor');
    fireEvent.click(screen.getByRole('button', { name: 'Akceptuj' }));
    expect(await screen.findByRole('alert')).toHaveTextContent('To nie jest Twoja oferta');
    expect(screen.getByRole('button', { name: 'Akceptuj' })).toBeEnabled();
  });

  it('brak sieci przy odpowiedzi: komunikat po polsku', async () => {
    vi.stubGlobal('fetch', vi.fn(async () => { throw new TypeError('x'); }));
    renderAt(<DispatcherView />, '/spedytor');
    fireEvent.click(screen.getByRole('button', { name: 'Akceptuj' }));
    expect(await screen.findByRole('alert')).toHaveTextContent('Brak połączenia z serwerem');
  });

  it('oferta wygasła przed chwilą zostaje na liście jako „Wygasła — przekazana dalej” (spec 08 §4)', () => {
    const s = freshState();
    extraOffer(s, { id: 11, state: 'expired', expires_at_ms: s.now_ms - 10_000, order_id: 8 });
    setOnline(s, { actor: 'carrier:2' });
    renderAt(<DispatcherView />, '/spedytor');
    const card = screen.getByRole('article', { name: 'Oferta 11' });
    expect(card).toHaveTextContent('Wygasła — przekazana dalej');
    expect(within(card).queryByRole('button', { name: 'Akceptuj' })).toBeNull();
  });

  it('oferta wygasła ponad 30 s temu nie jest już pokazywana', () => {
    const s = freshState();
    extraOffer(s, { id: 11, state: 'expired', expires_at_ms: s.now_ms - 45_000 });
    setOnline(s, { actor: 'carrier:2' });
    renderAt(<DispatcherView />, '/spedytor');
    expect(screen.queryByRole('article', { name: 'Oferta 11' })).toBeNull();
  });

  it('oczekująca oferta, której czas minął, zmienia się na wygasłą bez przeładowania', async () => {
    const s = freshState();
    extraOffer(s, { id: 12, expires_at_ms: s.now_ms + 1500 });
    setOnline(s, { actor: 'carrier:2' });
    renderAt(<DispatcherView />, '/spedytor');
    const card = screen.getByRole('article', { name: 'Oferta 12' });
    expect(within(card).getByRole('button', { name: 'Akceptuj' })).toBeInTheDocument();
    expect(await within(card).findByText('Wygasła — przekazana dalej', {}, { timeout: 4000 })).toBeInTheDocument();
  });

  it('brak ofert: „Brak ofert — flota w gotowości”', () => {
    setOnline(freshState(), { actor: 'carrier:3' });
    renderAt(<DispatcherView />, '/spedytor');
    expect(screen.getByText('Brak ofert — flota w gotowości')).toBeInTheDocument();
  });

  it('przy utracie serwera przyciski „Akceptuj” i „Odrzuć” są wyłączone', () => {
    useStore.setState({ conn: 'offline' });
    renderAt(<DispatcherView />, '/spedytor');
    expect(screen.getByRole('button', { name: 'Akceptuj' })).toBeDisabled();
    expect(screen.getByRole('button', { name: 'Odrzuć' })).toBeDisabled();
  });
});

describe('spedytor: flota', () => {
  it('pojazdy firmy: kierowca, kolejka, oczekujące propozycje, czas od kontaktu', () => {
    renderAt(<DispatcherView />, '/spedytor');
    expect(screen.getByText('Flota (2)')).toBeInTheDocument();
    const k3 = screen.getByText('K3', { selector: 'span.font-semibold' }).closest('li') as HTMLElement;
    expect(k3).toHaveTextContent('Marek Wójcik');
    expect(k3).toHaveTextContent(/Propozycja/);
    expect(k3).toHaveTextContent(/Z-1 Leki 2 → Szpital Dzieciątka Jezus/);
    expect(k3).toHaveTextContent(/kontakt .* temu/);
    const k4 = screen.getByText('K4', { selector: 'span.font-semibold' }).closest('li') as HTMLElement;
    expect(k4).toHaveTextContent('Kolejka: Z-3 Żywność 4 → Schronienie Torwar');
  });

  it('nie pokazuje pojazdów innych firm', () => {
    renderAt(<DispatcherView />, '/spedytor');
    expect(screen.queryByText('K1', { selector: 'span.font-semibold' })).toBeNull();
    expect(screen.queryByText('K5', { selector: 'span.font-semibold' })).toBeNull();
  });

  it('pojazd bez kontaktu od dawna jest oznaczony jako możliwie nieaktualny', () => {
    setOnline(freshState(), { actor: 'carrier:3' }); // K6: kontakt 12 min temu
    renderAt(<DispatcherView />, '/spedytor');
    const k6 = screen.getByText('K6', { selector: 'span.font-semibold' }).closest('li') as HTMLElement;
    expect(k6).toHaveTextContent(/może być nieaktualne/);
    expect(k6).toHaveTextContent('Kolejka pusta');
  });

  it('przełącznik dostępności: POST /api/vehicles/3/availability {available:false}', async () => {
    renderAt(<DispatcherView />, '/spedytor');
    const sw = screen.getByRole('switch', { name: 'Dostępność K3 w puli' });
    expect(sw).toHaveAttribute('aria-checked', 'true');
    fireEvent.click(sw);
    await waitFor(() => expect(f).toHaveBeenCalled());
    expect(lastCall(f)).toMatchObject({ url: '/api/vehicles/3/availability', method: 'POST', body: { available: false } });
    await waitFor(() => expect(sw).toHaveAttribute('aria-checked', 'false'));
    expect(sw).toHaveTextContent('Poza pulą');
  });

  it('pojazd poza pulą: przełącznik włącza z powrotem ({available:true})', async () => {
    setOnline(freshState(), { actor: 'carrier:3' });
    renderAt(<DispatcherView />, '/spedytor');
    const sw = screen.getByRole('switch', { name: 'Dostępność K6 w puli' });
    expect(sw).toHaveAttribute('aria-checked', 'false');
    fireEvent.click(sw);
    await waitFor(() => expect(f).toHaveBeenCalled());
    expect(lastCall(f)).toMatchObject({ url: '/api/vehicles/6/availability', body: { available: true } });
  });

  it('błąd serwera przy zmianie dostępności: komunikat, przełącznik bez zmiany', async () => {
    f = mockFetch(() => json({ ok: false, error: 'x', message: 'Nie można zmienić dostępności' }, 409));
    renderAt(<DispatcherView />, '/spedytor');
    const sw = screen.getByRole('switch', { name: 'Dostępność K3 w puli' });
    fireEvent.click(sw);
    expect(await screen.findByRole('alert')).toHaveTextContent('Nie można zmienić dostępności');
    expect(sw).toHaveAttribute('aria-checked', 'true');
  });

  it('przy utracie serwera przełączniki są wyłączone', () => {
    useStore.setState({ conn: 'offline' });
    renderAt(<DispatcherView />, '/spedytor');
    expect(screen.getByRole('switch', { name: 'Dostępność K3 w puli' })).toBeDisabled();
  });
});

describe('spedytor: mapa i błędy', () => {
  it('mapa dostaje tylko pojazdy tej firmy oraz utrudnienia', () => {
    renderAt(<DispatcherView />, '/spedytor');
    const m = screen.getByTestId('mapa');
    expect(m).toHaveAttribute('data-vehicles', '2');
    expect(Number(m.getAttribute('data-obstructions'))).toBeGreaterThan(0);
  });

  it('render bez błędów w konsoli', () => {
    const err = vi.spyOn(console, 'error').mockImplementation(() => undefined);
    renderAt(<DispatcherView />, '/spedytor');
    act(() => undefined);
    expect(err).not.toHaveBeenCalled();
  });

  it('tryb wzorcowy: odpowiedź nie wywołuje sieci, a karta pokazuje wynik', async () => {
    vi.spyOn(console, 'info').mockImplementation(() => undefined);
    useStore.setState({ mock: true, conn: 'mock' });
    renderAt(<DispatcherView />, '/spedytor?mock=1');
    fireEvent.click(screen.getByRole('button', { name: 'Akceptuj' }));
    expect(await screen.findByText(/Zaakceptowana/)).toBeInTheDocument();
    expect(f).not.toHaveBeenCalled();
  });
});
