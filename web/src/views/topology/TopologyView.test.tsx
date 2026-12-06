// Widok topologii wg docs/spec/08-panel-web.md §5 (projektor): węzły, krawędzie, liczniki, oś czasu, „Wyczyść”.
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { act, fireEvent, screen, waitFor, within } from '@testing-library/react';
import { TopologyView } from './TopologyView';
import { roleOf } from './model';
import { useStore } from '../../store/store';
import type { Hop } from '../../api/types';
import hops from '../../mocks/hops.json';
import { freshState, mockFetch, setOnline } from '../../test/helpers';
import { renderAt } from '../../test/render';

const mockHops = hops as unknown as Hop[];

// jsdom nie liczy układu: dajemy kontenerowi SVG wymiary ekranu 1920 × 1080 (inaczej węzłów się nie rysuje).
beforeEach(() => {
  vi.spyOn(HTMLElement.prototype, 'clientWidth', 'get').mockReturnValue(1920);
  vi.spyOn(HTMLElement.prototype, 'clientHeight', 'get').mockReturnValue(700);
  mockFetch();
  setOnline();
});
afterEach(() => vi.restoreAllMocks());

const timelineRows = () => within(screen.getByRole('list')).queryAllByRole('listitem').filter((li) => li.textContent !== '·');
const hop = (over: Partial<Hop>): Hop => ({ ...mockHops[0], ...over });

describe('topologia: render na danych wzorcowych', () => {
  it('pokazuje liczniki: na łączu, przed kompresją, odpowiednik JSON, zdarzenia, odrzucone (bez drobnych podpisów)', () => {
    renderAt(<TopologyView />, '/topologia?mock=1');
    for (const t of ['Na łączu', 'Przed kompresją', 'Odpowiednik w JSON', 'Zdarzenia', 'Odrzucone']) {
      expect(screen.getByText(t)).toBeInTheDocument();
    }
    expect(screen.queryByText('Bez zmian')).not.toBeInTheDocument();
    expect(screen.queryByText(/szacunek ze stosunku|rozmiar surowych|na serwerze łącznie/)).not.toBeInTheDocument();
  });

  it('ma oś czasu „Ostatnie przeskoki” i jedyną akcję „Wyczyść”', () => {
    renderAt(<TopologyView />, '/topologia');
    expect(screen.getByText('Ostatnie przeskoki')).toBeInTheDocument();
    const buttons = screen.getAllByRole('button');
    expect(buttons).toHaveLength(1);
    expect(buttons[0]).toHaveAccessibleName('Wyczyść');
  });

  it('nie zgłasza błędów w konsoli', () => {
    const err = vi.spyOn(console, 'error').mockImplementation(() => undefined);
    renderAt(<TopologyView />, '/topologia');
    expect(err).not.toHaveBeenCalled();
  });

  it('rysuje węzły urządzeń ze stanu w czterech kolumnach: placówki, mieszkańcy, kierowcy i bramy, serwer', () => {
    const { container } = renderAt(<TopologyView />, '/topologia');
    const svg = container.querySelector('svg') as SVGSVGElement;
    expect(svg).not.toBeNull();
    const texts = Array.from(svg.querySelectorAll('text')).map((t) => t.textContent);
    for (const t of ['PLACÓWKI', 'MIESZKAŃCY', 'KIEROWCY I BRAMY', 'SERWER SZTABU']) expect(texts).toContain(t);
    const labels = freshState().devices.map((d) => d.label);
    expect(labels.length).toBeGreaterThan(0);
    for (const l of labels) expect(texts.some((t) => t?.includes(l.split(' ')[0]))).toBe(true);
    expect(texts).toContain('Czekam na pierwszy przeskok');
  });

  it('kolejność kolumn od lewej: placówka < mieszkaniec < brama < serwer', () => {
    const { container } = renderAt(<TopologyView />, '/topologia');
    const x = (label: string) => {
      const t = Array.from(container.querySelectorAll('svg text')).find((e) => e.textContent?.includes(label));
      return Number(t?.getAttribute('x'));
    };
    expect(x('Szpital Praski')).toBeLessThan(x('Mieszkaniec 17'));
    expect(x('Mieszkaniec 17')).toBeLessThan(x('Brama K2'));
    expect(x('Brama K2')).toBeLessThan(x('Serwer sztabu'));
  });
});

describe('topologia: historia przeskoków z magazynu', () => {
  beforeEach(() => {
    useStore.setState({ hops: mockHops.slice(0, 4) });
  });

  it('oś czasu pokazuje „Nazwa → Nazwa · zgłoszenie potrzeby · 105 B” z transportem', () => {
    renderAt(<TopologyView />, '/topologia');
    expect(screen.getByText('Szpital Praski → Mieszkaniec 17 · zgłoszenie potrzeby · 105 B · W pobliżu')).toBeInTheDocument();
    expect(screen.getByText('Brama K2 → Serwer sztabu · zgłoszenie potrzeby · 118 B · HTTP')).toBeInTheDocument();
  });

  it('fałszywka jest na osi czasu z napisem „Odrzucono: nieważny podpis”', () => {
    renderAt(<TopologyView />, '/topologia');
    expect(screen.getByText(/Nieznane urządzenie → Brama K2 · Odrzucono: nieważny podpis/)).toBeInTheDocument();
  });

  it('najnowszy przeskok jest na górze osi czasu', () => {
    renderAt(<TopologyView />, '/topologia');
    const rows = timelineRows();
    expect(rows).toHaveLength(4);
    expect(rows[0]).toHaveTextContent('Nieznane urządzenie → Brama K2');
    expect(rows[3]).toHaveTextContent('Szpital Praski → Mieszkaniec 17');
  });

  it('oś czasu trzyma co najwyżej 10 przeskoków', () => {
    useStore.setState({ hops: Array.from({ length: 25 }, (_, i) => hop({ at_ms: 1780999970000 + i * 1000, from_label: `Węzeł ${i}`, from: `n${i}` })) });
    renderAt(<TopologyView />, '/topologia');
    expect(timelineRows()).toHaveLength(10);
  });

  it('krawędzie: mesh przerywana, HTTP ciągła', () => {
    const { container } = renderAt(<TopologyView />, '/topologia');
    const lines = Array.from(container.querySelectorAll('svg line'));
    expect(lines.length).toBeGreaterThanOrEqual(3);
    const dashed = lines.filter((l) => l.getAttribute('stroke-dasharray'));
    const solid = lines.filter((l) => !l.getAttribute('stroke-dasharray'));
    expect(dashed.length).toBeGreaterThanOrEqual(2); // nearby
    expect(solid.length).toBeGreaterThanOrEqual(1); // http
  });

  it('historia sprzed otwarcia widoku jest wliczona w liczniki (liczniki liczą to, co widać na osi czasu)', () => {
    useStore.setState({ hops: [hop({ at_ms: 1, events: 2, bytes: 300, raw_bytes: 700, transport: 'sim' }), hop({ at_ms: 2, events: 3, bytes: 200, raw_bytes: 500, transport: 'sim' })] });
    renderAt(<TopologyView />, '/topologia');
    expect(screen.getByText('Zdarzenia').parentElement).toHaveTextContent(/Zdarzenia\s*5/);
    const wire = screen.getByText('Na łączu').parentElement as HTMLElement;
    expect(wire).toHaveTextContent('500');
    expect(screen.getByText('Przed kompresją').parentElement).toHaveTextContent('1,2');
  });
});

describe('topologia: nowe przeskoki na żywo', () => {
  it('przeskok z WebSocketu zwiększa liczniki po odtworzeniu animacji (nie wcześniej niż po odstępie)', async () => {
    renderAt(<TopologyView />, '/topologia');
    const events = () => screen.getByText('Zdarzenia').parentElement as HTMLElement;
    expect(events()).toHaveTextContent(/Zdarzenia\s*0/);
    act(() => useStore.setState((s) => ({ hops: [...s.hops, hop({ at_ms: Date.now(), events: 3, bytes: 300, raw_bytes: 700 })] })));
    await waitFor(() => expect(events()).toHaveTextContent(/Zdarzenia\s*3/), { timeout: 4000 });
    const wire = screen.getByText('Na łączu').parentElement as HTMLElement;
    expect(wire).toHaveTextContent('300');
    expect(wire).toHaveTextContent('B');
  });

  it('przeskoki są odtwarzane po kolei, z odstępem co najmniej 600 ms (spec 08 §5)', async () => {
    renderAt(<TopologyView />, '/topologia');
    const t = Date.now();
    act(() => useStore.setState((s) => ({
      hops: [...s.hops, hop({ at_ms: t, events: 1, from: 'a1', from_label: 'A1' }), hop({ at_ms: t + 1, events: 1, from: 'a2', from_label: 'A2' })],
    })));
    // po pierwszym locie tylko jedna pozycja na osi; druga dopiero po odstępie
    await waitFor(() => expect(timelineRows().length).toBe(1), { timeout: 2000 });
    const t0 = performance.now();
    await waitFor(() => expect(timelineRows().length).toBe(2), { timeout: 3000 });
    expect(performance.now() - t0).toBeGreaterThan(400); // pierwsza już była widoczna, druga po przerwie
  });

  it('odrzucenie z WebSocketu („rejected”) z fałszywki trafia na oś czasu jako „Odrzucono: …”', async () => {
    renderAt(<TopologyView />, '/topologia');
    const t = Date.now();
    act(() => useStore.setState((s) => ({
      hops: [...s.hops, hop({ at_ms: t, rejected: 1, from: 'fake', from_label: 'Nieznane urządzenie', to: '460d71817be7296f', to_label: 'Brama K2', transport: 'nearby' })],
      rejectedLog: [...s.rejectedLog, { reason: 'unknown_author', via: 'nearby', at_ms: t }],
    })));
    expect(await screen.findByText(/Odrzucono: nieznany autor/, {}, { timeout: 4000 })).toBeInTheDocument();
    await waitFor(() => expect(screen.getByText('Odrzucone').parentElement).toHaveTextContent(/Odrzucone\s*1/), { timeout: 4000 });
  });

  it('kontakt bez zmian (0 zdarzeń) zwiększa „Na łączu”, nie „Zdarzenia”', async () => {
    renderAt(<TopologyView />, '/topologia');
    act(() => useStore.setState((s) => ({ hops: [...s.hops, hop({ at_ms: Date.now(), events: 0, bytes: 80, raw_bytes: 80, sample: [] })] })));
    await waitFor(() => expect(screen.getByText('Na łączu').parentElement).toHaveTextContent('80'), { timeout: 4000 });
    expect(screen.getByText('Zdarzenia').parentElement).toHaveTextContent(/Zdarzenia\s*0/);
    expect(screen.getByText(/bez zmian · 80 B/)).toBeInTheDocument();
  });

  it('przeskok z transportem „symulacja” też jest liczony', async () => {
    renderAt(<TopologyView />, '/topologia');
    act(() => useStore.setState((s) => ({ hops: [...s.hops, hop({ at_ms: Date.now(), transport: 'sim', events: 1, bytes: 103, raw_bytes: 103 })] })));
    await waitFor(() => expect(screen.getByText('Zdarzenia').parentElement).toHaveTextContent(/Zdarzenia\s*1/), { timeout: 4000 });
    expect(screen.getByText('Na łączu').parentElement).toHaveTextContent('103');
  });
});

describe('topologia: kolumny wg roli', () => {
  const colX = (container: HTMLElement, title: string) =>
    Number(Array.from(container.querySelectorAll('svg text')).find((e) => e.textContent === title)?.getAttribute('x'));
  const nodeX = (container: HTMLElement, label: string) =>
    Number(Array.from(container.querySelectorAll('svg text')).find((e) => e.textContent?.includes(label))?.getAttribute('x'));

  it('symulowany „Mieszkaniec (Telefon B)” i nieznany telefon trafiają do MIESZKAŃCÓW, a symulowana placówka do PLACÓWEK', () => {
    const base = freshState();
    const dev = (device: string, label: string, kind: 'phone' | 'sim') => ({ device, label, kind, last_seen_ms: 0 });
    useStore.setState({ state: { ...base, devices: [
      dev('aa', 'Mieszkaniec (Telefon B)', 'sim'), dev('bb', 'Placówka: Szpital Praski', 'sim'), dev('cc', 'Telefon 8D69', 'phone'),
    ] } });
    const { container } = renderAt(<TopologyView />, '/topologia');
    const residents = colX(container, 'MIESZKAŃCY');
    expect(nodeX(container, 'Mieszkaniec')).toBe(residents);
    expect(nodeX(container, 'Telefon 8D69')).toBe(residents);
    expect(nodeX(container, 'Szpital Praski')).toBe(colX(container, 'PLACÓWKI'));
  });

  it('roleOf: rodzaj „sim” nie przesądza o roli; bez rozpoznanej roli to mieszkaniec', () => {
    expect(roleOf('x', 'Mieszkaniec (Telefon B)', 'sim')).toBe('resident');
    expect(roleOf('x', 'Placówka: Szpital Praski', 'sim')).toBe('facility');
    expect(roleOf('x', 'Telefon 8D69', 'phone')).toBe('resident');
    expect(roleOf('x', 'Kierowca K3 (brama)', 'phone')).toBe('gate');
    expect(roleOf('x', 'Kierowca K4', 'phone')).toBe('driver');
    expect(roleOf('x', 'Nieznane urządzenie', 'phone')).toBe('unknown');
    expect(roleOf('bb5', 'Serwer sztabu', 'server')).toBe('server');
  });
});

describe('topologia: „Wyczyść”', () => {
  it('czyści oś czasu, liczniki i przeskoki w magazynie', async () => {
    useStore.setState({ hops: mockHops.slice(0, 3) });
    renderAt(<TopologyView />, '/topologia');
    expect(timelineRows().length).toBe(3);
    fireEvent.click(screen.getByRole('button', { name: 'Wyczyść' }));
    await waitFor(() => expect(timelineRows().length).toBe(0));
    expect(useStore.getState().hops).toEqual([]);
    expect(screen.getByText('Zdarzenia').parentElement).toHaveTextContent(/Zdarzenia\s*0/);
  });
});

describe('topologia: tryb demo (?demo=1)', () => {
  it('uruchamia się bez serwera i bez błędów', () => {
    const err = vi.spyOn(console, 'error').mockImplementation(() => undefined);
    useStore.setState({ state: null });
    renderAt(<TopologyView />, '/topologia?demo=1');
    expect(screen.getByText('Ostatnie przeskoki')).toBeInTheDocument();
    expect(err).not.toHaveBeenCalled();
  });
});
