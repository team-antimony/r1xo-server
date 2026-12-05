"""Prepares this folder on whatever PC it is on. play.cmd and host.cmd run it every time; it only changes what is
missing or wrong. Works for combined portable folders, standalone r1xo-client drop-ins, and standalone r1xo-server
drop-ins:

  build/pki319/pki/         a certificate authority and the login service's certificate, new on each installation
  <game>/cacert.pem         the game's trust list: the stock one (cacert.pem.orig) plus this installation's authority
  <game>/dwauth.ini, stun.ini, iips.ini   point the game at the services on this PC (127.0.0.1)
  backend/state/securitykey.bin, server/data/state/securitykey.bin   one shared 16-byte key
  server/data/base/c1_keys.bin   the game's archive keys, written once from the 3.19 program when absent
  client/r1xo.ini (game_dir, old r1-mod.ini/game_dir_319 still read) and/or server/data/local.json (GameDir)

Nothing is installed into Windows: no certificate store, registry, hosts file, service or firewall rule.
"""
import argparse
import datetime
import hashlib
import ipaddress
import json
import os
import re
import secrets
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CONNECTION_FILES = {
    'dwauth.ini': '127.0.0.1 3075\n127.0.0.1 8443\n0x03EA\n',
    'stun.ini': '127.0.0.1\n',
    'iips.ini': 'enable_iips=1\niips_url="http://127.0.0.1/"\n',
}


def fail(text):
    print('Cannot start: ' + text)
    raise SystemExit(1)


def is_valid_game_dir(path):
    return path is not None and (path / 'codoMP_client_shipRetail.exe').is_file()


def read_ini_game_dir(ini_path):
    if not ini_path.is_file():
        return None
    for line in ini_path.read_text(encoding='utf-8-sig', errors='replace').splitlines():
        m = re.match(r'^\s*(?:game_dir|game_dir_319)\s*=\s*(.*?)\s*$', line, re.IGNORECASE)
        if m and m.group(1):
            raw = m.group(1).strip('"')
            p = Path(raw)
            return p if p.is_absolute() else (ini_path.parent / p).resolve()
    return None


def write_ini_game_dir(ini_path, game_dir):
    if not ini_path.is_file():
        return
    try:
        rel = os.path.relpath(str(game_dir), str(ini_path.parent))
        value = rel if not rel.startswith('..\\..\\..') else str(game_dir)
    except ValueError:
        value = str(game_dir)
    lines = ini_path.read_text(encoding='utf-8-sig', errors='replace').splitlines()
    replaced = False
    key = 'game_dir' if ini_path.name.lower() == 'r1xo.ini' else 'game_dir_319'
    out = []
    for line in lines:
        if re.match(r'^\s*(?:game_dir|game_dir_319)\s*=', line, re.IGNORECASE):
            out.append(f'{key}={value}')
            replaced = True
        else:
            out.append(line)
    if not replaced:
        out.append(f'{key}={value}')
    write_if_changed(ini_path, ('\r\n'.join(out) + '\r\n').encode('ascii', errors='replace'))


def read_server_game_dir(local_json):
    if not local_json.is_file():
        return None
    try:
        raw = json.loads(local_json.read_text(encoding='utf-8-sig')).get('GameDir', '')
    except Exception:
        return None
    if not raw:
        return None
    p = Path(raw)
    return p if p.is_absolute() else (local_json.parents[1] / p).resolve()


def resolve_game_dir(cli_game_dir):
    candidates = []
    if cli_game_dir:
        candidates.append(Path(cli_game_dir).resolve())
    if os.environ.get('R1_GAME_DIR'):
        candidates.append(Path(os.environ['R1_GAME_DIR']).resolve())
    candidates.append(read_ini_game_dir(ROOT / 'client' / 'r1xo.ini'))
    candidates.append(read_ini_game_dir(ROOT / 'client' / 'r1-mod.ini'))
    candidates.append(read_server_game_dir(ROOT / 'server' / 'data' / 'local.json'))
    candidates.append(ROOT / 'game')
    for cand in candidates:
        if is_valid_game_dir(cand):
            return cand
    if sys.stdin.isatty():
        print('CoD Online 3.19.26.22 game folder not configured yet.')
        raw = input('Enter the path to your clean 3.19.26.22 game folder: ').strip().strip('"')
        if raw:
            cand = Path(raw).resolve()
            if is_valid_game_dir(cand):
                return cand
            fail(f'codoMP_client_shipRetail.exe not found in {cand}')
    fail('3.19.26.22 game folder not found. Pass --game-dir <path>, set R1_GAME_DIR, or set game_dir= in client\\r1xo.ini.')


def check_folder(game_dir, has_client, has_server):
    # the launcher and game use ANSI paths and start helpers through cmd.exe
    for label, path in (('this folder', ROOT), ('the game folder', game_dir)):
        text = str(path)
        if not text.isascii() or re.search(r'[&^%!()=,;]', text):
            fail(f'move {label} to a path with only plain English letters, digits, spaces, - _ . (it is in {text})')
        if len(text) > 100:
            fail(f'move {label} closer to the top of a drive; its path is too long ({len(text)} characters)')
    probe = ROOT / '.write-test'
    try:
        probe.write_bytes(b'x')
        probe.unlink()
    except OSError:
        fail('this folder is not writable. Do not put it under Program Files.')
    if not is_valid_game_dir(game_dir):
        fail(f'codoMP_client_shipRetail.exe is missing in {game_dir}.')
    if has_client:
        for need in ('client/r1xo.exe', 'backend/local_auth/server.py'):
            if not (ROOT / need).is_file():
                fail(f'{need} is missing. Unzip the whole folder again (antivirus may have removed a file).')
        if not (game_dir / 'cacert.pem.orig').is_file() and not (game_dir / 'cacert.pem').is_file():
            fail(f'cacert.pem is missing in {game_dir}. Restore your clean 3.19.26.22 game folder.')
    if has_server and not (ROOT / 'server' / 'bin' / 'codoMP_319.exe').is_file():
        fail('server/bin/codoMP_319.exe is missing. Unzip the whole folder again (antivirus may have removed a file).')


def ensure_archive_keys(game_dir):
    """Write server/data/base/c1_keys.bin from the 3.19 program when the package did not ship it.

    Every 3.19.26.22 program carries the two key blocks (packed or unpacked); tools/codol_export_c1_keys.py
    locates them by SHA-256, so no 1.1.1.13 installation and no manual export step is involved."""
    keys = ROOT / 'server' / 'data' / 'base' / 'c1_keys.bin'
    if keys.is_file():
        return
    tool = Path(__file__).resolve().parent / 'codol_export_c1_keys.py'
    if not tool.is_file():
        fail('server/data/base/c1_keys.bin is missing and tools/codol_export_c1_keys.py was not shipped. '
             'Unzip the whole folder again.')
    sys.path.insert(0, str(tool.parent))
    try:
        import codol_export_c1_keys
    finally:
        sys.path.pop(0)
    keys.parent.mkdir(parents=True, exist_ok=True)
    ok, message = codol_export_c1_keys.export(game_dir / 'codoMP_client_shipRetail.exe', keys)
    if not ok:
        fail('cannot write server/data/base/c1_keys.bin: ' + message)
    print(message)


def check_build(game_dir):
    """Verify the retail 3.19.26.22 (1649370) client binaries match the expected build."""
    stamp = ROOT / 'client' / 'dumps-build.json'
    if not stamp.is_file():
        return
    wanted = json.loads(stamp.read_text(encoding='utf-8-sig'))
    for relative, digest in wanted['files'].items():
        name = relative[len('game/'):] if relative.startswith('game/') else relative
        path = game_dir / name
        if not path.is_file() or hashlib.sha256(path.read_bytes()).hexdigest() != digest:
            fail(f'{path} is not from game build {wanted["build"]}. '
                 'Use a clean retail 3.19.26.22 (1649370) game folder.')


def strip_local_ca_tail(data):
    """Remove any trailing codol-local-ca PEM certificates so cacert.pem.orig holds only stock CAs."""
    import base64
    marker = b'-----BEGIN CERTIFICATE-----'
    while True:
        idx = data.rfind(marker)
        if idx < 0:
            break
        block = data[idx:]
        lines = [ln.strip() for ln in block.splitlines()[1:] if ln.strip() and not ln.strip().startswith(b'-')]
        try:
            der = base64.b64decode(b''.join(lines))
        except Exception:
            break
        if b'codol-local-ca' not in der:
            break
        data = data[:idx].rstrip(b'\r\n ')
    return data


def ensure_stock_cacert(game_dir):
    """Back up a clean retail cacert.pem to cacert.pem.orig on first run if .orig does not exist."""
    orig = game_dir / 'cacert.pem.orig'
    cur = game_dir / 'cacert.pem'
    if not orig.is_file():
        cleaned = strip_local_ca_tail(cur.read_bytes()).rstrip(b'\r\n') + b'\r\n'
        write_if_changed(orig, cleaned)
    return strip_local_ca_tail(orig.read_bytes())


def write_if_changed(path, data):
    if not path.is_file() or path.read_bytes() != data:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        try:
            shown = str(path.relative_to(ROOT))
        except ValueError:
            shown = str(path)
        print('  wrote ' + shown)


def make_certificates(folder):
    from cryptography import x509
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import rsa
    from cryptography.x509.oid import NameOID

    now = datetime.datetime.now(datetime.timezone.utc)
    start, end = now - datetime.timedelta(days=2), now + datetime.timedelta(days=3650)

    def name(text):
        return x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, text)])

    ca_key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    ca = (x509.CertificateBuilder().subject_name(name('codol-local-ca')).issuer_name(name('codol-local-ca'))
          .public_key(ca_key.public_key()).serial_number(x509.random_serial_number())
          .not_valid_before(start).not_valid_after(end)
          .add_extension(x509.BasicConstraints(ca=True, path_length=None), critical=True)
          .add_extension(x509.KeyUsage(False, False, False, False, False, True, True, False, False), critical=True)
          .sign(ca_key, hashes.SHA256()))
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    server = (x509.CertificateBuilder().subject_name(name('127.0.0.1')).issuer_name(name('codol-local-ca'))
              .public_key(key.public_key()).serial_number(x509.random_serial_number())
              .not_valid_before(start).not_valid_after(end)
              .add_extension(x509.BasicConstraints(ca=False, path_length=None), critical=True)
              .add_extension(x509.SubjectAlternativeName([x509.IPAddress(ipaddress.IPv4Address('127.0.0.1'))]),
                             critical=False)
              .add_extension(x509.ExtendedKeyUsage([x509.oid.ExtendedKeyUsageOID.SERVER_AUTH]), critical=False)
              .sign(ca_key, hashes.SHA256()))
    folder.mkdir(parents=True, exist_ok=True)
    # the authority's private key is not kept: nothing else can be signed with it later
    (folder / 'ca.pem').write_bytes(ca.public_bytes(serialization.Encoding.PEM))
    (folder / 'server.pem').write_bytes(
        server.public_bytes(serialization.Encoding.PEM)
        + key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.TraditionalOpenSSL,
                            serialization.NoEncryption()))
    print('  made a new certificate for this installation')


def main():
    parser = argparse.ArgumentParser(add_help=True)
    parser.add_argument('--game-dir', default='', help='Path to a clean CoD Online 3.19.26.22 installation')
    args, _ = parser.parse_known_args()

    has_client = (ROOT / 'client').is_dir()
    has_server = (ROOT / 'server').is_dir()
    if not has_client and not has_server:
        fail('neither client\\ nor server\\ is present in this folder.')

    game_dir = resolve_game_dir(args.game_dir)
    check_folder(game_dir, has_client, has_server)
    check_build(game_dir)
    if has_server:
        ensure_archive_keys(game_dir)

    if has_client:
        ini = ROOT / 'client' / 'r1xo.ini'
        if not ini.is_file():
            ini = ROOT / 'client' / 'r1-mod.ini'
        write_ini_game_dir(ini, game_dir)
        pki = ROOT / 'build' / 'pki319' / 'pki'
        if not (pki / 'server.pem').is_file() or not (pki / 'ca.pem').is_file():
            make_certificates(pki)
        stock = ensure_stock_cacert(game_dir)
        write_if_changed(game_dir / 'cacert.pem', stock.rstrip(b'\r\n') + b'\n\n' + (pki / 'ca.pem').read_bytes())
        for file, text in CONNECTION_FILES.items():
            path = game_dir / file
            if not path.is_file() or path.read_text(errors='replace').split() != text.split():
                write_if_changed(path, text.replace('\n', '\r\n').encode('ascii'))

    keys = []
    if has_client:
        keys.append(ROOT / 'backend' / 'state' / 'securitykey.bin')
    if has_server:
        keys.append(ROOT / 'server' / 'data' / 'state' / 'securitykey.bin')
    key = next((k.read_bytes() for k in keys if k.is_file() and k.stat().st_size == 16), None) or secrets.token_bytes(16)
    for path in keys:
        write_if_changed(path, key)

    if has_server:
        (ROOT / 'server' / 'data' / 'state' / 'profiles').mkdir(parents=True, exist_ok=True)
        local = ROOT / 'server' / 'data' / 'local.json'
        try:
            rel = os.path.relpath(str(game_dir), str(ROOT / 'server'))
            stored = rel if not rel.startswith('..\\..\\..') else str(game_dir)
        except ValueError:
            stored = str(game_dir)
        cur = None
        if local.is_file():
            try:
                cur = json.loads(local.read_text(encoding='utf-8-sig')).get('GameDir')
            except Exception:
                cur = None
        if cur != stored:
            write_if_changed(local, json.dumps({'GameDir': stored}).encode())


if __name__ == '__main__':
    sys.exit(main())
