'use strict';
const assert = require('node:assert/strict');
const vm = require('node:vm');
const fs = require('node:fs');
const path = require('node:path');
const app = fs.readFileSync(path.join(__dirname, '../backend/web/app.js'), 'utf8');
const source = app.slice(app.indexOf('const pendingPurges = new Map();'), app.indexOf('function purgeControl('));
const timers = [], purges = [];
const context = vm.createContext({history:'checkpoint', token:'fixture', recoveryRequired:false,
  render(){}, sync(){}, purgeNow:async (...args)=>purges.push(args),
  setTimeout(fn, ms){assert.equal(ms,5000);timers.push(fn);}});
const run = code => vm.runInContext(code, context);
run(source);
(async()=>{
  run('schedulePurges([{id:"old",revision:1}]);');
  assert.equal(run('pendingPurges.has("old")'),true);
  assert.equal(purges.length,0);
  run('undoPurge("old")');await timers.shift()();assert.equal(purges.length,0);
  run('schedulePurges([{id:"old",revision:1}]);');
  run('schedulePurges([{id:"old",revision:1}]);');
  await timers.shift()();await timers.shift()();
  assert.equal(purges.length,1);assert.equal(purges[0][0].revision,1);assert.equal(purges[0][3],'checkpoint');
  run('schedulePurges([{id:"new",revision:2}]);token="changed";');await timers.shift()();
  assert.equal(purges.length,1);
  run('schedulePurges([{id:"new",revision:2}]);recoveryRequired=true;');await timers.shift()();
  assert.equal(purges.length,1);
  console.log('PASS: five-second purge delay, undo, duplicate scheduling, session change and recovery guards');
})().catch(e=>{console.error(e);process.exit(1)});
