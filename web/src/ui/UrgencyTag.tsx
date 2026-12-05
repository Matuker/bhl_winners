import { ChevronDown, ChevronUp, Minus, OctagonAlert, type LucideIcon } from 'lucide-react';
import type { Urgency } from '../api/types';
import { Icon } from './Icon';
import { URGENCY_LABEL } from './labels';

const CFG: Record<Urgency, { icon: LucideIcon; cls: string }> = {
  critical: { icon: OctagonAlert, cls: 'text-critical' },
  high: { icon: ChevronUp, cls: 'text-warn' },
  normal: { icon: Minus, cls: 'text-text' },
  low: { icon: ChevronDown, cls: 'text-muted' },
};

/** Pilność: kolor tylko dla krytycznej i wysokiej; zawsze ikona i słowo. */
export function UrgencyTag({ urgency }: { urgency: Urgency }) {
  const c = CFG[urgency];
  return (
    <span className={`inline-flex items-center gap-1 text-xs font-medium whitespace-nowrap ${c.cls}`}>
      <Icon icon={c.icon} size={14} />
      {URGENCY_LABEL[urgency]}
    </span>
  );
}
