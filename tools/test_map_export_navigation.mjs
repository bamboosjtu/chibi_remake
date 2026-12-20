import assert from 'node:assert/strict';
import fs from 'node:fs';
import {buildNavigation} from './lib/map_export_navigation.mjs';
import {isLandTile, waterCells} from './lib/water_grid.mjs';

// A gate may reopen traversable ground under a structure; cliffs remain blocked.
const mm = {rows: 3, cols: 3, layers: [
  [[0xf000, 0xf000, 0xffff], [0x8000, 0x9000, 0x2000], [0xf000, 0xf000, 0xf000]],
  [[0xffff, 1, 0xffff], [0xffff, 0xffff, 0xffff], [0xffff, 0xffff, 0xffff]],
  Array.from({length: 3}, () => Array(3).fill(0xffff)),
]};
const terrain = buildNavigation(mm, []);
assert.deepEqual(terrain.terrainWalk, [1, 0, 0, 1, 1, 0, 1, 1, 1]);
const gate = buildNavigation(mm, [{unit: 16, A: 1, B: 1}]);
assert.equal(gate.terrainWalk[1], 1);
assert.equal(gate.terrainWalk[2], 0);
assert.equal(gate.terrainWalk[5], 0);
assert.equal(gate.walk[4], 0);
assert.equal(gate.gateOpen, 1);
assert.ok(gate.decor.some(([a, b, phase]) => a === 1 && b === 0 && phase === 1));

// The low nibble chooses artwork, while the preceding two nibbles distinguish
// deep water from a ford, a bank or a bridge. Exercise both land and ships.
const coast = {
  rows:1, cols:10,
  layers:[
    [[0xf3c0,0xf3c1,0xf3c9,0xf380,0xf4c0,0xf563,0xf3c1,0x23c0,0x83c0,0xffff]],
    [[0xffff,0xffff,0xffff,0xffff,0xffff,0xffff,0x1234,0xffff,0xffff,0xffff]],
    [Array(10).fill(0xffff)]
  ]
};
assert.deepEqual([...waterCells(coast)], [1,1,1,0,0,0,0,0,1,0]);
assert.deepEqual(buildNavigation(coast,[]).terrainWalk, [0,0,0,1,1,1,0,0,0,0]);
assert.equal(isLandTile(0xf3c0),false);

const maps = JSON.parse(fs.readFileSync('source/terrain/index.json', 'utf8')).maps;
assert.equal(new Set(maps).size, 34);
let gates = 0, fleets = 0, harbors = 0, mapsWithWater = 0, deepCells = 0;
for (const id of maps) {
  const source = JSON.parse(fs.readFileSync('source/terrain/' + id + '.json', 'utf8'));
  const level = JSON.parse(fs.readFileSync('godot/chibi_remake/data/' + id + '.json', 'utf8'));
  const nav = buildNavigation(source, level.objects, id);
  assert.deepEqual(nav.terrainWalk, level.terrainWalkable, id + ' ground');
  assert.deepEqual(nav.walk, level.walkable, id + ' placement');
  const deep = waterCells(source);
  assert.deepEqual([...deep], level.waterWalkable, id+' ship navigation');
  assert(!deep.some((v,i)=>v && (nav.terrainWalk[i] || nav.walk[i])), id+' land and water overlap');
  if (deep.some(Boolean)) mapsWithWater++;
  deepCells += deep.reduce((n,v)=>n+v,0);
  for (const unit of level.objects) {
    const at = unit.A * level.cols + unit.B;
    const ship = unit.unit >= 46 && unit.unit <= 49;
    if (ship) fleets++;
    if (unit.unit === 20) harbors++;
    assert.equal(deep[at], Number(ship || unit.unit===20), id+' MED placement '+unit.A+'/'+unit.B);
  }
  assert.deepEqual(nav.decor, level.decor, id + ' resources');
  assert.deepEqual(nav.gatePassages, level.navigation.gatePassages ?? {}, id + ' passages');
  const openings = level.objects.filter(v => v.unit === 16 || v.unit === 17);
  assert.equal(Object.keys(nav.gatePassages).length, openings.length, id);
  if (id === 'chibil1') assert.equal(openings.length, 4);
  for (const gate of openings) {
    const passage = nav.gatePassages[gate.A + '/' + gate.B];
    const cells = passage.cells;
    assert.equal(new Set(cells.map(c => c.join('/'))).size, cells.length);
    if (id !== 'chibil1') assert.equal(cells.length, 9);
    for (const [a,b] of cells) {
      assert.ok(a >= 0 && b >= 0 && a < level.rows && b < level.cols);
      assert.equal(nav.terrainWalk[a * level.cols + b], 1, id);
      assert.notEqual(source.layers[0][a][b], 0xffff);
      assert.ok([8,9,15].includes(source.layers[0][a][b] >>> 12));
    }
    assert.equal(nav.walk[gate.A * level.cols + gate.B], 0, id + ' gate is occupied');
    gates++;
  }
}
assert.equal(gates, 67);
assert.deepEqual([mapsWithWater,deepCells,fleets,harbors],[25,148546,392,35]);
console.log('MAP EXPORT NAVIGATION PASS 34 maps / 67 gate passages / 148546 deep-water cells / 392 ships and 35 docks / terrain / structures / placement / decor');
