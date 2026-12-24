import fs from 'node:fs';
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readPng } from './lib/pngread.mjs';

const read = file => JSON.parse(fs.readFileSync(file, 'utf8'));
const root = 'godot/chibi_remake/art/full/gate_terrain/';
const data = read(root + 'manifest.json');
assert.equal(data.schemaVersion, 3);
// MED layer 1 also contains timber fortifications without a masonry gate.
// Check the projected silhouette against the source mask independently of
// the Godot baker. Palette index zero is transparent on this sheet.
// Lightweight CI checks out LFS pointers. Keep the eight silhouettes as
// vertical runs, bound to the mask OID, and verify them from the PNG wherever
// LFS has been materialized. Both checkouts exercise all 4,225 map placements.
function fenceProfiles() {
  const file = 'source/terrain/masks/terrain-12-source.png';
  const fixture = 'tools/inputs/palisade_spans.json';
  const bytes = fs.readFileSync(file);
  const pointer = bytes.toString('ascii', 0, 200).trim().match(/^version https:\/\/git-lfs\.github\.com\/spec\/v1\r?\noid sha256:([0-9a-f]{64})\r?\nsize (\d+)$/);
  if (pointer) {
    const ref = read(fixture);
    assert.equal(pointer[1], ref.sha256);
    assert.equal(Number(pointer[2]), ref.bytes);
    return ref.columns;
  }
  const fence = readPng(file);
  assert.deepEqual([fence.w, fence.h, fence.ctype], [352, 50, 3]);
  const columns = Array.from({length: fence.w}, (_, x) => {
    const edges = [];
    for (let y = 0; y <= fence.h; y++) {
      if (Boolean(fence.idx[y * fence.w + x]) !== Boolean(edges.length % 2)) edges.push(y);
    }
    return edges;
  });
  const ref = {sha256: createHash('sha256').update(bytes).digest('hex'), bytes: bytes.length, columns};
  if (process.argv.includes('--write-palisade-spans')) fs.writeFileSync(fixture, JSON.stringify(ref) + '\n');
  assert.deepEqual(ref, read(fixture));
  return columns;
}
const profiles = fenceProfiles().map(edges => {
  const column = new Uint8Array(50);
  for (let i = 0; i < edges.length; i += 2) column.fill(1, edges[i], edges[i + 1]);
  return column;
});
assert.equal(profiles.length, 352);
function checkPalisades(source, rows, bricks) {
  const columns = Map.groupBy(rows, row => row[0]);
  const covered = new Map();
  let count = 0;
  for (const [a, cells] of source.layers[1].entries()) {
    for (const [b, value] of cells.entries()) {
      if (((value >> 8) & 15) !== 12) continue;
      count++;
      const frame = (value >> 4) & 15;
      const y0 = b * 11 - 28;
      for (let col = 0; col < 44; col++) {
        const x = a * 44 + (b & 1) * 22 + col;
        const mask = profiles[frame * 44 + col];
        const last = mask.lastIndexOf(1);
        if (last < 0) continue;
        const spans = columns.get(x);
        assert(spans, source.id + ' missing palisade column ' + x);
        if (!bricks && !covered.has(x)) covered.set(x, new Uint8Array(source.height + 50));
        let tip = true;
        for (let y = 0; y <= last; y++) {
          if (!mask[y]) continue;
          const py = y0 + y;
          // The HD paint can end one pixel short of the tip of a post.
          // All painted rails in this column must sort at the support's foot.
          const span = spans.find(row => row[1] <= py && py < row[2]);
          if (!span && !(tip && y < last)) assert.fail(source.id + ' missing fence at ' + x + ',' + py);
          if (span && span[3] <= y0 + last) assert.fail(source.id + ' fence depth at ' + x + ',' + py);
          tip = false;
          if (!bricks) covered.get(x)[py + 28] = 1;
        }
      }
    }
  }
  if (!bricks) {
    for (const [x, start, end] of rows) {
      const col = covered.get(x);
      for (let y = start; y < end; y++) {
        if (!col?.[y + 28]) assert.fail(source.id + ' obscured gap at ' + x + ',' + y);
      }
    }
  }
  return count;
}

let walls = 0, timber = 0, tiles = 0, turns = 0, doors = 0, strips = 0;
for (const id of read('source/terrain/index.json').maps) {
  const source = read('source/terrain/' + id + '.json');
  const bricks = source.layers[1].some(col => col.some(v => ((v >> 8) & 15) === 6));
  const fences = source.layers[1].some(col => col.some(v => ((v >> 8) & 15) === 12));
  assert.equal(Boolean(data.wallDepth[id]), bricks || fences, id);
  assert.equal(Boolean(data.maps[id]), bricks, id);
  if (!bricks && !fences) continue;
  const name = id + '-depth.json';
  assert.equal(data.wallDepth[id], 'res://art/full/gate_terrain/' + name);
  const rows = read(root + name);
  const corners = data.corners[id] ?? [];
  const used = new Set();
  let prevX = -Infinity, prevEnd = -Infinity;
  for (const row of rows) {
    assert(row.length === 5 && row.every(Number.isInteger), id);
    const [x, top, end, z, owner] = row;
    assert(x >= prevX && top < end && z >= end, id);
    if (prevX === x) assert(top >= prevEnd, id + ' duplicate wall surface');
    assert(owner >= -1 && owner < corners.length, id);
    if (owner >= 0) {
      const [left, y] = corners[owner].position;
      assert(x >= left && top >= y, id);
      used.add(owner);
    }
    prevX = x;
    prevEnd = end;
  }
  assert(rows.length && used.size === corners.length, id);
  if (fences) {
    timber++;
    tiles += checkPalisades(source, rows, bricks);
  }
  strips += rows.length;
  if (!bricks) continue;
  const level = read('godot/chibi_remake/data/' + id + '.json');
  const gates = level.objects.filter(u => u.unit === 16 || u.unit === 17);
  const cells = data.maps[id].map(e => e.cell.join('/')).sort();
  assert.deepEqual(cells, gates.map(u => u.A + '/' + u.B).sort(), id);
  for (const { wallProfile: profile } of data.maps[id]) {
    assert(profile.length > 0 && profile.length % 2 === 0 && profile.some(v => v > 0), id);
    for (let i = 0; i < profile.length; i += 2) assert(profile[i + 1] >= profile[i], id);
  }
  walls++;
  doors += gates.length;
  turns += used.size;
}
assert.deepEqual([walls, doors, turns], [18, 67, 59]);
assert.deepEqual([Object.keys(data.wallDepth).length, timber, tiles], [31, 26, 4225]);
console.log('WALL COVERAGE PASS 18 masonry maps / 67 gates / 59 corners / 4225 palisades on 26 maps / ' + strips + ' disjoint strips');
