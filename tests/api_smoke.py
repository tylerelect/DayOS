#!/usr/bin/env python3
"""Process-level HTTPS test; Python is only used for development tests, not deployment."""
import contextlib, json, os, pathlib, socket, sqlite3, ssl, subprocess, tempfile, time, urllib.error, urllib.request
ROOT = pathlib.Path(__file__).resolve().parents[1]
TOKEN = '0' * 64  # Test only.

def run(*args, **kw): subprocess.run(args, check=True, **kw)
with tempfile.TemporaryDirectory() as d:
    work = pathlib.Path(d); binary = work/'dayos-server'
    run('go','build','-o',str(binary),'.',cwd=ROOT/'backend')
    (work/'tokens').write_text(TOKEN); os.chmod(work/'tokens',0o600)
    quiet = dict(stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
    run('openssl','req','-new','-newkey','rsa:2048','-nodes','-x509','-days','1','-subj','/CN=DayOS Test CA','-addext','basicConstraints=critical,CA:TRUE','-addext','keyUsage=critical,keyCertSign,cRLSign','-addext','subjectKeyIdentifier=hash','-keyout',str(work/'ca.key'),'-out',str(work/'ca.crt'),**quiet)
    run('openssl','req','-new','-newkey','rsa:2048','-nodes','-subj','/CN=127.0.0.1','-keyout',str(work/'server.key'),'-out',str(work/'server.csr'),**quiet)
    (work/'ext').write_text('basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature,keyEncipherment\nextendedKeyUsage=serverAuth\nsubjectKeyIdentifier=hash\nauthorityKeyIdentifier=keyid,issuer:always\nsubjectAltName=IP:127.0.0.1\n')
    run('openssl','x509','-req','-in',str(work/'server.csr'),'-CA',str(work/'ca.crt'),'-CAkey',str(work/'ca.key'),'-CAcreateserial','-days','1','-extfile',str(work/'ext'),'-out',str(work/'server.crt'),**quiet)
    with socket.socket() as s: s.bind(('127.0.0.1',0)); port=s.getsockname()[1]
    url=f'https://127.0.0.1:{port}'; trust=ssl.create_default_context(cafile=str(work/'ca.crt'))
    env=os.environ | {'DAYOS_ADDR':f'127.0.0.1:{port}','DAYOS_DB':str(work/'data.db'),'DAYOS_TOKEN_FILE':str(work/'tokens'),'DAYOS_TLS_CERT':str(work/'server.crt'),'DAYOS_TLS_KEY':str(work/'server.key')}
    env.pop('DAYOS_TICKTICK_TOKEN_FILE',None)
    def call(path,body=None,token=TOKEN,context=trust,history=None):
        headers = {'Authorization': 'Bearer '+token, 'Content-Type': 'application/json'}
        if history: headers['DayOS-History'] = history
        req=urllib.request.Request(url+path,data=None if body is None else json.dumps(body).encode(),headers=headers)
        with urllib.request.urlopen(req,context=context,timeout=5) as r: return r.read(),r.headers
    changes, mutations, resolve = '/api/sync/changes', '/api/sync/mutations', '/api/sync/conflicts/resolve'
    def api(path, body=None, history=None):
        if body is not None and history is None: history = api(changes+'?after=0')['history']
        return json.loads(call(path, body, history=history)[0])
    def expect_status(status, path, body=None, history=None):
        try: call(path, body, history=history)
        except urllib.error.HTTPError as error: assert error.code == status, error.code
        else: raise AssertionError(f'Expected HTTP {status} for {path}')
    def backup(source, destination):
        with contextlib.closing(sqlite3.connect(source)) as src, contextlib.closing(sqlite3.connect(destination)) as dst:
            src.backup(dst)
    @contextlib.contextmanager
    def server():
        p=subprocess.Popen([str(binary)],env=env,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        try:
            for _ in range(80):
                try: call('/health'); break
                except urllib.error.URLError as error:
                    if isinstance(error.reason, ssl.SSLCertVerificationError): raise
                    last_error = error
                    time.sleep(.1)
            else: raise RuntimeError('Server did not become ready over HTTPS') from last_error
            yield
        finally:
            p.terminate(); p.wait(timeout=15); assert p.returncode==0,p.returncode
    with server():
        try: call(changes+'?after=0',token='incorrect'); raise AssertionError('Unauthorized read succeeded')
        except urllib.error.HTTPError as e: assert e.code==401
        try: call('/health',context=ssl.create_default_context()); raise AssertionError('Untrusted TLS succeeded')
        except urllib.error.URLError as e: assert isinstance(e.reason,ssl.SSLCertVerificationError)
        html,h=call('/'); assert b'DayOS' in html and "script-src 'self'" in h['Content-Security-Policy']
        js,h=call('/app.js'); assert b'textContent' in js and h['Content-Type'].startswith('text/javascript')
        task={'id':'one','kind':'task','title':'Original','body':'<script>inert</script>','project':'','due':'','start':'','end':'','done':False,'deleted':False,'source':'test','model':'','created':'2026-11-30T00:00:00Z','revision':0}
        m={'id':'create','base':0,'record':task}; created=api(mutations,m)['record']; assert api(mutations,m)['record']==created
        backup(work/'data.db', work/'backup.db')
        baseline = api(changes+'?after=0')['history']
        linked = task | {'id': 'linked', 'appleBaseline': 'baseline-fixture', 'appleContainer': 'container-fixture',
                         'appleIdentity': 'original-event-fixture', 'appleObserved': 'observed-fixture',
                         'appleIssue': 'Changed title', 'appleResolution': 'apple'}
        saved = api(mutations, {'id': 'link', 'base': 0, 'record': linked})['record']
        assert all(saved[field] == linked[field] for field in linked if field.startswith('apple'))
        old_client = task | {'id': 'linked', 'deleted': True}
        removed = api(mutations, {'id': 'legacy-delete', 'base': saved['revision'], 'record': old_client})['record']
        assert removed['appleBaseline'] == linked['appleBaseline']
        assert removed['appleIdentity'] == linked['appleIdentity']
        assert not removed.get('appleDeleteRequested')
        expect_status(428, mutations, m)
        expect_status(428, changes+'?after=1')
        expect_status(428, '/api/mutations', m, baseline)
        expect_status(428, '/api/changes?after=0')
        mac=api(mutations,{'id':'mac','base':created['revision'],'record':created|{'title':'Mac'}})['record']
        c=api(mutations,{'id':'ipad','base':created['revision'],'record':created|{'title':'iPad'}})['conflict']; assert c['server']['title']=='Mac'
        result=api(resolve,{'id':c['id'],'choice':'local','expected':mac['revision']}); assert result['conflict']['resolved'] and result['record']['title']=='iPad'
    with server():
        p=api(changes+'?after=0'); assert any(c.get('record',{}).get('title')=='iPad' for c in p['changes']); assert any(c.get('conflict',{}).get('resolved') for c in p['changes'])
        abandoned = p['history']
        assert api(changes+'?after='+str(p['cursor']), history=abandoned)['history'] == abandoned
        stale_edit = {'id':'offline-edit','base':result['record']['revision'],'record':result['record']|{'title':'Offline draft'}}

    backup(work/'backup.db', work/'data.db')
    with server():
        assert api(changes+'?after=1', history=baseline)['history'] == baseline
        restored = created
        # Advance the restored branch until the old cursor AND the old record revision exist again.
        # Each title must genuinely change: identical writes no longer advance revisions.
        for index in range(2, p['cursor']+1):
            record = restored | {'id': 'other', 'title': 'Other record'} if index == p['cursor'] else restored | {'title': f'Restored branch {index}'}
            written = api(mutations, {'id':f'restored-{index}', 'base':0 if index == p['cursor'] else restored['revision'], 'record':record})['record']
            if index != p['cursor']: restored = written
        current = api(changes+'?after=0')
        assert current['cursor'] == p['cursor']
        assert restored['revision'] == stale_edit['base']
        expect_status(412, changes+'?after='+str(p['cursor']), history=abandoned)
        expect_status(412, mutations, stale_edit, abandoned)
        expect_status(412, resolve, {'id':c['id'],'choice':'local','expected':restored['revision']}, abandoned)
        assert api(changes+'?after=0')['history'] == current['history']
        reviewed = stale_edit | {'id':'reviewed-edit', 'base':restored['revision']}
        assert api(mutations, reviewed, current['history'])['record']['title'] == 'Offline draft'
    print('PASS: real database restore detected after revision reuse; old reads, writes and resolutions blocked; reviewed edit accepted')
    print('PASS: verified HTTPS, rejected untrusted TLS, unauthorized requests, web assets and CSP, idempotent writes, conflicts, restart persistence')
