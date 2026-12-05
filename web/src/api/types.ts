// KONTRAKT — kopia docs/spec/05-serwer-api.md, sekcja 4. Zmienia wyłącznie orkiestrator.
// Struktury Rust (sz-domain::dto) serializują się dokładnie do tego kształtu.

export type Id = number;
export type Product = 'water' | 'food' | 'meds' | 'fuel' | 'blankets' | 'generator';
export type Urgency = 'critical' | 'high' | 'normal' | 'low';
export type Via = 'local' | 'server' | 'nearby' | 'lan' | 'sim' | 'http';

/** Wiek i źródło — obowiązkowe przy każdej informacji pokazywanej użytkownikowi. */
export type Info = { at_ms: number; author: string; author_label: string; via: Via; via_label?: string };

export type State = {
  rev: number; now_ms: number; scenario: { name: string; bbox: [number, number, number, number] };
  products: { product: Product; label: string; unit_label: string }[];
  sites: Site[]; needs: Need[]; orders: Order[]; offers: Offer[];
  carriers: Carrier[]; vehicles: Vehicle[];
  stock: StockRow[]; forecasts: Forecast[]; obstructions: Obstruction[];
  plan: PlanDraft | null; feed: FeedItem[]; devices: DeviceInfo[]; stats: Stats;
  enrollments: Enrollment[];
  /** Komunikaty sztabu od najnowszego (najwyżej 20). */
  announcements: { text: string; alarm: boolean; info: Info }[];
};
export type Enrollment = { code: string; label: string; author: string; requested_at_ms: number };

export type Site = { id: Id; kind: 'hospital' | 'aid_point' | 'shelter' | 'water_point' | 'warehouse';
  name: string; lat: number; lon: number; contact?: string;
  status?: { avail: 'open' | 'limited' | 'full' | 'closed'; lacking: Product[]; note?: string; free_places?: number; info: Info } };

export type Need = { id: string; site_id: Id; product: Product; qty: number; lasts_min: number; life_threat: boolean;
  depletes_at_ms: number; urgency: Urgency; state: 'open' | 'ordered' | 'delivered' | 'superseded';
  order_id?: Id; note?: string; info: Info; bytes: number };

export type OrderState = 'unassigned' | 'offered' | 'awaiting_driver' | 'confirmed' | 'picked_up'
  | 'delivered' | 'closed' | 'cancelled';
export type Order = { id: Id; version: number; kind: 'delivery' | 'transfer'; need_id?: string; product: Product; qty: number;
  from_site?: Id; to_site: Id; deadline_ms: number; urgency: Urgency; state: OrderState;
  vehicle_id?: Id; carrier_id?: Id; offer_id?: Id; why?: string; eta_ms?: number;
  waiting_since_ms?: number; can_duplicate: boolean; duplicate_pending: boolean;
  history: { at_ms: number; text: string }[] };

export type Offer = { id: Id; order_id: Id; carrier_id: Id; vehicle_id: Id; from_site: Id;
  issued_at_ms: number; expires_at_ms: number; state: 'pending' | 'accepted' | 'rejected' | 'expired'; why: string };

export type Carrier = { id: Id; name: string };
export type Vehicle = { id: Id; carrier_id: Id; name: string; driver_name: string; capacity: number; available: boolean;
  pos?: { lat: number; lon: number; info: Info }; last_contact_ms?: number;
  queue: Id[]; pending: Id[]; route?: [number, number][] };

export type StockRow = { site_id: Id; product: Product; qty: number; reserved: number; available: number; info: Info };
export type Forecast = { subject: 'warehouse' | 'facility'; site_id: Id; product: Product;
  depletes_at_ms: number | null; rate_per_h: number; series: [number, number][];
  alert: 'none' | 'warn' | 'critical'; hint?: string };

export type Obstruction = { edge_id: number; kind: 'blocked' | 'flooded' | 'bridge_out' | 'accident' | 'debris';
  lat: number; lon: number; line: [number, number][]; credibility: number;
  level: 'unconfirmed' | 'probable' | 'confirmed'; confirmations: number; denials: number;
  expires_at_ms: number; blocks_routing: boolean; info: Info };

export type PlanDraft = { id: number; computed_at_ms: number; elapsed_ms: number; iterations: number; cost: number;
  trigger: string; items: PlanItem[]; unassigned: { key: string; reason: string }[];
  routes: { vehicle_id: Id; line: [number, number][]; stops: { key: string; kind: 'pickup' | 'dropoff'; site_id: Id; eta_ms: number }[] }[] };
export type PlanItem = { key: string; order_id?: Id; need_id?: string; product: Product; qty: number;
  to_site: Id; from_site: Id; vehicle_id: Id; carrier_id: Id; eta_ms: number; late_min: number;
  why: string; change: 'new' | 'kept' | 'moved'; frozen: boolean; approved: boolean };

export type FeedItem = { id: number; at_ms: number; level: 'info' | 'warn' | 'alert'; text: string; ref?: string };
export type DeviceInfo = { device: string; label: string; kind: 'server' | 'phone' | 'sim'; last_seen_ms: number };
/** bytes_* = na łączu (po kompresji); raw_bytes = przed kompresją; json_equiv_bytes = gdyby to był JSON. */
export type Stats = { events_total: number; bytes_in: number; bytes_out: number; raw_bytes: number; json_equiv_bytes: number;
  rejected: { malformed: number; unknown_author: number; bad_signature: number; revoked: number;
              unauthorized: number; wrong_scope: number; expired: number } };

export type Hop = { from: string; to: string; from_label: string; to_label: string; transport: Via;
  bytes: number; raw_bytes: number; events: number; rejected: number; at_ms: number;
  sample: { ref: string; kind: string; bytes: number }[] };

export type WsMsg = { t: 'state'; state: State } | { t: 'hop'; hop: Hop } | { t: 'rejected'; reason: string; via: Via; at_ms: number };

// ── Uzupełnienia kontraktu (5.12, po fali 0) ──

/**
 * Kolejność współrzędnych we wszystkich polach `line`, `route`, `series` z punktami mapy: [lat, lon].
 * `Obstruction.credibility` jest w skali 0..1 (progi: 0.5 blokuje trasy, 0.75 prawdopodobne, 0.85 potwierdzone).
 */
export type LatLon = [number, number];

/** Odpowiedź `GET /api/stock/sources`: magazyny z dostępnym towarem, posortowane czasem dojazdu do celu. */
export type StockSource = { site_id: Id; name: string; available: number; travel_s: number; suggested: boolean };

/** Pozycja zatwierdzona przez serwer (klucz pozycji planu; serwer dodaje też identyfikatory zlecenia i oferty). */
export type ApprovedItem = { key: string };
/** Pozycja odrzucona przy zatwierdzaniu, z powodem po polsku. */
export type RefusedItem = { key: string; reason: string };
/** Wynik zatwierdzenia: sukces niesie listy zatwierdzonych i odrzuconych (część pozycji może być odrzucona). */
export type ApproveResult =
  | { ok: true; approved: ApprovedItem[]; refused: RefusedItem[] }
  | { ok: false; error: string; message: string };
