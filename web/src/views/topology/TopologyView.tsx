import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react';
import { useLocation } from 'react-router-dom';
import { Ban, Eraser } from 'lucide-react';
import { Button, fmtBytes, fmtClock, Icon } from '../../ui';
import { useStore } from '../../store';
import type { Hop, Stats } from '../../api/types';
import { Engine, NOTE_MS, PULSE_MS, type Flight } from './engine';
import { COLUMN_TITLE, ROLE_COLUMN, ROLE_ICON, isMesh, type TNode } from './model';
import { DEMO_DEVICES, DEMO_STATS, startDemo } from './demo';

const ACCENT = 'var(--color-accent)';
const RED = 'var(--color-critical)';
const MUTED = 'var(--color-muted)';
const TEXT = 'var(--color-text)';

type P = { x: number; y: number };
const lerp = (a: P, b: P, t: number): P => ({ x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t });
const easeInOut = (t: number) => (t < 0.5 ? 2 * t * t : 1 - Math.pow(-2 * t + 2, 2) / 2);
const clamp = (v: number, lo: number, hi: number) => Math.max(lo, Math.min(hi, v));

/** Dzieli etykietę na najwyżej dwie linie. */
function wrap(label: string, max = 16): string[] {
  if (label.length <= max) return [label];
  const words = label.split(' ');
  let best = 0, bestDiff = Infinity;
  for (let i = 1; i < words.length; i++) {
    const d = Math.abs(words.slice(0, i).join(' ').length - words.slice(i).join(' ').length);
    if (d < bestDiff) { best = i; bestDiff = d; }
  }
  return best === 0 ? [label] : [words.slice(0, best).join(' '), words.slice(best).join(' ')];
}

function layout(nodes: TNode[], w: number, h: number, s: number): Map<string, P> {
  const pad = Math.max(90, 150 * s), top = 100 * s, bottom = h - 70 * s;
  const cols: TNode[][] = [[], [], [], []];
  for (const n of nodes) cols[ROLE_COLUMN[n.role]].push(n);
  const pos = new Map<string, P>();
  cols.forEach((col, ci) => {
    col.sort((a, b) => a.label.localeCompare(b.label, 'pl') || a.id.localeCompare(b.id));
    const x = pad + (ci / 3) * (w - 2 * pad);
    col.forEach((n, i) => pos.set(n.id, { x, y: top + ((i + 0.5) * (bottom - top)) / col.length }));
  });
  return pos;
}

function Tag({ x, y, text, color, size, solid }: { x: number; y: number; text: string; color: string; size: number; solid: boolean }) {
  const w = text.length * size * 0.58 + size * 1.2, h = size * 1.7;
  return (
    <g>
      {solid && <rect x={x - w / 2} y={y - h / 2} width={w} height={h} rx={4} fill="var(--color-surface)" stroke={color} strokeWidth={1} />}
      <text x={x} y={y} textAnchor="middle" dominantBaseline="central" fill={color} fontSize={size} fontWeight={solid ? 600 : 500}>{text}</text>
    </g>
  );
}

type Box = { x0: number; x1: number; y0: number; y1: number };

/** Prostokąty podpisów węzłów (pod kółkiem): etykiety lotu ich nie przykrywają. */
function labelBoxes(nodes: { id: string; label: string }[], pos: Map<string, P>, s: number): Box[] {
  const R = 34 * s, fs = Math.max(14, 22 * s), lh = Math.max(16, 26 * s);
  return nodes.flatMap((n) => {
    const p = pos.get(n.id);
    if (!p) return [];
    const lines = wrap(n.label);
    const w = Math.max(...lines.map((l) => l.length)) * fs * 0.6;
    return [{ x0: p.x - w / 2, x1: p.x + w / 2, y0: p.y + R + 26 * s - fs, y1: p.y + R + 26 * s + (lines.length - 1) * lh + fs * 0.4 }];
  });
}

function FlightMark({ f, now, a, b, s, width, boxes }: { f: Flight; now: number; a: P; b: P; s: number; width: number; boxes: Box[] }) {
  const R = 34 * s + 6;
  const d = Math.hypot(b.x - a.x, b.y - a.y) || 1;
  const u = { x: (b.x - a.x) / d, y: (b.y - a.y) / d };
  const A = { x: a.x + u.x * R, y: a.y + u.y * R }, B = { x: b.x - u.x * R, y: b.y - u.y * R };
  const p = clamp((now - f.start) / f.dur, 0, 1);
  let frac: number;
  if (f.mode === 'reject') frac = p < 0.5 ? Math.pow(p / 0.5, 2) : 1 - 0.4 * (1 - Math.pow(1 - (p - 0.5) / 0.5, 2));
  else frac = easeInOut(p);
  const pt = lerp(A, B, frac);
  const size = Math.max(f.mode === 'contact' ? 12 : 14, (f.mode === 'contact' ? 16 : 22) * s);
  const lx = clamp(pt.x, size * 6, width - size * 6);
  let ly = pt.y - 26 * s;
  {
    // Etykieta lotu nie może nachodzić na podpis węzła: gdy nachodzi, spada pod ten podpis.
    const tw = (f.label.length * size * 0.58 + size * 1.2) / 2, th = size * 0.9;
    const cy = f.mode === 'contact' ? ly + 6 * s : ly;
    for (const bx of boxes) {
      if (lx - tw < bx.x1 && lx + tw > bx.x0 && cy - th < bx.y1 && cy + th > bx.y0) ly += bx.y1 + th + 4 - cy;
    }
  }
  if (f.mode === 'contact') {
    return (
      <g>
        <circle cx={pt.x} cy={pt.y} r={5 * s} fill="none" stroke={MUTED} strokeWidth={1.5 * s} />
        <Tag x={lx} y={ly + 6 * s} text={f.label} color={MUTED} size={size} solid={false} />
      </g>
    );
  }
  const color = f.mode === 'reject' ? RED : ACCENT;
  return (
    <g>
      <circle cx={pt.x} cy={pt.y} r={9 * s} fill={color} />
      {(f.mode === 'data' || p < 0.5) && <Tag x={lx} y={ly} text={f.label} color={color} size={size} solid />}
    </g>
  );
}

function Topology({ engine, now, w, h }: { engine: Engine; now: number; w: number; h: number }) {
  const nodes = [...engine.nodes.values()];
  const perCol = [0, 0, 0, 0];
  for (const n of nodes) perCol[ROLE_COLUMN[n.role]] += 1;
  const s = clamp(Math.min(w / 1920, h / 640, (h - 170) / (Math.max(...perCol, 1) * 125)), 0.4, 1.6);
  const R = 34 * s;
  const pos = layout(nodes, w, h, s);
  const active = new Map<string, Flight>();
  for (const f of engine.flights) active.set([f.from, f.to].sort().join('|'), f);
  const pulses = engine.pulses;
  const boxes = labelBoxes(nodes, pos, s);
  const empty = engine.edges.size === 0 && engine.flights.length === 0;
  return (
    <svg width={w} height={h} className="block select-none" fontFamily="var(--font-sans)">
      {COLUMN_TITLE.map((t, i) => (
        <text key={t} x={Math.max(90, 150 * s) + (i / 3) * (w - 2 * Math.max(90, 150 * s))} y={34 * s} textAnchor="middle" fill={MUTED} fontSize={Math.max(12, 16 * s)} fontWeight={600} letterSpacing={2 * s}>
          {t.toUpperCase()}
        </text>
      ))}
      {[...engine.edges.entries()].map(([k, e]) => {
        const a = pos.get(e.a), b = pos.get(e.b);
        if (!a || !b) return null;
        const live = active.has(k);
        return (
          <line key={k} x1={a.x} y1={a.y} x2={b.x} y2={b.y} stroke={live ? ACCENT : MUTED}
            strokeOpacity={live ? 1 : e.contactOnly ? 0.3 : 0.55} strokeWidth={(live ? 3 : 2) * s}
            strokeDasharray={isMesh(e.transport) ? `${10 * s} ${8 * s}` : undefined} />
        );
      })}
      {nodes.map((n) => {
        const p = pos.get(n.id)!;
        const pulse = pulses.find((x) => x.node === n.id);
        const lines = wrap(n.label);
        return (
          <g key={n.id}>
            <circle cx={p.x} cy={p.y} r={R} fill="var(--color-surface)" stroke={MUTED} strokeOpacity={0.7} strokeWidth={2 * s}
              strokeDasharray={n.role === 'unknown' ? `${5 * s} ${5 * s}` : undefined} />
            <g transform={`translate(${p.x - R * 0.55},${p.y - R * 0.55})`} style={{ color: TEXT }}>
              {(() => { const I = ROLE_ICON[n.role]; return <I size={R * 1.1} strokeWidth={1.75} />; })()}
            </g>
            {pulse && (() => {
              const k = clamp((now - pulse.start) / PULSE_MS, 0, 1);
              return <circle cx={p.x} cy={p.y} r={R + 4 * s + k * 14 * s} fill="none" stroke={pulse.reject ? RED : ACCENT} strokeWidth={3 * s} strokeOpacity={1 - k} />;
            })()}
            <text x={p.x} y={p.y + R + 26 * s} textAnchor="middle" fill={TEXT} fontSize={Math.max(14, 22 * s)} fontWeight={600}>
              {lines.map((l, i) => <tspan key={i} x={p.x} dy={i === 0 ? 0 : Math.max(16, 26 * s)}>{l}</tspan>)}
            </text>
          </g>
        );
      })}
      {engine.flights.map((f) => {
        const a = pos.get(f.from), b = pos.get(f.to);
        return a && b ? <FlightMark key={f.id} f={f} now={now} a={a} b={b} s={s} width={w} boxes={boxes} /> : null;
      })}
      {engine.notes.map((n, i) => {
        const p = pos.get(n.node);
        if (!p) return null;
        const age = now - n.start;
        const op = age > NOTE_MS - 600 ? Math.max(0, (NOTE_MS - age) / 600) : 1;
        return (
          <g key={i} opacity={op}>
            <Tag x={clamp(p.x, 170 * s, w - 170 * s)} y={p.y - R - 26 * s} text={n.text} color={RED} size={Math.max(14, 22 * s)} solid />
          </g>
        );
      })}
      {empty && (
        <text x={w / 2} y={h / 2} textAnchor="middle" fill={MUTED} fontSize={24 * s}>Czekam na pierwszy przeskok</text>
      )}
    </svg>
  );
}

function bigParts(n: number): [string, string] {
  const t = fmtBytes(Math.round(n));
  const i = t.lastIndexOf(' ');
  return [t.slice(0, i), t.slice(i + 1)];
}

function Big({ label, sub, value, accent, size }: { label: string; sub: string; value: [string, string] | string; accent?: boolean; size: 'lg' | 'md' }) {
  const [num, unit] = typeof value === 'string' ? [value, ''] : value;
  const fs = size === 'lg' ? 'clamp(40px,4.4vw,88px)' : 'clamp(28px,3vw,60px)';
  return (
    <div className={`flex min-w-0 flex-1 flex-col justify-between rounded-lg border bg-surface px-5 py-3 ${accent ? 'border-accent' : 'border-line'}`}>
      <div className="text-[clamp(12px,0.95vw,18px)] font-semibold tracking-[0.1em] text-muted uppercase">{label}</div>
      <div className={`leading-none font-semibold ${accent ? 'text-accent' : 'text-text'}`} style={{ fontSize: fs }}>
        {num}
        {unit && <span className="ml-2 text-[0.45em] font-medium text-muted">{unit}</span>}
      </div>
      <div className="min-h-5 text-[clamp(12px,0.95vw,18px)] text-muted">{sub}</div>
    </div>
  );
}

function Counters({ engine, stats, demo }: { engine: Engine; stats: Stats | null; demo: boolean }) {
  const c = engine.counters;
  const json = stats && stats.raw_bytes > 0 ? (c.raw * stats.json_equiv_bytes) / stats.raw_bytes : null;
  const saved = json && json > 0 ? Math.round((1 - c.wire / json) * 100) : null;
  const rejTotal = stats ? Object.values(stats.rejected).reduce((a, b) => a + b, 0) : 0;
  const total = (n: number | undefined) => (!demo && n ? `na serwerze łącznie: ${n}` : ' ');
  return (
    <div className="flex shrink-0 gap-3 px-4 pt-4">
      <Big size="lg" accent label="Na łączu" value={bigParts(c.wire)}
        sub={saved !== null ? `po kompresji · oszczędność ${saved} % względem JSON` : 'po kompresji'} />
      <Big size="lg" label="Przed kompresją" value={bigParts(c.raw)} sub="rozmiar surowych zdarzeń" />
      <Big size="lg" label="Odpowiednik w JSON" value={json === null ? '—' : bigParts(json)} sub="szacunek ze stosunku z serwera" />
      <Big size="md" label="Zdarzenia" value={String(c.events)} sub={total(stats?.events_total)} />
      <Big size="md" label="Odrzucone" value={String(c.rejected)} sub={total(rejTotal)} />
      <Big size="md" label="Bez zmian" value={String(c.contacts)} sub="kontakty tylko ze skrótem stanu" />
    </div>
  );
}

function Timeline({ engine, onClear }: { engine: Engine; onClear: () => void }) {
  const rows = engine.timeline;
  return (
    <section className="shrink-0 px-4 pt-3 pb-4">
      <div className="mb-2 flex items-center justify-between">
        <h2 className="text-[clamp(12px,0.95vw,18px)] font-semibold tracking-[0.1em] text-muted uppercase">Ostatnie przeskoki</h2>
        <div className="flex items-center gap-4">
          <span className="text-[13px] text-muted">F: pełny ekran</span>
          <Button size="sm" icon={Eraser} onClick={onClear}>Wyczyść</Button>
        </div>
      </div>
      <ol className="grid grid-flow-col grid-cols-2 grid-rows-5 gap-x-8 gap-y-0.5 text-[clamp(13px,1.05vw,20px)] leading-snug">
        {Array.from({ length: 10 }, (_, i) => rows[i]).map((r, i) =>
          r ? (
            <li key={r.key} className={`flex min-w-0 gap-3 ${r.mode === 'reject' ? 'text-critical' : r.mode === 'contact' ? 'text-muted' : 'text-text'}`}>
              <span className="num shrink-0 text-muted">{fmtClock(r.at_ms)}</span>
              {r.mode === 'reject' && <Icon icon={Ban} size={16} className="mt-1 shrink-0" />}
              <span className="truncate">{r.text}</span>
            </li>
          ) : <li key={`e${i}`} className="text-transparent">·</li>)}
      </ol>
    </section>
  );
}

export function TopologyView() {
  const demo = new URLSearchParams(useLocation().search).get('demo') === '1';
  const engine = useMemo(() => new Engine(), []);
  const [now, setNow] = useState(0);
  const [full, setFull] = useState(false);
  const [size, setSize] = useState({ w: 0, h: 0 });
  const box = useRef<HTMLDivElement>(null);
  const raf = useRef(0);
  const seenHops = useRef(new WeakSet<Hop>());
  const rejSeen = useRef<number | null>(null);

  const devices = useStore((st) => st.state?.devices);
  const stateStats = useStore((st) => st.state?.stats ?? null);
  const stats = demo ? DEMO_STATS : stateStats;

  const kick = useCallback(() => {
    if (raf.current) return;
    const loop = () => {
      const t = performance.now();
      engine.tick(t);
      setNow(t);
      raf.current = engine.active ? requestAnimationFrame(loop) : 0;
    };
    raf.current = requestAnimationFrame(loop);
  }, [engine]);

  useEffect(() => () => { cancelAnimationFrame(raf.current); raf.current = 0; }, []);

  useEffect(() => {
    engine.setDevices(demo ? DEMO_DEVICES : devices ?? []);
    setNow(performance.now());
  }, [engine, demo, devices]);

  // Przeskoki i odrzucenia z magazynu (poza trybem demo).
  useEffect(() => {
    if (demo) return;
    const sync = () => {
      const { hops, rejectedLog } = useStore.getState();
      const fresh = hops.filter((h) => !seenHops.current.has(h));
      if (rejSeen.current === null) {
        engine.seed(fresh);
        rejSeen.current = rejectedLog.length;
      } else {
        for (const h of fresh) engine.ingestHop(h);
        if (rejectedLog.length < rejSeen.current) rejSeen.current = 0;
        for (const r of rejectedLog.slice(rejSeen.current)) engine.ingestRejected(r as { reason: string; via: Hop['transport']; at_ms: number }, performance.now());
        rejSeen.current = rejectedLog.length;
      }
      for (const h of fresh) seenHops.current.add(h);
      kick();
    };
    sync();
    return useStore.subscribe(sync);
  }, [engine, demo, kick]);

  useEffect(() => {
    if (!demo) return;
    return startDemo((batch) => { for (const h of batch) engine.ingestHop(h); kick(); });
  }, [engine, demo, kick]);

  useLayoutEffect(() => {
    const el = box.current;
    if (!el) return;
    const ro = new ResizeObserver(() => setSize({ w: Math.floor(el.clientWidth), h: Math.floor(el.clientHeight) }));
    ro.observe(el);
    setSize({ w: Math.floor(el.clientWidth), h: Math.floor(el.clientHeight) });
    return () => ro.disconnect();
  }, []);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if ((e.key !== 'f' && e.key !== 'F') || e.ctrlKey || e.metaKey || e.altKey) return;
      const t = e.target as HTMLElement | null;
      if (t && /^(INPUT|TEXTAREA|SELECT)$/.test(t.tagName)) return;
      setFull((v) => {
        if (!v) document.documentElement.requestFullscreen?.().catch(() => undefined);
        else if (document.fullscreenElement) void document.exitFullscreen().catch(() => undefined);
        return !v;
      });
    };
    const onFs = () => { if (!document.fullscreenElement) setFull(false); };
    window.addEventListener('keydown', onKey);
    document.addEventListener('fullscreenchange', onFs);
    return () => { window.removeEventListener('keydown', onKey); document.removeEventListener('fullscreenchange', onFs); };
  }, []);

  const clear = () => {
    engine.clear();
    useStore.getState().clearHops();
    kick();
    setNow(performance.now());
  };

  return (
    <div className={`flex flex-col bg-bg ${full ? 'fixed inset-0 z-50' : 'h-full'}`}>
      <Counters engine={engine} stats={stats} demo={demo} />
      <div ref={box} className="min-h-0 flex-1 overflow-hidden">
        {size.w > 0 && size.h > 0 && <Topology engine={engine} now={now} w={size.w} h={size.h} />}
      </div>
      <Timeline engine={engine} onClear={clear} />
    </div>
  );
}
