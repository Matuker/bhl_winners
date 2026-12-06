import type { IControl } from 'maplibre-gl';

const SVG = 'http://www.w3.org/2000/svg';
/** Ścieżki ikony „Maximize” z lucide (cztery narożniki). */
const PATHS = ['M8 3H5a2 2 0 0 0-2 2v3', 'M21 8V5a2 2 0 0 0-2-2h-3', 'M3 16v3a2 2 0 0 0 2 2h3', 'M16 21h3a2 2 0 0 0 2-2v-3'];

/** Przycisk „Pokaż cały obszar”: wraca do widoku całego obszaru operacyjnego scenariusza. */
export class FitAreaControl implements IControl {
  private el: HTMLDivElement | null = null;
  constructor(private readonly onClick: () => void, private readonly label = 'Pokaż cały obszar') {}

  onAdd(): HTMLElement {
    const el = document.createElement('div');
    el.className = 'maplibregl-ctrl maplibregl-ctrl-group sztafeta-ctrl-fit';
    const b = document.createElement('button');
    b.type = 'button';
    b.title = this.label;
    b.setAttribute('aria-label', this.label);
    const svg = document.createElementNS(SVG, 'svg');
    for (const [k, v] of Object.entries({ width: '16', height: '16', viewBox: '0 0 24 24', fill: 'none', stroke: 'currentColor', 'stroke-width': '1.75', 'stroke-linecap': 'round', 'stroke-linejoin': 'round', 'aria-hidden': 'true' })) svg.setAttribute(k, v);
    for (const d of PATHS) {
      const p = document.createElementNS(SVG, 'path');
      p.setAttribute('d', d);
      svg.appendChild(p);
    }
    b.appendChild(svg);
    b.addEventListener('click', this.onClick);
    el.appendChild(b);
    this.el = el;
    return el;
  }

  onRemove(): void {
    this.el?.remove();
    this.el = null;
  }
}
