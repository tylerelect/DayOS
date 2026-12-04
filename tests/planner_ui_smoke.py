#!/usr/bin/env python3
"""Offline DOM interaction test using a synthetic revisioned server; real TLS is tested separately."""
import contextlib, pathlib, re, os
from playwright.sync_api import sync_playwright, expect
from browser_driver import launch_browser
ROOT=pathlib.Path(__file__).resolve().parents[1]/'backend'/'web'
html=re.sub(r'<script[^>]*>.*?</script>|<link[^>]*>', '', (ROOT/'index.html').read_text())
with sync_playwright() as p, contextlib.ExitStack() as cleanup:
    browser=launch_browser(p)
    cleanup.callback(browser.close)
    page=browser.new_page(viewport={'width':390,'height':844}); errors=[]; confirmations=[]
    page.on('pageerror',lambda e: errors.append(str(e))); page.on('dialog',lambda d: (confirmations.append(d.message),d.accept()))
    page.route('https://fixture.test/**', lambda route: route.fulfill(body=html, content_type='text/html'))
    page.goto('https://fixture.test/'); page.add_style_tag(content=(ROOT/'style.css').read_text())
    page.evaluate('''() => {
      let seq=0, ids=0; const rows=new Map(), changes=[], conflicts=new Map();window.fixturePurgeConflict=false;window.fixturePurgeCalls=0;
      if(!crypto.randomUUID) Object.defineProperty(crypto,'randomUUID',{value:()=>`test-${++ids}`});
      const today=new Date(), a=new Date(today); a.setHours(10,0,0,0);const b=new Date(+a+3600000);
      const record=(id,kind,title,extra={})=>({id,kind,title,body:'',project:'',due:'',start:'',end:'',done:false,deleted:false,source:'Synthetic',model:'',created:new Date().toISOString(),revision:0,...extra});
      const save=r=>{r={...r,revision:++seq};if(r.kind==='task'&&r.done)r.completedAt=r.completedAt||new Date().toISOString();rows.set(r.id,r);changes.push({record:r});return r;};
      save(record('homework','task','Finish homework',{due:'2020-01-01',profile:'School'}));
      save(record('gym','event','Workout',{start:a.toISOString(),end:b.toISOString()}));
      save(record('apple-recurring','event','Recurring Apple fixture',{start:new Date(+a+32000).toISOString(),end:new Date(+b+47000).toISOString(),appleBaseline:"baseline-fixture",appleRecurringEvent:true}));
      save(record('meeting','event','Meeting',{start:new Date(+a+1800000).toISOString(),end:new Date(+b+1800000).toISOString()}));
      save(record('subject','subject','Computer science'));
      for(let i=1;i<=3;i++){const start=new Date(a);start.setDate(start.getDate()-7*i);save(record('weekly-'+i,'event','Weekly workout',{start:start.toISOString(),end:new Date(+start+3600000).toISOString()}));}
      window.fixtureSave=save; window.fixtureRows=rows; window.fixtureRecord=record; window.fixtureConflict=c=>{seq++;c.server.revision=seq;c.local.revision=seq-1;conflicts.set(c.id,c);changes.push({conflict:c});}; window.fetch=async(url,opts)=>{let result;if(url.includes('changes?after=')){const after=Number(url.split('after=')[1]);result={history:'fixture',cursor:seq,changes:changes.filter(c=>(c.record?.revision??c.conflict?.server?.revision??0)>after),more:false};}else if(url.endsWith('conflicts/resolve')){const request=JSON.parse(opts.body),c={...conflicts.get(request.id),resolved:true};conflicts.set(c.id,c);result={history:'fixture',conflict:c};}else if(url.endsWith('mutations')){const m=JSON.parse(opts.body);if((rows.get(m.record.id)?.revision||0)!==m.base)throw Error('Unexpected stale fixture write');result={history:'fixture',record:save(m.record)};}else if(url.endsWith('purge')){window.fixturePurgeCalls++;const m=JSON.parse(opts.body),current=rows.get(m.id);if(window.fixturePurgeConflict||current?.revision!==m.expected)return {ok:false,status:409};const purged={...current,revision:++seq,purged:true};rows.set(m.id,purged);changes.push({record:purged});result={history:'fixture',record:purged};}else throw Error(url);return {ok:true,status:200,json:async()=>result};};
    }''')
    page.add_script_tag(content=(ROOT/'recurrence.js').read_text());page.add_script_tag(content=(ROOT/'ocr.js').read_text());page.add_script_tag(content=(ROOT/'project-planning.js').read_text());page.add_script_tag(content=(ROOT/'app.js').read_text());page.locator('#token').fill('fixture');page.locator('#connect').click()
    expect(page.locator('#workspace')).to_be_visible();expect(page.get_by_role('heading',name='Did you finish Finish homework?')).to_be_visible();expect(page.locator('.heatmap button')).to_have_count(84)
    # Match the native Today plan even when input is unsorted and includes completed work.
    assert page.evaluate('''() => {
      const now = new Date(2026, 11, 2, 12), today = '2026-12-02';
      const start = new Date(2026, 11, 2, 13).toISOString(), end = new Date(2026, 11, 2, 14).toISOString();
      const task = (id, title, due, extra = {}) => ({id, title, due, start, end, kind: 'task', ...extra});
      const {tasks, events} = todayRecords([
        task('z', 'Zulu', today, {priority:'high'}), task('a', 'Alpha', today, {priority:'low'}),
        task('late', 'Late', '2026-12-01'), task('later', 'Later', '2026-12-03'),
        task('done', 'Done', today, {done:true}), task('deleted', 'Deleted', today, {deleted:true}),
        {id:'event', kind:'event', start, end},
        {id:'past', kind:'event', start:'2026-12-01', end:today, allDay:true}
      ], now);
      return JSON.stringify(Object.values(dailyPlan(tasks, events, now)).map(rows => rows.map(r => r.id)));
    }''') == '[["late"],["z","a"],["later"],["event"]]'
    # Settings uses semantic button states and the uploaded icons, not fallback glyphs.
    page.get_by_role('button',name='Settings',exact=True).click()
    expect(page.locator('#heading')).to_have_text('Settings')
    expect(page.locator('#nav [data-kind="settings"] svg circle')).to_have_count(2)
    show_all = page.get_by_role('checkbox', name='Show all profiles')
    show_school = page.get_by_role('checkbox', name='Show School')
    expect(show_all).to_be_checked()
    expect(show_school).to_be_disabled()
    show_all.uncheck()
    expect(show_school).to_be_enabled()
    show_school.uncheck()
    page.locator('#nav [data-kind="today"]').click()
    expect(page.get_by_text('Finish homework', exact=True)).to_have_count(0)
    page.locator('#nav [data-kind="settings"]').click()
    show_all.check()
    page.locator('#nav [data-kind="today"]').click()
    expect(page.get_by_role('heading', name='Did you finish Finish homework?')).to_be_visible()
    page.locator('#nav [data-kind="settings"]').click()
    page.locator('summary',has_text='Theme color').click()
    expect(page.locator('.theme-card')).to_have_count(11)
    for scheme in ['light','dark']:
        page.emulate_media(color_scheme=scheme)
        for name, background in [('red','rgb(220, 38, 38)'),('orange','rgb(234, 88, 12)'),('yellow','rgb(234, 179, 8)'),('green','rgb(22, 163, 74)'),('blue','rgb(37, 99, 235)'),('indigo','rgb(79, 70, 229)'),('violet','rgb(147, 51, 234)'),('frost','rgb(229, 238, 244)'),('slate','rgb(47, 54, 69)'),('midnight','rgb(15, 23, 42)'),('ocean','rgb(23, 126, 121)')]:
            choice=page.locator(f'.theme-card[data-theme-choice="{name}"]')
            choice.click()
            expect(choice).to_have_attribute('aria-pressed','true')
            expect(page.locator('html')).to_have_attribute('data-button-theme',name)
            assert page.locator('.theme-card[aria-pressed="true"]').count()==1
            expect(page.locator('#nav [data-kind="settings"]')).to_have_css('background-color',background)
            expect(page.locator('#logout')).to_have_css('background-color','rgb(180, 35, 45)')
    for scheme in ['light','dark']:
        page.emulate_media(color_scheme=scheme)
        hexfield=page.locator('#custom-theme-hex')
        hexfield.fill('#FFFFFF');page.get_by_role('button',name='Apply color').click()
        expect(page.locator('html')).to_have_attribute('data-button-theme','#ffffff')
        expect(page.locator('#nav [data-kind="settings"]')).to_have_css('background-color','rgb(255, 255, 255)')
        expect(page.locator('#nav [data-kind="settings"]')).to_have_css('color','rgb(0, 0, 0)')
        page.locator('#custom-theme-color').fill('#000000')
        expect(page.locator('html')).to_have_attribute('data-button-theme','#000000')
        expect(page.locator('#nav [data-kind="settings"]')).to_have_css('color','rgb(255, 255, 255)')
        hexfield.fill('bad');page.get_by_role('button',name='Apply color').click()
        expect(hexfield).to_have_attribute('aria-invalid','true')
        expect(page.locator('html')).to_have_attribute('data-button-theme','#000000')
        hexfield.fill('#ABC');page.evaluate("fixtureSave(fixtureRecord('theme-test-project','project','Sync while editing'))")
        page.wait_for_timeout(1200);expect(hexfield).to_have_value('#ABC')
        page.get_by_role('button',name='Reset to Ocean').click()
        expect(page.locator('html')).to_have_attribute('data-button-theme','ocean')
    page.get_by_role('button',name='Academics',exact=True).click()
    expect(page.locator('#nav [data-kind="academics"] svg circle[cx="17"][cy="18"]')).to_have_count(1)
    pencil=page.get_by_role('button',name='New subject',exact=True).locator('svg')
    expect(pencil.locator('path')).to_have_count(2)
    expect(pencil.locator('path').last).to_have_attribute('d','m15 5 4 4')
    page.get_by_role('button',name='Home',exact=True).click()

    expect(page.get_by_role('heading',name='Detected work on your calendar')).to_be_visible();page.locator('#items').get_by_text('Review 1 individual calendar items',exact=True).click();expect(page.get_by_role('button',name='Track as task')).to_have_count(1)
    candidate=page.locator('.recurrence-card').filter(has_text='Weekly workout');expect(candidate).to_have_count(1)
    candidate.click();review=page.locator('#recurrence-dialog');expect(review).to_be_visible();expect(review.get_by_label('Title',exact=True)).to_have_value('Weekly workout');review.get_by_text('All 3 dated records and gaps').click();expect(review.get_by_text('7 calendar-day gap',exact=False)).to_have_count(2)
    review.get_by_role('button',name='Confirm & save').click();expect(review).to_be_hidden();expect(candidate).to_contain_text('Reviewed')
    assert page.evaluate("[...fixtureRows.values()].filter(r=>r.title==='Weekly workout'&&!r.deleted).every(r=>r.calendarOverride!==true)")
    # Direct removal and Undo are local during the three-second grace period.
    expect(page.locator('#nav button').last).to_have_text('Recently Deleted')
    expect(page.locator('#nav [data-kind="academics"] svg')).to_have_count(1)
    page.emulate_media(color_scheme='dark');trash=page.locator('#trash-nav');expect(trash).to_have_attribute('data-has-items','false')
    assert trash.locator('svg').evaluate('(e)=>getComputedStyle(e).color')=='rgb(255, 255, 255)'
    page.get_by_role('button',name='Ignore repeating suggestion: Weekly workout').click();expect(candidate).to_have_count(0)
    notice=page.locator('.remove-notice');expect(notice).to_be_visible();notice.get_by_role('button',name='Undo ignore').click();expect(candidate).to_have_count(1);expect(notice).to_have_count(0);expect(candidate).to_contain_text('Reviewed')
    assert page.evaluate("[...fixtureRows.values()].find(r=>r.kind==='setting').body")=='reviewed'
    candidate.click();review.get_by_role('button',name='Ignore suggestion',exact=True).click();expect(review).to_be_hidden();expect(candidate).to_have_count(0);expect(notice).to_be_visible()
    expect(notice).to_have_count(0,timeout=5000);expect(trash).to_have_attribute('data-has-items','true',timeout=5000)
    assert trash.locator('svg').evaluate('(e)=>getComputedStyle(e).color')=='rgb(248, 113, 113)'
    expect(page.locator('#items').get_by_text('Review 1 individual calendar items',exact=True)).to_be_visible()
    assert page.evaluate("[...fixtureRows.values()].filter(r=>r.kind==='setting').length")==1
    assert page.evaluate("[...fixtureRows.values()].filter(r=>r.kind==='event'&&!r.id.endsWith('-series')&&r.title==='Weekly workout'&&!r.deleted).length")==3
    trash.click();expect(page.get_by_role('heading',name='Weekly workout')).to_be_visible();page.get_by_role('button',name='Restore suggestion').click();expect(trash).to_have_attribute('data-has-items','false');page.get_by_role('button',name='Home',exact=True).click();expect(candidate).to_have_count(1)
    candidate.click();review.get_by_role('button',name='Ignore suggestion').click();expect(notice).to_be_visible();notice.get_by_role('button',name='Undo ignore').click();expect(candidate).to_have_count(1)
    # Test an externally created task arriving through the live one-second poll.
    page.get_by_role('button',name='Tasks',exact=True).click();page.evaluate("fixtureSave(fixtureRecord('remote-task','task','Remote task from another device'))");expect(page.get_by_role('heading',name='Remote task from another device')).to_be_visible(timeout=5000)
    page.evaluate("fixtureSave(fixtureRecord('apple-issue','event','Apple conflict',{appleIssue:'Apple and DayOS versions differ',appleObserved:'observed-before'}))")
    page.get_by_role('button',name='Conflicts',exact=True).click();expect(page.get_by_text('Apple and DayOS versions differ',exact=True)).to_be_visible(timeout=5000)
    page.get_by_role('button',name='Keep Apple version',exact=True).click();page.wait_for_function("() => fixtureRows.get('apple-issue').appleResolution === 'apple'")
    assert page.evaluate("fixtureRows.get('apple-issue').appleObserved")=='observed-before'
    page.evaluate("fixtureSave({...fixtureRows.get('apple-issue'),id:'deleted-apple-issue',title:'Deleted Apple conflict',deleted:true,appleIssue:'Deleted Apple and DayOS versions differ',appleObserved:'deleted-observed',appleResolution:null})")
    expect(page.get_by_role('button',name='Conflicts',exact=True)).to_be_visible();page.get_by_role('button',name='Conflicts',exact=True).click()
    expect(page.get_by_role('heading',name='Deleted record: Deleted Apple conflict')).to_be_visible(timeout=5000)
    page.get_by_role('button',name='Keep DayOS version',exact=True).last.click()
    page.wait_for_function("() => fixtureRows.get('deleted-apple-issue').appleResolution === 'dayos'")
    assert page.evaluate("fixtureRows.get('deleted-apple-issue').appleObserved")=='deleted-observed'
    assert any(message=='Delete this changed item from Apple?' for message in confirmations)
    page.evaluate("fixtureSave(fixtureRecord('series-apple-issue','task','Repeating Apple conflict',{deleted:true,appleIssue:'Series confirmation required',appleObserved:'recurring-observed',appleRecurringReminder:true,appleDeleteRequested:true}))")
    series_issue = page.locator('article').filter(has=page.get_by_role('heading',name='Deleted record: Repeating Apple conflict'))
    expect(series_issue).to_be_visible(timeout=5000)
    series_issue.get_by_role('button',name='Keep DayOS version',exact=True).click()
    page.wait_for_function("() => fixtureRows.get('series-apple-issue').appleDeleteSeries === true")
    assert any(message=='Delete the entire Apple Reminders series?' for message in confirmations)
    page.evaluate("fixtureConflict({id:'sync-metadata-conflict',local:fixtureRecord('sync-metadata-record','event','Metadata conflict',{appleIdentity:'original-apple-event',appleBaseline:'baseline-local'}),server:fixtureRecord('sync-metadata-record','event','Metadata conflict',{appleIdentity:'original-apple-event',appleBaseline:'baseline-server'}),resolved:false})")
    page.get_by_role('button',name='Conflicts',exact=True).click()
    expect(page.get_by_text('Apple sync baseline — server: baseline-server · submitted: baseline-local',exact=True)).to_be_visible(timeout=5000)
    expect(page.get_by_text(re.compile('Server revision .* Submitted revision'))).to_be_visible()
    page.get_by_role('button',name='Keep server version',exact=True).click()
    # An authorized Apple worker, not the browser, acknowledges resolved issues.
    page.evaluate("""() => {for(const id of ['apple-issue','deleted-apple-issue','series-apple-issue']) {
        const r=fixtureRows.get(id);fixtureSave({...r,appleIssue:'',appleObserved:'',appleResolution:'',appleDeleteRequested:false});
    }}""")
    expect(page.get_by_text('No unresolved conflicts.',exact=True)).to_be_visible(timeout=5000)
    page.get_by_role('button',name='Home',exact=True).click()
    for width,height in [(1920,1080),(3840,2160),(390,844)]:
        page.set_viewport_size({'width':width,'height':height})
        assert page.evaluate('document.documentElement.scrollWidth <= innerWidth + 1'), (width,page.evaluate('document.documentElement.scrollWidth'))
        if width>=1920:
            assert page.locator('.dashboard').evaluate('(e)=>getComputedStyle(e).gridTemplateColumns.split(" ").length')==3
            assert page.locator('#workspace').evaluate('(e)=>e.getBoundingClientRect().width')>=width-1
            assert page.locator('#nav').evaluate('(e)=>getComputedStyle(e).flexDirection')=='column'
        else: assert page.locator('.dashboard').evaluate('(e)=>getComputedStyle(e).flexDirection')=='column'

    check=page.locator('#completion-checks article');check.get_by_role('button',name='Postpone').click();expect(page.locator('#task-dialog')).to_be_visible();page.get_by_role('button',name='Reschedule',exact=True).click();expect(page.get_by_role('button',name='Extend +1 hour')).to_have_count(0);page.get_by_role('button',name='Tomorrow').click();page.get_by_role('button',name='Save',exact=True).click();expect(page.locator('#task-dialog')).to_be_hidden();expect(check).to_have_count(0)
    page.get_by_role('button',name='Calendar',exact=True).click();page.get_by_role('button',name='Day',exact=True).click();expect(page.locator('.timeline-block')).to_have_count(3);assert page.locator('.timeline-block').first.evaluate('(e)=>e.style.width')
    page.get_by_role('button',name='Academics',exact=True).click();page.get_by_role('button',name='New assignment / exam').click();task=page.locator('#task-dialog');task.get_by_label('Title',exact=True).fill('Java final');priority=task.locator('#task-priority');expect(priority.locator('option')).to_have_count(4);priority.select_option('high');page.get_by_role('button',name='Save',exact=True).click();expect(page.get_by_role('heading',name='Java final')).to_be_visible();assert page.evaluate("[...fixtureRows.values()].find(r=>r.title==='Java final').priority")=='high';assignment=page.locator('article').filter(has=page.get_by_role('heading',name='Java final'));assignment.get_by_role('button',name='Edit',exact=True).click();priority=task.locator('#task-priority');expect(priority).to_have_value('high');priority.select_option('low');page.get_by_role('button',name='Save',exact=True).click();assert page.evaluate("[...fixtureRows.values()].find(r=>r.title==='Java final').priority")=='low';assignment=page.locator('article').filter(has=page.get_by_role('heading',name='Java final'));expect(assignment.get_by_text('Priority low',exact=False)).to_be_visible();page.get_by_role('button',name='Plan study session').click();page.get_by_role('button',name='Save',exact=True).click();expect(page.get_by_role('heading',name='Study: Java final')).to_be_visible();session=page.locator('article').filter(has=page.get_by_role('heading',name='Study: Java final'));session.get_by_role('button',name='Complete',exact=True).click();expect(session.get_by_role('button',name='Reopen',exact=True)).to_be_visible()
    page.get_by_role('button',name='Home',exact=True).click();expect(page.locator('.heatmap .heat-1')).to_have_count(1);page.locator('.heatmap .heat-1').click();expect(page.get_by_role('heading',name=re.compile('^Completed '))).to_be_visible();page.get_by_role('button',name='Close',exact=True).click()
    # Native Live Text clipboard workflow does not require the optional OCR engine.
    page.get_by_role('button',name='Inbox',exact=True).click();page.get_by_role('button',name='Import image / Live Text',exact=True).click()
    capture=page.locator('#capture-dialog');expect(capture).to_be_visible();expect(capture.get_by_role('button',name='Save to Inbox')).to_be_disabled()
    page.evaluate("""() => {if(!crypto.subtle)Object.defineProperty(crypto,'subtle',{value:{digest:async()=>new Uint8Array(32).fill(7).buffer}})}""")
    capture.get_by_label('Review extracted text').fill('Finish Java homework <script>literal</script>')
    assert page.evaluate("[...fixtureRows.values()].filter(r=>r.kind==='source').length")==0
    capture.get_by_role('button',name='Save to Inbox').click();expect(capture).to_be_hidden()
    expect(page.get_by_role('heading',name='Image capture',exact=True)).to_be_visible()
    assert page.evaluate("[...fixtureRows.values()].find(r=>r.kind==='source').body")=='Finish Java homework <script>literal</script>'
    page.get_by_role('button',name='Import image / Live Text',exact=True).click();capture.get_by_label('Review extracted text').fill('Finish Java homework <script>literal</script>');capture.get_by_role('button',name='Save to Inbox').click();expect(capture.get_by_role('status')).to_contain_text('already captured');assert page.evaluate("[...fixtureRows.values()].filter(r=>r.kind==='source').length")==1
    capture.get_by_role('button',name='Cancel',exact=True).click();expect(capture).to_be_hidden()
    # Daily plan is live; an older AI snapshot remains available only through its viewer.
    page.evaluate("""() => {const day=new Date(); const d=day.getFullYear()+'-'+String(day.getMonth()+1).padStart(2,'0')+'-'+String(day.getDate()).padStart(2,'0'); const tomorrow=new Date(day);tomorrow.setDate(day.getDate()+1);const end=tomorrow.getFullYear()+'-'+String(tomorrow.getMonth()+1).padStart(2,'0')+'-'+String(tomorrow.getDate()).padStart(2,'0');fixtureSave(fixtureRecord('all-day-fixture','event','All-day fixture',{allDay:true,start:d,end,source:'Calendar: Synthetic'}));fixtureSave(fixtureRecord('purge-fixture','event','Purged fixture',{deleted:true,start:d,end}));fixtureSave(fixtureRecord('old-briefing','overview','Saved old analysis',{created:'2020-01-01T12:00:00Z',body:'Stale UTC paragraph'}));}""")
    page.get_by_role('button',name='Home',exact=True).click();expect(page.get_by_role('button',name=re.compile('Your plan today'))).to_be_visible();expect(page.get_by_text('Older snapshot — not today’s live plan.',exact=True)).to_be_visible();expect(page.locator('#items').get_by_text('Stale UTC paragraph',exact=True)).to_have_count(0)
    page.locator('#items').get_by_role('button',name='View overview').click();expect(page.locator('#task-dialog').get_by_text('Stale UTC paragraph',exact=True)).to_be_visible();page.locator('#task-dialog').get_by_role('button',name='Close').click()
    page.get_by_role('button',name='Calendar',exact=True).click();page.locator('.calendar-toolbar').get_by_role('button',name='Day',exact=True).click();expect(page.locator('.all-day-chip').filter(has_text='All-day fixture')).to_have_count(1);expect(page.locator('.timeline-block').filter(has_text='All-day fixture')).to_have_count(0)
    page.locator('.calendar-toolbar').get_by_role('button',name='3 days',exact=True).click();days=page.locator('.timeline-day');all_day_start=page.evaluate("fixtureRows.get('all-day-fixture').start");all_day_end=page.evaluate("fixtureRows.get('all-day-fixture').end");page.locator('.all-day-chip').filter(has_text='All-day fixture').drag_to(days.nth(1).locator('.all-day-row'));event=page.locator('#task-dialog');expect(event.get_by_text('Proposed move.',exact=False)).to_be_visible();proposed=page.evaluate("[document.querySelector('#task-dialog input[type=date]').value, fixtureRows.get('all-day-fixture').start, fixtureRows.get('all-day-fixture').end]");assert proposed[0] != all_day_start and proposed[1:] == [all_day_start,all_day_end];event.get_by_role('button',name='Cancel',exact=True).click();expect(event).to_be_hidden()
    timed_before=page.evaluate("[fixtureRows.get('meeting').start,fixtureRows.get('meeting').end]");page.evaluate("""() => { const lane=document.querySelectorAll('.timeline-lane')[1], d=new Date(); d.setHours(0,0,0,0); d.setDate(d.getDate()+1); const r=fixtureRows.get('meeting'); dropCalendarEvent({preventDefault(){},dataTransfer:{getData:()=>JSON.stringify({id:r.id,revision:r.revision,start:r.start,end:r.end,allDay:false,sourceDay:d.toISOString().slice(0,10)})},clientY:lane.getBoundingClientRect().top+100},d,lane); }""");event=page.locator('#task-dialog');expect(event.get_by_text('Proposed move.',exact=False)).to_be_visible();proposed_timed=page.evaluate("[document.querySelector('#task-dialog input[type=datetime-local]').value, fixtureRows.get('meeting').start, fixtureRows.get('meeting').end]");assert proposed_timed[0].split('T')[0] != timed_before[0][:10] and proposed_timed[1:] == timed_before;event.get_by_role('button',name='Cancel',exact=True).click();expect(event).to_be_hidden();page.locator('.calendar-toolbar').get_by_role('button',name='Day',exact=True).click()
    page.locator('.all-day-chip').filter(has_text='All-day fixture').click();event=page.locator('#task-dialog');expect(event.get_by_label('All day',exact=True)).to_be_checked();event.get_by_label('Title',exact=True).fill('Updated all-day event');event.get_by_role('button',name='Save',exact=True).click();expect(event).to_be_hidden();expect(page.locator('.all-day-chip').filter(has_text='Updated all-day event')).to_have_count(1);assert page.evaluate("fixtureRows.get('all-day-fixture').calendarOverride") is True
    page.locator('.timeline-block').filter(has_text='Recurring Apple fixture').click();event=page.locator('#task-dialog');scope=event.get_by_label('This and future Apple occurrences',exact=True);expect(scope).not_to_be_checked();expect(event.get_by_text('Apple Calendar applies the edit from this occurrence forward',exact=False)).to_be_visible();scope.check();event.get_by_role('button',name='Save',exact=True).click();expect(event).to_be_hidden();assert page.evaluate("fixtureRows.get('apple-recurring').appleFutureEvents") is True;apple_dates=page.evaluate("[fixtureRows.get('apple-recurring').start,fixtureRows.get('apple-recurring').end]");assert apple_dates[0].endswith(":32.000Z") and apple_dates[1].endswith(":47.000Z")
    page.locator('.timeline-block').filter(has_text='Recurring Apple fixture').click();event=page.locator('#task-dialog');expect(event.get_by_label('This and future Apple occurrences',exact=True)).not_to_be_checked();event.get_by_role('button',name='Save',exact=True).click();assert page.evaluate("fixtureRows.get('apple-recurring').appleFutureEvents") is False;assert page.evaluate("[fixtureRows.get('apple-recurring').start,fixtureRows.get('apple-recurring').end]") == apple_dates
    page.locator('.timeline-block').filter(has_text='Meeting').click();expect(event.get_by_role('heading',name='Edit event')).to_be_visible();event.get_by_label('Title',exact=True).fill('Edited meeting');event.get_by_role('button',name='Save',exact=True).click();expect(event).to_be_hidden();expect(page.locator('.timeline-block').filter(has_text='Edited meeting')).to_have_count(1)
    page.get_by_role('button',name='New event',exact=True).click();event.get_by_label('Title',exact=True).fill('New calendar event');category=event.locator('#event-category');expect(category.locator('option')).to_have_count(4);expect(category).to_have_value('');category.select_option('School');event.get_by_role('button',name='Save',exact=True).click();expect(event).to_be_hidden();expect(page.locator('.timeline-block').filter(has_text='New calendar event')).to_have_count(1);assert page.evaluate("[...fixtureRows.values()].find(r=>r.title==='New calendar event').profile")=='School'
    page.locator('.timeline-block').filter(has_text='New calendar event').click();category=event.locator('#event-category');expect(category).to_have_value('School');category.select_option('Work');event.get_by_role('button',name='Save',exact=True).click();expect(event).to_be_hidden();assert page.evaluate("[...fixtureRows.values()].find(r=>r.title==='New calendar event').profile")=='Work'
    # Scheduled task dragging uses the same proposal flow while preserving its deadline.
    page.evaluate("""() => { const a=new Date();a.setHours(10,0,0,0);fixtureSave(fixtureRecord('drag-task','task','Drag task fixture',{start:a.toISOString(),end:new Date(+a+3600000).toISOString(),due:dayKey(a),priority:'high'})); }""")
    page.get_by_role('button',name='Calendar',exact=True).click()
    page.locator('.calendar-toolbar').get_by_role('button',name='Today',exact=True).click()
    page.locator('.calendar-toolbar').get_by_role('button',name='3 days',exact=True).click()
    before=page.evaluate("[fixtureRows.get('drag-task').start,fixtureRows.get('drag-task').end,fixtureRows.get('drag-task').due]")
    expect(page.locator('.timeline-block').filter(has_text='Drag task fixture')).to_be_visible(timeout=15000)
    page.evaluate("""() => { const lane=document.querySelectorAll('.timeline-lane')[1], d=new Date(); d.setHours(0,0,0,0); d.setDate(d.getDate()+1); const r=fixtureRows.get('drag-task'); dropCalendarEvent({preventDefault(){},dataTransfer:{getData:()=>JSON.stringify({id:r.id,revision:r.revision,start:r.start,end:r.end,allDay:false,sourceDay:d.toISOString().slice(0,10)})},clientY:lane.getBoundingClientRect().top+100},d,lane); }""")
    task=page.locator('#task-dialog');expect(task.get_by_text('Proposed move.',exact=False)).to_be_visible();expect(task.get_by_label('Deadline')).to_have_value(before[2]);assert task.get_by_label('Deadline').get_attribute('readonly') is not None
    task.get_by_role('button',name='Cancel',exact=True).click();expect(task).to_be_hidden();assert page.evaluate("[fixtureRows.get('drag-task').start,fixtureRows.get('drag-task').end,fixtureRows.get('drag-task').due]")==before
    page.get_by_role('button',name='Recently Deleted',exact=True).click()
    purged=page.locator('article').filter(has=page.get_by_role('heading',name='Purged fixture'))
    purge=purged.get_by_role('button',name='Purge permanently',exact=True)
    undo=purged.get_by_role('button',name='Undo (5 seconds)',exact=True)
    expect(purge).to_be_visible();purge.click();expect(undo).to_be_visible();undo.click()
    expect(purge).to_be_visible();page.wait_for_timeout(5200)
    assert page.evaluate("!fixtureRows.get('purge-fixture').purged && fixturePurgeCalls===0")
    page.evaluate('window.fixturePurgeConflict=true');purge.click();expect(undo).to_be_visible()
    page.wait_for_function('() => fixturePurgeCalls === 1',timeout=10000)
    assert page.evaluate("!fixtureRows.get('purge-fixture').purged")
    expect(purge).to_be_visible();page.evaluate('window.fixturePurgeConflict=false');purge.click()
    expect(undo).to_be_visible();expect(purged).to_be_hidden(timeout=10000)
    assert 'Backups may remain' in confirmations[-1]
    assert page.evaluate("() => {const r=fixtureRows.get('purge-fixture');applyRecord({...r,purged:false,revision:r.revision});render();return records.get(r.id).purged===true && ![...document.querySelectorAll('#items h2')].some(h=>h.textContent==='Purged fixture')}")
    # Calendar copy issues cannot offer a destructive choice for unrepresentable Apple rules.
    page.evaluate("fixtureSave(fixtureRecord('unsupported-copy','event','Unsupported copy fixture',{appleIssue:'Apple Calendar copy change cannot be represented safely: Unsupported copy fixture',appleObserved:'copy-review-pin'}))")
    page.get_by_role('button',name='Conflicts',exact=True).click()
    unsupported=page.locator('article').filter(has=page.get_by_role('heading',name='Unsupported copy fixture'))
    expect(unsupported.get_by_text('Resolve the unsupported change in Calendar, then refresh.')).to_be_visible(timeout=5000)
    expect(unsupported.get_by_role('button',name='Keep DayOS version')).to_have_count(0)
    expect(unsupported.get_by_role('button',name='Keep Apple version')).to_have_count(0)
    # Source links share the same stable-ID picker as task editors, including duplicate names.
    page.evaluate("""() => { fixtureSave(fixtureRecord('linked-project-a','project','Duplicate link fixture')); fixtureSave(fixtureRecord('linked-subject-b','subject','Duplicate link fixture')); fixtureSave(fixtureRecord('linked-source','source','Linked source fixture',{project:'missing-project'})); }""")
    page.get_by_role('button',name='Inbox',exact=True).click()
    source=page.locator('article').filter(has=page.get_by_role('heading',name='Linked source fixture',exact=True))
    expect(source).to_be_visible(timeout=10000)
    source.get_by_role('button',name='Link project').click()
    picker=page.locator('#source-project-select');expect(picker).to_have_value('missing-project')
    assert picker.locator('option[value="linked-project-a"]').inner_text() != picker.locator('option[value="linked-subject-b"]').inner_text()
    picker.select_option('linked-project-a');page.locator('#task-dialog').get_by_role('button',name='Save',exact=True).click()
    page.wait_for_function("fixtureRows.get('linked-source').project === 'linked-project-a'")
    page.get_by_role('button',name='Projects',exact=True).click()
    project=page.locator('article').filter(has=page.get_by_role('heading',name='Duplicate link fixture',exact=True))
    expect(project).to_be_visible();project.get_by_text('1 linked records',exact=True).click()
    expect(project.get_by_text('Linked source fixture',exact=True)).to_be_visible()
    # Invalid completion dates must not break a valid day's detail panel.
    page.evaluate("fixtureSave(fixtureRecord('invalid-completion','task','Invalid completion date fixture',{done:true,completedAt:'invalid'}))")
    page.get_by_role('button',name='Home',exact=True).click()
    expect(page.locator('.heatmap button')).to_have_count(84)
    page.locator('.heatmap button').last.click()
    expect(page.locator('#task-dialog').get_by_role('heading',name=re.compile('^Completed '))).to_be_visible()
    expect(page.locator('#task-dialog').get_by_text('Invalid completion date fixture',exact=True)).to_have_count(0)
    page.locator('#task-dialog').get_by_role('button',name='Close',exact=True).click()
    assert not errors, errors
print('PASS: browser dashboard, task detection, postpone, hourly timeline, academic task, study-session completion and reviewed image text capture (synthetic server)')
