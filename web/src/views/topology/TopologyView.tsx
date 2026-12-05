import { Panel } from '../../ui';

/** Zaślepka: zastępuje ją paczka widoku topologii. */
export function TopologyView() {
  return (
    <div className="p-4">
      <Panel title="Widok topologii" className="h-40" bodyClassName="p-4 text-muted">
        Zaślepka. Widok topologii powstaje w osobnej paczce.
      </Panel>
    </div>
  );
}
