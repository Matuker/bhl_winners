import { useState, type ReactNode } from 'react';
import { useTheme } from '../../shell/theme';
import { Check, Download, Plus, Trash2 } from 'lucide-react';
import type { Info, OrderState, State, Urgency } from '../../api/types';
import mockState from '../../mocks/state.json';
import { MapView, type MapRoute } from '../../map/MapView';
import { useNow } from '../../store';
import {
  AgeTag, AVAIL_LABEL, Badge, Button, ConnectionBanner, Countdown, CountdownBar, CredibilityBar, Icon,
  NEED_STATE_LABEL, OBSTRUCTION_ICON, OBSTRUCTION_KIND_LABEL, ORDER_STATE_LABEL, Panel, PRODUCT_LABEL, PRODUCTS,
  Field, Modal, Select, Switch, TextInput,
  SITE_ICON, SITE_KIND_LABEL, Sparkline, StateSteps, UrgencyTag, URGENCY_LABEL, AVAIL_COLOR,
} from '../../ui';

const S = mockState as unknown as State;

/** Tokeny kolorów: wartości czytane na żywo z arkusza stylów, więc zgodne z bieżącym motywem. */
const SWATCHES: { name: string; token: string; use: string }[] = [
  { name: 'Tło', token: 'bg', use: 'tło strony' },
  { name: 'Powierzchnia', token: 'surface', use: 'panele, karty' },
  { name: 'Powierzchnia 2', token: 'surface-2', use: 'tło najechania, pola' },
  { name: 'Obramowanie', token: 'line', use: '1 px' },
  { name: 'Tekst', token: 'text', use: 'treść' },
  { name: 'Drugorzędny', token: 'muted', use: 'etykiety' },
  { name: 'Akcent', token: 'accent', use: 'trasa, dane w ruchu, aktywny' },
  { name: 'Krytyczny', token: 'critical', use: 'stan: krytyczny' },
  { name: 'Ostrzeżenie', token: 'warn', use: 'stan: wysoki, stary' },
  { name: 'Pozytywny', token: 'ok', use: 'stan: ok, świeże' },
  { name: 'Główny przycisk', token: 'primary', use: 'z kontrastowym tekstem' },
];

const liveHex = (token: string): string => getComputedStyle(document.documentElement).getPropertyValue(`--color-${token}`).trim().toUpperCase();

function Sec({ title, children, className = '' }: { title: string; children: ReactNode; className?: string }) {
  return (
    <Panel title={title} className={className} bodyClassName="p-3">
      {children}
    </Panel>
  );
}

function Row({ label, children }: { label: string; children: ReactNode }) {
  return (
    <div className="flex min-h-7 items-center gap-3 border-b border-line/60 py-1 last:border-0">
      <div className="w-28 shrink-0 text-xs text-muted">{label}</div>
      <div className="flex flex-wrap items-center gap-2">{children}</div>
    </div>
  );
}

const mkInfo = (now: number, ageMin: number, via: Info['via'] = 'server', via_label?: string): Info => ({
  at_ms: now - ageMin * 60000, author: 'x', author_label: 'Wzornik', via, via_label,
});

const STATES: OrderState[] = ['unassigned', 'offered', 'awaiting_driver', 'confirmed', 'picked_up', 'delivered', 'closed', 'cancelled'];

function FormSamples() {
  const [sw, setSw] = useState(true);
  const [open, setOpen] = useState(false);
  return (
    <div className="flex flex-col gap-3">
      <div className="grid grid-cols-2 gap-3">
        <Field label="Pole: domyślne" hint="Podpowiedź pod polem"><TextInput defaultValue="Wartość" /></Field>
        <Field label="Pole: fokus (kliknij lub Tab)"><TextInput placeholder="Wpisz tekst" /></Field>
        <Field label="Pole: błąd" error="Podaj liczbę większą od zera."><TextInput defaultValue="0" /></Field>
        <Field label="Pole: wyłączone"><TextInput disabled defaultValue="Niedostępne" /></Field>
        <Field label="Lista: domyślna"><Select defaultValue="b"><option value="a">Pierwsza</option><option value="b">Druga</option></Select></Field>
        <Field label="Lista: błąd" error="Wybierz pozycję."><Select defaultValue=""><option value="">Wybierz…</option><option value="a">Pierwsza</option></Select></Field>
        <Field label="Lista: wyłączona"><Select disabled><option>Niedostępna</option></Select></Field>
      </div>
      <Row label="Przełącznik">
        <Switch checked={sw} onCheckedChange={setSw} aria-label="Przełącznik próbny">{sw ? 'W puli' : 'Poza pulą'}</Switch>
        <Switch checked={false} onCheckedChange={() => {}} aria-label="Przełącznik wyłączony" disabled>Wyłączony</Switch>
      </Row>
      <Row label="Okno dialogowe">
        <Button onClick={() => setOpen(true)}>Otwórz okno</Button>
      </Row>
      {open && (
        <Modal title="Okno próbne" onClose={() => setOpen(false)} width={420}
          footer={<><Button onClick={() => setOpen(false)}>Anuluj</Button><Button variant="primary" onClick={() => setOpen(false)}>Zapisz</Button></>}>
          <Field label="Nazwa" hint="Esc i kliknięcie tła zamykają okno."><TextInput defaultValue="Przykład" /></Field>
        </Modal>
      )}
    </div>
  );
}

export function WzornikView() {
  useTheme(); // przerysowanie wartości tokenów po zmianie motywu
  const now = useNow();
  const routes: MapRoute[] = [
    ...S.plan!.routes.map((r) => ({ id: `plan-${r.vehicle_id}`, line: r.line, kind: 'proposal' as const })),
    ...S.vehicles.filter((v) => v.route).map((v) => ({ id: `veh-${v.id}`, line: v.route!, kind: 'current' as const })),
  ];
  const fc = S.forecasts.filter((f) => f.subject === 'warehouse').slice(0, 4);

  return (
    <div className="grid min-h-full grid-cols-[minmax(0,1fr)_minmax(0,1fr)_minmax(0,1.25fr)] gap-3 p-3">
      <div className="flex flex-col gap-3">
        <Sec title="Tokeny: kolory">
          <div className="grid grid-cols-2 gap-x-3 gap-y-1.5">
            {SWATCHES.map((s) => (
              <div key={s.token} className="flex items-center gap-2">
                <span className="size-7 shrink-0 rounded-md border border-line" style={{ background: `var(--color-${s.token})` }} />
                <div className="min-w-0 leading-tight">
                  <div className="text-[13px] font-medium">{s.name} <span className="num font-normal text-muted">{liveHex(s.token)}</span></div>
                  <div className="truncate text-[11px] text-muted">{s.use}</div>
                </div>
              </div>
            ))}
          </div>
        </Sec>

        <Sec title="Tokeny: typografia (Inter, cyfry tabelaryczne)">
          <div className="flex flex-col gap-1">
            <div className="num text-[32px] leading-10 font-semibold">1 h 40 min · 128</div>
            <div className="text-lg font-semibold">Szpital Praski — woda 3 palety</div>
            <div className="text-sm">Treść podstawowa 14 px. Zostało 12 min do wygaśnięcia oferty.</div>
            <div className="text-xs text-muted">Etykieta pomocnicza 12 px, kolor drugorzędny</div>
            <div className="num mt-1 grid grid-cols-[auto_auto] justify-start gap-x-6 text-sm">
              <span>111 111</span><span>11:11:11</span>
              <span>888 888</span><span>88:88:88</span>
            </div>
            <div className="text-xs text-muted">Odstępy: siatka 4/8 px · promień 6–8 px · bez cieni</div>
          </div>
        </Sec>

        <Sec title="Przyciski">
          <Row label="Główny">
            <Button variant="primary" icon={Check}>Zatwierdź</Button>
            <Button variant="primary">Zatwierdź wszystkie</Button>
            <Button variant="primary" size="sm">Akceptuj</Button>
            <Button variant="primary" disabled>Wyłączony</Button>
          </Row>
          <Row label="Drugorzędny">
            <Button icon={Plus}>Zleć przewóz</Button>
            <Button>Odrzuć</Button>
            <Button size="sm">Zdubluj</Button>
            <Button disabled>Wyłączony</Button>
          </Row>
          <Row label="Niebezpieczny">
            <Button variant="danger" icon={Trash2}>Anuluj zlecenie</Button>
            <Button variant="danger" size="sm">Unieważnij klucz</Button>
            <Button variant="danger" disabled>Wyłączony</Button>
          </Row>
          <Row label="Z ikoną">
            <Button icon={Download}>Pobierz</Button>
            <Button size="sm" icon={Check}>Nadaj</Button>
          </Row>
        </Sec>

        <Sec title="Pola formularza i przełącznik">
          <FormSamples />
        </Sec>

        <Sec title="Odznaki">
          <Row label="Tony">
            <Badge>Neutralna</Badge>
            <Badge tone="accent">Zlecona</Badge>
            <Badge tone="ok" icon={Check}>Potwierdzona</Badge>
            <Badge tone="warn">Ograniczony</Badge>
            <Badge tone="critical">Pełny</Badge>
          </Row>
          <Row label="Zmiana planu">
            <Badge tone="accent">Nowe</Badge>
            <Badge>Bez zmian</Badge>
            <Badge tone="warn">Przeniesione</Badge>
          </Row>
          <Row label="Stan potrzeby">
            {Object.values(NEED_STATE_LABEL).map((l) => <Badge key={l}>{l}</Badge>)}
          </Row>
        </Sec>
      </div>

      <div className="flex flex-col gap-3">
        <Sec title="Pilność">
          <div className="grid grid-cols-2 gap-1">
            {(['critical', 'high', 'normal', 'low'] as Urgency[]).map((u) => (
              <div key={u} className="flex items-center justify-between rounded-md border border-line px-2 py-1">
                <UrgencyTag urgency={u} />
                <span className="text-xs text-muted">{URGENCY_LABEL[u]}</span>
              </div>
            ))}
          </div>
        </Sec>

        <Sec title="AgeTag: wiek i źródło">
          <Row label="< 5 min"><AgeTag info={mkInfo(now, 2, 'server')} now={now} /></Row>
          <Row label="5–30 min"><AgeTag info={mkInfo(now, 12, 'nearby', 'mesh')} now={now} /></Row>
          <Row label="30 min – 2 h"><AgeTag info={mkInfo(now, 47, 'nearby', 'mesh')} now={now} /></Row>
          <Row label="> 2 h"><AgeTag info={mkInfo(now, 190, 'nearby', 'mesh')} now={now} /></Row>
        </Sec>

        <Sec title="CredibilityBar">
          <Row label="Niepotwierdzone"><CredibilityBar level="unconfirmed" confirmations={1} /></Row>
          <Row label="Prawdopodobne"><CredibilityBar level="probable" confirmations={2} denials={1} /></Row>
          <Row label="Potwierdzone"><CredibilityBar level="confirmed" confirmations={4} /></Row>
        </Sec>

        <Sec title="Countdown">
          <Row label="> 1 h"><Countdown targetMs={now + 100 * 60000} prefix="zostało" /></Row>
          <Row label="< 10 min"><Countdown targetMs={now + 7 * 60000 + 21000} prefix="zostało" /></Row>
          <Row label="Po terminie"><Countdown targetMs={now - 5000} /></Row>
          <Row label="Pasek oferty">
            <div className="w-72"><CountdownBar startMs={now - 60000} endMs={now + 4 * 60000} /></div>
          </Row>
          <Row label="Pasek, końcówka">
            <div className="w-72"><CountdownBar startMs={now - 4 * 60000} endMs={now + 30000} /></div>
          </Row>
        </Sec>

        <Sec title="Sparkline: prognoza">
          <div className="grid grid-cols-2 gap-2">
            {fc.map((f) => (
              <div key={`${f.site_id}${f.product}`} className="flex items-center justify-between rounded-md border border-line px-2 py-1">
                <div className="leading-tight">
                  <div className="text-xs font-medium">W{f.site_id - 9} · {PRODUCT_LABEL[f.product]}</div>
                  <div className="num text-[11px] text-muted">{f.rate_per_h.toFixed(1).replace('.', ',')}/h</div>
                </div>
                <Sparkline series={f.series} tone={f.alert === 'critical' ? 'critical' : f.alert === 'warn' ? 'warn' : 'accent'} />
              </div>
            ))}
          </div>
        </Sec>

        <Sec title="StateSteps: oś stanów zlecenia">
          <div className="flex flex-col gap-2">
            {STATES.map((s) => (
              <div key={s}>
                <div className="text-xs text-muted">{ORDER_STATE_LABEL[s]}</div>
                <StateSteps state={s} />
              </div>
            ))}
          </div>
        </Sec>
      </div>

      <div className="flex flex-col gap-3">
        <Sec title="ConnectionBanner">
          <div className="flex flex-col gap-2 overflow-hidden rounded-md border border-line">
            <ConnectionBanner preview={{ conn: 'offline', ageMs: 7 * 60000 }} />
            <ConnectionBanner preview={{ conn: 'connecting' }} />
            <ConnectionBanner preview={{ mock: true }} />
          </div>
        </Sec>

        <Sec title="Ikony i etykiety (Lucide, jedna grubość linii)">
          <div className="grid grid-cols-2 gap-x-4 gap-y-1">
            <div>
              {(Object.keys(SITE_ICON) as (keyof typeof SITE_ICON)[]).map((k) => (
                <div key={k} className="flex items-center gap-2 py-0.5 text-[13px]"><Icon icon={SITE_ICON[k]} size={16} />{SITE_KIND_LABEL[k]}</div>
              ))}
              <div className="mt-1.5 flex flex-wrap gap-x-3 gap-y-0.5">
                {(Object.keys(AVAIL_LABEL) as (keyof typeof AVAIL_LABEL)[]).map((a) => (
                  <span key={a} className="flex items-center gap-1 text-xs"><span className="inline-block size-2 rounded-full" style={{ background: AVAIL_COLOR[a] }} />{AVAIL_LABEL[a]}</span>
                ))}
              </div>
            </div>
            <div>
              {(Object.keys(OBSTRUCTION_ICON) as (keyof typeof OBSTRUCTION_ICON)[]).map((k) => (
                <div key={k} className="flex items-center gap-2 py-0.5 text-[13px]"><Icon icon={OBSTRUCTION_ICON[k]} size={16} />{OBSTRUCTION_KIND_LABEL[k]}</div>
              ))}
              <div className="mt-2 text-xs text-muted">Produkty: {PRODUCTS.map((p) => PRODUCT_LABEL[p]).join(', ')}</div>
            </div>
          </div>
        </Sec>

        <Sec title="Panel z wierszem listy (akcja główna na prawej krawędzi)">
          <div className="-m-3 divide-y divide-line">
            {S.needs.filter((n) => n.state === 'open' || n.state === 'ordered').slice(0, 4).map((n) => {
              const site = S.sites.find((s) => s.id === n.site_id)!;
              return (
                <div key={n.id} className="flex items-center gap-3 px-3 py-2">
                  <div className="min-w-0 flex-1">
                    <div className="truncate text-sm font-medium">{site.name}</div>
                    <div className="flex items-center gap-2 text-xs text-muted">
                      <span>{PRODUCT_LABEL[n.product]} · <span className="num">{n.qty}</span></span>
                      <AgeTag info={n.info} now={now} />
                    </div>
                  </div>
                  <div className="flex flex-col items-end gap-0.5">
                    <Countdown targetMs={n.depletes_at_ms - 0} prefix="zostało" warnBelowMs={120 * 60000} className="text-[13px]" />
                    <UrgencyTag urgency={n.urgency} />
                  </div>
                  <Button size="sm" variant={n.state === 'open' ? 'primary' : 'secondary'} disabled={n.state !== 'open'}>
                    {n.state === 'open' ? 'Pokaż' : NEED_STATE_LABEL[n.state]}
                  </Button>
                </div>
              );
            })}
          </div>
        </Sec>

      </div>
      <Panel title="MapView: dane wzorcowe" className="col-span-3 h-[640px]" bodyClassName="relative p-0">
        <MapView
          className="absolute inset-0 !rounded-none !border-0"
          sites={S.sites}
          vehicles={S.vehicles}
          routes={routes}
          obstructions={S.obstructions}
          bbox={S.scenario.bbox}
        />
      </Panel>
    </div>
  );
}
