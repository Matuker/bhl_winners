import { CircleAlert, Hourglass, RefreshCw } from 'lucide-react';
import type { PlanItem, State } from '../../api/types';
import { approvePlan, recomputePlan } from '../../api/commands';
import { Badge, Button, CHANGE_LABEL, Icon, Panel } from '../../ui';
import { Empty } from './controls';
import { carrierName, hhmm, productLabel, siteName, unitLabel, useChangeFlash, vehicleName } from './lib';
import { notify, run } from './notice';

/** „1 przydział”, „2 przydziały”, „5 przydziałów”. */
const przydzialy = (n: number) =>
  `${n} ${n === 1 ? 'przydział' : n % 10 >= 2 && n % 10 <= 4 && (n % 100 < 10 || n % 100 >= 20) ? 'przydziały' : 'przydziałów'}`;

/** „1 potrzeba czeka”, „2 potrzeby czekają”, „5 potrzeb czeka”. */
const potrzeby = (n: number) =>
  n === 1 ? '1 potrzeba czeka' : `${n} ${n % 10 >= 2 && n % 10 <= 4 && (n % 100 < 10 || n % 100 >= 20) ? 'potrzeby czekają' : 'potrzeb czeka'}`;

const NO_DRIVER = /^Brak kierowcy z telefonem/;

/** Klucz pozycji planu to `order:<id>` albo `need:<id>`; zwraca „produkt ilość × jednostka → punkt” lub null. */
function unassignedLabel(state: State, key: string): string | null {
  const i = key.indexOf(':');
  const kind = key.slice(0, i), id = key.slice(i + 1);
  const src = kind === 'order' ? state.orders.find((o) => String(o.id) === id)
    : kind === 'need' ? state.needs.find((n) => n.id === id) : undefined;
  if (!src) return null;
  const site = 'to_site' in src ? src.to_site : src.site_id;
  return `${productLabel(state, src.product)} ${src.qty} × ${unitLabel(state, src.product)} → ${siteName(state, site)}`;
}

const sig = (i: PlanItem) => [i.vehicle_id, i.from_site, i.to_site, i.qty, i.eta_ms, i.late_min, i.change, i.approved].join('|');

/** Zatwierdza i raportuje wynik: pełne powodzenie to informacja, częściowe — ostrzeżenie z powodami i akcją „Przelicz plan”, brak zatwierdzeń — błąd. */
async function approve(state: State | null, sel: { keys: string[] } | { all: true }, okText: string) {
  const r = await approvePlan(sel);
  if (!r.ok) { notify('error', r.message); return; }
  if (r.refused.length === 0) { notify('info', okText); return; }
  const label = (key: string) => {
    const it = state?.plan?.items.find((x) => x.key === key);
    return it && state ? `${productLabel(state, it.product)} → ${siteName(state, it.to_site)}` : key;
  };
  const why = r.refused.map((x) => `${label(x.key)}: ${x.reason}`.trim()).join(' ');
  notify('warn', `Zatwierdzono: ${r.approved.length}, odrzucono: ${r.refused.length}. ${why}`,
    { label: 'Przelicz plan', run: () => void run(recomputePlan(), 'Zlecono przeliczenie planu') });
}

export function PlanPanel({ state, canCmd }: { state: State | null; canCmd: boolean }) {
  const plan = state?.plan ?? null;
  const flash = useChangeFlash(plan?.items ?? null, (i) => i.key, sig);
  const pending = plan ? plan.items.filter((i) => !i.approved && !i.frozen) : [];
  const settled = plan ? plan.items.length - pending.length : 0;
  const off = canCmd ? undefined : 'Brak połączenia z serwerem';
  return (
    <Panel
      title="Podpowiedź planu"
      className="h-full"
      bodyClassName="flex flex-col"
      actions={
        <>
          <Button size="sm" icon={RefreshCw} disabled={!canCmd} title={off} onClick={() => void run(recomputePlan(), 'Zlecono przeliczenie planu')}>
            Przelicz
          </Button>
          {pending.length > 0 && (
            <Button size="sm" variant="primary" disabled={!canCmd} title={off}
              onClick={() => void approve(state, { all: true }, `Zatwierdzono pozycje: ${pending.length}`)}>
              Zatwierdź wszystkie ({pending.length})
            </Button>
          )}
        </>
      }
    >
      {!state ? <Empty>Czekam na pierwszy stan z serwera.</Empty>
        : !plan ? <Empty>Brak planu. Planista nie przedstawił jeszcze propozycji.</Empty>
        : (
          <>
            <div className="shrink-0 border-b border-line px-3 py-1.5 text-xs text-muted"
              title={`Obliczenia: ${plan.elapsed_ms} ms, ${plan.iterations} iteracji`}>
              Przeliczono <span className="text-text">{hhmm(plan.computed_at_ms)}</span> · powód: {plan.trigger}
            </div>
            <div className="min-h-0 flex-1 overflow-auto">
              {plan.unassigned.length > 0 && state && (
                plan.unassigned.every((u) => NO_DRIVER.test(u.reason)) ? (
                  <div role="status" className="flex items-start gap-2 border-b border-line px-3 py-2 text-[13px]">
                    <Icon icon={Hourglass} size={16} className="mt-0.5 shrink-0 text-muted" />
                    <span>
                      <span className="font-semibold">Czekamy na kierowcę</span>
                      <span className="block text-muted">
                        {potrzeby(plan.unassigned.length)} na przydział. Zlecenia trafiają tylko do kierowców z telefonem — nadaj rolę kierowcy w „Urządzenia czekające na rolę”.
                      </span>
                    </span>
                  </div>
                ) : (
                  <ul className="border-b border-line">
                    {plan.unassigned.map((u) => {
                      const what = unassignedLabel(state, u.key);
                      return (
                        <li key={u.key} className="flex items-start gap-2 border-l-2 border-warn bg-warn/5 px-3 py-2 text-[13px]">
                          <Icon icon={CircleAlert} size={16} className="mt-0.5 shrink-0 text-warn" />
                          <span><span className="font-semibold text-warn">Nieprzydzielone</span> · {what ? <><span className="font-medium">{what}</span> · </> : null}{u.reason}</span>
                        </li>
                      );
                    })}
                  </ul>
                )
              )}
              {pending.length === 0 ? (
                plan.unassigned.length === 0 && settled === 0 ? <Empty>Nic do zatwierdzenia.</Empty>
                  : <div className="px-3 py-3 text-[13px] text-muted">Nic do zatwierdzenia.</div>
              ) : (
                <ul>
                  {pending.map((i) => (
                    <li key={i.key} className={`flex items-start gap-2 border-b border-line px-3 py-2 ${flash.has(i.key) ? 'flash-change' : ''}`}>
                      <div className="flex min-w-0 flex-1 flex-col gap-1">
                        <div className="text-sm">
                          <span className="font-semibold">{productLabel(state, i.product)} {i.qty} × {unitLabel(state, i.product)}</span>
                          {' → '}{siteName(state, i.to_site)}, z {siteName(state, i.from_site).split(' ')[0]},{' '}
                          <span className="font-semibold">{vehicleName(state, i.vehicle_id)} ({carrierName(state, i.carrier_id)})</span>
                        </div>
                        <div className="text-[13px] text-muted">{i.why}</div>
                        <div className="flex flex-wrap items-center gap-2 text-xs">
                          <span>dostawa <span className="font-medium">{hhmm(i.eta_ms)}</span></span>
                          {i.late_min > 0 && <span className="font-medium text-warn">spóźnienie {i.late_min} min</span>}
                          {i.change !== 'kept' && <Badge tone={i.change === 'new' ? 'accent' : 'warn'}>{CHANGE_LABEL[i.change]}</Badge>}
                        </div>
                      </div>
                      <Button size="sm" variant="primary" className="shrink-0" disabled={!canCmd} title={off}
                        onClick={() => void approve(state, { keys: [i.key] }, `Zatwierdzono: ${productLabel(state, i.product)} → ${siteName(state, i.to_site)}`)}>
                        Zatwierdź
                      </Button>
                    </li>
                  ))}
                </ul>
              )}
              {settled > 0 && <div className="px-3 py-2 text-xs text-muted">{przydzialy(settled)} bez zmian</div>}
            </div>
          </>
        )}
    </Panel>
  );
}
