import { useLayoutEffect } from 'react';
import { NavLink, Route, Routes, useLocation } from 'react-router-dom';
import { Activity, LayoutGrid, Network, Palette, Radio, Truck } from 'lucide-react';
import { HqView } from './views/hq/HqView';
import { DispatcherView } from './views/dispatcher/DispatcherView';
import { TopologyView } from './views/topology/TopologyView';
import { ZoneView } from './views/zone/ZoneView';
import { WzornikView } from './views/wzornik/WzornikView';
import { useActor, useNow, useStore } from './store';
import { ConnectionBanner, fmtClock, Icon, CONN_LABEL } from './ui';

const NAV = [
  { to: '/', label: 'Sztab', icon: LayoutGrid, end: true },
  { to: '/spedytor', label: 'Spedytor', icon: Truck, end: false },
  { to: '/topologia', label: 'Topologia', icon: Network, end: false },
  { to: '/strefa', label: 'Strefa', icon: Radio, end: false },
  { to: '/wzornik', label: 'Wzornik', icon: Palette, end: false },
];

const CONN_DOT = {
  connecting: 'bg-warn',
  online: 'bg-ok',
  offline: 'bg-critical',
  mock: 'bg-accent',
} as const;

function Header() {
  const conn = useStore((s) => s.conn);
  const mock = useStore((s) => s.mock);
  const scenario = useStore((s) => s.state?.scenario.name);
  const carriers = useStore((s) => s.state?.carriers);
  const [actor] = useActor();
  const now = useNow();
  const search = mock ? '?mock=1' : '';
  const actorLabel =
    actor === null ? 'Stanowisko: niewybrane'
      : actor === 'hq' ? 'Stanowisko: Sztab'
      : `Stanowisko: ${carriers?.find((c) => `carrier:${c.id}` === actor)?.name ?? actor}`;
  return (
    <header className="flex h-12 shrink-0 items-center gap-6 border-b border-line bg-surface px-4">
      <div className="flex items-center gap-2 text-[15px] font-semibold tracking-[0.12em]">
        <Icon icon={Activity} size={18} className="text-accent" />
        SZTAFETA
      </div>
      <nav className="flex h-full items-stretch gap-1">
        {NAV.map((n) => (
          <NavLink
            key={n.to}
            to={{ pathname: n.to, search }}
            end={n.end}
            className={({ isActive }) =>
              `flex items-center gap-2 border-b-2 px-3 text-sm font-medium transition-colors duration-150 ${
                isActive ? 'border-accent text-text' : 'border-transparent text-muted hover:text-text'}`}
          >
            <Icon icon={n.icon} size={16} />
            {n.label}
          </NavLink>
        ))}
      </nav>
      <div className="ml-auto flex items-center gap-5 text-[13px] text-muted">
        {scenario && <span>{scenario}</span>}
        <span>{actorLabel}</span>
        <span className="flex items-center gap-2 text-text">
          <span className={`inline-block size-2 rounded-full ${CONN_DOT[conn]}`} />
          {CONN_LABEL[conn]}
        </span>
        <span className="num w-[72px] text-right text-[15px] font-medium text-text" title="Czas serwera">{fmtClock(now)}</span>
      </div>
    </header>
  );
}

/** Stanowisko idzie za widokiem: Sztab zawsze jako sztab, Spedytor jako wybrana firma. */
function ActorSync() {
  const { pathname } = useLocation();
  const sync = useStore((s) => s.syncActorToPath);
  useLayoutEffect(() => sync(pathname), [pathname, sync]);
  return null;
}

export function App() {
  return (
    <div className="flex h-full flex-col">
      <ActorSync />
      <Header />
      <ConnectionBanner />
      <main className="min-h-0 flex-1 overflow-auto">
        <Routes>
          <Route path="/" element={<HqView />} />
          <Route path="/spedytor" element={<DispatcherView />} />
          <Route path="/topologia" element={<TopologyView />} />
          <Route path="/strefa" element={<ZoneView />} />
          <Route path="/wzornik" element={<WzornikView />} />
          <Route path="*" element={<HqView />} />
        </Routes>
      </main>
    </div>
  );
}
