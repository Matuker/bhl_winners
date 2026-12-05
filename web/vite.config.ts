import { defineConfig, type Plugin } from 'vite';
import react from '@vitejs/plugin-react';
import tailwindcss from '@tailwindcss/vite';
import fs from 'node:fs';
import path from 'node:path';
import type { IncomingMessage, ServerResponse } from 'node:http';

const target = 'http://localhost:8080';
const dataDir = path.resolve(import.meta.dirname, '../data');

const MIME: Record<string, string> = {
  '.pmtiles': 'application/octet-stream',
  '.pbf': 'application/x-protobuf',
  '.json': 'application/json',
  '.png': 'image/png',
  '.szg': 'application/octet-stream',
};

/**
 * Tryb dev bez serwera Rust: /data/* z katalogu data/ repozytorium, z obsługą Range
 * (wymaganą przez PMTiles). Gdy pliku nie ma lokalnie, żądanie idzie dalej do proxy :8080.
 */
const handler = (req: IncomingMessage, res: ServerResponse, next: () => void) => {
  const url = (req.url ?? '').split('?')[0];
  if (!url.startsWith('/data/')) return next();
  const file = path.resolve(dataDir, decodeURIComponent(url.slice('/data/'.length)));
  if (!file.startsWith(dataDir + path.sep) || !fs.existsSync(file) || !fs.statSync(file).isFile()) return next();
  const size = fs.statSync(file).size;
  res.setHeader('Content-Type', MIME[path.extname(file)] ?? 'application/octet-stream');
  res.setHeader('Accept-Ranges', 'bytes');
  res.setHeader('Cache-Control', 'no-transform'); // bez kompresji: PMTiles potrzebuje Content-Length
  const m = /^bytes=(\d*)-(\d*)$/.exec(String(req.headers.range ?? ''));
  if (m && (m[1] || m[2])) {
    const start = Math.max(0, m[1] ? Number(m[1]) : size - Number(m[2]));
    const end = Math.min(m[1] && m[2] ? Number(m[2]) : size - 1, size - 1);
    if (start > end) {
      res.statusCode = 416;
      res.setHeader('Content-Range', `bytes */${size}`);
      return res.end();
    }
    res.statusCode = 206;
    res.setHeader('Content-Range', `bytes ${start}-${end}/${size}`);
    res.setHeader('Content-Length', String(end - start + 1));
    fs.createReadStream(file, { start, end }).pipe(res);
  } else {
    res.setHeader('Content-Length', String(size));
    fs.createReadStream(file).pipe(res);
  }
};

/**
 * MapLibre 6 ładuje worker jako `./maplibre-gl-worker.mjs` względem pliku, w którym siedzi biblioteka.
 * Po zbundlowaniu to /assets/, więc kopiujemy tam worker i jego wspólny moduł (zero adresów zewnętrznych).
 */
function maplibreWorker(): Plugin {
  return {
    name: 'sztafeta-maplibre-worker',
    apply: 'build',
    generateBundle() {
      for (const f of ['maplibre-gl-worker.mjs', 'maplibre-gl-shared.mjs']) {
        this.emitFile({ type: 'asset', fileName: `assets/${f}`, source: fs.readFileSync(path.resolve(import.meta.dirname, 'node_modules/maplibre-gl/dist', f)) });
      }
    },
  };
}

function localData(): Plugin {
  return {
    name: 'sztafeta-local-data',
    configureServer(server) { server.middlewares.use(handler); },
    configurePreviewServer(server) { server.middlewares.use(handler); },
  };
}

export default defineConfig({
  plugins: [react(), tailwindcss(), localData(), maplibreWorker()],
  server: {
    proxy: {
      '/api': { target, ws: true, changeOrigin: true },
      '/v1': { target, changeOrigin: true },
      '/data': { target, changeOrigin: true },
    },
  },
  optimizeDeps: { exclude: ['maplibre-gl'] },
  preview: { proxy: { '/api': { target, ws: true, changeOrigin: true }, '/v1': { target, changeOrigin: true }, '/data': { target, changeOrigin: true } } },
  build: { outDir: 'dist', chunkSizeWarningLimit: 1500 },
});
