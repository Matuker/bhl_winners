import { StrictMode, type ReactElement } from 'react';
import { createRoot } from 'react-dom/client';
import { BrowserRouter } from 'react-router-dom';
import '../styles.css';
import { applyTheme, getTheme } from './theme';
import { configureApp, startStore, type AppId } from '../store';

/** Punkt wejścia aplikacji: ustawia rodzaj aplikacji (stanowisko), uruchamia magazyn i renderuje korzeń. */
export function mount(app: AppId, root: ReactElement): void {
  applyTheme(getTheme());
  configureApp(app);
  startStore();
  createRoot(document.getElementById('root')!).render(
    <StrictMode><BrowserRouter>{root}</BrowserRouter></StrictMode>,
  );
}
