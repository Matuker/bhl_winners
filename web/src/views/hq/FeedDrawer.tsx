import { useEffect } from 'react';
import { Info, OctagonAlert, TriangleAlert, X } from 'lucide-react';
import type { FeedItem, State } from '../../api/types';
import { Button, fmtClock, Icon } from '../../ui';
import { Empty } from './controls';

const LEVEL = {
  info: { icon: Info, cls: 'text-muted', label: 'Informacja' },
  warn: { icon: TriangleAlert, cls: 'text-warn', label: 'Ostrzeżenie' },
  alert: { icon: OctagonAlert, cls: 'text-critical', label: 'Alert' },
} as const;

/** Wysuwany kanał zdarzeń: zmiany wywołane przez system, które inaczej „przeskoczyłyby” bez wyjaśnienia. */
export function FeedDrawer({ state, onClose }: { state: State | null; onClose: () => void }) {
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => { if (e.key === 'Escape' && !e.defaultPrevented) onClose(); };
    document.addEventListener('keydown', onKey);
    return () => document.removeEventListener('keydown', onKey);
  }, [onClose]);
  const items: FeedItem[] = state ? [...state.feed].sort((a, b) => b.at_ms - a.at_ms) : [];
  return (
    <aside aria-label="Kanał zdarzeń" className="absolute top-0 right-0 bottom-0 z-30 flex w-[440px] flex-col rounded-lg border border-line bg-surface">
      <header className="flex h-10 shrink-0 items-center justify-between border-b border-line px-3">
        <h2 className="text-[13px] font-semibold tracking-wide text-muted uppercase">Kanał zdarzeń</h2>
        <Button size="sm" icon={X} aria-label="Zamknij" className="border-transparent" onClick={onClose} />
      </header>
      <div className="min-h-0 flex-1 overflow-auto">
        {items.length === 0 ? <Empty>Brak zdarzeń.</Empty> : (
          <ul>
            {items.map((f) => {
              const l = LEVEL[f.level];
              return (
                <li key={f.id} className="flex items-start gap-2 border-b border-line px-3 py-2 text-[13px]">
                  <Icon icon={l.icon} size={16} className={`mt-0.5 shrink-0 ${l.cls}`} />
                  <span className="min-w-0 flex-1"><span className="sr-only">{l.label}: </span>{f.text}</span>
                  <span className="shrink-0 text-xs text-muted">{fmtClock(f.at_ms)}</span>
                </li>
              );
            })}
          </ul>
        )}
      </div>
    </aside>
  );
}
