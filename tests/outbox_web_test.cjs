'use strict';
const assert=require('node:assert/strict'),vm=require('node:vm'),fs=require('node:fs'),{webcrypto}=require('node:crypto');
const source=fs.readFileSync(require('node:path').join(__dirname,'../backend/web/app.js'),'utf8').split('async function loadRestoredWorkspace()')[0].replace(/function appearance\(value\) \{[\s\S]*?(?=let retryAfter)/, '');
function fixture(storage=new Map()) {
  let failStorage=false, mode='offline', sends=[], locked=false, received=new Map();
  let renders=0;
  const changePages=[];
  const nodes=new Map();
  const context=vm.createContext({console,crypto:webcrypto,TextEncoder,structuredClone,AbortSignal,Uint8Array,setTimeout,location:{protocol:'https:'},navigator:{locks:{request:async(_,options,callback)=>{if(locked)return callback(null);locked=true;try{await callback({});}finally{locked=false;}}}},localStorage:{getItem:k=>storage.get(k)??null,setItem:(k,v)=>{if(failStorage)throw Error('quota');storage.set(k,v);}},document:{getElementById:id=>{if(!nodes.has(id))nodes.set(id,{dataset:{},children:[{}],textContent:'',hidden:false});return nodes.get(id);}},render:()=>{renders++; vm.runInContext("lastRenderDay = dayKey(new Date()); if (typeof lastRenderedCursor !== 'undefined') lastRenderedCursor = cursor;",context);},dayKey:()=> 'today',refreshPrompts:()=>{},fetch:async(url,options)=>{
    if(url.includes('changes?') && changePages.length) {
      const page=changePages.shift();
      if (page instanceof Error) throw page;
      return {ok:true,json:async()=>page};
    }
    if(url.includes('changes?'))return {ok:true,json:async()=>({history:'h1',cursor:1,changes:[],more:false})};
    const mutation=JSON.parse(options.body);sends.push(mutation);
    assert([...storage.values()].some(value=>JSON.parse(value).outbox.some(x=>x.id===mutation.id)), 'must persist before sending');
    if(mode==='offline')throw Error('offline');
    if(mode==='changed')return {ok:false,status:412};
    if(mode==='reject')return {ok:false,status:400};
    if(!received.has(mutation.id))received.set(mutation.id,{history:'h1',record:{...mutation.record,revision:2}});
    if(mode==='lost')throw Error('lost response after commit');
    if(mode==='storageAfterAck')failStorage=true;
    return {ok:true,json:async()=>received.get(mutation.id)};
  }});
  vm.runInContext(source,context);
  const run=(code)=>vm.runInContext(code,context), journal=()=>JSON.parse([...storage.values()][0]);
  return {run,journal,storage,sends,received,changePages,renders:()=>renders,setMode:x=>mode=x,fail:x=>failStorage=x,init:async()=>{assert.equal(await run('openJournal("fixture")'),true);run('token="fixture";history=history||"h1";persistJournal()');}};
}
(async()=>{
 let f=fixture();await f.init();const accepted=await f.run('mutate(newRecord("task","Homework","details",""))');assert(accepted);assert.equal(f.journal().outbox.length,1);const operation=f.journal().outbox[0];assert.equal(f.sends.length,1);assert.equal(f.run('visibleRecords()[0].title'),'Homework');
 const second=await f.run('openJournal("fixture")').then(()=>false,e=>/Another DayOS tab/.test(e.message));assert(second);
 f.run('releaseJournal()');f=fixture(f.storage);await f.init();assert.deepEqual(f.journal().outbox[0],operation);f.setMode('lost');await f.run('sendPending()');assert.deepEqual(f.sends[0],operation);assert.equal(f.journal().outbox.length,1);f.setMode('ok');assert(await f.run('sendPending()'));assert.deepEqual(f.sends[1],operation);assert.equal(f.received.size,1);assert.equal(f.journal().outbox.length,0);
 f.setMode('changed');await f.run('mutate(newRecord("task","Second","", ""))');assert(f.journal().recoveryRequired);assert.equal(f.journal().outbox.length,1);
 let g=fixture();await g.init();g.fail(true);assert.equal(await g.run('mutate(newRecord("task","Unsaved","", ""))'),false);assert.equal(g.sends.length,0);assert.equal(g.journal().outbox.length,0);g.fail(false);g.setMode('reject');assert.equal(await g.run('mutate(newRecord("task","Rejected","", ""))'),false);assert.equal(g.journal().outbox.length,0);assert.equal(g.journal().recovery.length,1);
 let h=fixture();await h.init();h.setMode('storageAfterAck');await h.run('mutate(newRecord("task","Third","", ""))');assert.equal(h.journal().outbox.length,1);const retry=h.journal().outbox[0];h.fail(false);h.setMode('ok');assert(await h.run('sendPending()'));assert.deepEqual(h.sends[1],retry);assert.equal(h.journal().outbox.length,0);
 const paged=fixture();await paged.init();
 paged.run('kind="task";render()');
 paged.changePages.push(
   {history:'h2',cursor:1,changes:[{record:{id:'first',kind:'task',revision:1}}],more:true},
   Error('connection dropped before the last page'),
   {history:'h2',cursor:1,changes:[],more:false}
 );
 await paged.run('sync()');
 assert.equal(paged.renders(),1);
 assert.equal(paged.journal().history,'h2','persist the checkpoint even if a later page fails');
 await paged.run('sync()');
 assert.equal(paged.renders(),2,'retry must display changes from the earlier page');
 const purge=fixture();await purge.init();
 purge.run(`const original={...newRecord('task','Private title','',''),revision:3};
 const oldConflict={id:'old',local:original,server:original,resolved:true};
 const tombstone={id:original.id,kind:'task',title:'',deleted:true,purged:true,revision:4};
 applyRecord(original);applyConflict(oldConflict);applyRecord(tombstone);
 applyConflict({...oldConflict,local:{...tombstone,revision:3},server:{...tombstone,revision:3}});
 applyConflict(oldConflict);applyRecord(original);`);
 assert.equal(purge.run("conflicts.get('old').local.title"),'');
 assert.equal(purge.run('records.get(original.id).purged'),true);
 assert.equal(await purge.run('mutate(original)'),false);
 console.log('PASS: journal before send, competing tab, reload, lost response, stable replay, stale history, rejection, storage failures, interrupted paging');
})().catch(e=>{console.error(e);process.exit(1);});
