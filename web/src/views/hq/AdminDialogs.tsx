import { useMemo, useState } from 'react';
import type { Enrollment, Id, Product, State } from '../../api/types';
import { announce, grantEnrollment, rejectEnrollment, revokeKey, setSiteStatus } from '../../api/commands';
import { AgeTag, Badge, Button, AVAIL_LABEL, fmtDuration, PRODUCT_LABEL, PRODUCTS } from '../../ui';
import { useNow } from '../../store';
import { Empty, Field, InlineError, Modal, Select, TextInput } from './controls';
import { run } from './notice';

type Role = 'hq' | 'dispatcher' | 'driver' | 'facility' | 'warehouse';
const ROLE_LABEL: Record<Role, string> = {
  hq: 'Sztab', dispatcher: 'Spedytor (firma)', driver: 'Kierowca (pojazd)', facility: 'Placówka', warehouse: 'Magazynier (magazyn)',
};

/** Role do nadania telefonom: tylko te, które aplikacja mobilna potrafi wyświetlić (sztab i spedytor pracują w panelu). */
const GRANTABLE: Role[] = ['driver', 'facility', 'warehouse'];

function subjects(state: State, role: Role): { id: Id; name: string }[] {
  switch (role) {
    case 'hq': return [{ id: 0, name: 'Sztab' }];
    case 'dispatcher': return state.carriers.map((c) => ({ id: c.id, name: c.name }));
    case 'driver': return state.vehicles.map((v) => ({ id: v.id, name: `${v.name} · ${v.driver_name}` }));
    case 'facility': return state.sites.filter((s) => s.kind !== 'warehouse').map((s) => ({ id: s.id, name: s.name }));
    case 'warehouse': return state.sites.filter((s) => s.kind === 'warehouse').map((s) => ({ id: s.id, name: s.name }));
  }
}

function EnrollRow({ e, state, canCmd }: { e: Enrollment; state: State; canCmd: boolean }) {
  const now = useNow();
  const [role, setRole] = useState<Role | ''>('');
  const [subject, setSubject] = useState<string>('');
  const list = role ? subjects(state, role) : [];
  const chosen = list.find((s) => String(s.id) === subject);
  const off = canCmd ? undefined : 'Brak połączenia z serwerem';
  return (
    <li className="flex flex-col gap-2 border-b border-line py-3 first:pt-0 last:border-b-0">
      <div className="flex items-baseline justify-between gap-3">
        <span className="text-lg font-semibold tracking-wider">{e.code}</span>
        <span className="text-[13px] text-muted">prośba sprzed {fmtDuration(now - e.requested_at_ms)}</span>
      </div>
      <div className="text-[13px]">{e.label}</div>
      <div className="flex items-center gap-2">
        <Select aria-label="Rola" value={role} onChange={(ev) => { setRole(ev.target.value as Role | ''); setSubject(''); }}>
          <option value="">Rola…</option>
          {GRANTABLE.map((r) => <option key={r} value={r}>{ROLE_LABEL[r]}</option>)}
        </Select>
        <Select aria-label="Podmiot" value={subject} disabled={!role} onChange={(ev) => setSubject(ev.target.value)} className="min-w-0 flex-1">
          <option value="">Podmiot…</option>
          {list.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}
        </Select>
        <Button variant="primary" disabled={!canCmd || !role || !chosen} title={off}
          onClick={() => role && chosen && void run(grantEnrollment(e.code, { role, subject_id: chosen.id, name: chosen.name }), `Nadano rolę: ${ROLE_LABEL[role]} · ${chosen.name}`)}>
          Nadaj
        </Button>
        <Button variant="danger" disabled={!canCmd} title={off} onClick={() => void run(rejectEnrollment(e.code), `Odrzucono prośbę ${e.code}`)}>
          Odrzuć
        </Button>
      </div>
    </li>
  );
}

/** Urządzenia czekające na rolę: kod, etykieta, czas → rola i podmiot → Nadaj. */
export function EnrollDialog({ state, canCmd, onClose }: { state: State; canCmd: boolean; onClose: () => void }) {
  return (
    <Modal title="Urządzenia czekające na rolę" onClose={onClose} width={640}>
      {state.enrollments.length === 0 ? <Empty>Żadne urządzenie nie czeka na rolę.</Empty> : (
        <>
          <p className="mb-3 text-[13px] text-muted">Sprawdź kod na ekranie urządzenia, zanim nadasz rolę.</p>
          <ul>{state.enrollments.map((e) => <EnrollRow key={e.code} e={e} state={state} canCmd={canCmd} />)}</ul>
        </>
      )}
    </Modal>
  );
}

export function SiteStatusDialog({ state, canCmd, onClose }: { state: State; canCmd: boolean; onClose: () => void }) {
  const sites = state.sites.filter((s) => s.kind !== 'warehouse');
  const [id, setId] = useState<Id>(sites[0]?.id ?? 0);
  const site = sites.find((s) => s.id === id);
  const [avail, setAvail] = useState<'open' | 'limited' | 'full' | 'closed'>(site?.status?.avail ?? 'open');
  const [lacking, setLacking] = useState<Product[]>(site?.status?.lacking ?? []);
  const [note, setNote] = useState(site?.status?.note ?? '');
  const [places, setPlaces] = useState(site?.status?.free_places != null ? String(site.status.free_places) : '');
  const [err, setErr] = useState<string | null>(null);
  const pick = (v: number) => {
    const s = sites.find((x) => x.id === v);
    setId(v); setAvail(s?.status?.avail ?? 'open'); setLacking(s?.status?.lacking ?? []); setNote(s?.status?.note ?? '');
    setPlaces(s?.status?.free_places != null ? String(s.status.free_places) : '');
  };
  return (
    <Modal title="Status punktu bez konta" onClose={onClose} width={520}>
      <form className="flex flex-col gap-3" onSubmit={(e) => {
        e.preventDefault();
        void run(setSiteStatus(id, { avail, lacking, note, ...(places.trim() === '' ? {} : { free_places: Number(places) }) }), `Ustawiono status: ${site?.name ?? id}`).then((r) => { if (r.ok) onClose(); else setErr(r.message); });
      }}>
        <Field label="Punkt">
          <Select value={id} onChange={(e) => pick(Number(e.target.value))}>{sites.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}</Select>
        </Field>
        <div className="flex flex-col gap-1">
          <span className="text-xs font-medium text-muted">Dostępność</span>
          <div className="flex gap-1.5">
            {(Object.keys(AVAIL_LABEL) as (keyof typeof AVAIL_LABEL)[]).map((a) => (
              <Button key={a} size="sm" aria-pressed={a === avail} onClick={() => setAvail(a)} className={a === avail ? 'border-accent text-accent' : ''}>{AVAIL_LABEL[a]}</Button>
            ))}
          </div>
        </div>
        <div className="flex flex-col gap-1">
          <span className="text-xs font-medium text-muted">Czego brakuje</span>
          <div className="flex flex-wrap gap-1.5">
            {PRODUCTS.map((p) => (
              <Button key={p} size="sm" aria-pressed={lacking.includes(p)}
                onClick={() => setLacking((l) => (l.includes(p) ? l.filter((x) => x !== p) : [...l, p]))}
                className={lacking.includes(p) ? 'border-warn text-warn' : ''}>{PRODUCT_LABEL[p]}</Button>
            ))}
          </div>
        </div>
        <Field label="Wolne miejsca (opcjonalnie)"><TextInput type="number" min={0} max={100000} step={1} value={places} onChange={(e) => setPlaces(e.target.value)} /></Field>
        <Field label="Notatka"><TextInput value={note} onChange={(e) => setNote(e.target.value)} maxLength={140} /></Field>
        <InlineError text={err} />
        <div className="flex justify-end gap-2">
          <Button onClick={onClose}>Anuluj</Button>
          <Button type="submit" variant="primary" disabled={!canCmd || !site || (places.trim() !== '' && !/^[0-9]{1,6}$/.test(places.trim()))}>Zapisz status</Button>
        </div>
      </form>
    </Modal>
  );
}

export function AnnounceDialog({ state, canCmd, onClose }: { state: State; canCmd: boolean; onClose: () => void }) {
  const [text, setText] = useState('');
  const [alarm, setAlarm] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [sent, setSent] = useState<{ text: string; alarm: boolean } | null>(null);
  return (
    <Modal title="Komunikat do mieszkańców" onClose={onClose} width={520}>
      <form className="flex flex-col gap-3" onSubmit={(e) => {
        e.preventDefault();
        setErr(null);
        const t = text.trim();
        void run(announce(t, alarm)).then((r) => { if (r.ok) { setSent({ text: t, alarm }); setText(''); setAlarm(false); } else setErr(r.message); });
      }}>
        <Field label="Treść"><TextInput autoFocus value={text} onChange={(e) => setText(e.target.value)} maxLength={200} /></Field>
        <label className="flex items-center gap-2 text-sm">
          <input type="checkbox" checked={alarm} onChange={(e) => setAlarm(e.target.checked)} className="accent-[var(--color-accent)]" />
          Alarm (wyróżniony na telefonach)
        </label>
        <InlineError text={err} />
        {sent && (
          <div role="status" className="flex items-center gap-2 text-[13px]">
            <Badge tone="ok">Wysłano</Badge>
            <span className="min-w-0 flex-1 truncate" title={sent.text}>{sent.alarm ? 'Alarm: ' : ''}{sent.text}</span>
          </div>
        )}
        {state.announcements.length > 0 && (
          <section aria-label="Wysłane">
            <h3 className="mb-1 text-xs font-semibold tracking-wide text-muted uppercase">Wysłane</h3>
            <ul className="max-h-48 overflow-auto rounded-md border border-line">
              {state.announcements.map((m, i) => (
                <li key={`${m.info.at_ms}-${i}`} className="flex items-start gap-2 border-b border-line px-2 py-1.5 text-[13px] last:border-b-0">
                  <span className="min-w-0 flex-1 break-words">{m.text}</span>
                  {m.alarm && <Badge tone="critical">alarm</Badge>}
                  <AgeTag info={m.info} />
                </li>
              ))}
            </ul>
          </section>
        )}
        <div className="flex justify-end gap-2">
          <Button onClick={onClose}>{sent ? 'Zamknij' : 'Anuluj'}</Button>
          <Button type="submit" variant="primary" disabled={!canCmd || text.trim() === ''}>Wyślij</Button>
        </div>
      </form>
    </Modal>
  );
}

export function RevokeDialog({ state, canCmd, onClose }: { state: State; canCmd: boolean; onClose: () => void }) {
  // `author` pochodzi z pól Info (np. „fac-1”), a nie z DeviceInfo.device („dev-fac-1”) — patrz raport.
  const authors = useMemo(() => {
    const m = new Map<string, string>();
    const add = (i?: { author: string; author_label: string }) => { if (i && i.author !== 'hq' && i.author !== 'server') m.set(i.author, i.author_label); };
    state.needs.forEach((n) => add(n.info));
    state.stock.forEach((r) => add(r.info));
    state.sites.forEach((s) => add(s.status?.info));
    state.vehicles.forEach((v) => add(v.pos?.info));
    state.obstructions.forEach((o) => add(o.info));
    return [...m].sort((a, b) => a[1].localeCompare(b[1], 'pl'));
  }, [state]);
  const [author, setAuthor] = useState('');
  const [err, setErr] = useState<string | null>(null);
  const label = authors.find(([a]) => a === author)?.[1];
  return (
    <Modal title="Unieważnienie klucza" onClose={onClose} width={520}>
      <form className="flex flex-col gap-3" onSubmit={(e) => {
        e.preventDefault();
        void run(revokeKey(author), `Unieważniono klucz: ${label ?? author}`).then((r) => { if (r.ok) onClose(); else setErr(r.message); });
      }}>
        <p className="text-[13px] text-muted">Urządzenie traci rolę i wraca do roli mieszkańca. Zdarzenia podpisane tym kluczem przestaną być przyjmowane.</p>
        <Field label="Autor (urządzenie)">
          <Select value={author} onChange={(e) => setAuthor(e.target.value)}>
            <option value="">Wybierz…</option>
            {authors.map(([a, l]) => <option key={a} value={a}>{l} ({a})</option>)}
          </Select>
        </Field>
        <InlineError text={err} />
        <div className="flex justify-end gap-2">
          <Button onClick={onClose}>Anuluj</Button>
          <Button type="submit" variant="danger" disabled={!canCmd || !author}>Unieważnij klucz</Button>
        </div>
      </form>
    </Modal>
  );
}
