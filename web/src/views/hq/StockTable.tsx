import { useMemo } from 'react';
import type { Forecast, Id, Product, State, StockRow } from '../../api/types';
import { fmtDuration } from '../../ui';
import { useNow } from '../../store';
import { Empty } from './controls';
import { PRODUCT_ORDER } from './stockUtil';

export function alertTone(f?: Forecast): 'accent' | 'warn' | 'critical' {
  return f?.alert === 'critical' ? 'critical' : f?.alert === 'warn' ? 'warn' : 'accent';
}

/** Magazyny: wiersze = produkty, kolumny = magazyny; w komórce dostępne (duże) oraz zarezerwowane i stan (małe). */
export function StockTable({ state, canCmd, onEdit }: {
  state: State | null; canCmd: boolean; onEdit: (site: Id, product: Product) => void;
}) {
  const now = useNow();
  const warehouses = useMemo(() => state?.sites.filter((s) => s.kind === 'warehouse') ?? [], [state]);
  const { rows, stock, fc } = useMemo(() => {
    const stock = new Map<string, StockRow>((state?.stock ?? []).map((r) => [`${r.site_id}:${r.product}`, r]));
    const fc = new Map<string, Forecast>((state?.forecasts ?? []).filter((f) => f.subject === 'warehouse').map((f) => [`${f.site_id}:${f.product}`, f]));
    const rows = [...(state?.products ?? [])].sort((a, b) => PRODUCT_ORDER.indexOf(a.product) - PRODUCT_ORDER.indexOf(b.product));
    return { rows, stock, fc };
  }, [state]);

  if (!state) return <Empty>Czekam na pierwszy stan z serwera.</Empty>;
  if (warehouses.length === 0) return <Empty>Scenariusz nie ma magazynów.</Empty>;

  return (
    <div className="h-full overflow-auto">
      <table className="w-full table-fixed border-collapse text-left">
        <thead className="sticky top-0 z-10 bg-surface">
          <tr className="border-b border-line text-xs text-muted">
            <th className="w-24 px-3 py-2 font-medium">Produkt</th>
            {warehouses.map((w) => <th key={w.id} className="px-2 py-2 font-medium">{w.name}</th>)}
          </tr>
        </thead>
        <tbody>
          {rows.map((p) => (
            <tr key={p.product} className="border-b border-line align-middle">
              <th scope="row" className="px-3 py-2 text-sm font-semibold">{p.label}</th>
              {warehouses.map((w) => {
                const r = stock.get(`${w.id}:${p.product}`);
                const f = fc.get(`${w.id}:${p.product}`);
                if (!r) return <td key={w.id} className="px-2 py-2 text-xs text-muted">brak wpisu</td>;
                const tone = alertTone(f);
                return (
                  <td key={w.id} className="p-1">
                    <button
                      type="button"
                      disabled={!canCmd}
                      onClick={() => onEdit(w.id, p.product)}
                      title={canCmd ? 'Korekta stanu' : 'Brak połączenia z serwerem'}
                      className={`flex w-full flex-col rounded-md border px-2 py-1 text-left transition-colors duration-150 hover:bg-surface-2 disabled:cursor-not-allowed ${
                        f?.alert === 'critical' ? 'border-critical/60' : f?.alert === 'warn' ? 'border-warn/60' : 'border-transparent'}`}
                    >
                      <span className={`text-2xl leading-7 font-semibold ${r.available === 0 ? 'text-critical' : ''}`}>{r.available}</span>
                      <span className="text-[11px] whitespace-nowrap text-muted">zarez. {r.reserved} · stan {r.qty}</span>
                      {f?.alert !== undefined && f.alert !== 'none' && f.depletes_at_ms != null && (
                        <span className={`text-[11px] whitespace-nowrap ${tone === 'critical' ? 'text-critical' : 'text-warn'}`}>
                          {f.depletes_at_ms <= now ? 'wyczerpane' : `starczy na ${fmtDuration(f.depletes_at_ms - now)}`}
                        </span>
                      )}
                    </button>
                  </td>
                );
              })}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}
