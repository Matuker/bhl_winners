// Sprawdza zgodność mocks/state.json i mocks/hops.json z kontraktem src/api/types.ts.
// JSON jest wstawiany jako literał do pliku TS przypisanego do State / Hop[], dzięki czemu kompilator
// sprawdza unie literałów i nadmiarowe pola (czego import JSON nie robi).
import { execFileSync } from 'node:child_process';
import { mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const dir = join(root, '.mockcheck');
const state = readFileSync(join(root, 'src/mocks/state.json'), 'utf8');
const hops = readFileSync(join(root, 'src/mocks/hops.json'), 'utf8');

mkdirSync(dir, { recursive: true });
writeFileSync(
  join(dir, 'check.ts'),
  `import type { State, Hop } from '../src/api/types';\nexport const s: State = ${state};\nexport const h: Hop[] = ${hops};\n`,
);
writeFileSync(
  join(dir, 'tsconfig.json'),
  JSON.stringify({ compilerOptions: { strict: true, noEmit: true, target: 'ES2022', module: 'ESNext', moduleResolution: 'bundler', skipLibCheck: true }, include: ['check.ts'] }),
);
try {
  execFileSync(process.execPath, [join(root, 'node_modules/typescript/bin/tsc'), '-p', join(dir, 'tsconfig.json')], { stdio: 'inherit' });
  console.log('mocks: zgodne z types.ts');
} catch {
  console.error('mocks: NIEZGODNE z types.ts');
  process.exitCode = 1;
} finally {
  rmSync(dir, { recursive: true, force: true });
}
