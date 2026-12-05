import { useState } from 'react';
import { CircleAlert, Truck } from 'lucide-react';
import type { State, Vehicle } from '../../api/types';
import { setVehicleAvailability } from '../../api/commands';
import { Badge, Icon, fmtDuration, PRODUCT_LABEL } from '../../ui';
import { useNow } from '../../store';

const STALE_MS = 5 * 60_000;

function Switch({ on, disabled, label, onToggle }: { on: boolean; disabled: boolean; label: string; onToggle: () => void }) {
  return (
    <button
      type="button" role="switch" aria-checked={on} aria-label={label} disabled={disabled} onClick={onToggle}
      className="inline-flex h-7 w-[120px] items-center whitespace-nowrap gap-2 text-[13px] disabled:cursor-not-allowed disabled:opacity-40"
    >
      <span className={`relative h-5 w-9 shrink-0 rounded-full border transition-colors duration-150 ${on ? 'border-ok bg-ok/25' : 'border-line bg-surface-2'}`}>
        <span className={`absolute top-0.5 size-3.5 rounded-full transition-all duration-150 ${on ? 'left-[18px] bg-ok' : 'left-0.5 bg-muted'}`} />
      </span>
      <span className={on ? 'text-text' : 'text-muted'}>{on ? 'W puli' : 'Poza pulą'}</span>
    </button>
  );
}

function VehicleRow({ v, state, canCommand }: { v: Vehicle; state: State; canCommand: boolean }) {
  const now = useNow();
  const [error, setError] = useState<string | null>(null);
  // Tryb wzorcowy nie zmienia stanu: pokazujemy wartość po poleceniu do czasu zmiany ze strony serwera.
  const [local, setLocal] = useState<{ base: boolean; value: boolean } | null>(null);
  const available = local && local.base === v.available ? local.value : v.available;
  const since = v.last_contact_ms != null ? now - v.last_contact_ms : null;
  const stale = since == null || since > STALE_MS;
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
        <Switch on={available} disabled={!canCommand} label={`Dostępność ${v.name} w puli`} onToggle={() => void toggle()} />
      </div>
      <div className="mt-1 ml-7 flex flex-col gap-0.5 text-[13px]">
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
