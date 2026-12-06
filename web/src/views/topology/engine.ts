import type { DeviceInfo, Hop, Via } from '../../api/types';
import { DEFAULT_REASON, hopLabel, isContact, nodeLabel, rejectText, roleOf, TRANSPORT_LABEL, type TNode } from './model';

/** Najkrótszy odstęp między startami kolejnych przeskoków (wymaganie: co najmniej 600 ms). */
export const MIN_GAP_MS = 650;
export const FLIGHT_MS = 950;
export const REJECT_FLIGHT_MS = 1500;
export const NOTE_MS = 3500;
export const PULSE_MS = 700;
const CLAIM_WINDOW_MS = 5000;
const STANDALONE_DELAY_MS = 2000;
const GHOST_ID = 'ext:unknown';

export type Mode = 'data' | 'contact' | 'reject';
export type Edge = { a: string; b: string; transport: Via; contactOnly: boolean };
export type Flight = {
  id: number; from: string; to: string; mode: Mode; label: string; start: number; dur: number;
  reason?: string; hop?: Hop; impacted: boolean;
};
export type Note = { node: string; text: string; start: number };
export type Pulse = { node: string; start: number; reject: boolean };
export type TimelineRow = { key: number; at_ms: number; text: string; mode: Mode };
export type Counters = { wire: number; raw: number; events: number; rejected: number; contacts: number };

type QItem =
  | { kind: 'hop'; hop: Hop; reason?: string }
  | { kind: 'rej'; reason: string; via: Via; at_ms: number };
type PendingRej = { reason: string; via: Via; at_ms: number; seen: number };

const ZERO: Counters = { wire: 0, raw: 0, events: 0, rejected: 0, contacts: 0 };
const edgeKey = (a: string, b: string) => (a < b ? `${a}|${b}` : `${b}|${a}`);

/** Stan i kolejka animacji widoku topologii (bez Reacta; widok woła tick() w pętli rAF). */
export class Engine {
  nodes = new Map<string, TNode>();
  private deviceIds = new Set<string>();
  edges = new Map<string, Edge>();
  flights: Flight[] = [];
  notes: Note[] = [];
  pulses: Pulse[] = [];
  timeline: TimelineRow[] = [];
  counters: Counters = { ...ZERO };
  private queue: QItem[] = [];
  private pendingRej: PendingRej[] = [];
  private nextStart = 0;
  private seq = 0;
  private lastTo: string | null = null;

  setDevices(devices: DeviceInfo[]): void {
    for (const id of this.deviceIds) if (!this.nodes.has(id)) this.deviceIds.delete(id);
    for (const d of devices) {
      this.deviceIds.add(d.device);
      this.nodes.set(d.device, { id: d.device, label: nodeLabel(d.label), role: roleOf(d.device, d.label, d.kind) });
    }
  }

  private ensureNode(id: string, label: string): void {
    if (!this.nodes.has(id)) this.nodes.set(id, { id, label: nodeLabel(label), role: roleOf(id, label) });
  }

  private addEdge(a: string, b: string, transport: Via, contactOnly: boolean): void {
    const k = edgeKey(a, b);
    const e = this.edges.get(k);
    if (!e) this.edges.set(k, { a, b, transport, contactOnly });
    else { e.transport = transport; e.contactOnly = e.contactOnly && contactOnly; }
  }

  /** Historia sprzed otwarcia widoku: węzły, krawędzie, oś czasu i liczniki (bez animacji). */
  seed(hops: Hop[]): void {
    for (const h of hops) {
      this.ensureNode(h.from, h.from_label);
      this.ensureNode(h.to, h.to_label);
      this.addEdge(h.from, h.to, h.transport, isContact(h));
      this.pushTimeline(h);
      this.counters.wire += h.bytes;
      this.counters.raw += h.raw_bytes;
      this.counters.events += h.events;
      this.counters.rejected += h.rejected;
      if (isContact(h)) this.counters.contacts += 1;
    }
  }

  ingestHop(h: Hop): void {
    this.ensureNode(h.from, h.from_label);
    this.ensureNode(h.to, h.to_label);
    const item: QItem = { kind: 'hop', hop: h };
    if (h.rejected > 0) {
      const i = this.pendingRej.findIndex((p) => p.via === h.transport && Math.abs(p.at_ms - h.at_ms) <= CLAIM_WINDOW_MS);
      if (i >= 0) item.reason = this.pendingRej.splice(i, 1)[0].reason;
    }
    this.insert(item, h.at_ms);
  }

  ingestRejected(r: { reason: string; via: Via; at_ms: number }, nowMs: number): void {
    const waiting = this.queue.find((q) => q.kind === 'hop' && q.hop.rejected > 0 && q.reason === undefined
      && q.hop.transport === r.via && Math.abs(q.hop.at_ms - r.at_ms) <= CLAIM_WINDOW_MS);
    if (waiting && waiting.kind === 'hop') { waiting.reason = r.reason; return; }
    this.pendingRej.push({ ...r, seen: nowMs });
  }

  private insert(item: QItem, at: number): void {
    const t = (q: QItem) => (q.kind === 'hop' ? q.hop.at_ms : q.at_ms);
    let i = this.queue.length;
    while (i > 0 && t(this.queue[i - 1]) > at) i -= 1;
    this.queue.splice(i, 0, item);
  }

  get active(): boolean {
    return this.queue.length > 0 || this.flights.length > 0 || this.notes.length > 0 || this.pulses.length > 0 || this.pendingRej.length > 0;
  }

  clear(): void {
    this.queue = []; this.pendingRej = []; this.flights = []; this.notes = []; this.pulses = [];
    this.timeline = []; this.edges.clear(); this.counters = { ...ZERO }; this.lastTo = null;
    for (const id of [...this.nodes.keys()]) if (!this.deviceIds.has(id)) this.nodes.delete(id);
  }

  tick(now: number): void {
    // Odrzucenia bez pary w raportach przeskoków: osobna animacja.
    for (const p of this.pendingRej.filter((x) => now - x.seen >= STANDALONE_DELAY_MS)) {
      this.pendingRej.splice(this.pendingRej.indexOf(p), 1);
      this.insert({ kind: 'rej', reason: p.reason, via: p.via, at_ms: p.at_ms }, p.at_ms);
    }
    while (this.queue.length > 0 && now >= this.nextStart) {
      const item = this.queue.shift()!;
      if (this.start(item, now)) this.nextStart = now + MIN_GAP_MS;
    }
    for (const f of this.flights) {
      const p = (now - f.start) / f.dur;
      if (f.mode === 'reject' && !f.impacted && p >= 0.5) {
        f.impacted = true;
        const reason = f.reason ?? DEFAULT_REASON;
        this.notes.push({ node: f.to, text: rejectText(reason), start: now });
        this.pulses.push({ node: f.to, start: now, reject: true });
        this.counters.rejected += f.hop ? f.hop.rejected : 1;
      }
    }
    for (const f of this.flights.filter((x) => now - x.start >= x.dur)) this.land(f, now);
    this.flights = this.flights.filter((f) => now - f.start < f.dur);
    this.notes = this.notes.filter((n) => now - n.start < NOTE_MS);
    this.pulses = this.pulses.filter((p) => now - p.start < PULSE_MS);
  }

  private land(f: Flight, now: number): void {
    if (f.mode === 'reject') {
      if (f.hop) { this.counters.wire += f.hop.bytes; this.counters.raw += f.hop.raw_bytes; this.counters.events += f.hop.events; }
      return;
    }
    const h = f.hop!;
    this.counters.wire += h.bytes;
    this.counters.raw += h.raw_bytes;
    this.counters.events += h.events;
    if (f.mode === 'contact') this.counters.contacts += 1;
    this.pulses.push({ node: f.to, start: now, reject: false });
  }

  private start(item: QItem, now: number): boolean {
    if (item.kind === 'rej') {
      const to = item.via === 'http' && this.nodes.has('server') ? 'server' : this.lastTo;
      if (!to) { this.counters.rejected += 1; return false; }
      this.nodes.set(GHOST_ID, { id: GHOST_ID, label: 'Nieznane urządzenie', role: 'unknown' });
      this.addEdge(GHOST_ID, to, item.via, false);
      this.flights.push({ id: this.seq++, from: GHOST_ID, to, mode: 'reject', label: 'odrzucony komunikat',
        start: now, dur: REJECT_FLIGHT_MS, reason: item.reason, impacted: false });
      this.timelineRow(item.at_ms, `Nieznane urządzenie → ${this.nodes.get(to)?.label ?? to} · ${rejectText(item.reason)}`, 'reject');
      return true;
    }
    const h = item.hop;
    this.addEdge(h.from, h.to, h.transport, isContact(h));
    this.lastTo = h.to;
    const rejected = h.rejected > 0;
    const mode: Mode = rejected ? 'reject' : isContact(h) ? 'contact' : 'data';
    this.flights.push({ id: this.seq++, from: h.from, to: h.to, mode, label: hopLabel(h), start: now,
      dur: rejected ? REJECT_FLIGHT_MS : FLIGHT_MS, reason: item.reason, hop: h, impacted: false });
    this.pushTimeline(h, item.reason);
    return true;
  }

  private pushTimeline(h: Hop, reason?: string): void {
    const tail = h.rejected > 0 ? rejectText(reason ?? DEFAULT_REASON) : hopLabel(h);
    const mode: Mode = h.rejected > 0 ? 'reject' : isContact(h) ? 'contact' : 'data';
    this.timelineRow(h.at_ms, `${h.from_label} → ${h.to_label} · ${tail} · ${TRANSPORT_LABEL[h.transport]}`, mode);
  }

  private timelineRow(at_ms: number, text: string, mode: Mode): void {
    this.timeline = [{ key: this.seq++, at_ms, text, mode }, ...this.timeline].slice(0, 10);
  }
}
