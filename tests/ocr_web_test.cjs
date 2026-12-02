'use strict';
// Verify the browser adapter's contract without claiming that the optional OCR engine ran.
const assert=require('node:assert/strict'),vm=require('node:vm'),fs=require('node:fs');
const source=fs.readFileSync(require('node:path').join(__dirname,'../backend/web/ocr.js'),'utf8');
(async()=>{
 let closed=0, terminated=0, draws=0, called=0, options, reply='  Homework due Friday  ', width=100,height=80;
 const bitmap=()=>({width,height,close(){closed++;}});
 const canvas={width:0,height:0,getContext(){return {fillRect(){},drawImage(){draws++;}};}};
 const context=vm.createContext({TextEncoder,DOMException,AbortController,createImageBitmap:async()=>bitmap(),document:{createElement(tag){assert.equal(tag,'canvas');return canvas;}},Tesseract:{createWorker:async(lang,mode,opts)=>{called++;assert.equal(lang,'eng');assert.equal(mode,1);options=opts;return{recognize:async(image)=>{assert.equal(image,canvas);return{data:{text:reply}};},terminate:async()=>{terminated++;}};}}});
 vm.runInContext(source,context);const adapter=context.DayOSOCR;
 assert.throws(()=>adapter.validate({type:'image/svg+xml',size:1}),/PNG/);assert.throws(()=>adapter.validate({type:'image/png',size:25000001}),/25 MB/);
 assert.equal(await adapter.recognize({type:'image/png',size:100}),'Homework due Friday');
 assert.equal(options.workerPath,'/ocr/worker.min.js');assert.equal(options.corePath,'/ocr');assert.equal(options.langPath,'/ocr');assert.equal(options.workerBlobURL,false);
 assert.equal(draws,1);assert.equal(terminated,1);assert.equal(closed,1);assert.equal(canvas.width,0);
 width=16001;await assert.rejects(adapter.recognize({type:'image/png',size:100}),/32 megapixels/);assert.equal(called,1);assert.equal(closed,2);width=100;
 reply='';await assert.rejects(adapter.recognize({type:'image/png',size:100}),/No readable text/);assert.equal(terminated,2);
 reply='x'.repeat(200001);await assert.rejects(adapter.recognize({type:'image/png',size:100}),/too long/);assert.equal(terminated,3);
 const cancelled=new AbortController();cancelled.abort();await assert.rejects(adapter.recognize({type:'image/png',size:100},undefined,cancelled.signal),e=>e.name==='AbortError');assert.equal(called,3);
 const absent=vm.createContext({fetch:async(url)=>{assert.equal(url,'/ocr/available.json');return {ok:true,json:async()=>({installed:false})};},TextEncoder,DOMException});vm.runInContext(source,absent);await assert.rejects(absent.DayOSOCR.recognize({type:'image/jpeg',size:100}),/not installed/);
 console.log('PASS: local OCR adapter paths, image/text limits, cancellation, cleanup, missing-engine guidance (mock engine; no real OCR)');
})().catch(e=>{console.error(e);process.exit(1);});
