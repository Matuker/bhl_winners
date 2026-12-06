import { Route, Routes } from 'react-router-dom';
import { HqView } from '../views/hq/HqView';
import { DispatcherView } from '../views/dispatcher/DispatcherView';
import { TopologyView } from '../views/topology/TopologyView';
import { WzornikView } from '../views/wzornik/WzornikView';
import { AppShell } from './AppShell';

export function SztabApp() {
  return <AppShell name="Sztab centralny"><HqView /></AppShell>;
}

export function SpedycjaApp() {
  return <AppShell name="Spedycja"><DispatcherView /></AppShell>;
}

/** Wymaga routera (BrowserRouter w main.tsx): poza `/` jest jeszcze ukryty `/wzornik`. */
export function TopologiaApp() {
  return (
    <AppShell name="Topologia sieci">
      <Routes>
        <Route path="/wzornik" element={<WzornikView />} />
        <Route path="*" element={<TopologyView />} />
      </Routes>
    </AppShell>
  );
}
