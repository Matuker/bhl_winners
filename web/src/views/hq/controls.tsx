import { useEffect, type ReactNode, type SelectHTMLAttributes, type InputHTMLAttributes } from 'react';
import { X } from 'lucide-react';
import { Button } from '../../ui';

export const FIELD =
  'h-9 rounded-md border border-line bg-bg px-2.5 text-sm text-text placeholder:text-muted/70 focus:border-accent disabled:opacity-40';

export function Select(props: SelectHTMLAttributes<HTMLSelectElement>) {
  return <select {...props} className={`${FIELD} ${props.className ?? ''}`} />;
}

export function TextInput(props: InputHTMLAttributes<HTMLInputElement>) {
  return <input {...props} className={`${FIELD} ${props.className ?? ''}`} />;
}

export function Field({ label, children }: { label: string; children: ReactNode }) {
  return (
    <label className="flex flex-col gap-1">
      <span className="text-xs font-medium text-muted">{label}</span>
      {children}
    </label>
  );
}

/** Okno dialogowe: płaskie, bez cienia i rozmycia; Esc zamyka. */
export function Modal({ title, onClose, children, width = 520 }: { title: string; onClose: () => void; children: ReactNode; width?: number }) {
  useEffect(() => {
    const h = (e: KeyboardEvent) => { if (e.key === 'Escape') onClose(); };
    window.addEventListener('keydown', h);
    return () => window.removeEventListener('keydown', h);
  }, [onClose]);
  return (
    <div className="fixed inset-0 z-50 flex items-start justify-center bg-bg/80 pt-[10vh]" onMouseDown={onClose}>
      <div
        role="dialog"
        aria-label={title}
        className="flex max-h-[80vh] flex-col rounded-lg border border-line bg-surface"
        style={{ width }}
        onMouseDown={(e) => e.stopPropagation()}
      >
        <header className="flex h-11 shrink-0 items-center justify-between border-b border-line px-4">
          <h2 className="text-[15px] font-semibold">{title}</h2>
          <Button size="sm" icon={X} onClick={onClose} aria-label="Zamknij" className="border-transparent" />
        </header>
        <div className="min-h-0 flex-1 overflow-auto p-4">{children}</div>
      </div>
    </div>
  );
}

export function InlineError({ text }: { text: string | null }) {
  if (!text) return null;
  return <p role="alert" className="text-[13px] text-critical">{text}</p>;
}

export function Empty({ children }: { children: ReactNode }) {
  return <div className="flex h-full min-h-16 items-center justify-center px-4 py-6 text-center text-[13px] text-muted">{children}</div>;
}
