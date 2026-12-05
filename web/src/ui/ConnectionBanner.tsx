import { FlaskConical, WifiOff } from 'lucide-react';
import { useNow, useStore } from '../store';
import { fmtDuration } from './format';
import { Icon } from './Icon';

/** Baner utraty serwera / trybu wzorcowego. Niewidoczny przy normalnym połączeniu. */
export function ConnectionBanner({ preview }: { preview?: { mock?: boolean; conn?: 'online' | 'offline' | 'connecting'; ageMs?: number } }) {
  const sConn = useStore((s) => s.conn);
  const sMock = useStore((s) => s.mock);
  const sReceived = useStore((s) => s.receivedAt);
  useNow();
  const conn = preview ? (preview.conn ?? 'online') : sConn;
  const mock = preview ? !!preview.mock : sMock;
  const receivedAt = preview ? (preview.ageMs != null ? Date.now() - preview.ageMs : null) : sReceived;
  if (mock) {
    return (
      <div className="flex h-8 items-center gap-2 border-b border-accent/40 bg-accent/10 px-4 text-[13px] text-accent">
        <Icon icon={FlaskConical} size={14} />
        Tryb danych wzorcowych — polecenia nie są wysyłane do serwera
      </div>
    );
  }
  if (conn === 'online') return null;
  const age = receivedAt ? fmtDuration(Date.now() - receivedAt) : null;
  const text =
    conn === 'connecting' && !receivedAt
      ? 'Łączenie z serwerem…'
      : age
        ? `Brak połączenia z serwerem — dane sprzed ${age}. Polecenia wyłączone, wznawiam połączenie.`
        : 'Brak połączenia z serwerem — brak zapisanych danych. Wznawiam połączenie.';
  return (
    <div className="flex h-8 items-center gap-2 border-b border-critical/50 bg-critical/10 px-4 text-[13px] text-critical" role="alert">
      <Icon icon={WifiOff} size={14} />
      {text}
    </div>
  );
}
