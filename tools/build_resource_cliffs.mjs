// Reconstruct the front cliff silhouette independently of the resident terrain LOD.
// One byte per 4 x 2 world pixels keeps the largest map below 3 MiB on the GPU.
import fs from 'node:fs';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {deflateSync, inflateSync} from 'node:zlib';
import {readPng} from './lib/pngread.mjs';

const source = 'source/terrain/';
const target = 'godot/chibi_remake/art/full/resource_cliffs.json';
const read = file => JSON.parse(fs.readFileSync(file, 'utf8'));
const hash = data => createHash('sha256').update(data).digest('hex');
const write = process.argv.includes('--write');
const index = read(source + 'index.json');
const profiles = {};
const sources = {};
for (const id of [7, 8]) {
  const file = source + 'masks/terrain-0' + id + '-source.png';
  const bytes = fs.readFileSync(file);
  const pointer = /^version https:\/\/git-lfs\.github\.com\/spec\/v1\r?\noid sha256:([0-9a-f]{64})\r?\nsize [0-9]+$/.exec(bytes.toString('ascii', 0, 200).trim());
  sources[id] = pointer ? pointer[1] : hash(bytes);
  if (pointer) continue;
  const {w,h,idx,ctype} = readPng(file);
  const g = index.grounds[id];
  assert.deepEqual([w,h,ctype], [44*g.cols,g.H*g.rows,3]);
  profiles[id] = {w,h,idx};
}
const complete = Object.keys(profiles).length === 2;
if (write || process.argv.includes('--source')) assert(complete, 'Materialize both cliff PNGs with Git LFS first');
const data = write ? {sources, maps:{}} : read(target);
assert.deepEqual(data.sources, sources);
const roster = [];
for (const map of index.maps) {
  const {width,height,layers} = read(source + map + '.json');
  const columns = Math.ceil(width / 4), rows = Math.ceil(height / 2);
  const tiles = [];
  for (const [a,line] of layers[1].entries()) {
    for (const [b,value] of line.entries()) {
      const set = (value >> 8) & 15;
      if (set === 7 || set === 8) tiles.push([a,b,set,(value >> 4) & 15,value & 15]);
    }
  }
  if (!tiles.length) continue;
  roster.push(map);
  const placement = hash(JSON.stringify([index.grounds[7],index.grounds[8],tiles]));
  const cover = Buffer.alloc(columns * rows);
  if (complete) for (const [a,b,set,col,row] of tiles) {
    const {w,h,idx} = profiles[set], {H} = index.grounds[set];
    assert((row+1)*H<=h && (col+1)*44<=w);
    const left = a*44 + (b&1)*22;
    const top = b*11 + 22 - H;
    for (let y = Math.max(0, top); y < Math.min(height, top+H); y++) {
      let src = (row*H+y-top)*w + col*44;
      const dst = (y>>1)*columns;
      for (let x = left; x < left+44; x++,src++) {
        if (idx[src]) cover[dst + (x>>2)] |= 1 << (((y&1)<<2) + (x&3));
      }
    }
  }
  if (write) data.maps[map] = {columns, rows, placement, digest:hash(cover), mask:deflateSync(cover, {level:9}).toString('base64')};
  const entry = data.maps[map];
  assert.deepEqual([entry.columns,entry.rows,entry.placement],[columns,rows,placement],map);
  const actual = inflateSync(Buffer.from(entry.mask,'base64'), {maxOutputLength:cover.length});
  assert.equal(actual.length, cover.length);
  assert.equal(hash(actual),entry.digest,map);
  if (complete) assert(cover.equals(actual),map);
  if (map==='chibil3') {
    const at = (x,y) => actual[(y>>1)*columns+(x>>2)] >> (((y&1)<<2)+(x&3)) & 1;
    // Grain at (64,84) and (64,86) is fully hidden. The exposed field at
    // (66,75) and its remaining stalks must not be clipped after harvesting.
    const coveredPixels = (a,b) => {
      const x = 44*a + (b&1)*22, y = 11*b + 22 - 60 + 27;
      let count = 0;
      for (let j = 0; j < 32; j++) for (let i = 0; i < 44; i++) count += at(x+i,y+j);
      return count;
    };
    assert.equal(coveredPixels(64,84),44*32);
    assert.equal(coveredPixels(64,86),44*32);
    assert.equal(coveredPixels(67,65),1299);
    assert.equal(coveredPixels(66,75),0);
  }
}
assert.deepEqual(Object.keys(data.maps),roster);
if (write) fs.writeFileSync(target, JSON.stringify(data,null,2)+'\n');
console.log('CLIFF COVER PASS',index.maps.length,'maps /',roster.length,'with slopes /', complete?'source pixels':'LFS IDs and placements');
