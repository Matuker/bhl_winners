import { cloneElement, useId, type ReactElement, type ReactNode } from 'react';

type ControlProps = { id?: string; 'aria-describedby'?: string; 'aria-invalid'?: boolean };

type Props = {
  label: string;
  /** Pojedyncza kontrolka (TextInput, Select…); dostaje `id`, `aria-describedby` i `aria-invalid`. */
  children: ReactElement<ControlProps>;
  hint?: ReactNode;
  error?: ReactNode;
  className?: string;
};

/** Etykieta + kontrolka + podpowiedź lub błąd, powiązane przez `htmlFor` i `aria-describedby`. */
export function Field({ label, children, hint, error, className = '' }: Props) {
  const auto = useId();
  const id = children.props.id ?? auto;
  const descId = `${id}-desc`;
  const note = error || hint;
  return (
    <div className={`flex flex-col gap-1 ${className}`}>
      <label htmlFor={id} className="text-xs font-medium text-muted">{label}</label>
      {cloneElement(children, {
        id,
        'aria-describedby': note ? descId : children.props['aria-describedby'],
        ...(error ? { 'aria-invalid': true } : {}),
      })}
      {note && (
        <span id={descId} role={error ? 'alert' : undefined} className={`text-xs ${error ? 'text-critical' : 'text-muted'}`}>{note}</span>
      )}
    </div>
  );
}
