#!/usr/bin/env python3
"""Offline DOM interaction test using a synthetic revisioned server; real TLS is tested separately."""
import pathlib, re, os
from playwright.sync_api import sync_playwright, expect
ROOT=pathlib.Path(__file__).resolve().parents[1]/'backend'/'web'
html=re.sub(r'<script[^>]*>.*?</script>|<link[^>]*>', '', (ROOT/'index.html').read_text())
with sync_playwright() as p:
    browser=p.chromium.launch(executable_path=os.environ.get('CHROMIUM','/usr/bin/chromium'),headless=True,args=['--no-sandbox'])
    page=browser.new_page(viewport={'width':390,'height':844}); errors=[]
    page.on('pageerror',lambda e: errors.append(str(e))); page.on('dialog',lambda d: d.accept())
    page.set_content(html); page.add_style_tag(content=(ROOT/'style.css').read_text())
    page.evaluate('''() => {
      let seq=0, ids=0; const rows=new Map(), changes=[];
      if(!crypto.randomUUID) Object.defineProperty(crypto,'randomUUID',{value:()=>`test-${++ids}`});
      const today=new Date(), a=new Date(today); a.setHours(10,0,0,0);const b=new Date(+a+3600000);
      const record=(id,kind,title,extra={})=>({id,kind,title,body:'',project:'',due:'',start:'',end:'',done:false,deleted:false,source:'Synthetic',model:'',created:new Date().toISOString(),revision:0,...extra});
      const save=r=>{r={...r,revision:++seq};if(r.kind==='task'&&r.done)r.completedAt=r.completedAt||new Date().toISOString();rows.set(r.id,r);changes.push({record:r});return r;};
      save(record('homework','task','Finish homework',{due:'2020-01-01'}));
      save(record('gym','event','Workout',{start:a.toISOString(),end:b.toISOString()}));
      save(record('meeting','event','Meeting',{start:new Date(+a+1800000).toISOString(),end:new Date(+b+1800000).toISOString()}));
      save(record('subject','subject','Computer science'));
      window.fetch=async(url,opts)=>{let result;if(url.includes('changes?after=')){const after=Number(url.split('after=')[1]);result={history:'fixture',cursor:seq,changes:changes.filter(c=>c.record.revision>after),more:false};}else if(url.endsWith('mutations')){const m=JSON.parse(opts.body);if((rows.get(m.record.id)?.revision||0)!==m.base)throw Error('Unexpected stale fixture write');result={history:'fixture',record:save(m.record)};}else throw Error(url);return {ok:true,status:200,json:async()=>result};};
    }''')
    page.add_script_tag(content=(ROOT/'app.js').read_text());page.locator('#token').fill('fixture');page.locator('#connect').click()
    expect(page.locator('#workspace')).to_be_visible();expect(page.get_by_role('heading',name='Did you finish Finish homework?')).to_be_visible();expect(page.locator('.heatmap span')).to_have_count(84)
    expect(page.get_by_role('heading',name='Detected work on your calendar')).to_be_visible();expect(page.get_by_role('button',name='Track as task')).to_have_count(1)
    check=page.locator('#completion-checks article');check.get_by_role('button',name='Postpone').click();expect(page.locator('#task-dialog')).to_be_visible();page.get_by_role('button',name='Reschedule',exact=True).click();page.get_by_role('button',name='Extend +1 hour').click();page.get_by_role('button',name='Save',exact=True).click();expect(page.locator('#task-dialog')).to_be_hidden();expect(check).to_have_count(0)
    page.get_by_role('button',name='Calendar',exact=True).click();page.get_by_role('button',name='Day',exact=True).click();expect(page.locator('.timeline-block')).to_have_count(3);assert page.locator('.timeline-block').first.evaluate('(e)=>e.style.width')
    page.get_by_role('button',name='Academics',exact=True).click();page.get_by_role('button',name='New assignment / exam').click();page.locator('#task-dialog').get_by_label('Title',exact=True).fill('Java final');page.get_by_role('button',name='Save',exact=True).click();expect(page.get_by_role('heading',name='Java final')).to_be_visible();page.get_by_role('button',name='Plan study session').click();page.get_by_role('button',name='Save',exact=True).click();expect(page.get_by_role('heading',name='Study: Java final')).to_be_visible();session=page.locator('article').filter(has=page.get_by_role('heading',name='Study: Java final'));session.get_by_role('button',name='Complete',exact=True).click();expect(session.get_by_role('button',name='Reopen',exact=True)).to_be_visible()
    page.get_by_role('button',name='Today',exact=True).click();expect(page.locator('.heatmap .heat-1')).to_have_count(1)
    assert not errors, errors
    browser.close()
print('PASS: browser dashboard, task detection, postpone, hourly timeline, academic task and study-session completion (synthetic server)')
