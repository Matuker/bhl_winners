import type { ReactElement } from 'react';
import { render } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import { configureApp, type AppId } from '../store';
import { SpedycjaApp, SztabApp, TopologiaApp } from '../shell/apps';

export function renderAt(ui: ReactElement, url = '/') {
  return render(<MemoryRouter initialEntries={[url]}>{ui}</MemoryRouter>);
}

const ROOTS = { sztab: SztabApp, spedycja: SpedycjaApp, topologia: TopologiaApp } as const;

/** Renderuje korzeń jednej z trzech aplikacji tak jak main.tsx (configureApp, potem render). */
export function renderApp(app: AppId, url = '/') {
  configureApp(app);
  const Root = ROOTS[app];
  return renderAt(<Root />, url);
}
