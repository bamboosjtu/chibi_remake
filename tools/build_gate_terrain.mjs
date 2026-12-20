import fs from 'node:fs';
import path from 'node:path';
import assert from 'node:assert/strict';
import { runGodot } from './lib/godot_process.mjs';

// Rebuilding must never overwrite a hand-painted or approved runtime asset.
const args = process.argv.slice(2);
const engine = args.includes('--engine') ? args[args.indexOf('--engine') + 1] : 'Godot_v4.7.2-stable_win64.exe';
const cache = path.resolve('_work/gate-terrain');
fs.mkdirSync(cache, { recursive: true });
const job = fs.mkdtempSync(path.join(cache, 'review-'));
const output = path.join(job, 'bake');
const project = path.resolve('godot/chibi_remake');
const runtime = path.join(project, 'art/full/gate_terrain');
const result = await runGodot({
  engine: path.resolve(engine), directory: job, name: 'build-gates', timeout: 1800,
  args: ['--headless', '--path', project, '--script', path.resolve('tools/gd/build_gate_terrain.gd'), '--',
    '--no-intro', '--save-test-id=wallbake', '--source-root=' + path.resolve('source/terrain').replaceAll('\\', '/'),
    '--output=' + output.replaceAll('\\', '/')],
  markers: ['GATE TERRAIN PASS 67 gates / 59 corner joins']
});
if (!result.ok) throw Error('Gate terrain bake failed. See ' + result.log);
console.log('Rebuilt gate terrain at ' + output);
if (args.includes('--check')) {
  const entries = dir => fs.readdirSync(dir).filter(f => /\.(png|json)$/.test(f)).sort();
  const baked = entries(output);
  assert.deepEqual(baked, entries(runtime), 'Unexpected set of gate textures or depth profiles');
  for (const file of baked) {
    const a = fs.readFileSync(path.join(output, file));
    const b = fs.readFileSync(path.join(runtime, file));
    if (file.endsWith('.json')) assert.deepEqual(JSON.parse(a), JSON.parse(b), file);
    else assert(a.equals(b), file);
  }
  console.log('GATE REBUILD PASS ' + baked.length + ' texture and profile files');
}
