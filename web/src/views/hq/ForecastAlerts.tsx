import { useMemo, useState } from 'react';
import { ArrowRightLeft, TriangleAlert } from 'lucide-react';
import type { State } from '../../api/types';
import { Button, Icon } from '../../ui';
import { orderTransfer, productLabel, siteName } from './lib';

const LIMIT = 3;

/** Alerty prognozy magazynów: kompaktowo nad listą potrzeb, nic nie widać, gdy alertów nie ma. */
export function ForecastAlerts({ state, canCmd }: { state: State; canCmd: boolean }) {
  const alerts = useMemo(
    () => state.forecasts.filter((f) => f.subject === 'warehouse' && f.alert !== 'none')
      .sort((a, b) => (a.alert === b.alert ? (a.depletes_at_ms ?? Infinity) - (b.depletes_at_ms ?? Infinity) : a.alert === 'critical' ? -1 : 1)),
    [state],
  );
  const [all, setAll] = useState(false);
  if (alerts.length === 0) return null;
  const shown = all ? alerts : alerts.slice(0, LIMIT);
  return (
    <div className="shrink-0 border-b border-line">
      <ul aria-label="Alerty prognozy">
        {shown.map((f) => {
          const crit = f.alert === 'critical';
          return (
            <li key={`${f.site_id}${f.product}`} className="border-b border-line px-3 py-2 last:border-b-0">
              <div className="flex flex-col items-start gap-1.5">
                <span className="text-[13px]">
                  <Icon icon={TriangleAlert} size={14} className={`mr-1.5 inline align-[-2px] ${crit ? 'text-critical' : 'text-warn'}`} />
                  <span className={`font-semibold ${crit ? 'text-critical' : 'text-warn'}`}>{crit ? 'Krytyczny' : 'Ostrzeżenie'}</span>
                  {' · '}<span>{f.hint ?? `${siteName(state, f.site_id)}: ${productLabel(state, f.product)}`}</span>
                </span>
                <Button size="sm" icon={ArrowRightLeft} disabled={!canCmd} title={canCmd ? undefined : 'Brak połączenia z serwerem'}
                  onClick={() => void orderTransfer(f, state)}>
                  Zleć przesunięcie
                </Button>
              </div>
            </li>
          );
        })}
      </ul>
      {alerts.length > LIMIT && (
        <button type="button" onClick={() => setAll((v) => !v)}
          className="w-full border-t border-line px-3 py-1.5 text-left text-xs text-muted hover:bg-surface-2 hover:text-text">
          {all ? 'Pokaż mniej' : `Pokaż wszystkie (${alerts.length})`}
        </button>
      )}
    </div>
  );
}
