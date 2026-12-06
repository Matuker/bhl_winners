import { useEffect, useMemo, useState } from 'react';
import { Inbox, Map as MapIcon, Truck } from 'lucide-react';
import { MapView, type MapRoute } from '../../map/MapView';
import { Button, Panel } from '../../ui';
import { useActor, useAppState, useCanCommand } from '../../store';
import type { Actor } from '../../store';
import { useStore } from '../../store/store';
import { Fleet } from './Fleet';
import { OfferCard, sortOffers } from './OfferCard';
import { useOfferViews } from './offers';

function carrierOf(actor: Actor | null): number | null {
  const m = actor && /^carrier:(\d+)$/.exec(actor);
  return m ? Number(m[1]) : null;
}

export function DispatcherView() {
  const state = useAppState();
  const [actor, setActor] = useActor();
  const canCommand = useCanCommand();
  const [changing, setChanging] = useState(false);
  // Jedna firma w scenariuszu: wybór jest zbędny, stanowisko ustawiamy samo (bez zapisu w localStorage).
  const only = state?.carriers.length === 1 ? state.carriers[0].id : null;
  const carrierId = only ?? carrierOf(actor);
  useEffect(() => {
    if (only != null && actor !== `carrier:${only}`) useStore.setState({ actor: `carrier:${only}` });
  }, [only, actor]);
  const carrier = state?.carriers.find((c) => c.id === carrierId);

  const myOffers = useMemo(
    () => (state && carrierId != null ? state.offers.filter((o) => o.carrier_id === carrierId) : []),
    [state, carrierId],
  );
  const { views, markAnswered } = useOfferViews(myOffers);

  if (!state) return <div className="p-6 text-muted">Oczekiwanie na dane z serwera…</div>;

  if (!carrier || (changing && only == null)) {
    return (
      <div className="mx-auto max-w-xl p-6">
        <Panel title="Stanowisko demo" icon={Truck} bodyClassName="p-4">
          <p className="mb-3 text-sm text-muted">
            Wybierz firmę transportową dla tego stanowiska. To uproszczenie demo — docelowo rola wynika z nadania przez sztab.
          </p>
          <div className="flex flex-col gap-2">
            {state.carriers.map((c) => (
              <Button key={c.id} variant={c.id === carrierId ? 'primary' : 'secondary'} className="justify-start"
                onClick={() => { setActor(`carrier:${c.id}`); setChanging(false); }}>
                {c.name}
              </Button>
            ))}
          </div>
          {carrier && (
            <Button size="sm" className="mt-3" onClick={() => setChanging(false)}>Anuluj</Button>
          )}
        </Panel>
      </div>
    );
  }

  const vehicles = state.vehicles.filter((v) => v.carrier_id === carrier.id);
  const routes: MapRoute[] = vehicles
    .filter((v) => v.route && v.route.length > 1)
    .map((v) => ({ id: `v${v.id}`, line: v.route!, kind: 'current' as const }));
  const sorted = sortOffers(views, state);
  const pendingCount = sorted.filter((v) => v.shown === 'pending').length;

  return (
    <div className="flex h-full flex-col gap-3 p-3">
      <div className="flex items-baseline gap-3">
        <h1 className="text-xl font-semibold">{carrier.name}</h1>
        <span className="text-[13px] text-muted">Stanowisko demo</span>
        {only == null && (
          <button type="button" className="text-[13px] text-muted underline hover:text-text" onClick={() => setChanging(true)}>
            zmień firmę
          </button>
        )}
      </div>
      <div className="grid min-h-0 flex-1 grid-cols-[minmax(0,1.25fr)_minmax(0,1fr)] gap-3">
        <Panel title={`Oferty (${pendingCount})`} icon={Inbox} bodyClassName="overflow-y-auto p-3">
          {sorted.length === 0 ? (
            <p className="py-10 text-center text-[15px] text-muted">Brak ofert — flota w gotowości</p>
          ) : (
            <div className="flex flex-col gap-2">
              {sorted.map((v) => (
                <OfferCard key={v.offer.id} view={v} state={state} canCommand={canCommand}
                  onAnswered={(acc) => markAnswered(v.offer.id, acc)} />
              ))}
            </div>
          )}
        </Panel>
        <div className="grid min-h-0 grid-rows-[auto_minmax(0,1fr)] gap-3">
          <Panel title={`Flota (${vehicles.length})`} icon={Truck} bodyClassName="max-h-[46vh] overflow-y-auto">
            <Fleet vehicles={vehicles} state={state} canCommand={canCommand} />
          </Panel>
          <Panel title="Mapa" icon={MapIcon} bodyClassName="relative">
            <MapView className="absolute inset-0" vehicles={vehicles} routes={routes}
              obstructions={state.obstructions} bbox={state.scenario.bbox} />
          </Panel>
        </div>
      </div>
    </div>
  );
}
