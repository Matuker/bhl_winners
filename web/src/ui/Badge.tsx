import type { ReactNode } from 'react';
import type { LucideIcon } from 'lucide-react';
import { Icon } from './Icon';

export type Tone = 'neutral' | 'accent' | 'critical' | 'warn' | 'ok';

const TONE: Record<Tone, string> = {
  neutral: 'text-muted border-line',
  accent: 'text-accent border-accent/50',
  critical: 'text-critical border-critical/60',
  warn: 'text-warn border-warn/60',
  ok: 'text-ok border-ok/50',
};

export function Badge({ tone = 'neutral', icon, children }: { tone?: Tone; icon?: LucideIcon; children: ReactNode }) {
  return (
    <span className={`inline-flex h-5 items-center gap-1 rounded-sm border px-1.5 text-xs font-medium whitespace-nowrap ${TONE[tone]}`}>
      {icon && <Icon icon={icon} size={12} />}
      {children}
    </span>
  );
}
