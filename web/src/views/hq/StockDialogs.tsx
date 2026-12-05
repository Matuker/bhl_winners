import { useEffect, useMemo, useState } from 'react';
import type { Id, Product, State, StockSource } from '../../api/types';
import { createOrder, setStock } from '../../api/commands';
import { AgeTag, Button, fmtDuration, PRODUCTS } from '../../ui';
import { Field, InlineError, Modal, Select, TextInput } from './controls';
import { loadSources, productLabel, siteName, unitLabel } from './lib';
import { run } from './notice';

/** Korekta stanu / przyjęcie towaru: kliknięcie w komórkę → nowa wartość → Zapisz. */
export function StockEditDialog({ state, site, product, onClose }: { state: State; site: Id; product: Product; onClose: () => void }) {
  const row = state.stock.find((r) => r.site_id === site && r.product === product);
  const [val, setVal] = useState(String(row?.qty ?? 0));
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const n = Number(val);
  const valid = val.trim() !== '' && Number.isInteger(n) && n >= 0;
  const save = async () => {
    if (!valid || busy) return;
    setBusy(true);
    const r = await run(setStock(site, product, n), `Zapisano stan: ${productLabel(state, product)}, ${siteName(state, site)} = ${n}`);
    setBusy(false);
    if (r.ok) onClose(); else setErr(r.message);
  };
  return (
    <Modal title={`Korekta stanu: ${productLabel(state, product)}, ${siteName(state, site)}`} onClose={onClose} width={440}>
      <form className="flex flex-col gap-3" onSubmit={(e) => { e.preventDefault(); void save(); }}>
        {row ? (
          <div className="flex items-center justify-between text-[13px] text-muted">
            <span>Obecnie: stan {row.qty} · zarezerwowane {row.reserved} · dostępne {row.available}</span>
            <AgeTag info={row.info} />
          </div>
        ) : <p className="text-[13px] text-muted">Brak dotychczasowego wpisu stanu.</p>}
        <Field label={`Nowy stan (${unitLabel(state, product)})`}>
          <TextInput autoFocus inputMode="numeric" value={val} onChange={(e) => setVal(e.target.value)} onFocus={(e) => e.target.select()} />
        </Field>
        {valid && row && n < row.reserved && (
          <p className="text-[13px] text-warn">Nowy stan jest niższy niż zarezerwowane ({row.reserved}).</p>
        )}
        <InlineError text={err} />
        <div className="flex justify-end gap-2">
          <Button onClick={onClose}>Anuluj</Button>
          <Button type="submit" variant="primary" disabled={!valid || busy}>Zapisz</Button>
        </div>
      </form>
    </Modal>
  );
}

/** „Zleć przewóz”: produkt, ilość, cel → magazyny z towarem (podpowiedź zaznaczona) → Zleć. */
export function TransportDialog({ state, preset, onClose }: {
  state: State; preset?: { product?: Product; to_site?: Id }; onClose: () => void;
}) {
  const sitesOrdered = useMemo(
    () => [...state.sites].sort((a, b) => Number(a.kind === 'warehouse') - Number(b.kind === 'warehouse')),
    [state.sites],
  );
  const [product, setProduct] = useState<Product>(preset?.product ?? state.needs.find((n) => n.state === 'open')?.product ?? 'water');
  const [qty, setQty] = useState('1');
  const [toSite, setToSite] = useState<Id>(preset?.to_site ?? state.needs.find((n) => n.state === 'open')?.site_id ?? sitesOrdered[0]?.id ?? 0);
  const [deadline, setDeadline] = useState(240);
  const [critical, setCritical] = useState(false);
  const [sources, setSources] = useState<StockSource[] | null>(null);
  const [srcErr, setSrcErr] = useState<string | null>(null);
  const [from, setFrom] = useState<Id | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const q = Number(qty);
  const qtyOk = Number.isInteger(q) && q > 0;

  useEffect(() => {
    if (!qtyOk || !toSite) { setSources(null); return; }
    let alive = true;
    setSources(null); setSrcErr(null);
    void loadSources({ product, to_site: toSite, qty: q }).then((r) => {
      if (!alive) return;
      if (!r.ok) { setSrcErr(r.message); setFrom(null); return; }
      setSources(r.sources);
      setFrom((r.sources.find((s) => s.suggested) ?? null)?.site_id ?? null);
    });
    return () => { alive = false; };
  }, [product, toSite, q, qtyOk]);

  const toWarehouse = state.sites.find((s) => s.id === toSite)?.kind === 'warehouse';
  const submit = async () => {
    if (!qtyOk || busy) return;
    setBusy(true);
    const r = await run(
      createOrder({ to_site: toSite, product, qty: q, deadline_min: deadline, critical, ...(from != null ? { from_site: from } : {}) }),
      `Zlecono przewóz: ${productLabel(state, product)} ${q} → ${siteName(state, toSite)}`,
    );
    setBusy(false);
    if (r.ok) onClose(); else setErr(r.message);
  };

  return (
    <Modal title="Zleć przewóz" onClose={onClose} width={620}>
      <form className="flex flex-col gap-4" onSubmit={(e) => { e.preventDefault(); void submit(); }}>
        <div className="flex flex-col gap-1">
          <span className="text-xs font-medium text-muted">Produkt</span>
          <div className="flex flex-wrap gap-1.5" role="group" aria-label="Produkt">
            {PRODUCTS.map((p) => (
              <Button key={p} size="sm" aria-pressed={p === product} onClick={() => setProduct(p)}
                className={p === product ? 'border-accent text-accent' : ''}>{productLabel(state, p)}</Button>
            ))}
          </div>
        </div>
        <div className="grid grid-cols-[120px_1fr] gap-3">
          <Field label={`Ilość (${unitLabel(state, product)})`}>
            <TextInput inputMode="numeric" value={qty} onChange={(e) => setQty(e.target.value)} onFocus={(e) => e.target.select()} />
          </Field>
          <Field label="Cel">
            <Select value={toSite} onChange={(e) => setToSite(Number(e.target.value))}>
              {sitesOrdered.map((s) => <option key={s.id} value={s.id}>{s.name}{s.kind === 'warehouse' ? ' (przesunięcie)' : ''}</option>)}
            </Select>
          </Field>
        </div>
        <div className="flex flex-col gap-1">
          <span className="text-xs font-medium text-muted">Skąd: magazyny z towarem, najkrótszy dojazd pierwszy</span>
          <div className="min-h-[96px] rounded-md border border-line">
            {!qtyOk ? <p className="p-3 text-[13px] text-muted">Podaj ilość większą od zera.</p>
              : srcErr ? <p role="alert" className="p-3 text-[13px] text-critical">{srcErr}</p>
              : sources === null ? <p className="p-3 text-[13px] text-muted">Szukam towaru…</p>
              : sources.length === 0 ? <p className="p-3 text-[13px] text-warn">Brak magazynu z dostępnym towarem. Zlecenie trafi do planisty bez wskazanego źródła.</p>
              : (
                <ul role="radiogroup" aria-label="Magazyn źródłowy">
                  {sources.map((s) => (
                    <li key={s.site_id} className="border-b border-line last:border-b-0">
                      <label className={`flex cursor-pointer items-center gap-3 px-3 py-2 text-sm hover:bg-surface-2 ${from === s.site_id ? 'bg-surface-2' : ''}`}>
                        <input type="radio" name="from" checked={from === s.site_id} onChange={() => setFrom(s.site_id)} className="accent-[var(--color-accent)]" />
                        <span className="flex-1 font-medium">{s.name}</span>
                        {s.suggested && <span className="text-xs font-medium text-accent">podpowiedź</span>}
                        {s.available < q && <span className="text-xs text-warn">tylko {s.available}</span>}
                        <span className="w-24 text-right text-[13px]">dostępne {s.available}</span>
                        <span className="w-28 text-right text-[13px] whitespace-nowrap text-muted">dojazd {fmtDuration(s.travel_s * 1000)}</span>
                      </label>
                    </li>
                  ))}
                </ul>
              )}
          </div>
          {sources && sources.length > 0 && from == null && (
            <span className="text-xs text-warn">Żaden magazyn nie ma pełnej ilości; wybierz źródło ręcznie albo zostaw wybór planiście.</span>
          )}
        </div>
        <div className="flex items-end gap-4">
          <Field label="Termin">
            <Select value={deadline} onChange={(e) => setDeadline(Number(e.target.value))}>
              {[60, 120, 240, 480, 1440].map((m) => <option key={m} value={m}>{fmtDuration(m * 60000)}</option>)}
            </Select>
          </Field>
          <label className="flex h-9 items-center gap-2 text-sm">
            <input type="checkbox" checked={critical} onChange={(e) => setCritical(e.target.checked)} className="accent-[var(--color-accent)]" />
            Krytyczne
          </label>
          <span className="ml-auto text-xs text-muted">{toWarehouse ? 'Cel jest magazynem: powstanie przesunięcie.' : 'Powstanie oferta dla firmy przewozowej.'}</span>
        </div>
        <InlineError text={err} />
        <div className="flex justify-end gap-2">
          <Button onClick={onClose}>Anuluj</Button>
          <Button type="submit" variant="primary" disabled={!qtyOk || busy}>Zleć</Button>
        </div>
      </form>
    </Modal>
  );
}
