import { useMemo, useState } from 'react';
import { CircleCheck, TriangleAlert, X } from 'lucide-react';
import type { Id, Product, State } from '../../api/types';
import { clearObstruction, reportObstruction } from '../../api/commands';
import { MapView, type MapEstimate, type MapRoute } from '../../map/MapView';
import { Button, OBSTRUCTION_KIND_LABEL, Switch } from '../../ui';
import { estimateIfStale, useNow } from '../../store';
import { Empty, Select } from './controls';
import { run } from './notice';
import { StockTable } from './StockTable';

type Tab = 'map' | 'stock';
type Kind = keyof typeof OBSTRUCTION_KIND_LABEL;

export function MapPanel({ state, canCmd, selectedSite, onSelect, onEdit }: {
  state: State | null; canCmd: boolean; selectedSite: Id | null; onSelect: (id: Id) => void;
  onEdit: (site: Id, product: Product) => void;
}) {
  const [tab, setTab] = useState<Tab>('map');
  const [spot, setSpot] = useState<{ lat: number; lon: number } | null>(null);
  /** Kliknięte utrudnienie (odcinek), dla którego pokazujemy odwołanie zgłoszenia. */
  const [pickedEdge, setPickedEdge] = useState<Id | null>(null);
  const [kind, setKind] = useState<Kind>('blocked');
  /** Propozycje tras z planu zaśmiecają mapę, więc są domyślnie ukryte; trasy pojazdów w drodze zostają. */
  const [showProposals, setShowProposals] = useState(false);
  const now = useNow(5000);

  const routes = useMemo<MapRoute[]>(() => {
    if (!state) return [];
    const cur: MapRoute[] = state.vehicles.filter((v) => v.route && v.route.length > 1)
      .map((v) => ({ id: `v${v.id}`, line: v.route ?? [], kind: 'current' as const }));
    const prop: MapRoute[] = (showProposals ? state.plan?.routes ?? [] : []).filter((r) => r.line.length > 1)
      .map((r) => ({ id: `p${r.vehicle_id}`, line: r.line, kind: 'proposal' as const }));
    return [...cur, ...prop];
  }, [state, showProposals]);
  const estimates = useMemo<MapEstimate[]>(() => {
    if (!state) return [];
    const out: MapEstimate[] = [];
    for (const vehicle of state.vehicles) {
      const estimate = estimateIfStale(vehicle, state.plan, now);
      if (estimate) out.push({ vehicle, estimate });
    }
    return out;
  }, [state, now]);
  const obstructions = useMemo(() => (state ? state.obstructions.filter((o) => o.expires_at_ms > now) : []), [state, now]);
  const picked = pickedEdge == null ? null : obstructions.find((o) => o.edge_id === pickedEdge) ?? null;

  const tabCls = (t: Tab) =>
    `flex h-full items-center border-b-2 px-3 text-sm font-medium transition-colors duration-150 ${
      tab === t ? 'border-accent text-text' : 'border-transparent text-muted hover:text-text'}`;

  return (
    <section className="flex h-full min-h-0 flex-col rounded-lg border border-line bg-surface">
      <header className="flex h-10 shrink-0 items-stretch gap-1 border-b border-line px-2" role="tablist">
        <button role="tab" aria-selected={tab === 'map'} className={tabCls('map')} onClick={() => setTab('map')}>Mapa</button>
        <button role="tab" aria-selected={tab === 'stock'} className={tabCls('stock')} onClick={() => setTab('stock')}>Magazyny</button>
        {tab === 'map' && (
          <Switch className="my-auto ml-auto mr-1" checked={showProposals} onCheckedChange={setShowProposals}>Propozycje tras</Switch>
        )}
      </header>
      <div className="relative min-h-0 flex-1">
        {!state ? <Empty>Czekam na pierwszy stan z serwera.</Empty> : tab === 'map' ? (
          <>
            <MapView
              className="absolute inset-0 rounded-none border-0"
              sites={state.sites}
              vehicles={state.vehicles}
              routes={routes}
              obstructions={obstructions}
              estimates={estimates}
              bbox={state.scenario.bbox}
              selectedSiteId={selectedSite}
              onSiteClick={(s) => onSelect(s.id)}
              onMapClick={(lat, lon) => { setPickedEdge(null); setSpot({ lat, lon }); }}
              onObstructionClick={(o) => { setSpot(null); setPickedEdge(o.edge_id); }}
              spot={spot}
            />
            {picked && (
              <div className="absolute bottom-10 left-3 z-10 flex max-w-sm flex-col gap-2 rounded-md border border-line bg-surface p-3 text-[13px]">
                <div className="flex items-center justify-between gap-6">
                  <span className="font-semibold">Utrudnienie: {OBSTRUCTION_KIND_LABEL[picked.kind]}</span>
                  <Button size="sm" icon={X} aria-label="Zamknij" className="border-transparent" onClick={() => setPickedEdge(null)} />
                </div>
                <span className="text-muted">
                  Potwierdzenia: {picked.confirmations} · zaprzeczenia: {picked.denials}. Odwołanie oznacza drogę jako przejezdną; trafia do telefonów i planisty.
                </span>
                <Button icon={CircleCheck} disabled={!canCmd} title={canCmd ? undefined : 'Brak połączenia z serwerem'} className="self-start"
                  onClick={() => void run(clearObstruction(picked), 'Odwołano utrudnienie (droga przejezdna)').then((r) => { if (r.ok) setPickedEdge(null); })}>
                  Odwołaj zgłoszenie
                </Button>
              </div>
            )}
            {!spot && !picked && (
              <span className="pointer-events-none absolute bottom-9 left-2 z-10 rounded bg-surface/80 px-2 py-0.5 text-[11px] whitespace-nowrap text-muted">
                Kliknij mapę, by zgłosić utrudnienie
              </span>
            )}
            {spot && (
              <div className="absolute bottom-10 left-3 z-10 flex flex-col gap-2 rounded-md border border-line bg-surface p-3 text-[13px]">
                <div className="flex items-center justify-between gap-6">
                  <span className="font-semibold">Zgłoś utrudnienie tutaj</span>
                  <Button size="sm" icon={X} aria-label="Zamknij" className="border-transparent" onClick={() => setSpot(null)} />
                </div>
                <span className="text-muted">{spot.lat.toFixed(5)}, {spot.lon.toFixed(5)} · zostanie przyciągnięte do najbliższego odcinka</span>
                <div className="flex items-center gap-2">
                  <Select value={kind} onChange={(e) => setKind(e.target.value as Kind)} aria-label="Rodzaj utrudnienia">
                    {(Object.keys(OBSTRUCTION_KIND_LABEL) as Kind[]).map((k) => <option key={k} value={k}>{OBSTRUCTION_KIND_LABEL[k]}</option>)}
                  </Select>
                  <Button variant="primary" icon={TriangleAlert} disabled={!canCmd} title={canCmd ? undefined : 'Brak połączenia z serwerem'}
                    onClick={() => void run(reportObstruction({ lat: spot.lat, lon: spot.lon, kind, passable: false }), 'Zgłoszono utrudnienie (nieprzejezdne)')
                      .then((r) => { if (r.ok) setSpot(null); })}>
                    Zgłoś utrudnienie tutaj
                  </Button>
                </div>
              </div>
            )}
          </>
        ) : (
          <div className="absolute inset-0"><StockTable state={state} canCmd={canCmd} onEdit={onEdit} /></div>
        )}
      </div>
    </section>
  );
}
