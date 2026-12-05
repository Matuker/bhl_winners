import { useMemo } from 'react';
import { ArrowRightLeft } from 'lucide-react';
import type { Forecast, Id, Product, State } from '../../api/types';
import { Badge, Button, Countdown, Panel, Sparkline } from '../../ui';
import { Empty } from './controls';
import { orderTransfer, productLabel, siteName } from './lib';
import { alertTone } from './StockTable';

export function StockBar({ state, canCmd, onEdit }: { state: State | null; canCmd: boolean; onEdit: (site: Id, product: Product) => void }) {
  const warehouses = useMemo(() => state?.sites.filter((s) => s.kind === 'warehouse') ?? [], [state]);
  const alerts = useMemo(
    () => state?.forecasts.filter((f) => f.subject === 'warehouse' && f.alert !== 'none')
      .sort((a, b) => (a.alert === b.alert ? (a.depletes_at_ms ?? Infinity) - (b.depletes_at_ms ?? Infinity) : a.alert === 'critical' ? -1 : 1)) ?? [],
    [state],
  );
  const facilities = useMemo(
    () => state?.forecasts.filter((f) => f.subject === 'facility' && f.depletes_at_ms != null)
      .sort((a, b) => (a.depletes_at_ms ?? 0) - (b.depletes_at_ms ?? 0)).slice(0, 4) ?? [],
    [state],
  );
  const off = canCmd ? undefined : 'Brak połączenia z serwerem';
  return (
    <Panel title="Magazyny i prognoza" className="h-[clamp(160px,24vh,236px)] shrink-0" bodyClassName="flex min-h-0 divide-x divide-line">
      {!state ? <Empty>Czekam na pierwszy stan z serwera.</Empty> : (
        <>
          <div className="flex min-w-0 flex-1 divide-x divide-line overflow-x-auto">
            {warehouses.length === 0 && <Empty>Scenariusz nie ma magazynów.</Empty>}
            {warehouses.map((w) => {
              const rows = state.stock.filter((r) => r.site_id === w.id);
              return (
                <div key={w.id} className="flex min-w-[330px] flex-1 flex-col overflow-auto">
                  <div className="sticky top-0 flex items-center justify-between bg-surface px-3 py-1 text-xs font-semibold">
                    {w.name}
                    <span className="font-normal text-muted">dostępne · zarez. · stan</span>
                  </div>
                  {rows.length === 0 && <Empty>Brak wpisów stanu.</Empty>}
                  {rows.map((r) => {
                    const f = state.forecasts.find((x) => x.subject === 'warehouse' && x.site_id === w.id && x.product === r.product);
                    return (
                      <button key={r.product} type="button" disabled={!canCmd} onClick={() => onEdit(w.id, r.product)}
                        title={canCmd ? 'Korekta stanu' : off}
                        className="flex h-[26px] shrink-0 items-center gap-2 px-3 text-left text-[13px] transition-colors duration-150 hover:bg-surface-2 disabled:cursor-not-allowed">
                        <span className="w-[68px] truncate">{productLabel(state, r.product)}</span>
                        <Sparkline series={f?.series ?? []} width={72} height={18} tone={alertTone(f)} label={`Prognoza: ${productLabel(state, r.product)}`} />
                        <span className="ml-auto flex items-baseline gap-2">
                          <span className={`w-9 text-right text-[15px] font-semibold ${r.available === 0 ? 'text-critical' : ''}`}>{r.available}</span>
                          <span className="w-8 text-right text-muted">{r.reserved}</span>
                          <span className="w-8 text-right text-muted">{r.qty}</span>
                        </span>
                      </button>
                    );
                  })}
                </div>
              );
            })}
          </div>
          <div className="flex w-[480px] shrink-0 flex-col overflow-auto">
            <div className="px-3 py-1 text-xs font-semibold">Alerty prognozy</div>
            {alerts.length === 0 && <div className="px-3 py-1 text-[13px] text-muted">Brak alertów.</div>}
            {alerts.map((f) => <AlertRow key={`${f.site_id}${f.product}`} f={f} state={state} canCmd={canCmd} />)}
            <div className="mt-1 border-t border-line px-3 py-1 text-xs font-semibold">Placówki: najbliższe terminy</div>
            {facilities.length === 0 && <div className="px-3 py-1 text-[13px] text-muted">Brak prognoz placówek.</div>}
            {facilities.map((f) => (
              <div key={`${f.site_id}${f.product}`} className="flex items-center justify-between gap-2 px-3 py-1 text-[13px]">
                <span className="truncate">{siteName(state, f.site_id)} · {productLabel(state, f.product)}</span>
                <Countdown targetMs={f.depletes_at_ms ?? 0} prefix="za" overdueText="wyczerpane" className="text-xs" />
              </div>
            ))}
          </div>
        </>
      )}
    </Panel>
  );
}

function AlertRow({ f, state, canCmd }: { f: Forecast; state: State; canCmd: boolean }) {
  return (
    <div className="flex items-center gap-2 px-3 py-1 text-[13px]">
      <Badge tone={f.alert === 'critical' ? 'critical' : 'warn'}>{f.alert === 'critical' ? 'Krytyczny' : 'Ostrzeżenie'}</Badge>
      <span className="min-w-0 flex-1">{f.hint ?? `${siteName(state, f.site_id)}: ${productLabel(state, f.product)}`}</span>
      <Button size="sm" icon={ArrowRightLeft} disabled={!canCmd} title={canCmd ? undefined : 'Brak połączenia z serwerem'}
        onClick={() => void orderTransfer(f, state)}>
        Zleć przesunięcie
      </Button>
    </div>
  );
}
