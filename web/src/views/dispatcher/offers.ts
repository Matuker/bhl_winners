import { useRef, useState } from 'react';
import type { Id, Offer } from '../../api/types';
import { now, useNow } from '../../store';

/** Czas, przez jaki oferta po rozstrzygnięciu albo wygaśnięciu zostaje na liście (08 §4). */
export const KEEP_MS = 30_000;
/** Czas krótkiego podświetlenia nowej oferty. */
const FRESH_MS = 2500;

export type OfferView = {
  offer: Offer;
  /** Stan do wyświetlenia: oczekująca po terminie jest traktowana jak wygasła. */
  shown: 'pending' | 'accepted' | 'rejected' | 'expired';
  fresh: boolean;
};

type Seen = { firstSeen: number | null; resolvedAt?: number };

/**
 * Łączy oferty ze stanu z lokalną wiedzą:
 * - odpowiedź udzielona tutaj (po `ok`) ukrywa przyciski od razu, także w trybie wzorcowym;
 * - oferta widziana jako oczekująca, która zmieniła stan, zostaje 30 s z wynikiem;
 * - oferta wygasła zostaje 30 s od `expires_at_ms`;
 * - oferty rozstrzygnięte już przy otwarciu widoku nie są pokazywane.
 */
export function useOfferViews(offers: Offer[]): {
  views: OfferView[];
  markAnswered: (id: Id, accepted: boolean) => void;
} {
  const tick = useNow();
  const [answered, setAnswered] = useState<Record<Id, { accepted: boolean; at: number }>>({});
  const seen = useRef<Map<Id, Seen>>(new Map());
  const first = useRef(true);

  const t = now();
  const map = seen.current;
  const initial = first.current;
  for (const o of offers) {
    let e = map.get(o.id);
    if (!e) {
      e = { firstSeen: initial ? null : t };
      map.set(o.id, e);
    }
    if (o.state !== 'pending' && o.state !== 'expired' && e.resolvedAt === undefined && e.firstSeen !== null) e.resolvedAt = t;
  }
  if (offers.length > 0) first.current = false;

  const views: OfferView[] = [];
  for (const o of offers) {
    const e = map.get(o.id)!;
    const a = answered[o.id];
    let shown: OfferView['shown'];
    let visible: boolean;
    if (a && o.state === 'pending') {
      shown = a.accepted ? 'accepted' : 'rejected';
      visible = tick - a.at < KEEP_MS;
    } else if (o.state === 'pending') {
      if (tick >= o.expires_at_ms) { shown = 'expired'; visible = tick - o.expires_at_ms < KEEP_MS; }
      else { shown = 'pending'; visible = true; }
    } else if (o.state === 'expired') {
      shown = 'expired';
      visible = tick - o.expires_at_ms < KEEP_MS;
    } else {
      shown = o.state;
      const at = e.resolvedAt ?? (a ? a.at : undefined);
      visible = at !== undefined && tick - at < KEEP_MS;
    }
    if (visible) views.push({ offer: o, shown, fresh: e.firstSeen !== null && tick - e.firstSeen < FRESH_MS });
  }
  return { views, markAnswered: (id, accepted) => setAnswered((p) => ({ ...p, [id]: { accepted, at: now() } })) };
}
