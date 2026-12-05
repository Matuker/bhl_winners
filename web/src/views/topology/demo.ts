import type { DeviceInfo, Hop, Stats, Via } from '../../api/types';

/** Dane demonstracyjne (`?demo=1`): bogatsza sekwencja niż mocks/hops.json, z raportami hurtem i fałszywkami. */
const RAW_DEVICES: [string, string, DeviceInfo['kind']][] = [
  ['server', 'Serwer sztabu', 'server'],
  ['dev-fac-1', 'Szpital Praski', 'phone'], ['dev-fac-3', 'Punkt pomocy Wola', 'phone'], ['dev-fac-6', 'Schronienie Torwar', 'phone'],
  ['dev-res-17', 'Mieszkaniec 17', 'phone'], ['dev-res-21', 'Mieszkaniec 21', 'phone'], ['dev-res-8', 'Mieszkaniec 8', 'phone'],
  ['dev-gate-2', 'Brama K2', 'phone'], ['dev-gate-5', 'Brama K5', 'phone'], ['dev-drv-4', 'K4 · Ewa Kamińska', 'phone'],
  ['dev-fake-1', 'Nieznane urządzenie', 'phone'],
];
export const DEMO_DEVICES: DeviceInfo[] = RAW_DEVICES.map(([device, label, kind]) => ({ device, label, kind, last_seen_ms: 0 }));

/** Stosunek JSON/przed kompresją jak w mocks/state.json. */
export const DEMO_STATS: Stats = {
  events_total: 0, bytes_in: 0, bytes_out: 0, raw_bytes: 142330, json_equiv_bytes: 391200,
  rejected: { malformed: 0, unknown_author: 0, bad_signature: 0, revoked: 0, unauthorized: 0, wrong_scope: 0, expired: 0 },
};

const KINDS = ['NeedReported', 'StockReported', 'OrderConfirmed', 'ObstructionReported', 'PositionReported'];
const label = (id: string) => DEMO_DEVICES.find((d) => d.device === id)?.label ?? id;

type Opt = { kind?: string; events?: number; bytes?: number; rejected?: number; n?: number };

function hop(from: string, to: string, transport: Via, at: number, o: Opt): Hop {
  const events = o.events ?? 1;
  const bytes = o.bytes ?? 80 + events * 25;
  const kind = o.kind ?? KINDS[0];
  return {
    from, to, from_label: label(from), to_label: label(to), transport, bytes,
    raw_bytes: events === 0 ? bytes : Math.round(bytes * 2.5),
    events, rejected: o.rejected ?? 0, at_ms: at,
    sample: events === 0 ? [] : Array.from({ length: Math.min(events, 2) }, (_, i) => ({ ref: `N-${100 + (o.n ?? 0) + i}`, kind, bytes: Math.round(bytes / events) })),
  };
}

/** Co 4,5 s „łańcuch” placówka → mieszkaniec → brama → serwer (raporty hurtem); co 3. runda kontakt bez zmian, co 4. fałszywka. */
export function startDemo(emit: (h: Hop[]) => void): () => void {
  let round = 0;
  const run = () => {
    const t = Date.now();
    const fac = ['dev-fac-1', 'dev-fac-3', 'dev-fac-6'][round % 3];
    const res = ['dev-res-17', 'dev-res-21', 'dev-res-8'][round % 3];
    const gate = round % 2 ? 'dev-gate-5' : 'dev-gate-2';
    const kind = KINDS[round % KINDS.length];
    const events = round % 3 === 2 ? 3 : 1;
    const batch: Hop[] = [
      hop(fac, res, 'nearby', t, { kind, events, n: round }),
      hop(res, gate, round % 4 === 1 ? 'lan' : 'nearby', t + 100, { kind, events, n: round }),
      hop(gate, 'server', 'http', t + 200, { kind, events, bytes: 25 + 80 * events, n: round }),
    ];
    if (round % 3 === 0) batch.push(hop('server', gate, 'http', t + 300, { events: 0, bytes: 80 }));
    if (round % 4 === 3) batch.push(hop('dev-fake-1', gate, 'nearby', t + 400, { kind: 'NeedReported', rejected: 1, n: 900 + round }));
    if (round % 5 === 4) batch.push(hop(gate, 'dev-drv-4', 'nearby', t + 500, { kind: 'OrderConfirmed', events: 2, n: round }));
    emit(batch);
    round += 1;
  };
  const first = window.setTimeout(run, 0);
  const id = window.setInterval(run, 4500);
  return () => { window.clearTimeout(first); window.clearInterval(id); };
}
