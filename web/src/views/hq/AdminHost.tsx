import type { State } from '../../api/types';
import { AnnounceDialog, EnrollDialog, RevokeDialog, SiteStatusDialog } from './AdminDialogs';

export type AdminDialog = 'enroll' | 'status' | 'announce' | 'revoke';

export function AdminDialogsHost({ which, state, canCmd, onClose }: { which: AdminDialog; state: State; canCmd: boolean; onClose: () => void }) {
  switch (which) {
    case 'enroll': return <EnrollDialog state={state} canCmd={canCmd} onClose={onClose} />;
    case 'status': return <SiteStatusDialog state={state} canCmd={canCmd} onClose={onClose} />;
    case 'announce': return <AnnounceDialog state={state} canCmd={canCmd} onClose={onClose} />;
    case 'revoke': return <RevokeDialog state={state} canCmd={canCmd} onClose={onClose} />;
  }
}
