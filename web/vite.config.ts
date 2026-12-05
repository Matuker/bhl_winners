import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';
import tailwindcss from '@tailwindcss/vite';

const target = 'http://localhost:8080';

export default defineConfig({
  plugins: [react(), tailwindcss()],
  server: {
    proxy: {
      '/api': { target, ws: true, changeOrigin: true },
      '/v1': { target, changeOrigin: true },
      '/data': { target, changeOrigin: true },
    },
  },
  optimizeDeps: { exclude: ['maplibre-gl'] },
  build: { outDir: 'dist', chunkSizeWarningLimit: 1500 },
});
