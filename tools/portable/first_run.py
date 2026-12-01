"""Prepares this folder on whatever PC it is on. play.cmd and host.cmd run it every time; it only changes what is
missing or wrong. Everything it writes is inside this folder:

  build/pki319/pki/      a certificate authority and the login service's certificate, new on each installation
  game/cacert.pem        the game's trust list: the stock one (cacert.pem.orig) plus this installation's authority
  game/dwauth.ini, stun.ini, iips.ini     point the game at the services on this PC (127.0.0.1)
  backend/state/securitykey.bin, server/data/state/securitykey.bin    one new shared key
  server/data/local.json

Nothing is installed into Windows: no certificate store, registry, hosts file, service or firewall rule.
"""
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


def check_folder():
    # the launcher and game use ANSI paths and start helpers through cmd.exe
    text = str(ROOT)
    if not text.isascii() or re.search(r'[&^%!()=,;]', text):
        fail(f'move this folder to a path with only plain English letters, digits, spaces, - _ . (it is in {text})')
    if len(text) > 100:
        fail(f'move this folder closer to the top of a drive; its path is too long ({len(text)} characters)')
    probe = ROOT / '.write-test'
    try:
        probe.write_bytes(b'x')
        probe.unlink()
    except OSError:
        fail('this folder is not writable. Do not put it under Program Files.')
    for need in ('game/codoMP_client_shipRetail.exe', 'client/r1-mod.exe',
                 'server/bin/codoMP_319.exe', 'backend/local_auth/server.py',
                 'server/data/state/profiles/mpdata', 'server/data/state/profiles/mpdata_s.ranklevel31.proposed'):
        if not (ROOT / need).is_file():
            fail(f'{need} is missing. Unzip the whole folder again (antivirus may have removed a file).')
    if not (ROOT / 'game' / 'cacert.pem.orig').is_file() and not (ROOT / 'game' / 'cacert.pem').is_file():
        fail('game/cacert.pem is missing. Unzip the whole folder again (or restore your clean 3.19.26.22 game folder).')


def check_build():
    """Verify the retail 3.19.26.22 (1649370) client binaries match the expected build."""
    stamp = ROOT / 'client' / 'dumps-build.json'
    if not stamp.is_file():
        return
    wanted = json.loads(stamp.read_text(encoding='utf-8-sig'))
    for relative, digest in wanted['files'].items():
        path = ROOT / relative
        if not path.is_file() or hashlib.sha256(path.read_bytes()).hexdigest() != digest:
            fail(f'{relative} is not from game build {wanted["build"]}. '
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


def ensure_stock_cacert():
    """Back up a clean retail game/cacert.pem to game/cacert.pem.orig on first run if .orig does not exist."""
    orig = ROOT / 'game' / 'cacert.pem.orig'
    cur = ROOT / 'game' / 'cacert.pem'
    if not orig.is_file():
        cleaned = strip_local_ca_tail(cur.read_bytes()).rstrip(b'\r\n') + b'\r\n'
        write_if_changed(orig, cleaned)
    return strip_local_ca_tail(orig.read_bytes())


def write_if_changed(path, data):
    if not path.is_file() or path.read_bytes() != data:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        print('  wrote ' + str(path.relative_to(ROOT)))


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
    check_folder()
    check_build()
    pki = ROOT / 'build' / 'pki319' / 'pki'
    if not (pki / 'server.pem').is_file() or not (pki / 'ca.pem').is_file():
        make_certificates(pki)
    stock = ensure_stock_cacert()
    write_if_changed(ROOT / 'game' / 'cacert.pem', stock.rstrip(b'\r\n') + b'\n\n' + (pki / 'ca.pem').read_bytes())
    for file, text in CONNECTION_FILES.items():
        path = ROOT / 'game' / file
        if not path.is_file() or path.read_text(errors='replace').split() != text.split():
            write_if_changed(path, text.replace('\n', '\r\n').encode('ascii'))
    keys = [ROOT / 'backend' / 'state' / 'securitykey.bin', ROOT / 'server' / 'data' / 'state' / 'securitykey.bin']
    key = next((k.read_bytes() for k in keys if k.is_file() and k.stat().st_size == 16), None) or secrets.token_bytes(16)
    for path in keys:
        write_if_changed(path, key)
    (ROOT / 'server' / 'data' / 'state' / 'profiles').mkdir(parents=True, exist_ok=True)
    local = ROOT / 'server' / 'data' / 'local.json'
    if not local.is_file() or json.loads(local.read_text(encoding='utf-8-sig')).get('GameDir') != '..\\game':
        write_if_changed(local, json.dumps({'GameDir': '..\\game'}).encode())


if __name__ == '__main__':
    sys.exit(main())
