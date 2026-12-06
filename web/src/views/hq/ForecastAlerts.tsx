import { useMemo } from 'react';
import { ArrowRightLeft } from 'lucide-react';
import type { State } from '../../api/types';
import { Button } from '../../ui';
import { orderTransfer, productLabel, siteName } from './lib';

/** Alerty prognozy magazynów: kompaktowo nad listą potrzeb, nic nie widać, gdy alertów nie ma. */
export function ForecastAlerts({ state, canCmd }: { state: State; canCmd: boolean }) {
  const alerts = useMemo(
    () => state.forecasts.filter((f) => f.subject === 'warehouse' && f.alert !== 'none')
      .sort((a, b) => (a.alert === b.alert ? (a.depletes_at_ms ?? Infinity) - (b.depletes_at_ms ?? Infinity) : a.alert === 'critical' ? -1 : 1)),
    [state],
  );
  if (alerts.length === 0) return null;
  return (
    <ul aria-label="Alerty prognozy" className="max-h-[38%] shrink-0 overflow-y-auto border-b border-line">
      {alerts.map((f) => (
        <li key={`${f.site_id}${f.product}`}
          className={`border-b border-line px-3 py-2 last:border-b-0 ${f.alert === 'critical' ? 'border-l-2 border-l-critical bg-critical/5' : 'border-l-2 border-l-warn bg-warn/5'}`}>
          <div className="flex flex-col items-start gap-1.5">
            <span className="text-[13px]">{f.hint ?? `${siteName(state, f.site_id)}: ${productLabel(state, f.product)}`}</span>
            <Button size="sm" icon={ArrowRightLeft} disabled={!canCmd} title={canCmd ? undefined : 'Brak połączenia z serwerem'}
              onClick={() => void orderTransfer(f, state)}>
              Zleć przesunięcie
            </Button>
          </div>
        </li>
      ))}
    </ul>
  );
}
