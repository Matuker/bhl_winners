import type { ReactNode } from 'react';

export { Field, Modal, Select, TextInput } from '../../ui';

export function InlineError({ text }: { text: string | null }) {
  if (!text) return null;
  return <p role="alert" className="text-[13px] text-critical">{text}</p>;
}

export function Empty({ children }: { children: ReactNode }) {
  return <div className="flex h-full min-h-16 items-center justify-center px-4 py-6 text-center text-[13px] text-muted">{children}</div>;
}
