import {
  Ban, CarFront, Construction, Cross, Droplet, Hospital, House, TriangleAlert, Warehouse, Waves,
  type LucideIcon,
} from 'lucide-react';
import type { Obstruction, Site } from '../api/types';

/** Kształt ikony różny dla każdego rodzaju punktu (nie tylko kolor). */
export const SITE_ICON: Record<Site['kind'], LucideIcon> = {
  hospital: Hospital,
  aid_point: Cross,
  shelter: House,
  water_point: Droplet,
  warehouse: Warehouse,
};

export const OBSTRUCTION_ICON: Record<Obstruction['kind'], LucideIcon> = {
  blocked: Ban,
  flooded: Waves,
  bridge_out: Construction,
  accident: CarFront,
  debris: TriangleAlert,
};

/** Kolor dostępności punktu (nośnik znaczenia obok ikony i słowa). */
export const AVAIL_COLOR = {
  open: 'var(--color-ok)',
  limited: 'var(--color-warn)',
  full: 'var(--color-critical)',
  closed: 'var(--color-critical)',
} as const;
