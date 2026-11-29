#!/usr/bin/env python3
"""Phase 1: record every file one codoMP_319 opens, so no dependency on old data is missed.

  uv run --no-project --with frida python tools/trace-files.py mp [--map mp_nuked --gametype war] --out files.tsv

The provenance report (codol_provenance.h) only knows the lookups it was hooked into: zones, assets, tables, raw
files, scripts and streamed models. This sees the rest too (keys, configs, dumps, archives). The server is first
started once through start-server.ps1, hidden, so that its home exists as in a real launch; then the same command
line is spawned under Frida, with its windows kept hidden. Relative paths are resolved against bin.
Output: one row per path, "ok" (opened at least once) or "no" (every open failed), and the folder under data/.
"""
import argparse, os, re, shutil, socket, subprocess, sys, time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
sys.path.insert(0, str(HERE))
import fridatmp  # noqa: E402  keeps Frida's temp folders from piling up; must come before frida
import frida     # noqa: E402

JS = r"""
const seen = new Set();
const open = Process.getModuleByName('kernelbase.dll').findExportByName('CreateFileW');
Interceptor.attach(open, {
  onEnter(a) { this.s = a[0].readUtf16String(); },
  onLeave(r) { const k = (r.equals(ptr('-1')) ? 'no ' : 'ok ') + this.s; if (!seen.has(k)) { seen.add(k); send(k); } }
});
// never show a window or take focus from the user's game
const u = Module.load('user32.dll');
Interceptor.attach(u.findExportByName('ShowWindow'), { onEnter(a) { a[1] = ptr(0); } });
Interceptor.replace(u.findExportByName('SetForegroundWindow'), new NativeCallback(h => 1, 'int', ['pointer'], 'stdcall'));
"""


def status(port):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.settimeout(1.5)
    try:
        s.sendto(b'\xff\xff\xff\xffgetstatus x', ('127.0.0.1', port))
        return s.recv(8192)
    except OSError:
        return None
    finally:
        s.close()


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('mode', choices=['mp', 'zm', 'private'])
    ap.add_argument('--map')
    ap.add_argument('--gametype')
    ap.add_argument('--port', type=int, default=28978)
    ap.add_argument('--seconds', type=int, default=40, help='play time after the server answers')
    ap.add_argument('--out', required=True)
    ap.add_argument('--root', default='', help='another server folder with a start-server.ps1 (a staged bundle)')
    ap.add_argument('--launcher', default='start-server.ps1', help='another launcher script in the server folder')
    ap.add_argument('--exe', default='', help='passed to the launcher as -Exe (a build in another folder)')
    args = ap.parse_args()
    global ROOT
    if args.root:
        ROOT = Path(args.root).resolve()
    if status(args.port):
        raise SystemExit(f'port {args.port} already answers')
    launch = ['powershell.exe', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', str(ROOT / args.launcher),
              '-Mode', args.mode, '-Port', str(args.port), '-NoMaster']
    if args.exe:
        launch += ['-Exe', str(Path(args.exe).resolve())]
    if args.map:
        launch += ['-Map', args.map]
    if args.gametype:
        launch += ['-Gametype', args.gametype]
    home = ROOT / 'data' / 'home' / f'{args.mode}-{args.port}'
    if home.exists():
        raise SystemExit(f'{home} already exists; use another --port (the folder is deleted afterwards)')
    note = Path(args.out).with_suffix('.start.txt')
    note.parent.mkdir(parents=True, exist_ok=True)
    try:
        with open(note, 'w') as f:  # a file, not a pipe: the server inherits the handles
            subprocess.run(launch + ['-Hidden'], stdout=f, stderr=f, timeout=90, check=True)
        first = re.search(r' pid (\d+) ', note.read_text(errors='replace'))
        if not first:
            raise SystemExit('the preparing launch failed: ' + note.read_text(errors='replace'))
        time.sleep(3)
        subprocess.run(['taskkill', '/F', '/PID', first.group(1)], check=True, capture_output=True)
        note.unlink()
        time.sleep(2)
        lines = [x for x in subprocess.check_output(launch + ['-DryRun'], text=True).splitlines() if x.strip()]
        argv = [lines[0]]
        for item in lines[1:]:
            argv += [m.group(1) if m.group(1) is not None else m.group(2)
                     for m in re.finditer(r'"([^"]*)"|(\S+)', item)]
        binary = os.path.normpath(os.path.join(str(ROOT / 'bin'), argv[0]))
        argv[0] = binary
        cwd = str(ROOT / 'bin')
        opened = []
        device = frida.get_local_device()
        pid = device.spawn(argv, cwd=cwd, env=dict(fridatmp.ENV, CODOL_NO_ERROR_BOX='1'))
        up = False
        try:
            session = device.attach(pid)
            script = session.create_script(JS)
            script.on('message', lambda m, d: opened.append(m.get('payload') or ''))
            script.load()
            device.resume(pid)
            end = time.time() + 180
            while time.time() < end and not up:
                up = status(args.port) is not None
                time.sleep(1)
            time.sleep(args.seconds if up else 0)  # bots spawn; scripts and models load on demand
        finally:
            device.kill(pid)
    finally:
        time.sleep(1.5)
        shutil.rmtree(home, ignore_errors=True)

    paths = {}
    for line in opened:
        state, path = line[:2], line[3:].replace('/', '\\').removeprefix('\\\\?\\')
        if path.startswith('\\\\') or not path:
            continue  # pipes and devices
        full = os.path.normpath(os.path.join(cwd, path)).lower()
        paths.setdefault(full, set()).add(state)
    data = str(ROOT / 'data').lower() + '\\'
    system = (os.environ.get('SystemRoot', r'C:\Windows').lower() + '\\',)
    counts = {}
    with open(args.out, 'w', encoding='utf-8') as f:
        f.write('opened\tdata folder\tpath\n')
        for path, states in sorted(paths.items()):
            if path.startswith(system):
                continue
            folder = path[len(data):].split('\\')[0] if path.startswith(data) else ''
            state = 'ok' if 'ok' in states else 'no'
            f.write(f'{state}\t{folder}\t{path}\n')
            if state == 'ok' and folder:
                counts[folder] = counts.get(folder, 0) + 1
    print('server answered' if up else 'NO STATUS REPLY')
    print('files opened under data/:', dict(sorted(counts.items())))
    return 0 if up else 1


if __name__ == '__main__':
    sys.exit(main())
