import fs from 'node:fs';
import assert from 'node:assert/strict';

const read = file => JSON.parse(fs.readFileSync(file, 'utf8'));
const root = 'godot/chibi_remake/art/full/gate_terrain/';
const data = read(root + 'manifest.json');
assert.equal(data.schemaVersion, 3);
assert.deepEqual(Object.keys(data.wallDepth).sort(), Object.keys(data.maps).sort());
let walls = 0, turns = 0, doors = 0, strips = 0;
for (const id of read('source/terrain/index.json').maps) {
  const source = read('source/terrain/' + id + '.json');
  const bricks = source.layers[1].some(col => col.some(v => ((v >> 8) & 15) === 6));
  assert.equal(Boolean(data.wallDepth[id]), bricks, id);
  if (!bricks) continue;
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
  strips += rows.length;
}
assert.deepEqual([walls, doors, turns], [18, 67, 59]);
console.log('WALL COVERAGE PASS 18 maps / 67 gates / 59 corners / ' + strips + ' disjoint strips');
