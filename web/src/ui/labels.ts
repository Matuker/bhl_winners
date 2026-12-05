import type { Order, OrderState, Product, Site, Urgency, Via, Obstruction, Offer } from '../api/types';

/** Wszystkie etykiety PL w jednym miejscu. */

export const PRODUCT_LABEL: Record<Product, string> = {
  water: 'Woda',
  food: 'Żywność',
  meds: 'Leki',
  fuel: 'Paliwo',
  blankets: 'Koce',
  generator: 'Agregaty',
};

export const PRODUCT_UNIT: Record<Product, string> = {
  water: 'paleta 500 l',
  food: 'skrzynia 100 porcji',
  meds: 'zestaw',
  fuel: 'beczka 200 l',
  blankets: 'paczka 50 szt.',
  generator: 'szt.',
};

export const PRODUCTS: Product[] = ['water', 'food', 'meds', 'fuel', 'blankets', 'generator'];

export const SITE_KIND_LABEL: Record<Site['kind'], string> = {
  hospital: 'Szpital',
  aid_point: 'Punkt pomocy',
  shelter: 'Schronienie',
  water_point: 'Punkt wody',
  warehouse: 'Magazyn',
};

export const AVAIL_LABEL: Record<NonNullable<Site['status']>['avail'], string> = {
  open: 'Otwarty',
  limited: 'Ograniczony',
  full: 'Pełny',
  closed: 'Zamknięty',
};

export const ORDER_STATE_LABEL: Record<OrderState, string> = {
  unassigned: 'Nieprzydzielone',
  offered: 'Oferta wysłana',
  awaiting_driver: 'Czeka na kierowcę',
  confirmed: 'Potwierdzone',
  picked_up: 'Odebrane',
  delivered: 'Dostarczone',
  closed: 'Zamknięte',
  cancelled: 'Anulowane',
};

export const OFFER_STATE_LABEL: Record<Offer['state'], string> = {
  pending: 'Oczekuje',
  accepted: 'Przyjęta',
  rejected: 'Odrzucona',
  expired: 'Wygasła',
};

export const URGENCY_LABEL: Record<Urgency, string> = {
  critical: 'Krytyczna',
  high: 'Wysoka',
  normal: 'Normalna',
  low: 'Niska',
};

/** Kolejność sortowania: najpilniejsze pierwsze. */
export const URGENCY_RANK: Record<Urgency, number> = { critical: 0, high: 1, normal: 2, low: 3 };

export const NEED_STATE_LABEL = {
  open: 'Otwarta',
  ordered: 'Zlecona',
  delivered: 'Dostarczona',
  superseded: 'Zastąpiona',
} as const;

export const OBSTRUCTION_KIND_LABEL: Record<Obstruction['kind'], string> = {
  blocked: 'Droga zablokowana',
  flooded: 'Zalana droga',
  bridge_out: 'Most wyłączony',
  accident: 'Wypadek',
  debris: 'Gruz na drodze',
};

export const CREDIBILITY_LABEL: Record<Obstruction['level'], string> = {
  unconfirmed: 'niepotwierdzone',
  probable: 'prawdopodobne',
  confirmed: 'potwierdzone',
};

export const VIA_LABEL: Record<Via, string> = {
  local: 'lokalnie',
  server: 'serwer',
  nearby: 'mesh',
  lan: 'sieć lokalna',
  sim: 'symulacja',
  http: 'brama',
};

export const CHANGE_LABEL = { new: 'Nowe', kept: 'Bez zmian', moved: 'Przeniesione' } as const;

export const ALERT_LABEL = { none: 'Bez alertu', warn: 'Ostrzeżenie', critical: 'Krytyczny' } as const;

export const ORDER_KIND_LABEL: Record<Order['kind'], string> = { delivery: 'Dostawa', transfer: 'Przesunięcie' };

/** Kroki osi stanów zlecenia, w kolejności. */
export const ORDER_STEPS = ['Oferta', 'Spedytor', 'Kierowca', 'Odebrano', 'Dostarczono', 'Potwierdzono'] as const;

/** Ile kroków osi jest zakończonych w danym stanie zlecenia. */
export const ORDER_STEPS_DONE: Record<OrderState, number> = {
  unassigned: 0,
  offered: 1,
  awaiting_driver: 2,
  confirmed: 3,
  picked_up: 4,
  delivered: 5,
  closed: 6,
  cancelled: 0,
};

export const CONN_LABEL = {
  connecting: 'Łączenie z serwerem',
  online: 'Połączono',
  offline: 'Brak połączenia',
  mock: 'Dane wzorcowe',
} as const;
