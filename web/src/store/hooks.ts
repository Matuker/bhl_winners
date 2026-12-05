import { useEffect, useState } from 'react';
import { now, useStore, type Actor } from './store';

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
