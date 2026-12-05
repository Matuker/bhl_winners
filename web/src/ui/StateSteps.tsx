import { Check } from 'lucide-react';
import type { OrderState } from '../api/types';
import { Icon } from './Icon';
import { ORDER_STATE_LABEL, ORDER_STEPS, ORDER_STEPS_DONE } from './labels';

/** Oś stanów zlecenia: oferta → spedytor → kierowca → odebrano → dostarczono → potwierdzono. */
export function StateSteps({ state }: { state: OrderState }) {
  const done = ORDER_STEPS_DONE[state];
  const cancelled = state === 'cancelled';
  return (
    <div className="flex w-full items-start" role="img" aria-label={ORDER_STATE_LABEL[state]}>
      {ORDER_STEPS.map((label, i) => {
        const isDone = !cancelled && i < done;
        const isCurrent = !cancelled && i === done;
        return (
          <div key={label} className={`flex items-start ${i > 0 ? 'flex-1' : ''}`}>
            {i > 0 && <span className={`mt-2 h-px min-w-1 flex-1 ${isDone || isCurrent ? 'bg-accent' : 'bg-line'}`} />}
            <div className="flex w-[56px] flex-col items-center gap-1">
              <span
                className={`flex size-4 items-center justify-center rounded-full border ${
                  isDone ? 'border-accent bg-accent text-primary-text'
                    : isCurrent ? 'border-accent text-accent'
                    : 'border-line text-muted'}`}
              >
                {isDone ? <Icon icon={Check} size={10} /> : isCurrent ? <span className="size-1.5 rounded-full bg-accent" /> : null}
              </span>
              <span className={`text-[11px] leading-none ${isCurrent ? 'text-text' : isDone ? 'text-muted' : 'text-muted/60'}`}>{label}</span>
            </div>
          </div>
        );
      })}
      {cancelled && <span className="ml-3 text-xs text-critical">Anulowane</span>}
    </div>
  );
}
