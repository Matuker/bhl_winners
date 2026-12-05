import { defineConfig } from 'vitest/config';
import react from '@vitejs/plugin-react';

// Konfiguracja testów panelu (npm test). Osobno od vite.config.ts: bez serwera dev, proxy i wtyczek build.
export default defineConfig({
  plugins: [react()],
  test: {
    environment: 'jsdom',
    globals: true,
    setupFiles: ['src/test/setup.ts'],
    include: ['src/**/*.test.{ts,tsx}'],
    css: false,
    restoreMocks: true,
  },
});
