// CB.EXE 453C6B: MED layer 0, bits 8..11. Four cells per byte,
// least significant pair first. The terrain group cannot be inferred from nav.
import assert from 'node:assert/strict';
import fs from 'node:fs';

const source = 'source/terrain/';
const read = name => JSON.parse(fs.readFileSync(source + name + '.json', 'utf8'));
const target = 'godot/chibi_remake/data/db/fire_terrain.json';
const maps = {};
let count = 0;
for (const id of read('index').maps) {
  const {rows, cols, layers} = read(id);
  const bytes = Buffer.alloc(Math.ceil(rows * cols / 4));
  for (let a = 0; a < rows; ++a) {
    for (let b = 0; b < cols; ++b) {
      const word = layers[0][a][b];
      assert(Number.isInteger(word) && word >= 0 && word <= 65535, id);
      const group = (word >> 8) & 15;
      const loss = group === 1 || group === 2 ? 1 : group === 3 || group === 4 ? 3 : 0;
      const i = a * cols + b;
      bytes[i >> 2] |= loss << ((i & 3) * 2);
      count++;
    }
  }
  maps[id] = {rows, cols, cells: bytes.toString('base64')};
}
const text = JSON.stringify({schemaVersion: 1, maps}, null, 2) + '\n';
if (process.argv.includes('--write')) fs.writeFileSync(target, text);
else if (fs.readFileSync(target, 'utf8').replaceAll('\r\n','\n') !== text)
  throw Error('Fire terrain differs from MED layer 0. Review and run node tools/fire_terrain.mjs --write');
console.log(`FIRE TERRAIN PASS ${Object.keys(maps).length} maps / ${count} ground cells`);
