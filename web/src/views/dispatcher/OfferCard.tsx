import { useState } from 'react';
import { ArrowRight, Check, CircleAlert, Clock, Truck, X } from 'lucide-react';
import type { State } from '../../api/types';
import { answerOffer } from '../../api/commands';
import { Badge, Button, Countdown, CountdownBar, Icon, UrgencyTag, PRODUCT_LABEL, URGENCY_RANK } from '../../ui';
import type { OfferView } from './offers';

const RESULT: Record<string, string> = {
  accepted: 'Zaakceptowana — czeka na potwierdzenie kierowcy',
  rejected: 'Odrzucona — przekazana dalej',
  expired: 'Wygasła — przekazana dalej',
};

export function OfferCard({ view, state, canCommand, onAnswered }: {
  view: OfferView; state: State; canCommand: boolean; onAnswered: (accepted: boolean) => void;
}) {
  const { offer, shown, fresh } = view;
  const order = state.orders.find((o) => o.id === offer.order_id);
  const siteName = (id?: number) => state.sites.find((s) => s.id === id)?.name ?? `Miejsce ${id}`;
  const vehicle = state.vehicles.find((v) => v.id === offer.vehicle_id);
  const product = order && state.products.find((p) => p.product === order.product);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const answer = async (accept: boolean) => {
    setBusy(true);
    setError(null);
    const r = await answerOffer(offer.id, accept);
    setBusy(false);
    if (r.ok) onAnswered(accept);
    else setError(r.message);
  };

  const pending = shown === 'pending';
  const critical = order?.urgency === 'critical';
  return (
    <article
      className={`rounded-lg border p-3 transition-colors duration-200 ${fresh ? 'bg-accent/15' : 'bg-surface'} ${
        pending ? (critical ? 'border-critical/70' : 'border-line') : 'border-line opacity-80'}`}
      aria-label={`Oferta ${offer.id}`}
    >
      <div className="flex items-start gap-3">
        <div className="min-w-0 flex-1">
          <div className="flex flex-wrap items-center gap-2">
            <span className="num text-[13px] text-muted">Z-{offer.order_id}</span>
            {order && <UrgencyTag urgency={order.urgency} />}
            {order && <Badge>{order.kind === 'transfer' ? 'Przesunięcie' : 'Dostawa'}</Badge>}
            {fresh && pending && <Badge tone="accent">Nowa</Badge>}
          </div>
          <div className="mt-1 text-lg leading-snug font-semibold">
            {order ? (
              <>
                {product?.label ?? PRODUCT_LABEL[order.product]}
                <span className="num"> {order.qty}</span>{' '}
                <span className="text-[15px] font-normal text-muted">{product?.unit_label}</span>
              </>
            ) : <span className="text-muted">Zlecenie nieznane</span>}
          </div>
          <div className="mt-1 flex flex-wrap items-center gap-1.5 text-sm">
            <span>{siteName(offer.from_site)}</span>
            <Icon icon={ArrowRight} size={14} className="text-muted" />
            <span>{order ? siteName(order.to_site) : '—'}</span>
          </div>
          <div className="mt-1 flex flex-wrap items-center gap-x-4 gap-y-1 text-[13px] text-muted">
            <span className="inline-flex items-center gap-1.5 text-text">
              <Icon icon={Truck} size={14} />
              {vehicle ? `${vehicle.name} · ${vehicle.driver_name}` : `Pojazd ${offer.vehicle_id}`}
              {vehicle && <span className="num text-muted">· ład. {vehicle.capacity}</span>}
            </span>
            {order && (
              <span className="inline-flex items-center gap-1.5">
                <Icon icon={Clock} size={14} /> termin dostawy <Countdown targetMs={order.deadline_ms} className="text-[13px]" />
              </span>
            )}
          </div>
          <p className="mt-1.5 text-sm text-muted">{offer.why}</p>
        </div>
        <div className="flex w-[148px] shrink-0 flex-col gap-2">
          {pending ? (
            <>
              <Button variant="primary" icon={Check} disabled={!canCommand || busy} onClick={() => void answer(true)}>Akceptuj</Button>
              <Button variant="secondary" icon={X} disabled={!canCommand || busy} onClick={() => void answer(false)}>Odrzuć</Button>
            </>
          ) : (
            <div className="flex items-start gap-1.5 text-[13px] text-muted">
              <Icon icon={shown === 'accepted' ? Check : X} size={14} className={shown === 'accepted' ? 'mt-0.5 text-ok' : 'mt-0.5'} />
              <span>{RESULT[shown]}</span>
            </div>
          )}
        </div>
      </div>
      {pending && <div className="mt-2"><CountdownBar startMs={offer.issued_at_ms} endMs={offer.expires_at_ms} /></div>}
      {error && (
        <div role="alert" className="mt-2 flex items-center gap-1.5 text-[13px] text-critical">
          <Icon icon={CircleAlert} size={14} /> {error}
        </div>
      )}
    </article>
  );
}

/** Oczekujące na górze (krytyczne pierwsze, potem najpilniejsze wygaśnięcie), rozstrzygnięte pod spodem. */
export function sortOffers(views: OfferView[], state: State): OfferView[] {
  const urg = (v: OfferView) => URGENCY_RANK[state.orders.find((o) => o.id === v.offer.order_id)?.urgency ?? 'normal'];
  return [...views].sort((a, b) => {
    const pa = a.shown === 'pending' ? 0 : 1;
    const pb = b.shown === 'pending' ? 0 : 1;
    return pa - pb || (pa === 0 ? urg(a) - urg(b) : 0) || a.offer.expires_at_ms - b.offer.expires_at_ms;
  });
}
