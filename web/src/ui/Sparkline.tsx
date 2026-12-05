type Tone = 'accent' | 'warn' | 'critical' | 'muted';
const STROKE: Record<Tone, string> = {
  accent: 'var(--color-accent)',
  warn: 'var(--color-warn)',
  critical: 'var(--color-critical)',
  muted: 'var(--color-muted)',
};

/** Mini-wykres prognozy (SVG). Seria: pary [czas_ms, wartość]. */
export function Sparkline({ series, width = 96, height = 24, tone = 'accent', label }: {
  series: [number, number][]; width?: number; height?: number; tone?: Tone; label?: string;
}) {
  if (series.length < 2) return <svg width={width} height={height} role="img" aria-label={label ?? 'brak serii'} />;
  const xs = series.map((p) => p[0]);
  const ys = series.map((p) => p[1]);
  const x0 = Math.min(...xs), x1 = Math.max(...xs);
  const y1 = Math.max(...ys, 1e-9);
  const pad = 2;
  const sx = (x: number) => pad + ((x - x0) / Math.max(1, x1 - x0)) * (width - 2 * pad);
  const sy = (y: number) => height - pad - (y / y1) * (height - 2 * pad);
  const pts = series.map(([x, y]) => `${sx(x).toFixed(1)},${sy(y).toFixed(1)}`).join(' ');
  const last = series[series.length - 1];
  return (
    <svg width={width} height={height} role="img" aria-label={label ?? 'prognoza'}>
      <line x1={pad} x2={width - pad} y1={height - pad} y2={height - pad} stroke="var(--color-line)" strokeWidth={1} />
      <polyline points={pts} fill="none" stroke={STROKE[tone]} strokeWidth={1.5} strokeLinejoin="round" strokeLinecap="round" />
      <circle cx={sx(last[0])} cy={sy(last[1])} r={2} fill={STROKE[tone]} />
    </svg>
  );
}
