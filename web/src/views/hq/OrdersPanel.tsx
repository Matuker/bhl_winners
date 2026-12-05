import { useMemo } from 'react';
import type { Order, State } from '../../api/types';
import { cancelOrder, duplicateOrder } from '../../api/commands';
import { Badge, Button, Countdown, fmtDuration, ORDER_KIND_LABEL, Panel, StateSteps, URGENCY_RANK, UrgencyTag } from '../../ui';
import { useNow } from '../../store';
import { Empty } from './controls';
import { carrierName, hhmm, productLabel, siteName, unitLabel, vehicleName } from './lib';
import { run } from './notice';

function Detail({ o, state }: { o: Order; state: State }) {
  const now = useNow();
  if (o.state === 'awaiting_driver' && o.waiting_since_ms != null)
    return <span className="text-warn">Oczekuje na potwierdzenie kierowcy {fmtDuration(now - o.waiting_since_ms)}</span>;
  if (o.state === 'offered') {
    const offer = state.offers.find((x) => x.id === o.offer_id);
    return (
      <span>
        Oferta u {carrierName(state, o.carrier_id)}
        {offer && <> · wygasa za <Countdown targetMs={offer.expires_at_ms} overdueText="wygasła" warnBelowMs={60000} className="text-xs" /></>}
      </span>
    );
  }
  if (o.state === 'unassigned') return <span className="text-warn">Nieprzydzielone</span>;
  return <span>{vehicleName(state, o.vehicle_id)} · {carrierName(state, o.carrier_id)}{o.eta_ms != null && <> · dostawa {hhmm(o.eta_ms)}</>}</span>;
}

export function OrdersPanel({ state, canCmd }: { state: State | null; canCmd: boolean }) {
  const orders = useMemo(
    () => (state ? state.orders.filter((o) => o.state !== 'closed' && o.state !== 'cancelled')
      .sort((a, b) => URGENCY_RANK[a.urgency] - URGENCY_RANK[b.urgency] || a.deadline_ms - b.deadline_ms) : []),
    [state],
  );
  const off = canCmd ? undefined : 'Brak połączenia z serwerem';
  return (
    <Panel title="Zlecenia w toku" className="h-full" bodyClassName="overflow-auto"
      actions={state && <span className="text-xs text-muted">{orders.length}</span>}>
      {!state ? <Empty>Czekam na pierwszy stan z serwera.</Empty>
        : orders.length === 0 ? <Empty>Brak zleceń w toku.</Empty>
        : (
          <ul>
            {orders.map((o) => (
              <li key={o.id} className="flex items-start gap-3 border-b border-line px-3 py-2">
                <div className="flex min-w-0 flex-1 flex-col gap-1.5">
                  <div className="flex items-center gap-2 text-sm">
                    <span className="font-semibold">Z-{o.id}</span>
                    <span className="truncate">{productLabel(state, o.product)} {o.qty} × {unitLabel(state, o.product)} → {siteName(state, o.to_site)}</span>
                  </div>
                  <StateSteps state={o.state} />
                  <div className="flex flex-wrap items-center gap-3 text-xs text-muted">
                    <Detail o={o} state={state} />
                    <UrgencyTag urgency={o.urgency} />
                    {o.kind === 'transfer' && <Badge>{ORDER_KIND_LABEL.transfer}</Badge>}
                    {o.duplicate_pending && <Badge tone="accent">Dublet czeka</Badge>}
                  </div>
                </div>
                <div className="flex shrink-0 flex-col items-stretch gap-1.5">
                  {o.can_duplicate && (
                    <Button size="sm" variant="primary" disabled={!canCmd || o.duplicate_pending} title={off}
                      onClick={() => void run(duplicateOrder(o.id), `Zdublowano Z-${o.id}`)}>Zdubluj</Button>
                  )}
                  <Button size="sm" variant="danger" disabled={!canCmd} title={off}
                    onClick={() => void run(cancelOrder(o.id), `Anulowano Z-${o.id}`)}>Anuluj</Button>
                </div>
              </li>
            ))}
          </ul>
        )}
    </Panel>
  );
}
