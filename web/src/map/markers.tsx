import { Truck } from 'lucide-react';
import type { Obstruction, Site, Vehicle } from '../api/types';
import { AgeTag } from '../ui/AgeTag';
import { CredibilityBar } from '../ui/CredibilityBar';
import { fmtDuration } from '../ui/format';
import { Icon } from '../ui/Icon';
import { AVAIL_COLOR, OBSTRUCTION_ICON, SITE_ICON } from '../ui/icons';
import { AVAIL_LABEL, OBSTRUCTION_KIND_LABEL } from '../ui/labels';
import { useVehicleContact } from '../store';

/** zoom < 13: tylko ikony (nazwa w podpowiedzi); szpitale i magazyny zachowują nazwę. */
export function SiteMarker({ site, selected, zoom, hideLabel }: { site: Site; selected?: boolean; zoom: number; hideLabel?: boolean }) {
  const showLabel = !hideLabel && (zoom >= 13 || site.kind === 'hospital' || site.kind === 'warehouse');
  const showAge = zoom >= 13;
  const color = site.status ? AVAIL_COLOR[site.status.avail] : 'var(--color-muted)';
  // Nazwa w podpowiedzi tylko, gdy nie ma widocznej etykiety (inaczej nazwa dubluje się w drzewie dostępności).
  const info = site.status ? `${AVAIL_LABEL[site.status.avail]}${site.status.free_places != null ? ` · Wolne miejsca: ${site.status.free_places}` : ''}` : '';
  const tooltip = showLabel ? info || undefined : info ? `${site.name} · ${info}` : site.name;
  return (
    <div className="flex items-center gap-1.5 select-none">
      <span
        className={`flex size-7 items-center justify-center rounded-md border-2 bg-bg text-text ${selected ? 'outline-2 outline-accent' : ''}`}
        style={{ borderColor: color }}
        title={tooltip}
      >
        <Icon icon={SITE_ICON[site.kind]} size={16} />
      </span>
      {showLabel && (
        <span className="flex flex-col rounded-sm bg-bg/85 px-1.5 py-0.5 text-[11px] leading-tight">
          <span className="font-medium text-text">{site.name}</span>
          {site.status?.free_places != null && <span className="num text-muted">Wolne miejsca: {site.status.free_places}</span>}
          {showAge && site.status && <AgeTag info={site.status.info} />}
        </span>
      )}
    </div>
  );
}

export function VehicleMarker({ vehicle, zoom }: { vehicle: Vehicle; zoom: number }) {
  const { since, stale } = useVehicleContact(vehicle.last_contact_ms);
  return (
    <div className={`flex items-center gap-1.5 rounded-md border bg-bg px-1.5 py-1 select-none ${stale ? 'border-line text-muted' : 'border-accent text-text'}`}>
      <Icon icon={Truck} size={14} className={stale ? 'text-muted' : 'text-accent'} />
      <span className="text-[11px] font-semibold">{vehicle.name}</span>
      {(zoom >= 13 || stale) && <span className="num text-[11px] text-muted">{since == null ? 'brak kontaktu' : fmtDuration(since)}</span>}
    </div>
  );
}

/** Szacowana pozycja pojazdu bez kontaktu: kształt znacznika pojazdu, obrys przerywany, dopisek „oszacowanie”. */
export function EstimateMarker({ vehicle }: { vehicle: Vehicle }) {
  return (
    <div className="flex items-center gap-1.5 rounded-md border border-dashed border-text bg-bg px-1.5 py-1 text-text select-none"
      title={`${vehicle.name}: szacowana pozycja na trasie, nie odczyt z urządzenia`}>
      <Icon icon={Truck} size={14} className="text-text" />
      <span className="text-[11px] font-semibold">{vehicle.name}</span>
      <span className="text-[11px] text-muted">oszacowanie</span>
    </div>
  );
}

export function ObstructionMarker({ o, zoom }: { o: Obstruction; zoom: number }) {
  const color = o.blocks_routing ? 'var(--color-critical)' : 'var(--color-warn)';
  return (
    <div className="flex items-center gap-1.5 select-none">
      <span className="flex size-6 items-center justify-center rounded-md border-2 bg-bg" style={{ borderColor: color, color }}>
        <Icon icon={OBSTRUCTION_ICON[o.kind]} size={14} />
      </span>
      <span className="flex flex-col gap-0.5 rounded-sm bg-bg/85 px-1.5 py-0.5 text-[11px] leading-tight">
        <span className="font-medium">{OBSTRUCTION_KIND_LABEL[o.kind]}</span>
        {zoom >= 13 && (
          <>
            <CredibilityBar level={o.level} confirmations={o.confirmations} denials={o.denials} />
            <AgeTag info={o.info} />
          </>
        )}
      </span>
    </div>
  );
}

/** Znacznik klikniętego miejsca: pierścień w kolorze akcentu, środek w punkcie kliknięcia. */
export function SpotMarker() {
  return <div className="pointer-events-none size-5 rounded-full border-2 border-accent bg-accent/25" aria-label="Wskazane miejsce" />;
}
