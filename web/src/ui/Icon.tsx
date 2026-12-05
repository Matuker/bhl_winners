import type { LucideIcon } from 'lucide-react';

/** Jedna grubość linii dla wszystkich ikon panelu. */
export const ICON_STROKE = 1.75;

export function Icon({ icon: I, size = 16, className }: { icon: LucideIcon; size?: number; className?: string }) {
  return <I size={size} strokeWidth={ICON_STROKE} className={className} aria-hidden />;
}
