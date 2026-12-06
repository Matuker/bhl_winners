// Widok sztabu wg docs/spec/08-panel-web.md §3 (dane wzorcowe, mapa podmieniona atrapą).
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { act, fireEvent, screen, waitFor, within } from '@testing-library/react';
import { HqView } from './HqView';
import { useStore } from '../../store/store';
import { json, lastCall, mockFetch, setOnline, freshState } from '../../test/helpers';
import { renderAt } from '../../test/render';

const calls = (f: ReturnType<typeof mockFetch>) =>
  f.mock.calls.map(([u, i]) => ({ url: String(u), method: (i as RequestInit | undefined)?.method, body: (i as RequestInit | undefined)?.body ? JSON.parse(String((i as RequestInit).body)) : undefined }));

let f: ReturnType<typeof mockFetch>;
beforeEach(() => {
  f = mockFetch();
  setOnline();
});

describe('sztab: render na danych wzorcowych', () => {
  it('pokazuje obszary ze spec 08 §3 po polsku', () => {
    renderAt(<HqView />);
    for (const t of ['Potrzeby', 'Podpowiedź planu', 'Zlecenia w toku']) {
      expect(screen.getByText(t)).toBeInTheDocument();
    }
    // brak dolnego paska magazynów i listy „najbliższe terminy” (magazyny tylko w zakładce)
    expect(screen.queryByText('Magazyny i prognoza')).toBeNull();
    expect(screen.queryByText(/najbliższe terminy/)).toBeNull();
    expect(screen.getByRole('tab', { name: 'Mapa' })).toBeInTheDocument();
    expect(screen.getByRole('tab', { name: 'Magazyny' })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: /Zleć przewóz/ })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: /Kanał zdarzeń/ })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: /Urządzenia czekające na rolę/ })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: /Więcej/ })).toBeInTheDocument();
    expect(screen.getByTestId('mapa')).toBeInTheDocument();
  });

  it('nie zgłasza błędów w konsoli', () => {
    const err = vi.spyOn(console, 'error').mockImplementation(() => undefined);
    const warn = vi.spyOn(console, 'warn').mockImplementation(() => undefined);
    renderAt(<HqView />);
    expect(err).not.toHaveBeenCalled();
    expect(warn).not.toHaveBeenCalled();
  });

  it('licznik urządzeń czekających na rolę pokazuje liczbę próśb ze stanu', () => {
    renderAt(<HqView />);
    const b = screen.getByRole('button', { name: /Urządzenia czekające na rolę/ });
    expect(within(b).getByText('1')).toBeInTheDocument();
  });

  it('bez stanu: komunikat oczekiwania, nie awaria', () => {
    useStore.setState({ state: null });
    renderAt(<HqView />);
    expect(screen.getAllByText(/Czekam na pierwszy stan/).length).toBeGreaterThan(0);
  });
});

describe('sztab: potrzeby (lewa kolumna)', () => {
  it('wiersz: placówka, produkt i ilość, odliczanie „zostało 1 h 40 min”, pilność, wiek', () => {
    renderAt(<HqView />);
    const row = screen.getByRole('button', { name: /Szpital Praski/ });
    expect(within(row).getByText(/Woda/)).toBeInTheDocument();
    expect(within(row).getByText('3 × paleta 500 l')).toBeInTheDocument();
    expect(within(row).getByText('zostało 1 h 40 min')).toBeInTheDocument();
    expect(within(row).getByText(/Krytyczn/i)).toBeInTheDocument();
    expect(within(row).getByText(/zagrożenie życia/)).toBeInTheDocument();
  });

  it('lista jest posortowana po pilności: krytyczne pierwsze, niska pilność na końcu', () => {
    renderAt(<HqView />);
    const panel = screen.getByText('Potrzeby').closest('section') as HTMLElement;
    const names = within(panel).getAllByRole('button', { pressed: false }).map((b) => b.textContent ?? '');
    const idx = (s: string) => names.findIndex((t) => t.includes(s));
    expect(idx('Szpital Praski')).toBeLessThan(idx('Schronienie Torwar'));
    expect(idx('Szpital Dzieciątka Jezus')).toBeLessThan(idx('Schronienie Torwar'));
    expect(idx('Schronienie Torwar')).toBeLessThan(idx('Punkt wody Plac Wileński'));
  });

  it('kliknięcie potrzeby wskazuje punkt (zaznaczenie), bez wysyłania poleceń', () => {
    renderAt(<HqView />);
    const row = screen.getByRole('button', { name: /Szpital Praski/ });
    fireEvent.click(row);
    expect(row).toHaveAttribute('aria-pressed', 'true');
    expect(f).not.toHaveBeenCalled();
  });
});

describe('sztab: podpowiedź planu (prawa góra)', () => {
  it('pozycja: produkt, ilość, cel, magazyn, pojazd (firma), wyjaśnienie, dostawa, spóźnienie, znacznik zmiany', () => {
    renderAt(<HqView />);
    const item = screen.getByText(/Szpital Praski, z W1/).closest('li') as HTMLElement;
    expect(item).toHaveTextContent('Woda 2 × paleta 500 l');
    expect(item).toHaveTextContent('K3 (SpedPol)');
    expect(item).toHaveTextContent('W2 nie ma wody; W1 ma zapas');
    expect(item).toHaveTextContent(/dostawa \d{2}:\d{2}/);
    expect(within(item).getByText('Nowe')).toBeInTheDocument();
    const late = screen.getByText('spóźnienie 12 min');
    expect(late).toBeInTheDocument();
  });

  it('meta planu: godzina i powód; czas obliczeń i iteracje tylko w podpowiedzi (title)', () => {
    renderAt(<HqView />);
    const plan = freshState().plan!;
    const meta = screen.getByText(/Przeliczono/).closest('div') as HTMLElement;
    expect(meta).toHaveTextContent(new RegExp(`Przeliczono \\d{2}:\\d{2} · powód: ${plan.trigger}`));
    expect(meta.textContent).not.toMatch(/ms|iteracji/);
    expect(meta).toHaveAttribute('title', `Obliczenia: ${plan.elapsed_ms} ms, ${plan.iterations} iteracji`);
  });

  it('nieprzydzielone są na górze z powodem', () => {
    renderAt(<HqView />);
    const un = within(screen.getByText('Podpowiedź planu').closest('section') as HTMLElement).getByText('Nieprzydzielone');
    expect(un.closest('li')).toHaveTextContent('Brak towaru w magazynach');
    const first = screen.getByText(/Szpital Praski, z W1/).closest('li') as HTMLElement;
    expect(un.compareDocumentPosition(first) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
  });

  it('wszystkie nieprzydzielone z powodem braku kierowcy: jedna spokojna informacja, bez czerwieni', () => {
    const s = freshState();
    const reason = 'Brak kierowcy z telefonem (żaden pojazd nie ma nadanego kierowcy)';
    s.plan!.unassigned = [1, 2, 3].map((n) => ({ key: `need:W-${n}`, reason }));
    setOnline(s);
    renderAt(<HqView />);
    const plan = screen.getByText('Podpowiedź planu').closest('section') as HTMLElement;
    const notice = within(plan).getByRole('status');
    expect(notice).toHaveTextContent('Czekamy na kierowcę');
    expect(notice).toHaveTextContent('3 potrzeby czekają na przydział');
    expect(notice.innerHTML).not.toMatch(/critical/);
    expect(within(plan).queryByText('Nieprzydzielone')).toBeNull();
  });

  it('nieprzydzielone z realnym powodem: wiersze w tonie ostrzeżenia z nazwą zlecenia', () => {
    const s = freshState();
    const o = s.orders[0];
    s.plan!.unassigned = [{ key: `order:${o.id}`, reason: 'Brak towaru w magazynach' }, { key: 'zły', reason: 'Inny powód' }];
    setOnline(s);
    renderAt(<HqView />);
    const plan = screen.getByText('Podpowiedź planu').closest('section') as HTMLElement;
    const rows = within(plan).getAllByText('Nieprzydzielone').map((e) => e.closest('li') as HTMLElement);
    expect(rows).toHaveLength(2);
    expect(rows[0]).toHaveTextContent(`${o.qty} ×`);
    expect(rows[0]).toHaveTextContent('Brak towaru w magazynach');
    expect(rows[0].className).not.toMatch(/critical/);
    expect(rows[1]).toHaveTextContent('Nieprzydzielone · Inny powód');
  });

  it('alerty prognozy: tylko 3 najpilniejsze, reszta za „Pokaż wszystkie”', () => {
    const s = freshState();
    const base = s.forecasts.find((f) => f.subject === 'warehouse' && f.alert !== 'none')!;
    s.forecasts = [1, 2, 3, 4, 5].map((n) => ({ ...base, site_id: 100 + n, alert: 'warn' as const, hint: `Alert ${n}`, depletes_at_ms: n }));
    setOnline(s);
    renderAt(<HqView />);
    const list = () => screen.getByRole('list', { name: 'Alerty prognozy' });
    expect(within(list()).getAllByRole('listitem')).toHaveLength(3);
    fireEvent.click(screen.getByRole('button', { name: 'Pokaż wszystkie (5)' }));
    expect(within(list()).getAllByRole('listitem')).toHaveLength(5);
    fireEvent.click(screen.getByRole('button', { name: 'Pokaż mniej' }));
    expect(within(list()).getAllByRole('listitem')).toHaveLength(3);
  });

  it('zatwierdzone/zamrożone/bez zmian nie są wypisane: jedna wyciszona linia z liczbą', () => {
    renderAt(<HqView />);
    const plan = freshState().plan!;
    const settled = plan.items.filter((i) => i.approved || i.frozen).length;
    expect(settled).toBeGreaterThan(0);
    expect(screen.queryByText(/Schronienie Torwar, z W3/)).toBeNull();
    expect(screen.queryByText('Zatwierdzone')).toBeNull();
    expect(screen.queryByText('Zamrożone')).toBeNull();
    expect(screen.queryByText('Bez zmian')).toBeNull();
    expect(screen.getByText(new RegExp(`^${settled} przydział\\S* bez zmian$`))).toBeInTheDocument();
    // pozycje do decyzji mają przycisk i jednozdaniowe „dlaczego”
    expect(screen.getAllByRole('button', { name: 'Zatwierdź' })).toHaveLength(plan.items.length - settled);
  });

  it('gdy nic nie czeka na decyzję: krótki pusty stan, bez przycisku „Zatwierdź wszystkie”', () => {
    const s = freshState();
    s.plan!.items = s.plan!.items.map((i) => ({ ...i, approved: true }));
    s.plan!.unassigned = [];
    setOnline(s);
    renderAt(<HqView />);
    expect(screen.getByText('Nic do zatwierdzenia.')).toBeInTheDocument();
    expect(screen.queryByRole('button', { name: /Zatwierdź wszystkie/ })).not.toBeInTheDocument();
  });

  it('„Zatwierdź” przy pozycji wysyła POST /api/plan/approve z kluczem tej pozycji', async () => {
    renderAt(<HqView />);
    const item = screen.getByText(/Szpital Praski, z W1/).closest('li') as HTMLElement;
    fireEvent.click(within(item).getByRole('button', { name: 'Zatwierdź' }));
    await waitFor(() => expect(f).toHaveBeenCalled());
    const c = lastCall(f);
    expect(c).toMatchObject({ url: '/api/plan/approve', method: 'POST', body: { keys: ['P-1'] } });
    expect(c.headers['X-Actor']).toBe('hq');
  });

  it('„Zatwierdź wszystkie (N)” wysyła {all:true}; N = pozycje czekające na decyzję', async () => {
    renderAt(<HqView />);
    const btn = screen.getByRole('button', { name: /Zatwierdź wszystkie \(3\)/ });
    fireEvent.click(btn);
    await waitFor(() => expect(f).toHaveBeenCalled());
    expect(lastCall(f)).toMatchObject({ url: '/api/plan/approve', method: 'POST', body: { all: true } });
  });

  it('„Przelicz” wysyła POST /api/plan/recompute', async () => {
    renderAt(<HqView />);
    fireEvent.click(screen.getByRole('button', { name: /Przelicz/ }));
    await waitFor(() => expect(f).toHaveBeenCalled());
    expect(lastCall(f)).toMatchObject({ url: '/api/plan/recompute', method: 'POST' });
  });

  it('błąd serwera przy zatwierdzaniu pokazuje komunikat serwera po polsku', async () => {
    f = mockFetch(() => json({ ok: false, error: 'conflict', message: 'Plan się zmienił, odśwież' }, 409));
    renderAt(<HqView />);
    fireEvent.click(screen.getByRole('button', { name: /Zatwierdź wszystkie/ }));
    expect(await screen.findByRole('alert')).toHaveTextContent('Plan się zmienił, odśwież');
  });

  it('częściowe zatwierdzenie: ostrzeżenie (nie błąd) z powodem i akcją „Przelicz plan”', async () => {
    f = mockFetch((url) => (url === '/api/plan/approve'
      ? json({ ok: true, approved: [{ key: 'P-2' }, { key: 'P-3' }], already: [], refused: [{ key: 'P-1', reason: 'Pojazd K1 jest niedostępny; podpowiedź planu jest nieaktualna, przelicz plan.' }] })
      : json({ ok: true })));
    renderAt(<HqView />);
    fireEvent.click(screen.getByRole('button', { name: /Zatwierdź wszystkie/ }));
    const w = await screen.findByText(/Zatwierdzono: 2, odrzucono: 1/);
    expect(w).toHaveTextContent('niedostępny');
    expect(screen.queryByRole('alert')).toBeNull();
    fireEvent.click(screen.getByRole('button', { name: 'Przelicz plan' }));
    await waitFor(() => expect(calls(f).some((c) => c.url === '/api/plan/recompute')).toBe(true));
  });

  it('nic nie zatwierdzono (409 nie_zatwierdzono) zostaje błędem', async () => {
    f = mockFetch(() => json({ ok: false, error: 'nie_zatwierdzono', message: 'Nie ma zlecenia Z-999.' }, 409));
    renderAt(<HqView />);
    fireEvent.click(screen.getByRole('button', { name: /Zatwierdź wszystkie/ }));
    expect(await screen.findByRole('alert')).toHaveTextContent('Nie ma zlecenia Z-999.');
  });

  it('plan bez pozycji i brak planu nie wywracają widoku', () => {
    const s = freshState();
    s.plan = null;
    setOnline(s);
    renderAt(<HqView />);
    expect(screen.getByText(/Brak planu/)).toBeInTheDocument();
  });
});

describe('sztab: zlecenia w toku (prawy dół)', () => {
  it('pokazuje stan i opis oczekiwania na kierowcę', () => {
    renderAt(<HqView />);
    const o2 = screen.getByText('Z-2').closest('li') as HTMLElement;
    expect(o2).toHaveTextContent(/Oczekuje na potwierdzenie kierowcy \d+ (min|s)/);
    expect(o2).toHaveTextContent('Koce');
    const o1 = screen.getByText('Z-1').closest('li') as HTMLElement;
    expect(o1).toHaveTextContent(/Oferta u SpedPol/);
  });

  it('zwarta oś stanu: podpisany tylko bieżący krok, bez etykiet pozostałych', () => {
    renderAt(<HqView />);
    const o2 = screen.getByText('Z-2').closest('li') as HTMLElement;
    const axis = within(o2).getByRole('img');
    expect(axis).toHaveAccessibleName('Czeka na kierowcę');
    expect(axis.textContent).toBe('Kierowca');
    const o4 = screen.getByText('Z-4').closest('li') as HTMLElement;
    const text = within(o4).getByRole('img').textContent ?? '';
    const steps = ['Oferta', 'Spedytor', 'Kierowca', 'Odebrano', 'Dostarczono', 'Potwierdzono'];
    expect(steps.filter((x) => text.includes(x))).toHaveLength(1);
  });

  it('nie pokazuje zleceń zamkniętych i anulowanych', () => {
    renderAt(<HqView />);
    expect(screen.queryByText('Z-7')).toBeNull();
  });

  it('„Zdubluj” jest tylko przy zleceniu z can_duplicate i wysyła POST /api/orders/2/duplicate', async () => {
    renderAt(<HqView />);
    expect(screen.getAllByRole('button', { name: 'Zdubluj' })).toHaveLength(1);
    fireEvent.click(screen.getByRole('button', { name: 'Zdubluj' }));
    await waitFor(() => expect(f).toHaveBeenCalled());
    expect(lastCall(f)).toMatchObject({ url: '/api/orders/2/duplicate', method: 'POST' });
  });

  it('„Anuluj” wysyła POST /api/orders/:id/cancel właściwego zlecenia', async () => {
    renderAt(<HqView />);
    const o3 = screen.getByText('Z-3').closest('li') as HTMLElement;
    fireEvent.click(within(o3).getByRole('button', { name: 'Anuluj' }));
    await waitFor(() => expect(f).toHaveBeenCalled());
    expect(lastCall(f)).toMatchObject({ url: '/api/orders/3/cancel', method: 'POST' });
  });
});

describe('sztab: mapa — zgłoszenie utrudnienia', () => {
  it('kliknięcie w mapę otwiera „Zgłoś utrudnienie tutaj”, a przycisk wysyła POST /api/obstructions', async () => {
    renderAt(<HqView />);
    fireEvent.click(screen.getByText('atrapa: kliknięcie w mapę'));
    expect(screen.getByText('Zgłoś utrudnienie tutaj', { selector: 'span' })).toBeInTheDocument();
    fireEvent.click(screen.getByRole('button', { name: 'Zgłoś utrudnienie tutaj' }));
    await waitFor(() => expect(f).toHaveBeenCalled());
    expect(lastCall(f)).toMatchObject({
      url: '/api/obstructions', method: 'POST', body: { lat: 52.2, lon: 21.0, kind: 'blocked', passable: false },
    });
  });

  it('mapa dostaje punkty, pojazdy i utrudnienia ze stanu', () => {
    renderAt(<HqView />);
    const m = screen.getByTestId('mapa');
    expect(m).toHaveAttribute('data-sites', '11');
    expect(m).toHaveAttribute('data-vehicles', '6');
    expect(Number(m.getAttribute('data-obstructions'))).toBeGreaterThan(0);
  });
});

describe('sztab: magazyny i prognoza', () => {
  it('alerty prognozy: kompaktowo nad potrzebami, z podpowiedzią i bez nagłówka-zapychacza', () => {
    renderAt(<HqView />);
    const needs = screen.getByText('Potrzeby').closest('section') as HTMLElement;
    expect(within(needs).getByText('W2: brak wody. Najbliższy zapas: W3')).toBeInTheDocument();
    expect(within(needs).getByText('W1: woda za ok. 9 h. Najbliższy zapas: W3')).toBeInTheDocument();
    expect(screen.queryByText('Alerty prognozy')).toBeNull();
  });

  it('bez alertów prognozy nie ma żadnego miejsca ani napisu „Brak alertów”', () => {
    const s = freshState();
    s.forecasts = s.forecasts.map((f) => ({ ...f, alert: 'none' as const }));
    setOnline(s);
    renderAt(<HqView />);
    expect(screen.queryByRole('list', { name: 'Alerty prognozy' })).toBeNull();
    expect(screen.queryByText(/Brak alertów/)).toBeNull();
    expect(screen.queryByRole('button', { name: /Zleć przesunięcie/ })).toBeNull();
  });

  it('zakładka „Magazyny”: tabela produkt × magazyn, bez sortowania i zdublowanego „Zleć przewóz”', () => {
    renderAt(<HqView />);
    fireEvent.click(screen.getByRole('tab', { name: 'Magazyny' }));
    expect(screen.getByRole('columnheader', { name: 'W1 Odolany' })).toBeInTheDocument();
    expect(screen.getByRole('columnheader', { name: 'W2 Port Praski' })).toBeInTheDocument();
    expect(screen.getByRole('columnheader', { name: 'W3 Siekierki' })).toBeInTheDocument();
    expect(screen.queryByText(/Sortowanie/)).toBeNull();
    expect(screen.getAllByRole('button', { name: /Zleć przewóz/ })).toHaveLength(1); // tylko pasek akcji
    const waterRow = screen.getByRole('rowheader', { name: 'Woda' }).closest('tr') as HTMLElement;
    expect(within(waterRow).getAllByTitle('Korekta stanu')).toHaveLength(3);
    expect(waterRow).toHaveTextContent(/zarez\. \d+ · stan \d+/);
  });

  it('podpowiedź „kliknij mapę” jest jednolinijkowa, tylko na zakładce Mapa', () => {
    renderAt(<HqView />);
    const hint = screen.getByText(/Kliknij mapę, by zgłosić utrudnienie/);
    expect(screen.getByRole('tablist')).not.toContainElement(hint);
    fireEvent.click(screen.getByRole('tab', { name: 'Magazyny' }));
    expect(screen.queryByText(/Kliknij mapę, by zgłosić utrudnienie/)).toBeNull();
  });

  it('„Zleć przesunięcie” z alertu: jedno kliknięcie → zlecenie z magazynu podpowiedzianego', async () => {
    f = mockFetch((url) => {
      if (url.startsWith('/api/stock/sources'))
        return json([
          { site_id: 12, name: 'W3 Siekierki', available: 9, travel_s: 900, suggested: true },
          { site_id: 10, name: 'W1 Odolany', available: 35, travel_s: 1500, suggested: false },
        ]);
      return json({ ok: true });
    });
    renderAt(<HqView />);
    const alertRow = screen.getByText('W2: brak wody. Najbliższy zapas: W3').closest('div') as HTMLElement;
    fireEvent.click(within(alertRow).getByRole('button', { name: /Zleć przesunięcie/ }));
    await waitFor(() => expect(calls(f).some((c) => c.url === '/api/orders')).toBe(true));
    const order = calls(f).find((c) => c.url === '/api/orders')!;
    expect(order.method).toBe('POST');
    expect(order.body).toMatchObject({ to_site: 11, product: 'water', from_site: 12, critical: true });
    expect(calls(f).find((c) => c.url.startsWith('/api/stock/sources'))?.url).toContain('product=water&to_site=11');
  });

  it('korekta stanu: klik w komórkę → nowa wartość → Zapisz wysyła POST /api/stock', async () => {
    renderAt(<HqView />);
    fireEvent.click(screen.getByRole('tab', { name: 'Magazyny' }));
    const w1water = screen.getAllByTitle('Korekta stanu')[0];
    fireEvent.click(w1water);
    const dlg = screen.getByRole('dialog');
    expect(dlg).toHaveAccessibleName(/Korekta stanu/);
    const input = within(dlg).getByRole('textbox');
    fireEvent.change(input, { target: { value: '55' } });
    fireEvent.click(within(dlg).getByRole('button', { name: 'Zapisz' }));
    await waitFor(() => expect(f).toHaveBeenCalled());
    expect(lastCall(f)).toMatchObject({ url: '/api/stock', method: 'POST', body: { site_id: 10, product: 'water', qty: 55 } });
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
  });

  it('korekta stanu: ujemna lub niecałkowita wartość blokuje Zapisz', () => {
    renderAt(<HqView />);
    fireEvent.click(screen.getByRole('tab', { name: 'Magazyny' }));
    fireEvent.click(screen.getAllByTitle('Korekta stanu')[0]);
    const dlg = screen.getByRole('dialog');
    const input = within(dlg).getByRole('textbox');
    for (const v of ['-1', '1.5', '', 'abc']) {
      fireEvent.change(input, { target: { value: v } });
      expect(within(dlg).getByRole('button', { name: 'Zapisz' })).toBeDisabled();
    }
  });
});

describe('sztab: „Zleć przewóz” (spec 08 §3: produkt, ilość, cel → magazyny → Zleć)', () => {
  const sources = [
    { site_id: 12, name: 'W3 Siekierki', available: 9, travel_s: 900, suggested: true },
    { site_id: 10, name: 'W1 Odolany', available: 35, travel_s: 1500, suggested: false },
  ];

  it('pokazuje listę magazynów z podpowiedzią zaznaczoną; „Zleć” wysyła zlecenie z from_site', async () => {
    f = mockFetch((url) => (url.startsWith('/api/stock/sources') ? json(sources) : json({ ok: true })));
    renderAt(<HqView />);
    fireEvent.click(screen.getByRole('button', { name: /^Zleć przewóz/ }));
    const dlg = await screen.findByRole('dialog', { name: 'Zleć przewóz' });
    const radio = await within(dlg).findByRole('radio', { name: /W3 Siekierki/ });
    expect(radio).toBeChecked();
    expect(within(dlg).getByText('podpowiedź')).toBeInTheDocument();
    expect(within(dlg).getByText(/dojazd 15 min/)).toBeInTheDocument();
    fireEvent.change(within(dlg).getByRole('textbox'), { target: { value: '4' } });
    await within(dlg).findByRole('radio', { name: /W3 Siekierki/ });
    fireEvent.click(within(dlg).getByRole('button', { name: 'Zleć' }));
    await waitFor(() => expect(calls(f).some((c) => c.url === '/api/orders')).toBe(true));
    const o = calls(f).filter((c) => c.url === '/api/orders').pop()!;
    expect(o.method).toBe('POST');
    expect(o.body).toMatchObject({ product: 'water', qty: 4, from_site: 12, critical: false });
    expect(typeof o.body.to_site).toBe('number');
    expect(typeof o.body.deadline_min).toBe('number');
  });

  it('brak magazynu z towarem: ostrzeżenie i zlecenie bez from_site (wybiera planista)', async () => {
    f = mockFetch((url) => (url.startsWith('/api/stock/sources') ? json([]) : json({ ok: true })));
    renderAt(<HqView />);
    fireEvent.click(screen.getByRole('button', { name: /^Zleć przewóz/ }));
    const dlg = await screen.findByRole('dialog', { name: 'Zleć przewóz' });
    expect(await within(dlg).findByText(/Brak magazynu z dostępnym towarem/)).toBeInTheDocument();
    fireEvent.click(within(dlg).getByRole('button', { name: 'Zleć' }));
    await waitFor(() => expect(calls(f).some((c) => c.url === '/api/orders')).toBe(true));
    expect(calls(f).find((c) => c.url === '/api/orders')!.body).not.toHaveProperty('from_site');
  });

  it('błąd pobrania magazynów (4xx) pokazuje komunikat serwera', async () => {
    f = mockFetch((url) => (url.startsWith('/api/stock/sources') ? json({ ok: false, error: 'x', message: 'Zła ilość' }, 400) : json({ ok: true })));
    renderAt(<HqView />);
    fireEvent.click(screen.getByRole('button', { name: /^Zleć przewóz/ }));
    const dlg = await screen.findByRole('dialog', { name: 'Zleć przewóz' });
    expect(await within(dlg).findByRole('alert')).toHaveTextContent('Zła ilość');
  });

  it('ilość zero blokuje „Zleć”', async () => {
    f = mockFetch(() => json([]));
    renderAt(<HqView />);
    fireEvent.click(screen.getByRole('button', { name: /^Zleć przewóz/ }));
    const dlg = await screen.findByRole('dialog', { name: 'Zleć przewóz' });
    fireEvent.change(within(dlg).getByRole('textbox'), { target: { value: '0' } });
    expect(within(dlg).getByRole('button', { name: 'Zleć' })).toBeDisabled();
  });
});

describe('sztab: kanał zdarzeń, menu „Więcej”, urządzenia czekające na rolę', () => {
  it('kanał zdarzeń wysuwa się i pokazuje wpisy ze stanu (najnowsze pierwsze)', () => {
    renderAt(<HqView />);
    fireEvent.click(screen.getByRole('button', { name: /Kanał zdarzeń/ }));
    const drawer = screen.getByRole('complementary', { name: 'Kanał zdarzeń' });
    const items = within(drawer).getAllByRole('listitem');
    expect(items).toHaveLength(freshState().feed.length);
    expect(items[0]).toHaveTextContent('Planista przeliczył plan');
  });

  it('Escape zamyka kanał zdarzeń, a panel zaczyna się pod paskiem akcji', () => {
    renderAt(<HqView />);
    fireEvent.click(screen.getByRole('button', { name: /Kanał zdarzeń/ }));
    const drawer = screen.getByRole('complementary', { name: 'Kanał zdarzeń' });
    expect(drawer.parentElement).not.toContainElement(screen.getByRole('button', { name: /Zleć przewóz/ }));
    fireEvent.keyDown(document.body, { key: 'Escape' });
    expect(screen.queryByRole('complementary', { name: 'Kanał zdarzeń' })).toBeNull();
  });

  it('licznik „nowe” w kanale rośnie po nowym wpisie ze stanu', () => {
    renderAt(<HqView />);
    const s = freshState();
    s.feed.push({ id: 99, at_ms: s.now_ms, level: 'warn', text: 'Nowy wpis', ref: 'x' });
    act(() => setOnline(s));
    expect(screen.getByRole('button', { name: /Kanał zdarzeń/ })).toHaveTextContent('1 nowe');
  });

  it('menu „Więcej” zawiera status punktu, komunikat i unieważnienie klucza', () => {
    renderAt(<HqView />);
    fireEvent.click(screen.getByRole('button', { name: /Więcej/ }));
    for (const t of ['Status punktu bez konta', 'Komunikat do mieszkańców', 'Unieważnienie klucza']) {
      expect(screen.getByRole('button', { name: t })).toBeInTheDocument();
    }
  });

  it('komunikat do mieszkańców: POST /api/announcements {text, alarm}', async () => {
    renderAt(<HqView />);
    fireEvent.click(screen.getByRole('button', { name: /Więcej/ }));
    fireEvent.click(screen.getByRole('button', { name: 'Komunikat do mieszkańców' }));
    const dlg = screen.getByRole('dialog');
    fireEvent.change(within(dlg).getByRole('textbox'), { target: { value: 'Woda niezdatna do picia' } });
    fireEvent.click(within(dlg).getByRole('checkbox'));
    fireEvent.click(within(dlg).getByRole('button', { name: 'Wyślij' }));
    await waitFor(() => expect(f).toHaveBeenCalled());
    expect(lastCall(f)).toMatchObject({ url: '/api/announcements', method: 'POST', body: { text: 'Woda niezdatna do picia', alarm: true } });
  });

  it('komunikat do mieszkańców: po wysłaniu dialog pokazuje potwierdzenie', async () => {
    renderAt(<HqView />);
    fireEvent.click(screen.getByRole('button', { name: /Więcej/ }));
    fireEvent.click(screen.getByRole('button', { name: 'Komunikat do mieszkańców' }));
    const dlg = screen.getByRole('dialog');
    fireEvent.change(within(dlg).getByRole('textbox'), { target: { value: 'Woda niezdatna do picia' } });
    fireEvent.click(within(dlg).getByRole('button', { name: 'Wyślij' }));
    expect(await within(dlg).findByText('Wysłano')).toBeInTheDocument();
    expect(within(dlg).getByText('Woda niezdatna do picia')).toBeInTheDocument();
  });

  it('komunikat do mieszkańców: błąd serwera pokazuje komunikat, bez potwierdzenia', async () => {
    f = mockFetch(() => json({ ok: false, error: 'zle_dane', message: 'Treść jest pusta.' }, 400));
    renderAt(<HqView />);
    fireEvent.click(screen.getByRole('button', { name: /Więcej/ }));
    fireEvent.click(screen.getByRole('button', { name: 'Komunikat do mieszkańców' }));
    const dlg = screen.getByRole('dialog');
    fireEvent.change(within(dlg).getByRole('textbox'), { target: { value: 'x' } });
    fireEvent.click(within(dlg).getByRole('button', { name: 'Wyślij' }));
    expect(await within(dlg).findByRole('alert')).toHaveTextContent('Treść jest pusta.');
    expect(within(dlg).queryByText('Wysłano')).toBeNull();
  });

  it('status punktu: POST /api/sites/:id/status {avail, lacking, note}', async () => {
    renderAt(<HqView />);
    fireEvent.click(screen.getByRole('button', { name: /Więcej/ }));
    fireEvent.click(screen.getByRole('button', { name: 'Status punktu bez konta' }));
    const dlg = screen.getByRole('dialog');
    fireEvent.click(within(dlg).getByRole('button', { name: 'Zamknięty' }));
    fireEvent.click(within(dlg).getByRole('button', { name: 'Żywność' }));
    fireEvent.change(within(dlg).getByRole('textbox'), { target: { value: 'brak prądu' } });
    fireEvent.click(within(dlg).getByRole('button', { name: 'Zapisz status' }));
    await waitFor(() => expect(f).toHaveBeenCalled());
    const c = lastCall(f);
    expect(c.method).toBe('POST');
    expect(c.url).toMatch(/^\/api\/sites\/\d+\/status$/);
    expect(c.body).toMatchObject({ avail: 'closed', note: 'brak prądu' });
    expect(c.body.lacking).toContain('food');
  });

  it('unieważnienie klucza: POST /api/keys/revoke {author}', async () => {
    renderAt(<HqView />);
    fireEvent.click(screen.getByRole('button', { name: /Więcej/ }));
    fireEvent.click(screen.getByRole('button', { name: 'Unieważnienie klucza' }));
    const dlg = screen.getByRole('dialog');
    const select = within(dlg).getByRole('combobox');
    const opt = within(select).getAllByRole('option')[1] as HTMLOptionElement;
    fireEvent.change(select, { target: { value: opt.value } });
    fireEvent.click(within(dlg).getByRole('button', { name: 'Unieważnij klucz' }));
    await waitFor(() => expect(f).toHaveBeenCalled());
    expect(lastCall(f)).toMatchObject({ url: '/api/keys/revoke', method: 'POST', body: { author: opt.value } });
  });

  it('urządzenia czekające na rolę: kod, etykieta, wybór roli i podmiotu → Nadaj / Odrzuć', async () => {
    renderAt(<HqView />);
    fireEvent.click(screen.getByRole('button', { name: /Urządzenia czekające na rolę/ }));
    const dlg = screen.getByRole('dialog');
    expect(within(dlg).getByText('K7-4M2')).toBeInTheDocument();
    expect(within(dlg).getByText('Telefon Magazyn W2')).toBeInTheDocument();
    expect(within(dlg).getByRole('button', { name: 'Nadaj' })).toBeDisabled();
    fireEvent.change(within(dlg).getByRole('combobox', { name: 'Rola' }), { target: { value: 'warehouse' } });
    fireEvent.change(within(dlg).getByRole('combobox', { name: 'Podmiot' }), { target: { value: '11' } });
    fireEvent.click(within(dlg).getByRole('button', { name: 'Nadaj' }));
    await waitFor(() => expect(f).toHaveBeenCalled());
    expect(lastCall(f)).toMatchObject({
      url: '/api/enrollments/K7-4M2/grant', method: 'POST', body: { role: 'warehouse', subject_id: 11, name: 'W2 Port Praski' },
    });
    fireEvent.click(within(dlg).getByRole('button', { name: 'Odrzuć' }));
    await waitFor(() => expect(f).toHaveBeenCalledTimes(2));
    expect(lastCall(f)).toMatchObject({ url: '/api/enrollments/K7-4M2/reject', method: 'POST' });
  });
});

describe('sztab: utrata serwera (spec 08 §1)', () => {
  beforeEach(() => {
    useStore.setState({ conn: 'offline' });
  });

  it('przyciski poleceń są wyłączone, a stan nadal widoczny', () => {
    renderAt(<HqView />);
    expect(screen.getByRole('button', { name: /^Zleć przewóz/ })).toBeDisabled();
    expect(screen.getByRole('button', { name: /Zatwierdź wszystkie/ })).toBeDisabled();
    expect(screen.getByRole('button', { name: /Przelicz/ })).toBeDisabled();
    for (const b of screen.getAllByRole('button', { name: 'Anuluj' })) expect(b).toBeDisabled();
    expect(screen.getByRole('button', { name: /Szpital Praski/ })).toBeInTheDocument();
    fireEvent.click(screen.getByRole('button', { name: /Zatwierdź wszystkie/ }));
    expect(f).not.toHaveBeenCalled();
  });
});

describe('sztab: tryb wzorcowy', () => {
  it('polecenia nie wołają sieci, a widok pokazuje komunikat o skutku', async () => {
    vi.spyOn(console, 'info').mockImplementation(() => undefined);
    useStore.setState({ mock: true, conn: 'mock' });
    renderAt(<HqView />);
    fireEvent.click(screen.getByRole('button', { name: /Zatwierdź wszystkie/ }));
    expect(await screen.findByText(/Zatwierdzono pozycje: 3/)).toBeInTheDocument();
    expect(f).not.toHaveBeenCalled();
  });
});
