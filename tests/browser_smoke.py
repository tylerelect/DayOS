#!/usr/bin/env python3
"""Optional development-only test. Uses Chromium + Playwright, not a server dependency."""
import contextlib, json, os, pathlib, socket, sqlite3, subprocess, tempfile, time, urllib.request, ssl
from playwright.sync_api import sync_playwright, expect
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
    def backup(source, destination):
        with contextlib.closing(sqlite3.connect(source)) as src, contextlib.closing(sqlite3.connect(destination)) as dst:
            src.backup(dst)

    with sync_playwright() as p, contextlib.ExitStack() as cleanup:
        # The strict HTTPS checks run separately in Python. Chrome only sees this temporary test CA.
        browser=p.chromium.launch(executable_path=os.environ.get('CHROMIUM','/usr/bin/chromium'),headless=True,args=['--no-sandbox'])
        cleanup.callback(browser.close)
        ctx=browser.new_context(ignore_https_errors=True); a=ctx.new_page(); b=ctx.new_page(); errors=[]
        with server():
            for page in (a,b):
                page.on('pageerror',lambda e:errors.append(str(e)))
            a.goto(url)
            a.locator('#token').fill(TOKEN)
            a.locator('#connect').click()
            expect(a.locator('#workspace')).to_be_visible(timeout=10000)
            a.reload()
            expect(a.locator('#workspace')).to_be_visible(timeout=10000)
            b.goto(url)
            expect(b.locator('#status')).to_contain_text('Another DayOS tab is open', timeout=10000)
            a.locator('#logout').click()
            expect(a.locator('#login')).to_be_visible()
            a.reload()
            expect(a.locator('#login')).to_be_visible()
            a.locator('#token').fill(TOKEN)
            a.locator('#connect').click()
            expect(a.locator('#workspace')).to_be_visible(timeout=10000)
            # Only one tab may own the durable journal. The second uses a tab-only login.
            b.locator('#remember-token').uncheck()
            b.locator('#token').fill(TOKEN)
            b.locator('#connect').click()
            expect(b.locator('#workspace')).to_be_visible(timeout=10000)
            expect(a.locator('header #logout')).to_be_visible()
            expect(a.locator('#nav button[data-kind]:not(:has(svg))')).to_have_count(0)
            backup(work/'data.db', work/'backup.db')
            a.get_by_role('button',name='Tasks',exact=True).click()
            a.route('**/api/sync/mutations', lambda route: route.fulfill(status=409, body='{}'), times=1)
            a.locator('#title').fill('Rejected browser draft')
            a.get_by_role('button', name='Add', exact=True).click()
            expect(a.locator('#status')).to_contain_text('Edit moved to Recovery')
            expect(a.locator('#retry')).to_be_hidden()
            a.get_by_role('button', name='Recovery', exact=True).click()
            expect(a.get_by_role('heading', name='Rejected browser draft')).to_be_visible()
            a.get_by_role('button', name='Tasks', exact=True).click()
            a.locator('#title').fill('Browser-created task')
            a.locator('#body').fill('🙂' * 50_001)
            a.get_by_role('button',name='Add',exact=True).click()
            expect(a.locator('#status')).to_contain_text('exceed the server size limit')
            expect(a.locator('#retry')).to_be_hidden()
            a.locator('#title').fill('Browser-created task'); a.locator('#body').fill('<script>inert text</script>'); a.get_by_role('button',name='Add',exact=True).click()
            b.get_by_role('button',name='Tasks',exact=True).click(); expect(b.get_by_text('Browser-created task',exact=True)).to_be_visible(timeout=12000); expect(b.get_by_text('<script>inert text</script>',exact=True)).to_be_visible()
            b.get_by_role('button',name='Complete',exact=True).click(); expect(a.get_by_role('button',name='Reopen',exact=True)).to_be_visible(timeout=12000)
            records=[c['record'] for c in call(url,trust,'/api/sync/changes?after=0')['changes'] if 'record' in c]; original=next(r for r in records if r['kind']=='task')
            call(url,trust,'/api/sync/mutations',{'id':'mac-edit','base':original['revision'],'record':original|{'title':'Mac version'}})
            conflict=call(url,trust,'/api/sync/mutations',{'id':'ipad-edit','base':original['revision'],'record':original|{'title':'iPad version'}})['conflict']
            a.get_by_role('button',name='Conflicts',exact=True).click(); expect(a.get_by_text('iPad version',exact=True)).to_be_visible(timeout=12000); a.get_by_role('button',name='Keep submitted version').click(); expect(a.get_by_text('No unresolved conflicts.')).to_be_visible(timeout=12000)
            a.get_by_role('button', name='Tasks', exact=True).click()
            expect(a.get_by_role('heading', name='iPad version')).to_be_visible()
            a.route('**/api/sync/mutations', lambda route: route.abort())
            a.locator('#title').fill('Browser offline draft')
            a.get_by_role('button', name='Add', exact=True).click()
            expect(a.locator('#retry')).to_be_visible()

        with server():
            state=call(url,trust,'/api/sync/changes?after=0')
            assert any(c.get('record',{}).get('title')=='iPad version' for c in state['changes'])
            assert any(c.get('conflict',{}).get('resolved') for c in state['changes'])
        backup(work/'backup.db', work/'data.db')
        with server():
            expect(a.get_by_role('heading', name='Recovery')).to_be_visible(timeout=12000)
            a.unroute('**/api/sync/mutations')
            a.get_by_role('button', name='Load server workspace for comparison').click()
            draft = a.locator('article').filter(has=a.get_by_role('heading', name='Browser offline draft'))
            expect(draft.get_by_text('Pending edit')).to_be_visible()
            assert call(url,trust,'/api/sync/changes?after=0')['changes'] == []
            draft.get_by_role('button', name='Submit this tab’s version').click()
            expect(draft).to_have_count(0)
            expect(a.get_by_text('Recovery history')).to_be_visible()
            changes=call(url,trust,'/api/sync/changes?after=0')['changes']
            assert any(c.get('record',{}).get('title')=='Browser offline draft' for c in changes)
        assert not errors, errors
    print('PASS: rejected writes unblock other edits, two-tab sync, oversized text, literal HTML, conflict resolution, restart persistence, and explicit review of a pending edit after restore')
