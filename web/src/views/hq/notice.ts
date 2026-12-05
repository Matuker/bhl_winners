import { create } from 'zustand';
import type { CommandResult } from '../../api/commands';

export type Notice = { id: number; tone: 'info' | 'error'; text: string };

type NoticeStore = { items: Notice[]; push: (tone: Notice['tone'], text: string) => void; dismiss: (id: number) => void };

let seq = 0;

/** Komunikaty o wyniku poleceń (lokalne dla widoku sztabu). Błędy zostają do zamknięcia, informacje znikają po 6 s. */
export const useNotices = create<NoticeStore>((set) => ({
  items: [],
  push: (tone, text) => {
    const id = ++seq;
    set((s) => ({ items: [...s.items.slice(-3), { id, tone, text }] }));
    if (tone === 'info') window.setTimeout(() => set((s) => ({ items: s.items.filter((n) => n.id !== id) })), 6000);
  },
  dismiss: (id) => set((s) => ({ items: s.items.filter((n) => n.id !== id) })),
}));

export const notify = (tone: Notice['tone'], text: string) => useNotices.getState().push(tone, text);

/** Wykonuje polecenie; porażka trafia do komunikatów (tekst z `message` serwera), sukces — opcjonalnie też. */
export async function run(p: Promise<CommandResult>, okText?: string): Promise<CommandResult> {
  const r = await p;
  if (!r.ok) notify('error', r.message);
  else if (okText) notify('info', okText);
  return r;
}
