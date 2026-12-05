import { useNow } from '../store';
import { fmtCountdown } from './format';

/** Odliczanie do chwili `targetMs` (czas serwera), odświeżane co sekundę. */
export function Countdown({ targetMs, prefix, overdueText = 'po terminie', warnBelowMs = 10 * 60000, className = '' }: {
  targetMs: number; prefix?: string; overdueText?: string; warnBelowMs?: number; className?: string;
}) {
  const now = useNow();
  const left = targetMs - now;
  const overdue = left <= 0;
  const color = overdue ? 'text-critical' : left < warnBelowMs ? 'text-warn' : 'text-text';
  return (
    <span className={`num font-medium whitespace-nowrap ${color} ${className}`}>
      {overdue ? overdueText : `${prefix ? prefix + ' ' : ''}${fmtCountdown(left)}`}
    </span>
  );
}

/** Pasek odliczania do wygaśnięcia (np. oferta): od `startMs` do `endMs`. */
export function CountdownBar({ startMs, endMs }: { startMs: number; endMs: number }) {
  const now = useNow();
  const total = Math.max(1, endMs - startMs);
  const left = Math.max(0, endMs - now);
  const pct = Math.min(100, (left / total) * 100);
  const color = left <= 0 ? 'bg-muted' : left < 60000 ? 'bg-critical' : 'bg-accent';
  return (
    <div className="flex items-center gap-2">
      <div className="h-1.5 flex-1 overflow-hidden rounded-sm bg-line">
        <div className={`h-full ${color}`} style={{ width: `${pct}%`, transition: 'width 1s linear' }} />
      </div>
      <Countdown targetMs={endMs} overdueText="wygasła" warnBelowMs={60000} className="text-xs" />
    </div>
  );
}
