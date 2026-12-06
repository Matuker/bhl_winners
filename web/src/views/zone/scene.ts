// Scena animacji „Strefa bez zasięgu” (opis projektu, pkt 7): czysta funkcja czasu.
// scene(t) zależy tylko od t (sekundy), nie ma stanu ani losowości.

export const WORLD = { w: 160, h: 90 } as const;
export const ZONE = { x: 80, y: 45, r: 27 } as const;
export const LOOP_S = 32;

export type ActorKind = 'driver' | 'walker' | 'car' | 'hq';
export type Actor = { id: string; kind: ActorKind; label: string; x: number; y: number; inZone: boolean; online: boolean; visible: boolean };
export type Link = { a: string; b: string; kind: 'mesh' | 'http' };
export type Packet = { id: string; from: string; to: string; x: number; y: number; label: string; progress: number };
export type DriverStatus = 'online' | 'lost' | 'relayed' | 'routed';
export type Scene = { t: number; actors: Actor[]; links: Link[]; packets: Packet[]; status: DriverStatus; caption: string };

type Pt = { x: number; y: number };
type Key = { t: number } & Pt;
type Win = readonly [number, number];

const HQ: Pt = { x: 140, y: 14 };

// Trasy: punkty kluczowe (czas w s, położenie). Poza zakresem pozycja stoi w pierwszym/ostatnim punkcie.
const PATHS = {
  driver: [{ t: 0, x: 8, y: 45 }, { t: 6.5, x: 56, y: 45 }, { t: 10, x: 74, y: 45 }, { t: LOOP_S, x: 74, y: 45 }],
  walker: [{ t: 0, x: 90, y: 100 }, { t: 7, x: 90, y: 100 }, { t: 12, x: 82, y: 53 }, { t: 15, x: 82, y: 53 }, { t: 21, x: 118, y: 24 }, { t: LOOP_S, x: 118, y: 24 }],
  car: [{ t: 0, x: 150, y: 70 }, { t: 24, x: 150, y: 70 }, { t: 28, x: 112, y: 60 }, { t: 30.5, x: 86, y: 52 }, { t: LOOP_S, x: 86, y: 52 }],
} satisfies Record<string, Key[]>;

const ease = (u: number) => (u < 0.5 ? 2 * u * u : 1 - Math.pow(-2 * u + 2, 2) / 2);
const clamp01 = (v: number) => Math.max(0, Math.min(1, v));

function at(path: Key[], t: number): Pt {
  if (t <= path[0].t) return { x: path[0].x, y: path[0].y };
  for (let i = 1; i < path.length; i++) {
    const a = path[i - 1], b = path[i];
    if (t <= b.t) {
      const u = (t - a.t) / (b.t - a.t);
      return { x: a.x + (b.x - a.x) * u, y: a.y + (b.y - a.y) * u };
    }
  }
  const last = path[path.length - 1];
  return { x: last.x, y: last.y };
}

const inZone = (p: Pt) => Math.hypot(p.x - ZONE.x, p.y - ZONE.y) < ZONE.r;

// Okna zdarzeń [od, do) w sekundach.
const W = {
  driverLive: [0, 5.2], // kierowca w zasięgu: łącze HTTP ze sztabem
  report: [12.5, 15], // kierowca -> przechodzień (mesh)
  upload: [21.5, 23.5], // przechodzień poza strefą -> sztab (HTTP)
  order: [24, 26], // sztab -> samochód (HTTP)
  deliver: [29.5, 31.5], // samochód -> kierowca (mesh)
} as const satisfies Record<string, Win>;

const inWin = (w: Win, t: number) => t >= w[0] && t < w[1];
const prog = (w: Win, t: number) => ease(clamp01((t - w[0]) / (w[1] - w[0])));

export function scene(tIn: number): Scene {
  const t = ((tIn % LOOP_S) + LOOP_S) % LOOP_S;
  const pos = { driver: at(PATHS.driver, t), walker: at(PATHS.walker, t), car: at(PATHS.car, t), hq: HQ };
  type Id = keyof typeof pos;
  const mk = (id: Id, kind: ActorKind, label: string, visible = true): Actor => {
    const p = pos[id];
    const z = inZone(p);
    return { id, kind, label, x: p.x, y: p.y, inZone: z, online: kind === 'hq' ? true : !z, visible };
  };
  const actors = [
    mk('hq', 'hq', 'Sztab'),
    mk('driver', 'driver', 'Kierowca'),
    mk('walker', 'walker', 'Przechodzień', t >= 6 && t < 25),
    mk('car', 'car', 'Samochód', t >= 23.5),
  ];

  const links: Link[] = [];
  const packets: Packet[] = [];
  const packet = (id: string, from: Id, to: Id, label: string, w: Win) => {
    const p = prog(w, t), a = pos[from], b = pos[to];
    packets.push({ id, from, to, label, progress: p, x: a.x + (b.x - a.x) * p, y: a.y + (b.y - a.y) * p });
  };

  if (inWin(W.driverLive, t)) links.push({ a: 'driver', b: 'hq', kind: 'http' });
  if (inWin(W.report, t)) { links.push({ a: 'driver', b: 'walker', kind: 'mesh' }); packet('report', 'driver', 'walker', 'Droga zablokowana · 105 B', W.report); }
  if (inWin(W.upload, t)) { links.push({ a: 'walker', b: 'hq', kind: 'http' }); packet('upload', 'walker', 'hq', 'Droga zablokowana · 105 B', W.upload); }
  if (inWin(W.order, t)) { links.push({ a: 'hq', b: 'car', kind: 'http' }); packet('order', 'hq', 'car', 'Objazd · 96 B', W.order); }
  if (inWin(W.deliver, t)) { links.push({ a: 'car', b: 'driver', kind: 'mesh' }); packet('deliver', 'car', 'driver', 'Objazd · 96 B', W.deliver); }

  let status: DriverStatus, caption: string;
  if (t < W.driverLive[1]) {
    status = 'online';
    caption = 'Kierowca jedzie w zasięgu. Sztab widzi jego pozycję.';
  } else if (t < W.upload[0]) {
    status = 'lost';
    caption = t < W.report[0]
      ? 'Kierowca wjechał w strefę bez zasięgu. Sztab traci z nim kontakt.'
      : 'Obok przechodzi człowiek z telefonem. Kierowca przekazuje mu zgłoszenie przez Bluetooth.';
  } else if (t < W.deliver[1]) {
    status = 'relayed';
    caption = t < W.order[0] ? 'Przechodzień wyszedł ze strefy i ma zasięg. Zgłoszenie trafia do sztabu.'
      : t < W.deliver[0] ? 'Sztab odpowiada: nowa trasa jedzie z samochodem w stronę strefy.'
      : 'Samochód mija kierowcę i przekazuje mu trasę.';
  } else {
    status = 'routed';
    caption = 'Kierowca ma nową trasę, choć sam nie miał łączności.';
  }
  return { t, actors, links, packets, status, caption };
}
