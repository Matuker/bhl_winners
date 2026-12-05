import { useMemo, useState } from 'react';
import { Truck } from 'lucide-react';
import type { Forecast, Id, Product, State, StockRow } from '../../api/types';
import { AgeTag, Button, fmtDuration, Sparkline } from '../../ui';
import { useNow } from '../../store';
import { Empty } from './controls';
import { PRODUCT_ORDER } from './stockUtil';

type Sort = 'product' | 'depletion';

export function alertTone(f?: Forecast): 'accent' | 'warn' | 'critical' {
  return f?.alert === 'critical' ? 'critical' : f?.alert === 'warn' ? 'warn' : 'accent';
}

export function StockTable({ state, canCmd, onEdit, onTransport }: {
  state: State | null; canCmd: boolean; onEdit: (site: Id, product: Product) => void; onTransport: (p?: { product: Product }) => void;
}) {
  const now = useNow();
  const [sort, setSort] = useState<Sort>('product');
  const warehouses = useMemo(() => state?.sites.filter((s) => s.kind === 'warehouse') ?? [], [state]);
  const rows = useMemo(() => {
    if (!state) return [];
    const stock = new Map<string, StockRow>(state.stock.map((r) => [`${r.site_id}:${r.product}`, r]));
    const fc = new Map<string, Forecast>(state.forecasts.filter((f) => f.subject === 'warehouse').map((f) => [`${f.site_id}:${f.product}`, f]));
    const list = state.products.map((p) => {
      const forecasts = warehouses.map((w) => fc.get(`${w.id}:${p.product}`));
      const soonest = Math.min(...forecasts.map((f) => f?.depletes_at_ms ?? Infinity));
      return { p, soonest, stock, fc };
    });
    list.sort(sort === 'depletion'
      ? (a, b) => a.soonest - b.soonest
      : (a, b) => PRODUCT_ORDER.indexOf(a.p.product) - PRODUCT_ORDER.indexOf(b.p.product));
    return list;
  }, [state, warehouses, sort]);

  if (!state) return <Empty>Czekam na pierwszy stan z serwera.</Empty>;
  if (warehouses.length === 0) return <Empty>Scenariusz nie ma magazynów.</Empty>;

  return (
    <div className="flex h-full min-h-0 flex-col">
      <div className="flex h-11 shrink-0 items-center justify-between gap-3 border-b border-line px-3">
        <div className="flex items-center gap-2 text-[13px] text-muted">
          Sortowanie:
          {(['product', 'depletion'] as const).map((s) => (
            <Button key={s} size="sm" aria-pressed={sort === s} onClick={() => setSort(s)}
              className={sort === s ? 'border-accent text-accent' : ''}>
              {s === 'product' ? 'po produkcie' : 'po czasie do wyczerpania'}
            </Button>
          ))}
        </div>
        <Button size="sm" variant="primary" icon={Truck} disabled={!canCmd} onClick={() => onTransport()} title={canCmd ? undefined : 'Brak połączenia z serwerem'}>
          Zleć przewóz
        </Button>
      </div>
      <div className="min-h-0 flex-1 overflow-auto">
        <table className="w-full border-collapse text-left">
          <thead className="sticky top-0 z-10 bg-surface">
            <tr className="border-b border-line text-xs text-muted">
              <th className="w-32 px-3 py-2 font-medium">Produkt</th>
              {warehouses.map((w) => <th key={w.id} className="px-3 py-2 font-medium">{w.name}</th>)}
            </tr>
          </thead>
          <tbody>
            {rows.map(({ p, stock, fc }) => (
              <tr key={p.product} className="border-b border-line align-top">
                <th className="px-3 py-3 text-sm font-semibold">
                  {p.label}
                  <div className="text-xs font-normal text-muted">{p.unit_label}</div>
                </th>
                {warehouses.map((w) => {
                  const r = stock.get(`${w.id}:${p.product}`);
                  const f = fc.get(`${w.id}:${p.product}`);
                  if (!r) return <td key={w.id} className="px-3 py-3 text-muted">brak wpisu</td>;
                  const tone = alertTone(f);
                  return (
                    <td key={w.id} className="p-1.5">
                      <button
                        type="button"
                        disabled={!canCmd}
                        onClick={() => onEdit(w.id, p.product)}
                        title={canCmd ? 'Korekta stanu' : 'Brak połączenia z serwerem'}
                        className={`flex w-full flex-col gap-1 rounded-md border px-2.5 py-2 text-left transition-colors duration-150 hover:bg-surface-2 disabled:cursor-not-allowed ${
                          f?.alert === 'critical' ? 'border-critical/60' : f?.alert === 'warn' ? 'border-warn/60' : 'border-line'}`}
                      >
                        <span className="flex items-baseline justify-between gap-2">
                          <span className="flex items-baseline gap-1.5">
                            <span className={`text-[28px] leading-8 font-semibold ${r.available === 0 ? 'text-critical' : ''}`}>{r.available}</span>
                            <span className="text-xs text-muted">dostępne</span>
                          </span>
                          <Sparkline series={f?.series ?? []} width={84} height={26} tone={tone} label={`Prognoza: ${p.label}, ${w.name}`} />
                        </span>
                        <span className="text-xs text-muted">zarezerwowane {r.reserved} · stan {r.qty}</span>
                        <span className="flex items-center justify-between gap-2">
                          <AgeTag info={r.info} />
                          {f?.depletes_at_ms != null && (
                            <span className={`text-xs ${tone === 'critical' ? 'text-critical' : tone === 'warn' ? 'text-warn' : 'text-muted'}`}>
                              wyczerpie się za {fmtDuration(f.depletes_at_ms - now)}
                            </span>
                          )}
                        </span>
                      </button>
                    </td>
                  );
                })}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  );
}
