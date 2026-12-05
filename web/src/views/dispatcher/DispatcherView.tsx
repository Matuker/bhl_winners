import { Panel } from '../../ui';

/** Zaślepka: zastępuje ją paczka widoku spedytora. */
export function DispatcherView() {
  return (
    <div className="p-4">
      <Panel title="Widok spedytora" className="h-40" bodyClassName="p-4 text-muted">
        Zaślepka. Widok spedytora powstaje w osobnej paczce.
      </Panel>
    </div>
  );
}
