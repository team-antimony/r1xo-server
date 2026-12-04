#!/usr/bin/env python3
"""Phase 1 test matrix: one hidden codoMP_319 per case on a spare port, bots playing, with the provenance report on.

  python tools/provenance_run.py --out data/provenance/baseline maps            every 3.19 mp map, war
  python tools/provenance_run.py --out ... modes [--map mp_nuked]              every overlay319 game mode
  python tools/provenance_run.py --out ... zm                                  the zombies maps
  python tools/provenance_run.py --out ... case mp:mp_raid:dm [more cases]
  --without-zones "<a;b>" --without-stream "iwd;qa" --without-scripts          take old sources away
  --seconds 40     play time after the server answers      --jobs 1

Per case <out>/<case>.prov.tsv (kind, type, name, version, source, note), <case>.log (the server log) and one line in
<out>/results.tsv. Cases already in results.tsv are skipped, so a run can be stopped and resumed. The server is
started through start-server.ps1 of the tree this file is in; its home under data/home is deleted afterwards.
"""
import argparse, concurrent.futures, os, re, shutil, socket, subprocess, sys, threading, time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LOCK = threading.Lock()


def maps_319(game):
    folders = [Path(game) / 'client_shipRetail' / 'chinese', ROOT / 'data' / 'cache' / 'zones',
               ROOT / 'data' / 'zones-319-maps']
    found = {p.stem for f in folders if f.is_dir() for p in f.glob('mp_*.ff')
             if not p.stem.endswith(('_load', '_const'))}
    return sorted(found)


def modes():
    gt = ROOT / 'scripts' / 'overlay319' / 'maps' / 'mp' / 'gametypes'
    listed = gt / '_gametypes.txt'
    base = ['war', 'dm', 'dom', 'sab', 'sd', 'koth', 'ctf', 'dd', 'conf', 'arena']
    own = sorted(p.stem for p in gt.glob('*.gsc') if not p.stem.startswith('_') and (gt / (p.stem + '.txt')).exists())
    if listed.exists():
        base += [w for w in re.findall(r'^\s*([a-z0-9_]+)\s*$', listed.read_text(errors='replace'), re.M)]
    return sorted(set(base + own))


def status(port, timeout=1.5):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.settimeout(timeout)
    try:
        s.sendto(b'\xff\xff\xff\xffgetstatus x', ('127.0.0.1', port))
        return s.recv(16384).decode('utf-8', 'replace')
    except OSError:
        return None
    finally:
        s.close()


def alive(pid):
    out = subprocess.run(['tasklist', '/FI', f'PID eq {pid}', '/FO', 'CSV', '/NH'], capture_output=True, text=True).stdout
    return f'"{pid}"' in out


def run_case(case, port, args, out):
    mode, mapname, gametype = case.split(':')
    name = f'{mode}.{mapname}.{gametype}'
    prov = out / f'{name}.prov.tsv'
    prov.unlink(missing_ok=True)
    env = dict(os.environ, CODOL_PROVENANCE=str(prov))
    for var, value in (('CODOL_WITHOUT_ZONES', args.without_zones), ('CODOL_WITHOUT_STREAM', args.without_stream),
                       ('CODOL_WITHOUT_SCRIPTS', '1' if args.without_scripts else '')):
        env.pop(var, None)
        if value:
            env[var] = value
    if status(port, 0.5):
        raise SystemExit(f'port {port} already answers; stop that server or use --port')
    ps = ['powershell.exe', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', str(ROOT / 'start-server.ps1'),
          '-Mode', mode, '-Port', str(port), '-Map', mapname, '-Gametype', gametype, '-NoMaster', '-Hidden', *args.launcher_arg]
    # the launcher's output goes to a file: the server inherits its handles and would keep a pipe open
    note = out / f'{name}.start.txt'
    with open(note, 'w') as f:
        subprocess.run(ps, env=env, stdout=f, stderr=f, timeout=90)
    m = re.search(r' pid (\d+) ', note.read_text(errors='replace'))
    home = ROOT / 'data' / 'home' / (f'private-{port}' if mode == 'private' else f'{mode}-{port}')
    if not m:
        return [name, 'launcher-failed', '', '', '', note.read_text(errors='replace').strip().replace('\n', ' ')[:200]]
    pid = int(m.group(1))
    up, reply, t0 = False, None, time.time()
    try:
        while time.time() - t0 < 120 and alive(pid):
            reply = status(port)
            if reply:
                up = True
                break
            time.sleep(1)
        loaded = int(time.time() - t0)
        end = time.time() + (args.seconds if up else 0)
        while time.time() < end and alive(pid):
            time.sleep(2)
        survived = up and alive(pid)
        reply = status(port) or reply
        players = len(re.findall(r'^\d+ \d+ "', reply or '', re.M))
        score = sum(int(x) for x in re.findall(r'^(\d+) \d+ "', reply or '', re.M))
    finally:
        subprocess.run(['taskkill', '/F', '/PID', str(pid)], capture_output=True)
        time.sleep(1.5)
    log = home / 'main' / 'qconsole.log'
    text = log.read_text(encoding='utf-8', errors='replace') if log.exists() else ''
    if text:
        shutil.copyfile(log, out / f'{name}.log')
    # not errors that matter: the engine looking for Steam, and map data complaining about bot path nodes
    errors = [e for e in re.findall(r'^.*(?:script compile error|script runtime error|\*{4,} ERROR|\^1Error:).*$',
                                    text, re.M) if not re.search(r'steam_api\.dll|ERROR: Pathnode', e)]
    first = errors[0] if errors else ('' if survived else (text.strip().splitlines() or ['no log'])[-1])
    note.unlink(missing_ok=True)
    shutil.rmtree(home, ignore_errors=True)
    verdict = 'ok' if survived else ('died-while-playing' if up else 'did-not-start')
    return [name, verdict, str(loaded), f'players={players} score={score}', str(len(errors)),
            re.sub(r'\s+', ' ', first)[:200]]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('what', choices=['maps', 'modes', 'zm', 'case'])
    ap.add_argument('cases', nargs='*')
    ap.add_argument('--out', required=True)
    ap.add_argument('--map', default='mp_nuked')
    ap.add_argument('--game', default=r'D:\CODOL_v3.19.26.22')
    ap.add_argument('--port', type=int, default=28977)
    ap.add_argument('--jobs', type=int, default=1)
    ap.add_argument('--seconds', type=int, default=40)
    ap.add_argument('--without-zones', default='')
    ap.add_argument('--without-stream', default='')
    ap.add_argument('--without-scripts', action='store_true')
    ap.add_argument('--launcher-arg', action='append', default=[], help='passed on to start-server.ps1, e.g. --launcher-arg=-OldKeys')
    args = ap.parse_args()
    out = Path(args.out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    if args.what == 'maps':
        cases = [f'mp:{m}:war' for m in maps_319(args.game)]
    elif args.what == 'modes':
        cases = [f'mp:{args.map}:{g}' for g in modes()]
    elif args.what == 'zm':
        cases = [f'zm:{m}:zm' for m in ('zm_asylum_sh', 'zm_factory_sh', 'zm_prototype_sh', 'zm_sumpf_sh')]
    else:
        cases = args.cases
    results = out / 'results.tsv'
    done = {l.split('\t')[0] for l in results.read_text().splitlines()} if results.exists() else set()
    todo = [c for c in cases if '.'.join(c.split(':')) not in done]
    print(f'{len(cases)} case(s), {len(todo)} to run', flush=True)
    ports = list(range(args.port, args.port + args.jobs))
    free = ports[:]

    def one(case):
        with LOCK:
            port = free.pop()
        try:
            row = run_case(case, port, args, out)
        except Exception as e:  # one broken case must not end the matrix
            row = ['.'.join(case.split(':')), 'harness-error', '', '', '', repr(e)[:200]]
        with LOCK:
            free.append(port)
            with open(results, 'a', encoding='utf-8') as f:
                f.write('\t'.join(row) + '\n')
            print('  '.join(row[:5]), flush=True)

    with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
        list(pool.map(one, todo))


if __name__ == '__main__':
    sys.exit(main())
