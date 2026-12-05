import { Panel } from '../../ui';

/** Zaślepka: zastępuje ją paczka widoku sztabu. */
export function HqView() {
  return (
    <div className="p-4">
      <Panel title="Widok sztabu" className="h-40" bodyClassName="p-4 text-muted">
        Zaślepka. Widok sztabu powstaje w osobnej paczce.
      </Panel>
    </div>
  );
}
