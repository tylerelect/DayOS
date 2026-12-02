'use strict';
// Exercise the actual login block in a mock browser origin; no real credentials.
const assert=require('node:assert/strict'),vm=require('node:vm'),fs=require('node:fs');
const app=fs.readFileSync(require('node:path').join(__dirname,'../backend/web/app.js'),'utf8');
const source=app.slice(app.indexOf('const tokenKey ='),app.indexOf("$('retry').onclick"));
async function fixture({protocol='https:',stored=null,remember=true,fail=false,blocked=false}={}){
  let value=stored,reloads=0,validated=0,polled=0;
  const nodes=new Map(), $=id=>{if(!nodes.has(id))nodes.set(id,{checked:remember,disabled:false,hidden:false,value:'fixture-token',addEventListener(){},textContent:''});return nodes.get(id);};
  const context=vm.createContext({$,location:{protocol,reload(){reloads++;}},localStorage:{getItem(){if(blocked)throw Error('blocked');return value;},setItem(k,v){if(blocked)throw Error('blocked');value=v;},removeItem(){if(blocked)throw Error('blocked');value=null;}},openJournal:async()=>false,pauseForRecovery:()=>{},api:async()=>{validated++;if(fail){const e=Error('Unauthorized');e.status=401;throw e;}},sync:async()=>{polled++;},setInterval(){return 1;},clearInterval(){},confirm:()=>true});
  vm.runInContext('let token="",timer=null,outbox=[],recoveryRequired=false,recovery=[],journalKey=null,releaseJournal=null;\n'+source,context);
  await new Promise(resolve=>setImmediate(resolve));
  return {context,$,get value(){return value;},get reloads(){return reloads;},get validated(){return validated;},get polled(){return polled;},connect:()=>vm.runInContext('connect("fixture-token")',context)};
}
(async()=>{
 const remembered=await fixture();await remembered.connect();assert.equal(remembered.value,'fixture-token');assert.equal(remembered.polled,1);remembered.$('logout').onclick();assert.equal(remembered.value,null);assert.equal(remembered.reloads,1);
 const restored=await fixture({stored:'fixture-token'});assert.equal(restored.validated,1);assert.equal(restored.polled,1);
 const unchecked=await fixture({remember:false});await unchecked.connect();assert.equal(unchecked.value,null);assert.equal(unchecked.polled,1);
 const http=await fixture({protocol:'http:'});assert.equal(http.$('remember-token').checked,false);assert.equal(http.$('remember-token').disabled,true);await http.connect();assert.equal(http.value,null);
 const rejected=await fixture({stored:'revoked',fail:true});assert.equal(rejected.value,null);assert.equal(rejected.polled,0);
 const wrong=await fixture({fail:true});await wrong.connect();assert.equal(wrong.value,null);
 const blocked=await fixture({blocked:true});await blocked.connect();assert.equal(blocked.value,null);assert.equal(blocked.polled,1);
 console.log('PASS: HTTPS remember by default, automatic restore, opt-out, logout, rejected tokens, HTTP and blocked storage');
})().catch(e=>{console.error(e);process.exit(1);});
