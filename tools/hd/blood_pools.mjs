// Optional rebuild from the supplied disc data. No original files are needed
// for a checkout, a game build or its regression tests.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {deflateSync} from 'node:zlib';
import {loadBank, decodeFrame} from '../lib/unitdec.mjs';
import {readPal} from '../lib/lwc2png.mjs';

const root = process.argv[2] || '_work/iso';
const bank = loadBank(path.join(root,'BMP/UNIT.LWC'), path.join(root,'BMP/UNIT.IDX'));
const palette = readPal(path.join(root,'RES/BATTLE.PAL'));
const project = 'godot/chibi_remake/';
const units = JSON.parse(fs.readFileSync(project+'data/db/unit_definitions.json')).units;
const result = {};
assert.deepEqual(palette.slice(76,79), [[120,0,0],[140,0,0],[160,0,0]]);
for (let id = 37; id <= 44; ++id) {
  const unit = units[id], frames = {};
  const standing = new Set(Object.entries(unit.clips).filter(([k]) => k !== 'die').flatMap(([,v]) => v.flat()));
  for (const row of unit.clips.die) {
    // The first six poses are still actors. Directional riders share a
    // common pool tail after their two direction-specific contact frames.
    for (const [step, n] of row.entries()) {
      if (step < 6 || frames[n]) continue;
      assert(!standing.has(n));
      const {w,h,px} = decodeFrame(bank,unit.frames.first+n);
      assert.deepEqual([w,h],[unit.w,unit.h]);
      const plane = Buffer.alloc(w*h*2);
      for (let i = 0; i < px.length; i++) {
        // One LA8 texel per ground pixel. Preserve the three intensity
        // levels and avoid introducing dark fringes at filtered edges.
        // Two large cavalry cels have isolated scan-line remnants at their
        // top edge, far above the ground (frames 178 and 179).
        const ink = i >= w && px[i] >= 76 && px[i] <= 78;
        plane[2*i] = ink ? palette[px[i]][0] : palette[77][0];
        plane[2*i+1] = ink ? 255 : 0;
      }
      const mixed = px.some(p => p && (p < 75 || p > 85));
      // The last intact HD pose supplies clothing, horse and equipment
      // separately. Never show a spurious standing pose on a pool-only cel.
      const body = mixed && step < (unit.clips.die.length === 8 ? 8 : 9)
        ? row[id === 39 || id === 44 ? 4 : 5] : -1;
      frames[n] = {body, opacity: body < 0 ? 0 : [1,0.65,0.36][step-6],
        mask: deflateSync(plane,{level:9}).toString('base64')};
    }
  }
  result[id] = {width:unit.w,height:unit.h,frames};
}
const output = project+'art/full/blood_pools.json';
if (process.argv.includes('--write')) fs.writeFileSync(output,JSON.stringify(result,null,2)+'\n');
else assert.deepEqual(JSON.parse(fs.readFileSync(output)),result);
console.log('BLOOD MASK PASS',Object.values(result).reduce((n,u)=>n+Object.keys(u.frames).length,0),'frames');
