"""Offline exact-QA oracle comparison using a real MinGW32 PE32 harness.
No DLL/ctypes, client execution, network, or production integration.
"""
import argparse
import importlib.util
import os
from pathlib import Path
import struct
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
ORACLE = EXE = None


def run(lines):
    p = subprocess.run([str(EXE)], input='\n'.join(lines)+'\n', text=True,
                       capture_output=True, check=True)
    return p.stdout.splitlines()


class QA(unittest.TestCase):
    def test_signed_key_against_independent_qa_oracle(self):
        texts = [b'', b'hello', b'%', b'\xff', b'\x80', b'%\xff\x80',
                 b'\xff'*32, b'\x80'*40, bytes(range(1, 100)), b'ab\0ignored',
                 b'x'*31+b'\xff'+b'not hashed']
        texts += [bytes([i]) for i in range(1, 256)]
        got = run([f'K 12345 4294967295 {s.hex() or "-"}' for s in texts])
        want = [str((12345 ^ 0xffffffff ^ ORACLE.com_hash_key(s)) & 0xffffffff) for s in texts]
        self.assertEqual(got, want)

    def test_legacy_key_sanitization_unchanged(self):
        texts = [b'', b'hello', b'%\xff\x80', bytes(range(1, 100)), b'a\0b']
        def legacy(s):
            h = sum((46 if c >= 128 or c == 37 else c)*(119+i)
                    for i, c in enumerate(s[:32].split(b'\0')[0]))
            return str((12345 ^ 45678 ^ h ^ (h >> 10) ^ (h >> 20)) & 0xffffffff)
        self.assertEqual(run([f'L 12345 45678 {s.hex() or "-"}' for s in texts]),
                         [legacy(s) for s in texts])


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--oracle', type=Path, required=True)
    parser.add_argument('--cc', default='C:/msys64/mingw32/bin/gcc.exe')
    args, rest = parser.parse_known_args()
    os.environ['PATH'] = str(Path(args.cc).parent) + os.pathsep + os.environ['PATH']
    spec = importlib.util.spec_from_file_location('independent_qa', args.oracle)
    ORACLE = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(ORACLE)
    scratch = os.environ.get('TMPDIR') or str(Path.home()/'AppData/Local/hermes/cache/scratch')
    with tempfile.TemporaryDirectory(prefix='qa-usercmd-', dir=scratch) as tmp:
        EXE = Path(tmp)/'qa-usercmd.exe'
        src = ROOT/'src'
        cmd = [args.cc, '-std=c11', '-Wall', '-Wextra', '-Werror', '-O2',
               '-I'+str(src), *['-I'+str(d) for d in sorted((src/'codol').iterdir()) if d.is_dir()],
               str(ROOT/'tests/test_codol_qa_usercmd.c'),
               str(src/'codol/net/codol_msg.c'), str(src/'codol/player/codol_usercmd.c')]
        qa = src/'codol/player/codol_qa_usercmd.c'
        if qa.exists(): cmd.append(str(qa))
        cmd += ['-o', str(EXE)]
        print('COMPILE:', subprocess.list2cmdline(cmd), flush=True)
        subprocess.run(cmd, check=True)
        raw = EXE.read_bytes(); pe = struct.unpack_from('<I', raw, 0x3c)[0]
        assert struct.unpack_from('<H', raw, pe+4)[0] == 0x14c
        assert struct.unpack_from('<H', raw, pe+24)[0] == 0x10b
        print('VERIFIED PE32 machine=0x14c optional=0x10b', flush=True)
        suite = unittest.main(argv=[__file__]+rest, exit=False)
        raise SystemExit(not suite.result.wasSuccessful())
