import { useState } from 'react';
import { CircleAlert, Truck } from 'lucide-react';
import type { State, Vehicle } from '../../api/types';
import { setVehicleAvailability } from '../../api/commands';
import { Badge, Icon, Switch, fmtDuration, PRODUCT_LABEL } from '../../ui';
import { fmtDistance } from '../../map/estimate';
import { useVehicleContact, useVehicleEstimate } from '../../store';

function VehicleRow({ v, state, canCommand }: { v: Vehicle; state: State; canCommand: boolean }) {
  const { since, stale } = useVehicleContact(v.last_contact_ms);
  const estimate = useVehicleEstimate(v, state.plan);
  const [error, setError] = useState<string | null>(null);
  // Tryb wzorcowy nie zmienia stanu: pokazujemy wartość po poleceniu do czasu zmiany ze strony serwera.
  const [local, setLocal] = useState<{ base: boolean; value: boolean } | null>(null);
  const available = local && local.base === v.available ? local.value : v.available;
  const orderLabel = (id: number) => {
    const o = state.orders.find((x) => x.id === id);
    return o ? `Z-${o.id} ${PRODUCT_LABEL[o.product]} ${o.qty} → ${state.sites.find((s) => s.id === o.to_site)?.name ?? o.to_site}` : `Z-${id}`;
  };
  const toggle = async () => {
    setError(null);
    const r = await setVehicleAvailability(v.id, !available);
    if (r.ok) setLocal({ base: v.available, value: !available });
    else setError(r.message);
  };
  return (
    <li className={`px-3 py-2 ${stale ? 'text-muted' : ''}`}>
      <div className="flex items-center gap-3">
        <Icon icon={Truck} size={16} className={stale ? 'text-muted' : 'text-accent'} />
        <div className="flex min-w-0 flex-1 items-baseline gap-2">
          <span className="font-semibold text-text">{v.name}</span>
          <span className="truncate text-sm">{v.driver_name}</span>
          <span className="num text-[13px] text-muted">· ład. {v.capacity}</span>
        </div>
        <span className="num text-right text-[13px]" title="Czas od ostatniego kontaktu">
          {since == null ? 'brak kontaktu' : `kontakt ${fmtDuration(since)} temu`}
          {stale && since != null && ' · może być nieaktualne'}
        </span>
        <Switch checked={available} disabled={!canCommand} aria-label={`Dostępność ${v.name} w puli`} onCheckedChange={() => void toggle()} className="w-[120px]">{available ? 'W puli' : 'Poza pulą'}</Switch>
      </div>
      <div className="mt-1 ml-7 flex flex-col gap-0.5 text-[13px]">
        {estimate && since != null && (
          <span className="num">
            Ostatni kontakt {fmtDuration(since)} temu · szacunkowo {fmtDistance(estimate.distanceM)} dalej na trasie
            {estimate.atEnd && ' (koniec trasy)'}
          </span>
        )}
        {v.queue.length === 0 && v.pending.length === 0 && <span className="text-muted">Kolejka pusta</span>}
        {v.queue.map((id) => <span key={id} className="text-text">Kolejka: {orderLabel(id)}</span>)}
        {v.pending.map((id) => (
          <span key={id} className="flex items-center gap-1.5 text-warn">
            <Badge tone="warn">Propozycja</Badge> {orderLabel(id)}
          </span>
        ))}
      </div>
      {error && (
        <div role="alert" className="mt-1 ml-7 flex items-center gap-1.5 text-[13px] text-critical">
          <Icon icon={CircleAlert} size={14} /> {error}
        </div>
      )}
    </li>
  );
}

export function Fleet({ vehicles, state, canCommand }: { vehicles: Vehicle[]; state: State; canCommand: boolean }) {
  if (vehicles.length === 0) return <p className="p-3 text-sm text-muted">Firma nie ma pojazdów.</p>;
  return <ul className="divide-y divide-line">{vehicles.map((v) => <VehicleRow key={v.id} v={v} state={state} canCommand={canCommand} />)}</ul>;
}
