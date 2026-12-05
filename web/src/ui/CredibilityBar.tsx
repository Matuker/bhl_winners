import type { Obstruction } from '../api/types';
import { CREDIBILITY_LABEL } from './labels';

const FILLED: Record<Obstruction['level'], number> = { unconfirmed: 1, probable: 2, confirmed: 3 };
const COLOR: Record<Obstruction['level'], string> = {
  unconfirmed: 'bg-muted',
  probable: 'bg-warn',
  confirmed: 'bg-ok',
};

/** Trzy segmenty + słowo + liczba zgłaszających. */
export function CredibilityBar({ level, confirmations, denials = 0 }: { level: Obstruction['level']; confirmations: number; denials?: number }) {
  const n = FILLED[level];
  return (
    <span className="inline-flex items-center gap-2 text-xs whitespace-nowrap">
      <span className="inline-flex gap-0.5" aria-hidden>
        {[0, 1, 2].map((i) => (
          <span key={i} className={`h-1.5 w-4 rounded-sm ${i < n ? COLOR[level] : 'bg-line'}`} />
        ))}
      </span>
      <span className="text-text">{CREDIBILITY_LABEL[level]}</span>
      <span className="text-muted num">
        · {confirmations} {confirmations === 1 ? 'zgłoszenie' : 'zgłoszeń'}
        {denials > 0 ? `, ${denials} zaprzecza` : ''}
      </span>
    </span>
  );
}
