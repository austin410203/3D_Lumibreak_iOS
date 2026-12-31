"""Tiny GitHub API helper using the git credential token (no gh on this machine). Prints no secrets.
usage: python -I tools/gh.py visibility public|private
       python -I tools/gh.py runs                  (latest workflow runs)
       python -I tools/gh.py dispatch testflight   (workflow_dispatch with testflight=true)
       python -I tools/gh.py dispatch storeshots [testflight]   (6.9-inch App Store screenshots, 5 languages)
"""
import json, subprocess, sys, urllib.request

REPO = 'austin410203/3D_Lumibreak_iOS'


def token():
    out = subprocess.run(['git', 'credential', 'fill'], input='protocol=https\nhost=github.com\n\n', capture_output=True, text=True).stdout
    return dict(l.split('=', 1) for l in out.splitlines() if '=' in l)['password']


def api(method, path, body=None):
    req = urllib.request.Request(f'https://api.github.com{path}', method=method, data=json.dumps(body).encode() if body is not None else None,
                                 headers={'Authorization': f'token {token()}', 'Accept': 'application/vnd.github+json', 'User-Agent': 'lumibreak-ci'})
    with urllib.request.urlopen(req) as r:
        t = r.read()
        return json.loads(t) if t else {}


cmd = sys.argv[1]
if cmd == 'shots':
    api('POST', f'/repos/{REPO}/actions/workflows/storeshots.yml/dispatches', {'ref': 'main'}); print('dispatched store shots'); sys.exit()
if cmd == 'create':   # create OWNER/NAME：建 private repo
    r = api('POST', '/user/repos', {'name': sys.argv[2], 'private': True}); print(r['full_name'], 'private' if r['private'] else 'PUBLIC'); sys.exit()
if cmd == 'visibility':
    r = api('PATCH', f'/repos/{REPO}', {'private': sys.argv[2] == 'private'})
    print('private' if r['private'] else 'public')
elif cmd == 'runs':
    for w in api('GET', f'/repos/{REPO}/actions/runs?per_page=5')['workflow_runs']:
        print(w['run_number'], w['status'], w['conclusion'], w['head_sha'][:7], w['display_title'][:60])
elif cmd == 'jobs':
    run = next(w for w in api('GET', f'/repos/{REPO}/actions/runs?per_page=10')['workflow_runs'] if w['conclusion'] != 'skipped')
    for j in api('GET', f"/repos/{REPO}/actions/runs/{run['id']}/jobs")['jobs']:
        print(j['name'], j['status'], j['conclusion'], [(s['name'], s['conclusion']) for s in j['steps'] if s['conclusion'] not in ('success', 'skipped', None)])
elif cmd == 'dispatch':
    api('POST', f'/repos/{REPO}/actions/workflows/ios.yml/dispatches', {'ref': 'main', 'inputs': {'testflight': 'testflight' in sys.argv[2:]}})
    print('dispatched')
elif cmd == 'asc':        # asc status|sub|legal|prepare
    api('POST', f'/repos/{REPO}/actions/workflows/asc.yml/dispatches', {'ref': 'main', 'inputs': {'task': sys.argv[2]}}); print('dispatched asc', sys.argv[2])
elif cmd == 'log':        # 最近一次 run 的 log
    run = next(w for w in api('GET', f'/repos/{REPO}/actions/runs?per_page=10')['workflow_runs'] if w['conclusion'] != 'skipped')
    class NoAuth(urllib.request.HTTPRedirectHandler):
        def redirect_request(self, req, fp, code, msg, headers, newurl): return urllib.request.Request(newurl)
    for j in api('GET', f"/repos/{REPO}/actions/runs/{run['id']}/jobs")['jobs']:
        req = urllib.request.Request(f"https://api.github.com/repos/{REPO}/actions/jobs/{j['id']}/logs", headers={'Authorization': f'token {token()}', 'User-Agent': 'lumibreak-ci'})
        print(urllib.request.build_opener(NoAuth).open(req).read().decode('utf-8', 'replace'))
elif cmd == 'secret':
    # secret NAME VALUE — encrypted with the repo public key (libsodium sealed box)
    from base64 import b64encode, b64decode
    from nacl import encoding, public
    k = api('GET', f'/repos/{REPO}/actions/secrets/public-key')
    box = public.SealedBox(public.PublicKey(k['key'].encode(), encoding.Base64Encoder()))
    enc = b64encode(box.encrypt(sys.argv[3].encode())).decode()
    api('PUT', f'/repos/{REPO}/actions/secrets/{sys.argv[2]}', {'encrypted_value': enc, 'key_id': k['key_id']})
    print('set', sys.argv[2])
elif cmd == 'secrets':
    print(' '.join(s['name'] for s in api('GET', f'/repos/{REPO}/actions/secrets')['secrets']))
elif cmd == 'cancel':   # 取消還在跑的 CI（保留最新一次）
    for w in [w for w in api('GET', f'/repos/{REPO}/actions/runs?per_page=10')['workflow_runs'] if w['status'] != 'completed'][int(sys.argv[2]) if len(sys.argv) > 2 else 0:]:
        api('POST', f"/repos/{REPO}/actions/runs/{w['id']}/cancel"); print('cancelled', w['run_number'])
elif cmd == 'rerun':    # 排不到 Mac 而被取消（0 個步驟）的工作自動重排；真的失敗不重跑
    for w in api('GET', f'/repos/{REPO}/actions/runs?per_page=4')['workflow_runs']:
        if w['status'] != 'completed' or w['conclusion'] in ('success', 'skipped') or w['head_sha'] != sys.argv[2]: continue
        js = api('GET', f"/repos/{REPO}/actions/runs/{w['id']}/jobs")['jobs']
        if any(j['conclusion'] == 'cancelled' and not j['steps'] for j in js) and not any(j['conclusion'] == 'failure' for j in js):
            api('POST', f"/repos/{REPO}/actions/runs/{w['id']}/rerun-failed-jobs"); print('requeued', w['run_number'])
elif cmd == 'last':     # last SHA EVENT
    w = next(w for w in api('GET', f'/repos/{REPO}/actions/runs?per_page=10')['workflow_runs'] if w['head_sha'] == sys.argv[2] and w['event'] == sys.argv[3])
    js = api('GET', f"/repos/{REPO}/actions/runs/{w['id']}/jobs")['jobs']
    print(w['run_number'], w['status'], w['conclusion'], [(j['name'], j['conclusion'], [s['name'][:60] for s in j['steps'] if s['conclusion'] == 'failure']) for j in js])
