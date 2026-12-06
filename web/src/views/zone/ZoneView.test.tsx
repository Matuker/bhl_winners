// Widok strefy bez zasięgu (spec 08 §5a): scena jako czysta funkcja czasu i render.
import { describe, expect, it } from 'vitest';
import { screen } from '@testing-library/react';
import { ZoneView } from './ZoneView';
import { LOOP_S, scene } from './scene';
import { renderAt } from '../../test/render';

describe('scene(t)', () => {
  it('jest czysta i zapętlona', () => {
    expect(scene(17.3)).toEqual(scene(17.3));
    expect(scene(10)).toEqual(scene(10 + LOOP_S));
  });
  it('kierowca traci kontakt w strefie, a trasę dostaje przez samochód', () => {
    expect(scene(2).status).toBe('online');
    expect(scene(8).status).toBe('lost');
    expect(scene(14).links).toEqual([{ a: 'driver', b: 'walker', kind: 'mesh' }]);
    expect(scene(30.5).links).toEqual([{ a: 'car', b: 'driver', kind: 'mesh' }]);
    expect(scene(31.9).status).toBe('routed');
  });
});

describe('ZoneView', () => {
  it('pokazuje podpis sceny i dwa przyciski', () => {
    renderAt(<ZoneView />, '/strefa');
    expect(screen.getByText(/Kierowca jedzie w zasięgu/)).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Wstrzymaj' })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Od początku' })).toBeInTheDocument();
  });
});
