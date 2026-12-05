import { useEffect, useState } from 'react';
import { Bell, ChevronDown, MonitorSmartphone, Truck, X } from 'lucide-react';
import type { Id, Product } from '../../api/types';
import { useAppState, useCanCommand } from '../../store';
import { Badge, Button, Icon } from '../../ui';
import { AdminDialogsHost, type AdminDialog } from './AdminHost';
import { FeedDrawer } from './FeedDrawer';
import { MapPanel } from './MapPanel';
import { NeedsPanel } from './NeedsPanel';
import { notify, useNotices } from './notice';
import { OrdersPanel } from './OrdersPanel';
import { PlanPanel } from './PlanPanel';
import { StockBar } from './StockBar';
import { StockEditDialog, TransportDialog } from './StockDialogs';

type Dialog =
  | { t: 'transport'; preset?: { product?: Product; to_site?: Id } }
  | { t: 'stock'; site: Id; product: Product }
  | { t: 'admin'; which: AdminDialog };

const MORE: { which: Exclude<AdminDialog, 'enroll'>; label: string }[] = [
  { which: 'status', label: 'Status punktu bez konta' },
  { which: 'announce', label: 'Komunikat do mieszkańców' },
  { which: 'revoke', label: 'Unieważnienie klucza' },
];

export function HqView() {
  const state = useAppState();
  const canCmd = useCanCommand();
  const [selectedSite, setSelectedSite] = useState<Id | null>(null);
  const [dialog, setDialog] = useState<Dialog | null>(null);
  const [feedOpen, setFeedOpen] = useState(false);
  const [moreOpen, setMoreOpen] = useState(false);
  const [seen, setSeen] = useState<number | null>(null);
  const notices = useNotices((s) => s.items);
  const dismiss = useNotices((s) => s.dismiss);

  const maxFeed = state?.feed.reduce((m, f) => Math.max(m, f.id), 0) ?? 0;
  useEffect(() => { if (state && seen === null) setSeen(maxFeed); }, [state, seen, maxFeed]);
  useEffect(() => { if (feedOpen) setSeen(maxFeed); }, [feedOpen, maxFeed]);
  const unread = state && seen !== null ? state.feed.filter((f) => f.id > seen).length : 0;
  const waiting = state?.enrollments.length ?? 0;
  const off = canCmd ? undefined : 'Brak połączenia z serwerem';

  const close = () => setDialog(null);
  const openStock = (site: Id, product: Product) => {
    if (!canCmd) return notify('error', 'Brak połączenia z serwerem: korekta stanu jest wyłączona');
    setDialog({ t: 'stock', site, product });
  };
  const openTransport = (preset?: { product?: Product; to_site?: Id }) => setDialog({ t: 'transport', preset });

  return (
    <div className="relative flex h-full min-h-[600px] flex-col gap-2 p-2">
      <div className="flex h-9 shrink-0 items-center gap-2">
        <Button variant="primary" icon={Truck} disabled={!canCmd || !state} title={off} onClick={() => openTransport(selectedSite ? { to_site: selectedSite } : undefined)}>
          Zleć przewóz
        </Button>
        <Button icon={MonitorSmartphone} disabled={!state} onClick={() => setDialog({ t: 'admin', which: 'enroll' })}>
          Urządzenia czekające na rolę
          <Badge tone={waiting > 0 ? 'warn' : 'neutral'}>{waiting}</Badge>
        </Button>
        <div className="relative">
          <Button disabled={!state} aria-expanded={moreOpen} onClick={() => setMoreOpen((v) => !v)}>
            Więcej
            <Icon icon={ChevronDown} size={16} />
          </Button>
          {moreOpen && (
            <ul className="absolute top-10 left-0 z-40 w-64 rounded-md border border-line bg-surface py-1" onMouseLeave={() => setMoreOpen(false)}>
              {MORE.map((m) => (
                <li key={m.which}>
                  <button type="button" className="block h-9 w-full px-3 text-left text-sm hover:bg-surface-2"
                    onClick={() => { setMoreOpen(false); setDialog({ t: 'admin', which: m.which }); }}>
                    {m.label}
                  </button>
                </li>
              ))}
            </ul>
          )}
        </div>
        <div className="flex min-w-0 flex-1 flex-col justify-center gap-1 overflow-hidden">
          {notices.map((n) => (
            <div key={n.id} role={n.tone === 'error' ? 'alert' : 'status'}
              className={`flex min-h-9 items-center gap-2 rounded-md border px-3 py-1 text-[13px] ${n.tone === 'error' ? 'border-critical/60 text-critical' : n.tone === 'warn' ? 'border-warn/60 text-warn' : 'border-line text-text'}`}>
              <span className={`min-w-0 flex-1 ${n.tone === 'warn' ? 'line-clamp-2' : 'truncate'}`} title={n.text}>{n.text}</span>
              {n.action && <Button size="sm" onClick={() => { n.action?.run(); dismiss(n.id); }}>{n.action.label}</Button>}
              <button type="button" aria-label="Zamknij komunikat" onClick={() => dismiss(n.id)} className="text-muted hover:text-text"><Icon icon={X} size={14} /></button>
            </div>
          )).slice(-1)}
        </div>
        <Button icon={Bell} aria-expanded={feedOpen} onClick={() => setFeedOpen((v) => !v)}>
          Kanał zdarzeń
          {unread > 0 && <Badge tone="accent">{unread} nowe</Badge>}
        </Button>
      </div>

      <div className="grid min-h-0 flex-1 grid-cols-[380px_minmax(0,1fr)_580px] gap-2">
        <NeedsPanel state={state} selectedSite={selectedSite} onSelect={setSelectedSite} />
        <MapPanel state={state} canCmd={canCmd} selectedSite={selectedSite} onSelect={setSelectedSite} onEdit={openStock}
          onTransport={(p) => openTransport(p)} />
        <div className="grid min-h-0 grid-rows-[minmax(0,1.15fr)_minmax(0,1fr)] gap-2">
          <PlanPanel state={state} canCmd={canCmd} />
          <OrdersPanel state={state} canCmd={canCmd} />
        </div>
      </div>

      <StockBar state={state} canCmd={canCmd} onEdit={openStock} />

      {feedOpen && <FeedDrawer state={state} onClose={() => setFeedOpen(false)} />}

      {state && dialog?.t === 'transport' && <TransportDialog state={state} preset={dialog.preset} onClose={close} />}
      {state && dialog?.t === 'stock' && <StockEditDialog state={state} site={dialog.site} product={dialog.product} onClose={close} />}
      {state && dialog?.t === 'admin' && <AdminDialogsHost which={dialog.which} state={state} canCmd={canCmd} onClose={close} />}
    </div>
  );
}
