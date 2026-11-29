"""verify-portable-backend.py <staged folder>: run the folder's own login service with the folder's own Python on spare
ports (another copy of the service may be running), record every file it opens outside the folder, check that the
game's trust list accepts its certificate (TLS 1.0 too, which the game may use), then stop it.

Run this script with any Python; the service itself always runs on <folder>/python/python.exe."""
import os
import socket
import ssl
import subprocess
import sys
import tempfile
import time
import urllib.request
import warnings

ROOT = os.path.abspath(sys.argv[1])
PORTS = {'--port': 38443, '--lobby-port': 33075, '--discovery-port': 33074, '--stun-port': 38000,
         '--content-port': 38001, '--control-port': 30812, '--master-port': 30810}
HOOK = r'''
import os, runpy, sys
seen = open(sys.argv.pop(1), 'a', encoding='utf-8', buffering=1)
done = set()
def hook(event, args):
    if event == 'open' and isinstance(args[0], str) and args[0] not in done:
        done.add(args[0]); seen.write(os.path.abspath(args[0]) + '\n')
sys.addaudithook(hook)
sys.path.insert(0, os.getcwd())
runpy.run_module('local_auth.server', run_name='__main__', alter_sys=True)
'''

for port in PORTS.values():
    with socket.socket() as s:
        if s.connect_ex(('127.0.0.1', port)) == 0:
            raise SystemExit(f'port {port} is in use; not starting')
work = tempfile.mkdtemp(prefix='portable-backend-')
opened, log = os.path.join(work, 'opened.txt'), os.path.join(work, 'backend.log')
args = [os.path.join(ROOT, 'python', 'python.exe'), '-E', '-s', '-c', HOOK, opened, '--player', 'Test',
        '--game-server', '127.0.0.1:38972', '--certificate', '../build/pki319/pki/server.pem',
        '--database', '../build/profiles319.sqlite3', '--custom-game-dir', os.path.join(ROOT, 'game')]
for k, v in PORTS.items():
    args += [k, str(v)]
env = {k: v for k, v in os.environ.items() if k.upper() in ('SYSTEMROOT', 'TEMP', 'TMP', 'USERPROFILE', 'LOCALAPPDATA')}
env['PATH'] = os.path.join(env['SYSTEMROOT'], 'System32')
ok = True
with open(log, 'w') as out:
    proc = subprocess.Popen(args, cwd=os.path.join(ROOT, 'backend'), stdout=out, stderr=subprocess.STDOUT, env=env,
                            creationflags=0x08000000)
try:
    def is_open(port):
        with socket.socket() as s:
            s.settimeout(1)
            return s.connect_ex(('127.0.0.1', port)) == 0

    end = time.time() + 30
    while time.time() < end and proc.poll() is None and not (is_open(38443) and is_open(33075)):
        time.sleep(0.5)
    for label, port in (('auth', 38443), ('lobby', 33075), ('message page', 38001), ('control', 30812)):
        up = is_open(port)
        ok &= up
        print(f'{label} port {port}: {"listening" if up else "NOT listening"}')
    for label, version in (('default TLS', None), ('TLS 1.0', ssl.TLSVersion.TLSv1)):
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        context.load_verify_locations(os.path.join(ROOT, 'game', 'cacert.pem'))
        if version:
            with warnings.catch_warnings():
                warnings.simplefilter('ignore')
                context.set_ciphers('ALL:@SECLEVEL=0')
                context.minimum_version = context.maximum_version = version
        try:
            with socket.create_connection(('127.0.0.1', 38443), 5) as raw, \
                    context.wrap_socket(raw, server_hostname='127.0.0.1') as tls:
                print(f'{label}: the game trust list accepts the certificate ({tls.version()})')
                # ask something and read the answer before closing: closing with the service's bytes unread makes
                # Windows reset the connection, which the service then logs as an error of its own
                tls.sendall(b'GET / HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n')
                tls.settimeout(5)
                try:
                    while tls.recv(4096):
                        pass
                except (OSError, ssl.SSLError):
                    pass
        except Exception as e:  # report, do not stop the other checks
            ok = False
            print(f'{label}: FAILED {type(e).__name__}: {e}')
    try:
        page = urllib.request.urlopen('http://127.0.0.1:38001/', timeout=5)
        print('message page answers:', page.status)
    except Exception as e:
        print('message page:', type(e).__name__, getattr(e, 'code', ''))
finally:
    proc.kill()
    proc.wait(10)
allowed = (ROOT.lower() + os.sep, os.environ['SYSTEMROOT'].lower() + os.sep, work.lower())
paths = {p.strip() for p in open(opened, encoding='utf-8', errors='replace')} if os.path.exists(opened) else set()
outside = sorted(p for p in paths if not p.lower().startswith(allowed) and not p.lower().startswith(('\\\\.\\', 'nul')))
print(f'files the service opened: {len(paths)}; outside the folder and Windows: {len(outside)}')
for p in outside[:15]:
    print('   ' + p)
text = open(log, errors='replace').read()
bad = [l for l in text.splitlines() if 'Traceback' in l or 'Error' in l]
print(f'error lines in its output: {len(bad)}')
lines = text.splitlines()
if bad:  # the whole of the first traceback, to see which request it was
    start = next((i for i, l in enumerate(lines) if 'Traceback' in l), lines.index(bad[0]))
    for line in lines[max(0, start - 4):start + 24]:
        print('   | ' + line[:200])
raise SystemExit(0 if ok and not outside else 1)
