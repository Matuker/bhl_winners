import type { InputHTMLAttributes } from 'react';

export const FIELD_CLASS =
  'h-9 rounded-md border border-line bg-bg px-2.5 text-sm text-text transition-colors duration-150 placeholder:text-muted/70 focus:border-accent aria-[invalid=true]:border-critical disabled:cursor-not-allowed disabled:opacity-40';

export function TextInput({ className = '', ...rest }: InputHTMLAttributes<HTMLInputElement>) {
  return <input {...rest} className={`${FIELD_CLASS} ${className}`} />;
}
