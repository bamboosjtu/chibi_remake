import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import assert from 'node:assert/strict';
const args=process.argv.slice(2),option=(key,fallback)=>args.includes(key)?args[args.indexOf(key)+1]:fallback;
const digest=buffer=>crypto.createHash('sha256').update(buffer).digest('hex');
const reference=option('--reference','tools/inputs/terrain_equivalence.sha256');
const metadata=JSON.parse(fs.readFileSync(reference+'.json','utf8'));
const bytes=fs.readFileSync(reference);
assert.equal(digest(bytes),metadata.snapshotSha256,'Terrain reference snapshot changed');
const sources=JSON.parse(fs.readFileSync('source/terrain/inputs.json','utf8'));
assert.equal(digest(JSON.stringify(sources.files)),metadata.sourceInputsSha256,'Terrain reference source inputs changed');
const maps=JSON.parse(fs.readFileSync('source/terrain/index.json','utf8')).maps;
assert.deepEqual(Object.keys(metadata.maps).sort(),[...maps].sort(),'Terrain reference must cover all maps');
const rows=bytes.toString('utf8').trim().split(/\r?\n/).map(line=>line.split('\t'));
const paths=new Set();
for(const [sha,file] of rows){
 assert.match(sha,/^[a-f0-9]{64}$/);assert.match(file,/^art\/full\/terrain_chunks\/chibi[a-z0-9]+\/[\w]+\.bin$/);
 assert(!paths.has(file),'Duplicate terrain reference: '+file);paths.add(file);
 assert(maps.includes(file.split('/')[3]),'Undeclared terrain map: '+file);
}
assert.equal(rows.length,metadata.files);
for(const id of maps)assert.equal(rows.filter(row=>row[1].split('/')[3]===id).length,metadata.maps[id].chunks*3,id+' LOD count');
// The original catalog remains the source of truth for names, coverage and
// geometry. The current continuous painted surface has one aggregate per map.
// A user-supplied historical list can still be checked against its own bytes.
const historical=args.includes('--historical')||(args.includes('--reference')&&!args.includes('--surface'));
const surface=historical?null:JSON.parse(fs.readFileSync(option('--surface','tools/inputs/terrain_surface_v2.json'),'utf8'));
if(!historical){
 assert.equal(surface.schemaVersion,2);
 assert.equal(surface.historicalSnapshotSha256,metadata.snapshotSha256,'Terrain surface path list changed');
 assert.equal(surface.sourceInputsSha256,metadata.sourceInputsSha256,'Terrain surface inputs changed');
 assert.deepEqual(Object.keys(surface.maps).sort(),[...maps].sort(),'Terrain surface must cover all maps');
 for(const id of maps)assert.match(surface.maps[id],/^[a-f0-9]{64}$/,id+' surface hash');
}
if(args.includes('--declarations')){
 console.log('TERRAIN EQUIVALENCE DECLARATIONS PASS '+maps.length+' maps / '+rows.length+' historical transport hashes'+(historical?'':' / continuous surface v2'));
 process.exit(0);
}
const generated=option('--generated','_work/terrain/current');
let checked=0;
for(const id of maps){
 const group=rows.filter(([,file])=>file.split('/')[3]===id);
 const computed=crypto.createHash('sha256');
 for(const [sha,file] of group){
  const hash=digest(fs.readFileSync(path.join(generated,file)));
  if(historical)assert.equal(hash,sha,'Terrain differs from historical transport: '+file);
  computed.update(hash+'\t'+file+'\n');
  checked++;
 }
 if(!historical)assert.equal(computed.digest('hex'),surface.maps[id],id+' continuous surface differs');
 const actual=fs.readdirSync(path.join(generated,'art/full/terrain_chunks',id)).filter(file=>file.endsWith('.bin')).sort();
 assert.deepEqual(actual,group.map(([,file])=>path.basename(file)).sort(),id+' chunk file set');
 const manifest=JSON.parse(fs.readFileSync(path.join(generated,'art/full/terrain_chunks',id,'manifest.json')));
 const geometry={width:manifest.worldWidth,height:manifest.worldHeight,chunks:manifest.chunks.map(c=>({rect:c.rect,lods:Object.keys(c.lods).sort()}))};
 assert.equal(digest(JSON.stringify(geometry)),metadata.maps[id].geometrySha256,id+' geometry differs');
 const references=manifest.chunks.flatMap(c=>Object.values(c.lods).map(lod=>String(lod.texture).replace(/^res:\/\//,'')));
 assert.deepEqual(references.sort(),group.map(([,file])=>file).sort(),id+' manifest paths');
}
console.log('TERRAIN EQUIVALENCE PASS '+maps.length+' maps / '+checked+(historical?' historical chunks':' painted surface v2 chunks')+' / geometry, paths and LODs');
