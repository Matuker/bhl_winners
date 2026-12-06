import { CircleQuestionMark, Cpu, Hospital, House, RadioTower, Server, Truck, type LucideIcon } from 'lucide-react';
import type { DeviceInfo, Hop, Via } from '../../api/types';

export type Role = 'facility' | 'sim' | 'resident' | 'unknown' | 'gate' | 'driver' | 'server';

/** Kolumna układu od lewej: placówki → mieszkańcy → kierowcy i bramy → serwer. */
export const ROLE_COLUMN: Record<Role, number> = { facility: 0, sim: 0, resident: 1, unknown: 1, gate: 2, driver: 2, server: 3 };
export const COLUMN_TITLE = ['Placówki', 'Mieszkańcy', 'Kierowcy i bramy', 'Serwer sztabu'];
export const ROLE_ICON: Record<Role, LucideIcon> = {
  facility: Hospital, sim: Cpu, resident: House, unknown: CircleQuestionMark, gate: RadioTower, driver: Truck, server: Server,
};

/**
 * Rola z identyfikatora i etykiety (kontrakt nie ma pola roli). Rodzaj „sim” mówi tylko, że telefon jest
 * symulowany, więc nie rozstrzyga o roli: „Mieszkaniec (Telefon B)” to mieszkaniec. Telefon bez rozpoznanej
 * roli (np. „Telefon 8D69”) traktujemy jak mieszkańca.
 */
export function roleOf(id: string, label: string, kind?: DeviceInfo['kind']): Role {
  if (kind === 'server' || id === 'server') return 'server';
  if (/nieznan/i.test(label) || /fake|unknown/i.test(id)) return 'unknown';
  if (/^sim-/.test(id)) return 'sim';
  if (/^dev-fac/.test(id) || /szpital|schronisk|punkt|magazyn|plac[oó]wk/i.test(label)) return 'facility';
  if (/^dev-res/.test(id) || /mieszka/i.test(label)) return 'resident';
  if (/^dev-gate/.test(id) || /brama/i.test(label)) return 'gate';
  if (/^dev-drv/.test(id) || /kierowc/i.test(label) || /^K\d+\b/.test(label)) return 'driver';
  return 'resident';
}

export type TNode = { id: string; label: string; role: Role };

/** Etykieta węzła bez dopisku rodzaju urządzenia. */
export function nodeLabel(label: string): string {
  return label.replace(/\s*\((telefon|tel\.)\)\s*$/i, '');
}

export const TRANSPORT_LABEL: Record<Via, string> = {
  local: 'lokalnie', server: 'serwer', nearby: 'W pobliżu', lan: 'LAN', sim: 'symulacja', http: 'HTTP',
};
export const isMesh = (v: Via) => v === 'nearby' || v === 'lan' || v === 'sim';

/** Rodzaje zdarzeń z protokołu (nazwy techniczne) po polsku; nieznane pokazujemy bez zmian. */
export const EVENT_KIND_LABEL: Record<string, string> = {
  NeedReported: 'zgłoszenie potrzeby',
  StockReported: 'stan magazynu',
  OrderConfirmed: 'potwierdzenie zlecenia',
  ObstructionReported: 'zgłoszenie utrudnienia',
  PositionReported: 'pozycja pojazdu',
};

export const REJECT_LABEL: Record<string, string> = {
  malformed: 'uszkodzony komunikat',
  unknown_author: 'nieznany autor',
  bad_signature: 'nieważny podpis',
  revoked: 'klucz unieważniony',
  unauthorized: 'brak uprawnień',
  wrong_scope: 'poza zakresem',
  expired: 'wygasły komunikat',
};
/** Przyczyna odrzucenia, gdy dane jej nie niosą (Hop nie ma pola przyczyny). */
export const DEFAULT_REASON = 'bad_signature';

export function rejectText(reason: string): string {
  return `Odrzucono: ${REJECT_LABEL[reason] ?? reason}`;
}

function plural(n: number, one: string, few: string, many: string): string {
  if (n === 1) return one;
  const m10 = n % 10, m100 = n % 100;
  return m10 >= 2 && m10 <= 4 && !(m100 >= 12 && m100 <= 14) ? few : many;
}

const bytesTxt = (n: number) => (n < 1024 ? `${n} B` : `${(n / 1024).toFixed(1).replace('.', ',')} KB`);

export function isContact(h: Hop): boolean {
  return h.events === 0 && h.rejected === 0;
}

/** „zgłoszenie potrzeby · 105 B”; bez próbki: „2 zdarzenia · 164 B”; kontakt bez zmian: „bez zmian · 80 B”. */
export function hopLabel(h: Hop): string {
  if (isContact(h)) return `bez zmian · ${bytesTxt(h.bytes)}`;
  const s = h.sample[0];
  const extra = h.sample.length > 1 ? ` +${h.sample.length - 1}` : '';
  const what = s ? `${EVENT_KIND_LABEL[s.kind] ?? s.kind}${extra}` : `${h.events} ${plural(h.events, 'zdarzenie', 'zdarzenia', 'zdarzeń')}`;
  return `${what} · ${bytesTxt(h.bytes)}`;
}
