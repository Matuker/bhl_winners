// Sprawdza scene(t) z src/views/zone/scene.ts w kluczowych chwilach (Node < 22.18 wymaga flagi --experimental-strip-types).
// Uruchomienie: node --experimental-strip-types scripts/check-scene.mjs
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const { scene, LOOP_S } = await import(pathToFileURL(join(root, 'src/views/zone/scene.ts')).href);

let bad = 0;
const check = (name, ok, detail = '') => {
  console.log(`${ok ? 'OK  ' : 'BŁĄD'} ${name}${detail ? ' — ' + detail : ''}`);
  if (!ok) bad++;
};
const actor = (s, id) => s.actors.find((a) => a.id === id);
const has = (s, a, b, kind) => s.links.some((l) => l.a === a && l.b === b && l.kind === kind);

const s0 = scene(2);
check('t=2: kierowca w zasięgu, łącze HTTP ze sztabem', s0.status === 'online' && actor(s0, 'driver').online && has(s0, 'driver', 'hq', 'http'));
const s1 = scene(8);
check('t=8: kierowca w strefie, brak kontaktu, brak łączy', s1.status === 'lost' && actor(s1, 'driver').inZone && s1.links.length === 0);
const s2 = scene(14);
check('t=14: przechodzień w strefie, mesh kierowca-przechodzień z pakietem', actor(s2, 'walker').inZone && has(s2, 'driver', 'walker', 'mesh') && s2.packets.length === 1);
const s3 = scene(22.5);
check('t=22.5: przechodzień poza strefą, HTTP do sztabu', !actor(s3, 'walker').inZone && has(s3, 'walker', 'hq', 'http'));
const s4 = scene(30.5);
check('t=30.5: samochód w strefie, mesh do kierowcy', actor(s4, 'car').inZone && has(s4, 'car', 'driver', 'mesh'));
const s5 = scene(31.9);
check('t=31.9: kierowca ma trasę', s5.status === 'routed');
check('pętla: scene(t) == scene(t + LOOP_S)', JSON.stringify(scene(10)) === JSON.stringify(scene(10 + LOOP_S)));
check('czystość: dwa wywołania dają to samo', JSON.stringify(scene(17.3)) === JSON.stringify(scene(17.3)));
const wild = Array.from({ length: 640 }, (_, i) => scene(i * 0.05)).some((s) =>
  s.actors.some((a) => !Number.isFinite(a.x) || !Number.isFinite(a.y)) || s.packets.some((p) => p.progress < 0 || p.progress > 1));
check('640 próbek: brak NaN i postępu poza 0..1', !wild);

for (const t of [0, 5, 8, 14, 22.5, 26.5, 30.5, 31.9]) {
  const s = scene(t);
  console.log(`t=${t}`, s.status, '|', s.actors.filter((a) => a.visible).map((a) => `${a.id}(${a.x.toFixed(0)},${a.y.toFixed(0)})${a.inZone ? 'Z' : ''}`).join(' '), '|', s.links.map((l) => `${l.a}-${l.b}:${l.kind}`).join(',') || '-');
}
if (bad) { console.error(`${bad} błędów`); process.exitCode = 1; } else console.log('scene: wszystko zgodne');
