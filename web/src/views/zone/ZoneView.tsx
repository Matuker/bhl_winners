import { useEffect, useRef, useState } from 'react';
import { Car, Footprints, Pause, Play, RotateCcw, Server, Truck, type LucideIcon } from 'lucide-react';
import { Button } from '../../ui';
import { LOOP_S, scene, WORLD, ZONE, type ActorKind, type DriverStatus } from './scene';

const KIND_ICON: Record<ActorKind, LucideIcon> = { driver: Truck, walker: Footprints, car: Car, hq: Server };
const STATUS_LABEL: Record<DriverStatus, string> = {
  online: 'Kierowca: w zasięgu',
  lost: 'Kierowca: brak kontaktu',
  relayed: 'Kierowca: informacja w drodze',
  routed: 'Kierowca: ma nową trasę',
};
const STATUS_COLOR: Record<DriverStatus, string> = {
  online: 'var(--color-ok)', lost: 'var(--color-critical)', relayed: 'var(--color-warn)', routed: 'var(--color-ok)',
};
const R = 4.2;

/** Animacja z opisu projektu: kropka wjeżdża w strefę bez zasięgu, a ludzie i pojazdy przenoszą informację w obie strony. */
export function ZoneView() {
  const [t, setT] = useState(0);
  const [playing, setPlaying] = useState(true);
  const tRef = useRef(0);

  useEffect(() => {
    if (!playing) return;
    let raf = 0, last = performance.now();
    const tick = (n: number) => {
      tRef.current = (tRef.current + (n - last) / 1000) % LOOP_S;
      last = n;
      setT(tRef.current);
      raf = requestAnimationFrame(tick);
    };
    raf = requestAnimationFrame(tick);
    return () => cancelAnimationFrame(raf);
  }, [playing]);

  const s = scene(t);
  const byId = new Map(s.actors.map((a) => [a.id, a]));
  return (
    <div className="flex h-full flex-col gap-3 p-4">
      <div className="flex items-center justify-between gap-4">
        <div>
          <div className="text-[13px] font-semibold tracking-wide text-muted uppercase">Strefa bez zasięgu</div>
          <div className="mt-1 text-lg font-medium" aria-live="polite">{s.caption}</div>
        </div>
        <div className="flex items-center gap-3">
          <span className="flex items-center gap-2 text-sm" style={{ color: STATUS_COLOR[s.status] }}>
            <span className="inline-block size-2 rounded-full" style={{ background: STATUS_COLOR[s.status] }} />
            {STATUS_LABEL[s.status]}
          </span>
          <Button icon={playing ? Pause : Play} onClick={() => setPlaying((p) => !p)}>{playing ? 'Wstrzymaj' : 'Odtwórz'}</Button>
          <Button icon={RotateCcw} onClick={() => { tRef.current = 0; setT(0); }}>Od początku</Button>
        </div>
      </div>
      <div className="min-h-0 flex-1 rounded-lg border border-line bg-surface">
        <svg viewBox={`0 0 ${WORLD.w} ${WORLD.h}`} className="block h-full w-full select-none" fontFamily="var(--font-sans)" role="img" aria-label="Schemat strefy bez zasięgu">
          <circle cx={ZONE.x} cy={ZONE.y} r={ZONE.r} fill="var(--color-critical)" fillOpacity={0.08} stroke="var(--color-critical)" strokeWidth={0.4} strokeDasharray="2 1.6" />
          <text x={ZONE.x} y={ZONE.y - ZONE.r - 2} textAnchor="middle" fontSize={3} fontWeight={600} fill="var(--color-critical)">BRAK ZASIĘGU</text>
          {s.links.map((l) => {
            const a = byId.get(l.a), b = byId.get(l.b);
            if (!a || !b) return null;
            return (
              <line key={`${l.a}-${l.b}`} x1={a.x} y1={a.y} x2={b.x} y2={b.y} stroke="var(--color-accent)" strokeWidth={0.5}
                strokeDasharray={l.kind === 'mesh' ? '2 1.4' : undefined} />
            );
          })}
          {s.actors.filter((a) => a.visible).map((a) => {
            const color = a.kind === 'hq' ? 'var(--color-text)' : a.online ? 'var(--color-ok)' : 'var(--color-critical)';
            const I = KIND_ICON[a.kind];
            return (
              <g key={a.id}>
                <circle cx={a.x} cy={a.y} r={R} fill="var(--color-surface-2)" stroke={color} strokeWidth={0.5} />
                <g transform={`translate(${a.x - 2.4},${a.y - 2.4}) scale(0.2)`} style={{ color: 'var(--color-text)' }}><I size={24} strokeWidth={1.75} /></g>
                <text x={a.x} y={a.y + R + 3.2} textAnchor="middle" fontSize={2.8} fontWeight={600} fill="var(--color-text)">{a.label}</text>
              </g>
            );
          })}
          {s.packets.map((p) => (
            <g key={p.id}>
              <circle cx={p.x} cy={p.y} r={1.3} fill="var(--color-accent)" />
              <text x={Math.max(22, Math.min(WORLD.w - 22, p.x))} y={p.y - 3} textAnchor="middle" fontSize={2.6} fontWeight={600} fill="var(--color-accent)">{p.label}</text>
            </g>
          ))}
        </svg>
      </div>
    </div>
  );
}
