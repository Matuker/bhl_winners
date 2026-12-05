import type { ReactNode } from 'react';
import type { LucideIcon } from 'lucide-react';
import { Icon } from './Icon';

/** Płaska powierzchnia: obramowanie 1 px, promień 8 px, bez cienia. */
export function Panel({ title, icon, actions, children, className = '', bodyClassName = '' }: {
  title?: string; icon?: LucideIcon; actions?: ReactNode; children?: ReactNode; className?: string; bodyClassName?: string;
}) {
  return (
    <section className={`flex min-h-0 flex-col rounded-lg border border-line bg-surface ${className}`}>
      {title && (
        <header className="flex h-10 shrink-0 items-center justify-between gap-2 border-b border-line px-3">
          <h2 className="flex items-center gap-2 text-[13px] font-semibold tracking-wide text-muted uppercase">
            {icon && <Icon icon={icon} size={16} />}
            {title}
          </h2>
          {actions && <div className="flex items-center gap-2">{actions}</div>}
        </header>
      )}
      <div className={`min-h-0 flex-1 ${bodyClassName}`}>{children}</div>
    </section>
  );
}
