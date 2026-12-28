import assert from 'node:assert/strict';
import path from 'node:path';
import fs from 'node:fs';
import {spawnSync} from 'node:child_process';
import {runGodot} from './lib/godot_process.mjs';

const run = (name, code, options = {}) => runGodot({engine: process.execPath,
  args: ['--input-type=module', '-e', code], directory: '_work/process-runner-tests', name, ...options});
assert.ok((await run('success', 'console.log("PASS")', {markers: ['PASS']})).ok);
assert.equal((await run('exit', 'process.exit(2)')).ok, false);
assert.equal((await run('missing-marker', 'console.log("other")', {markers: ['PASS']})).ok, false);
assert.equal((await run('script-error', 'console.error("SCRIPT ERROR: test");setInterval(()=>{},1000)')).ok, false);
for (const message of ['ERROR: Error calling deferred method: Method not found.', 'ERROR: Error calling from signal: missing method', "ERROR: Couldn't save project.binary", 'SELFTEST RESULT: FAIL']) {
  assert.equal((await run('fatal-'+message.slice(0,20).replace(/\W/g,'_'), 'console.error('+JSON.stringify(message)+');console.log("PASS")', {markers:['PASS']})).ok,false,message);
}
assert.ok((await run('known-nonfatal','console.error("ERROR: Failed to read the root certificate store.");console.log("PASS")',{markers:['PASS']})).ok);
const terrainError = 'ERROR: Missing HD terrain: chibil1';
const withPass = msg => 'console.error('+JSON.stringify(msg)+');console.log("BUILD FEEDBACK PASS")';
for (const [i, message] of [
  terrainError, 'ERROR: Missing HD unit atlas: 30', 'ERROR: Invalid terrain chunk: chibil1/0.bin',
  'ERROR: TEX 缺失（声明为正式高清，不能回退）: res://art/full/unit.png',
  'ERROR: Failed loading resource: res://art/full/units/30.png',
  'ERROR: 地形缩略图解码失败：chibil1', 'ERROR: Terrain decoded chunk exceeds resident budget',
].entries()) {
  assert.equal((await run('presentation-'+i, withPass(message), {markers:['BUILD FEEDBACK PASS']})).ok,false,message);
}
assert.ok((await run('no-view',withPass(terrainError),{checkPresentation:false,markers:['BUILD FEEDBACK PASS']})).ok);
assert.equal((await run('no-view-error',withPass('SCRIPT ERROR: invalid command'),{checkPresentation:false})).ok,false);
assert.equal((await run('split-terrain','process.stderr.write("ERROR: Missing HD te");setTimeout(()=>process.stderr.write("rrain: chibil1"),30);setInterval(()=>{},1000)',{timeout:5})).timedOut,false);
const environment = await run('profile-env', 'console.log(JSON.stringify({APPDATA:process.env.APPDATA,LOCALAPPDATA:process.env.LOCALAPPDATA,XDG_DATA_HOME:process.env.XDG_DATA_HOME,XDG_CACHE_HOME:process.env.XDG_CACHE_HOME,XDG_CONFIG_HOME:process.env.XDG_CONFIG_HOME}))');
assert.ok(environment.ok);
const profile = path.resolve('_work/process-runner-tests/profile-env-profile');
assert.deepEqual(JSON.parse(environment.output.trim()), {APPDATA:profile,LOCALAPPDATA:profile,
  XDG_DATA_HOME:path.join(profile,'data'),XDG_CACHE_HOME:path.join(profile,'cache'),XDG_CONFIG_HOME:path.join(profile,'config')});
const text = '实时性能日志🧭'.repeat(12000);
const stream = await run('stream-log', 'const text="实时性能日志🧭".repeat(12000);const data=Buffer.from(text);for(let i=0;i<data.length;i+=997)process.stdout.write(data.subarray(i,i+997));');
assert.ok(stream.ok);assert.equal(stream.output,text);assert.equal(fs.readFileSync(stream.log,'utf8'),text);
const timeout = await run('timeout', 'setInterval(()=>{},1000)', {timeout: 0.1});
assert.ok(timeout.timedOut && !timeout.ok && timeout.seconds < 5);
assert.equal(timeout.timeoutSeconds, 0.1);
assert.ok(timeout.idleSeconds > 0);
const split = await run('split-error', 'process.stderr.write("SCRIPT ER");setTimeout(()=>process.stderr.write("ROR: split"),30);setInterval(()=>{},1000)', {timeout: 10});
assert.ok(!split.ok && !split.timedOut && split.seconds < 5);
const tree = await run('child-tree', `import {spawn} from 'node:child_process';
  const child=spawn(process.execPath,['-e','setInterval(()=>{},1000)'],{stdio:'inherit',windowsHide:true});
  console.log('child pid '+child.pid);setInterval(()=>{},1000);`, {timeout: 1, markers:['child pid']});
assert.ok(tree.timedOut && tree.seconds < 5 && !tree.missing.length);
const log = path.resolve('_work/process-runner-tests/build-cli-timeout.log');
const cli = spawnSync(process.execPath, ['tools/godot_cli.mjs', '--timeout', '0.5', '--log', log,
  process.execPath, '-e', 'console.log("import phase");setInterval(()=>{},1000)'], {encoding:'utf8', timeout:8000});
assert.equal(cli.status, 1, cli.stdout + cli.stderr);
assert.match(cli.stderr, /exceeded 0\.5s.*since last output/);
assert.match(fs.readFileSync(log, 'utf8'), /import phase/);
console.log('ENGINE PROCESS PASS exit / markers / script errors / deadline / process termination / Windows and XDG profile isolation');
