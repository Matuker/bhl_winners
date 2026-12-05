import { Clock } from 'lucide-react';
import type { Info } from '../api/types';
import { useNow } from '../store';
import { fmtDuration } from './format';
import { Icon } from './Icon';
import { VIA_LABEL } from './labels';

export type AgeClass = 'fresh' | 'normal' | 'aging' | 'stale';

/** Progi z rozdz. 07 §5: <5 min, 5–30 min, 30 min – 2 h, >2 h. */
export function ageClass(ageMs: number): AgeClass {
  const min = ageMs / 60000;
  if (min < 5) return 'fresh';
  if (min < 30) return 'normal';
  if (min < 120) return 'aging';
  return 'stale';
}

/** Wiek i źródło informacji: „2 min · serwer”. */
export function AgeTag({ info, now }: { info: Info; now?: number }) {
  const tick = useNow();
  const age = Math.max(0, (now ?? tick) - info.at_ms);
  const cls = ageClass(age);
  const via = info.via_label ?? VIA_LABEL[info.via];
  const color = cls === 'aging' ? 'text-warn' : cls === 'stale' ? 'text-muted/80' : 'text-text';
  return (
    <span className={`inline-flex items-center gap-1 text-xs whitespace-nowrap ${color}`} title={`${info.author_label} · ${via}`}>
      {cls === 'fresh' && <span className="inline-block size-1.5 rounded-full bg-ok" aria-label="świeże" />}
      {cls === 'aging' && <Icon icon={Clock} size={12} />}
      <span className="num">{fmtDuration(age)}</span>
      <span className="text-muted">· {via}</span>
      {cls === 'stale' && <span className="text-muted">· może być nieaktualne</span>}
    </span>
  );
}
