import { useEffect, useState } from 'react';
import { now, useStore, type Actor } from './store';
import type { PlanDraft, Vehicle } from '../api/types';
import { estimateVehicle, type VehicleEstimate } from '../map/estimate';

/** Czas serwera, odświeżany co sekundę. */
export function useNow(intervalMs = 1000): number {
  const [t, setT] = useState(now());
  useEffect(() => {
    const id = window.setInterval(() => setT(now()), intervalMs);
    return () => window.clearInterval(id);
  }, [intervalMs]);
  return t;
}

/** Stanowisko operatora: `hq` albo `carrier:<id>`. Ustawiane raz, trzymane w localStorage. */
export function useActor(): [Actor | null, (a: Actor) => void] {
  const actor = useStore((s) => s.actor);
  const setActor = useStore((s) => s.setActor);
  return [actor, setActor];
}

/** Polecenia wolno wysyłać tylko przy połączeniu (albo w trybie wzorcowym). */
export function useCanCommand(): boolean {
  const conn = useStore((s) => s.conn);
  return conn === 'online' || conn === 'mock';
}

export function useAppState() {
  return useStore((s) => s.state);
}

const STALE_CONTACT_MS = 5 * 60_000;

/** Wiek ostatniego kontaktu z pojazdem (null = brak kontaktu) i znacznik nieaktualności (brak lub ponad 5 min). */
export function useVehicleContact(lastContactMs: number | null | undefined): { since: number | null; stale: boolean } {
  const t = useNow();
  const since = lastContactMs != null ? t - lastContactMs : null;
  return { since, stale: since == null || since > STALE_CONTACT_MS };
}

/** Szacunek pozycji tylko dla pojazdu ze starym kontaktem (ten sam próg co `useVehicleContact`) i z trasą. */
export function estimateIfStale(vehicle: Vehicle, plan: PlanDraft | null | undefined, nowMs: number): VehicleEstimate | null {
  const since = vehicle.last_contact_ms != null ? nowMs - vehicle.last_contact_ms : null;
  if (since != null && since <= STALE_CONTACT_MS) return null;
  return estimateVehicle(vehicle, plan, nowMs);
}

/** Szacunek dla jednego pojazdu, odświeżany co kilka sekund. */
export function useVehicleEstimate(vehicle: Vehicle, plan: PlanDraft | null | undefined, intervalMs = 5000): VehicleEstimate | null {
  const t = useNow(intervalMs);
  return estimateIfStale(vehicle, plan, t);
}
