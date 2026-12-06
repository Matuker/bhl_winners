import type { ReactNode } from 'react';
import { Activity, Moon, Sun } from 'lucide-react';
import { useNow, useStore } from '../store';
import { Button, ConnectionBanner, fmtClock, Icon, CONN_LABEL } from '../ui';
import { useTheme } from './theme';

const CONN_DOT = {
  connecting: 'bg-warn',
  online: 'bg-ok',
  offline: 'bg-critical',
  mock: 'bg-accent',
} as const;

/** Wspólna powłoka: nagłówek (marka, nazwa aplikacji, miejsce na dodatek, scenariusz, połączenie, zegar), baner, treść. */
export function AppShell({ name, slot, children }: { name: string; slot?: ReactNode; children: ReactNode }) {
  const conn = useStore((s) => s.conn);
  const scenario = useStore((s) => s.state?.scenario.name);
  const now = useNow();
  const [theme, setTheme] = useTheme();
  const light = theme === 'light';
  return (
    <div className="flex h-full flex-col">
      <header className="flex h-12 shrink-0 items-center gap-6 border-b border-line bg-surface px-4">
        <div className="flex items-center gap-2 text-[15px] font-semibold tracking-[0.12em]">
          <Icon icon={Activity} size={18} className="text-accent" />
          SZTAFETA
        </div>
        <div className="border-l border-line pl-6 text-[15px] font-medium text-accent">{name}</div>
        {slot}
        <div className="ml-auto flex items-center gap-5 text-[13px] text-muted">
          {scenario && <span>{scenario}</span>}
          <span className="flex items-center gap-2 text-text">
            <span className={`inline-block size-2 rounded-full ${CONN_DOT[conn]}`} />
            {CONN_LABEL[conn]}
          </span>
          <span className="num w-[72px] text-right text-[15px] font-medium text-text" title="Czas serwera">{fmtClock(now)}</span>
          <Button size="sm" className="w-7 px-0!" icon={light ? Moon : Sun}
            aria-label={light ? 'Tryb ciemny' : 'Tryb jasny'} title={light ? 'Tryb ciemny' : 'Tryb jasny'}
            onClick={() => setTheme(light ? 'dark' : 'light')} />
        </div>
      </header>
      <ConnectionBanner />
      <main className="min-h-0 flex-1 overflow-auto">{children}</main>
    </div>
  );
}
