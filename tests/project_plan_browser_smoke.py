#!/usr/bin/env python3
"""Project plan browser interaction, persistence, and cross-client updates over synthetic HTTPS."""
import contextlib, json, os, pathlib, socket, sqlite3, subprocess, tempfile, time, urllib.request, ssl
from playwright.sync_api import sync_playwright, expect
from browser_driver import launch_browser
ROOT = pathlib.Path(__file__).resolve().parents[1]
TOKEN = '0' * 64  # test only; generated real tokens are random

def run(*args, **kwargs):
    return subprocess.run(args, check=True, **kwargs)

def wait_health(url, context):
    for _ in range(60):
        try:
            with urllib.request.urlopen(url + '/health', context=context, timeout=1) as r:
                if r.status == 200: return
        except urllib.error.URLError as error:
            if isinstance(error.reason, ssl.SSLCertVerificationError): raise
            last_error = error
            time.sleep(.1)
    raise RuntimeError('Server did not become ready over HTTPS') from last_error

def call(url, context, path, body=None):
    headers = {'Authorization': 'Bearer ' + TOKEN, 'Content-Type':'application/json'}
    if body is not None:
        headers['DayOS-History'] = call(url, context, '/api/sync/changes?after=0')['history']
    req = urllib.request.Request(url + path, data=None if body is None else json.dumps(body).encode(), headers=headers)
    with urllib.request.urlopen(req, context=context, timeout=5) as response: return json.load(response)

with tempfile.TemporaryDirectory() as d:
    work = pathlib.Path(d); binary = work / 'dayos-server'
    run('go', 'build', '-o', str(binary), '.', cwd=ROOT/'backend')
    (work/'tokens').write_text(TOKEN); os.chmod(work/'tokens', 0o600)
    # Use a real CA and leaf with the IP SAN, as the Proxmox installer does.
    quiet = dict(stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    run('openssl','req','-new','-newkey','rsa:2048','-nodes','-x509','-days','1','-subj','/CN=DayOS Test CA','-addext','basicConstraints=critical,CA:TRUE','-addext','keyUsage=critical,keyCertSign,cRLSign','-addext','subjectKeyIdentifier=hash','-keyout',str(work/'ca.key'),'-out',str(work/'ca.crt'),**quiet)
    run('openssl','req','-new','-newkey','rsa:2048','-nodes','-subj','/CN=127.0.0.1','-keyout',str(work/'server.key'),'-out',str(work/'server.csr'),**quiet)
    (work/'ext').write_text('basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature,keyEncipherment\nextendedKeyUsage=serverAuth\nsubjectKeyIdentifier=hash\nauthorityKeyIdentifier=keyid,issuer:always\nsubjectAltName=IP:127.0.0.1\n')
    run('openssl','x509','-req','-in',str(work/'server.csr'),'-CA',str(work/'ca.crt'),'-CAkey',str(work/'ca.key'),'-CAcreateserial','-days','1','-extfile',str(work/'ext'),'-out',str(work/'server.crt'),**quiet)
    with socket.socket() as s: s.bind(('127.0.0.1',0)); port=s.getsockname()[1]
    url=f'https://127.0.0.1:{port}'; trust=ssl.create_default_context(cafile=str(work/'ca.crt'))
    env=os.environ | {'DAYOS_ADDR':f'127.0.0.1:{port}','DAYOS_DB':str(work/'data.db'),'DAYOS_TOKEN_FILE':str(work/'tokens'),'DAYOS_TLS_CERT':str(work/'server.crt'),'DAYOS_TLS_KEY':str(work/'server.key')}
    @contextlib.contextmanager
    def server():
        process=subprocess.Popen([str(binary)],env=env,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        try:
            wait_health(url,trust); yield
        finally:
            process.terminate(); process.wait(timeout=15)
            assert process.returncode==0, process.returncode
    with sync_playwright() as p, server():
        browser=launch_browser(p)
        try:
            ctx=browser.new_context(ignore_https_errors=True)
            page=ctx.new_page(); errors=[]
            page.on('pageerror',lambda e:errors.append(str(e)))
            page.goto(url);page.locator('#token').fill(TOKEN);page.locator('#connect').click()
            expect(page.locator('#workspace')).to_be_visible(timeout=10000)
            page.get_by_role('button',name='Projects',exact=True).click()
            page.locator('#title').fill('Synthetic course');page.locator('#due').fill('2027-02-12')
            page.get_by_role('button',name='Add',exact=True).click()
            card=page.locator('article').filter(has_text='Synthetic course')
            expect(card).to_be_visible(timeout=10000)
            card.get_by_role('button',name='Open project',exact=True).click()
            dialog=page.locator('#task-dialog')
            dialog.get_by_label('Track workload').check()
            dialog.get_by_label('Tue',exact=True).uncheck()
            dialog.get_by_label('Thu',exact=True).uncheck()
            dialog.get_by_label('Fri',exact=True).uncheck()
            dialog.get_by_label('Sat',exact=True).check()
            dialog.get_by_label('Daily capacity (minutes, 0 disables forecast)').fill('60')
            dialog.get_by_text('Import course screenshot / text',exact=True).click()
            dialog.get_by_label('Recognized course text').fill('Section 1: Sample\n0 / 1 | 20min')
            dialog.get_by_role('button',name='Replace workload draft from text').click()
            expect(dialog.get_by_text('Prepared 1 sections; 0 incomplete headers skipped.',exact=False)).to_be_visible()
            dialog.get_by_text('Import / edit workload TSV',exact=True).click()
            dialog.get_by_label('Project workload TSV').fill('A\tLesson 1\t1\t1\t20\nA\tLesson 2\t1\t0\t40\nB\tModule\t2\t1\t60\t20')
            expect(dialog.locator('progress')).to_have_attribute('aria-label','Synthetic course progress: 22%')
            dialog.get_by_role('button',name='Save',exact=True).click()
            expect(dialog).not_to_be_visible(timeout=10000)
            expect(card.locator('progress')).to_have_attribute('aria-label','Synthetic course progress: 22%')
            # Wait for the durable mutation to reach the server before reopening.
            for _ in range(100):
                records=call(url,trust,'/api/sync/changes?after=0')['changes']
                saved=[c['record'] for c in records if 'record' in c and c['record'].get('title')=='Synthetic course' and c['record'].get('projectPlan')]
                if saved:break
                time.sleep(.1)
            assert saved and saved[-1]['projectPlan']['items'][1]['completed']==0
            assert saved[-1]['projectPlan']['weekdayMask']==37 and saved[-1]['projectPlan']['dailyCapacity']==60
            card.get_by_role('button',name='Open project',exact=True).click()
            dialog.get_by_label('Completed items for Lesson 2',exact=True).check()
            expect(dialog.locator('progress')).to_have_attribute('aria-label','Synthetic course progress: 61%')
            dialog.get_by_role('button',name='Save',exact=True).click()
            expect(dialog).not_to_be_visible(timeout=10000)
            expect(card.locator('progress')).to_have_attribute('aria-label','Synthetic course progress: 61%')
            page.reload();expect(page.locator('#workspace')).to_be_visible(timeout=10000)
            page.get_by_role('button',name='Projects',exact=True).click()
            expect(card.locator('progress')).to_have_attribute('aria-label','Synthetic course progress: 61%')
            assert not errors,errors
            print('Project plan browser import, checkbox progress, save and reload passed')
        finally: browser.close()
