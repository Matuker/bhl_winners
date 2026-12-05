import { useMemo } from 'react';
import { MapPin } from 'lucide-react';
import type { Id, State } from '../../api/types';
import { AgeTag, Badge, Countdown, Icon, NEED_STATE_LABEL, Panel, UrgencyTag } from '../../ui';
import { Empty } from './controls';
import { productLabel, siteName, sortNeeds, unitLabel, useFlip } from './lib';

export function NeedsPanel({ state, selectedSite, onSelect }: { state: State | null; selectedSite: Id | null; onSelect: (id: Id) => void }) {
  const needs = useMemo(() => (state ? sortNeeds([...state.needs]) : []), [state]);
  const listRef = useFlip<HTMLUListElement>();
  const open = needs.filter((n) => n.state === 'open').length;
  return (
    <Panel
      title="Potrzeby"
      actions={state && <span className="text-xs text-muted">{open} otwartych · {needs.length} razem</span>}
      className="h-full"
      bodyClassName="overflow-x-hidden overflow-y-auto"
    >
      {!state ? <Empty>Czekam na pierwszy stan z serwera.</Empty>
        : needs.length === 0 ? <Empty>Brak zgłoszonych potrzeb.</Empty>
        : (
          <ul ref={listRef} className="relative">
            {needs.map((n) => {
              const selected = n.site_id === selectedSite;
              const done = n.state === 'delivered';
              return (
                <li key={n.id} data-flip={n.id} className="border-b border-line">
                  <button
                    type="button"
                    onClick={() => onSelect(n.site_id)}
                    aria-pressed={selected}
                    title="Wskaż punkt na mapie"
                    className={`flex w-full items-center gap-3 border-l-2 px-3 py-2.5 text-left transition-colors duration-150 hover:bg-surface-2 ${
                      selected ? 'border-accent bg-surface-2' : 'border-transparent'} ${done ? 'opacity-60' : ''}`}
                  >
                    <span className="flex min-w-0 flex-1 flex-col gap-1">
                      <span className="flex items-center justify-between gap-2">
                        <span className="truncate text-sm font-semibold">{siteName(state, n.site_id)}</span>
                        <Badge tone={n.state === 'open' ? 'warn' : n.state === 'delivered' ? 'ok' : 'neutral'}>{NEED_STATE_LABEL[n.state]}</Badge>
                      </span>
                      <span className="truncate text-[13px]">
                        {productLabel(state, n.product)} · <span className="font-medium">{n.qty} × {unitLabel(state, n.product)}</span>
                        {n.life_threat && <span className="text-critical"> · zagrożenie życia</span>}
                      </span>
                      {n.note && <span className="truncate text-xs text-muted">{n.note}</span>}
                      <span className="flex items-center justify-between gap-2">
                        <span className="flex items-center gap-3">
                          <UrgencyTag urgency={n.urgency} />
                          {!done && <Countdown targetMs={n.depletes_at_ms} prefix="zostało" overdueText="zapas wyczerpany" className="text-xs" />}
                        </span>
                        <AgeTag info={n.info} />
                      </span>
                    </span>
                    <Icon icon={MapPin} size={16} className={selected ? 'text-accent' : 'text-muted'} />
                  </button>
                </li>
              );
            })}
          </ul>
        )}
    </Panel>
  );
}
