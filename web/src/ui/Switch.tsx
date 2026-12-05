import type { ButtonHTMLAttributes, ReactNode } from 'react';

type Props = Omit<ButtonHTMLAttributes<HTMLButtonElement>, 'onChange' | 'role' | 'children'> & {
  checked: boolean;
  onCheckedChange: (next: boolean) => void;
  /** Widoczny podpis obok przełącznika (opcjonalny; bez niego podaj `aria-label`). */
  children?: ReactNode;
};

/** Przełącznik: `role="switch"`, Spacja i Enter przełączają (natywny przycisk). */
export function Switch({ checked, onCheckedChange, children, className = '', type = 'button', ...rest }: Props) {
  return (
    <button
      type={type}
      {...rest}
      role="switch"
      aria-checked={checked}
      onClick={() => onCheckedChange(!checked)}
      className={`inline-flex h-7 items-center gap-2 whitespace-nowrap text-[13px] disabled:cursor-not-allowed disabled:opacity-40 ${className}`}
    >
      <span className={`relative h-5 w-9 shrink-0 rounded-full border transition-colors duration-150 ${checked ? 'border-ok bg-ok/25' : 'border-line bg-surface-2'}`}>
        <span className={`absolute top-0.5 size-3.5 rounded-full transition-all duration-150 ${checked ? 'left-[18px] bg-ok' : 'left-0.5 bg-muted'}`} />
      </span>
      {children != null && <span className={checked ? 'text-text' : 'text-muted'}>{children}</span>}
    </button>
  );
}
