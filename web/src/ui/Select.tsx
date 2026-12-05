import type { SelectHTMLAttributes } from 'react';
import { FIELD_CLASS } from './TextInput';

/** Natywny `<select>` w stylu pól tekstowych. */
export function Select({ className = '', ...rest }: SelectHTMLAttributes<HTMLSelectElement>) {
  return <select {...rest} className={`${FIELD_CLASS} ${className}`} />;
}
