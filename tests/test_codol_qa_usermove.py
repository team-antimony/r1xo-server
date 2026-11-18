"""Differential test: QA 3.3.3.3 clc-move decoder vs an independent oracle.

The vectors are produced by a writer implemented here directly from
the QA protocol (usercmd 9.1/9.2), so a bug shared with the
production C decoder is not possible. Each vector must first decode to the
intended values through the independent decoder (tests/qa_oracle/codol_usercmd.py with the
QA variant), and then the PE32 harness must report the same values.

No engine, network, client or server is started.
"""
import argparse
import importlib.util
import os
from pathlib import Path
import random
import struct
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
EXE = ORACLE = MSGMOD = None
KEY = 0xDEADBEEF


class W:
    """msg_t writer: bit writes reserve a fresh byte at the byte cursor."""

    def __init__(self):
        self.data = bytearray()
        self.bit = 0

    def bit1(self, v):
        if self.bit & 7 == 0:
            self.bit = len(self.data) * 8
            self.data.append(0)
        if v & 1:
            self.data[self.bit >> 3] |= 1 << (self.bit & 7)
        self.bit += 1

    def bits(self, v, n):
        if n == 32:
            self.u32(v)
            return
        for i in range(n):
            self.bit1((v >> i) & 1)

    def u8(self, v):
        self.data.append(v & 0xFF)

    def u16(self, v):
        self.data += struct.pack('<H', v & 0xFFFF)

    def u32(self, v):
        self.data += struct.pack('<I', v & 0xFFFFFFFF)


def d16(w, k, val):
    w.bit1(1)
    w.u16(val ^ k)


def d8(w, k, val):
    w.bit1(1)
    w.u8(val ^ k)


def dbits(w, k, val, n):
    w.bit1(1)
    w.bits(val ^ (k & ((1 << n) - 1)), n)


def base_tuple(b):
    return (b['time'], b['buttons'], b['a'][0], b['a'][1], b['a'][2], b['w'],
            b['off'], b['alt'], b['yaw'], b['dir'], b['dist'], b['sel'][0],
            b['sel'][1], b['selA'], b['rem'][0], b['rem'][1])


def enc(w, key, frm, to):
    """Emit one QA usercmd; to['mode'] selects the form, to['changed'] the fields."""
    mode, changes = to['mode'], to['changed']
    t = to['time']
    if frm['time'] <= t <= frm['time'] + 255:
        w.bit1(1)
        w.u8(t - frm['time'])
    else:
        w.bit1(0)
        w.u32(t)
    if mode == 'same':
        w.bit1(key & 1)                      # changed = 0
        w.bits(7, 3)
        return
    w.bit1(1 ^ (key & 1))                    # changed = 1
    kt = (t ^ key) & 0xFFFFFFFF
    if mode == 'partial':
        w.bit1(0 ^ (key & 1))                # full = 0
        w.bit1((to['buttons'] & 1) ^ (kt & 1))
        d16(w, kt, to['a'][0]) if 0 in changes else w.bit1(0)
        d16(w, kt, to['a'][1]) if 1 in changes else w.bit1(0)
        dbits(w, kt, to['dir'], 4) if 8 in changes else w.bit1(0)
        w.bits(2, 3)
        return
    w.bit1(1 ^ (key & 1))                    # full = 1
    w.bit1((to['buttons'] & 1) ^ (key & 1))
    d16(w, key, to['a'][0]) if 2 in changes else w.bit1(0)
    d16(w, key, to['a'][1]) if 3 in changes else w.bit1(0)
    dbits(w, key, to['dir'], 4) if 8 in changes else w.bit1(0)
    d16(w, kt, to['a'][2]) if 4 in changes else w.bit1(0)
    dbits(w, kt, to['buttons'] >> 1, 29) if 5 in changes else w.bit1(0)
    for order, fld in ((0, 'w'), (1, 'off'), (2, 'alt')):
        if (10 + order) in changes:
            dbits(w, kt, to[fld], 10)
        else:
            w.bit1(0)
    if to['buttons'] & 0x20000:
        for i in range(2):
            d8(w, kt, to['sel'][i]) if (20 + i) in changes else w.bit1(0)
        d8(w, kt, to['selA']) if 22 in changes else w.bit1(0)
    if to['buttons'] & 0x200000:
        for i in range(2):
            d8(w, kt, to['rem'][i]) if (30 + i) in changes else w.bit1(0)
    if to['buttons'] & 4:
        d16(w, kt, to['yaw']) if 40 in changes else w.bit1(0)
        dbits(w, kt, to['dist'], 8) if 41 in changes else w.bit1(0)
        dbits(w, kt, to['extra'], 11) if 42 in changes else w.bit1(0)
    w.bits(5, 3)


def newcmd(rng, buttons=None, extra=None):
    return dict(time=rng.randrange(0, 1 << 32), buttons=rng.getrandbits(32) if buttons is None else buttons,
                a=[rng.getrandbits(16) for _ in range(3)],
                w=rng.getrandbits(10), off=rng.getrandbits(10), alt=rng.getrandbits(10),
                yaw=rng.getrandbits(16), dir=rng.getrandbits(4), dist=rng.getrandbits(8),
                sel=[rng.getrandbits(8), rng.getrandbits(8)], selA=rng.getrandbits(8),
                rem=[rng.getrandbits(8), rng.getrandbits(8)],
                extra=rng.getrandbits(11) if extra is None else extra)


def oracle_decode(raw, key, frm):
    m = MSGMOD.Msg(raw)
    decoded, kind = ORACLE.read_usercmd(m, key, frm)
    return decoded, kind, m


def as_oracle(c):
    return {0: c['time'], 4: c['buttons'], 8: c['a'][0], 12: c['a'][1], 16: c['a'][2],
            20: c['w'], 24: c['off'], 22: c['alt'], 28: c['yaw'], 32: c['dist'],
            34: c['extra'], 36: c['sel'][0], 37: c['sel'][1],
            38: c['selA'], 39: c['rem'][0], 40: c['rem'][1], '_moveclass': c['dir']}


def run(lines):
    p = subprocess.run([str(EXE)], input='\n'.join(lines) + '\n', text=True,
                       capture_output=True, check=True)
    return p.stdout.splitlines()


class QAMove(unittest.TestCase):
    def vectors(self):
        rng = random.Random(0x3333)
        out = []
        for i in range(90):
            mode = ('same', 'partial', 'full')[i % 3]
            frm = newcmd(rng)
            to = dict(frm, a=list(frm['a']), sel=list(frm['sel']), rem=list(frm['rem']))
            want = dict(frm, a=list(frm['a']), sel=list(frm['sel']), rem=list(frm['rem']))
            to['time'] = (frm['time'] + rng.choice((1, 7, 255, 300, rng.getrandbits(31)))) & 0xFFFFFFFF
            want['time'] = to['time']
            if mode in ('partial', 'full'):
                # Only buttons bit 0 is transmitted in the partial form; the
                # upper 31 bits are inherited from the delta base.
                to['buttons'] = (frm['buttons'] & ~1) | rng.getrandbits(1)
                to['a'][0], to['a'][1] = rng.getrandbits(16), rng.getrandbits(16)
                to['dir'] = rng.getrandbits(4)
                want.update(buttons=to['buttons'], dir=to['dir'])
                want['a'] = [to['a'][0], to['a'][1], frm['a'][2]]
            if mode == 'full':
                # Only 29 upper bits + bit 0 travel; bits 30/31 are unrepresentable.
                b = rng.getrandbits(32)
                to['buttons'] = ((b >> 1) & ((1 << 29) - 1)) << 1 | (b & 1)
                to.update(a=[rng.getrandbits(16) for _ in range(3)],
                          w=rng.getrandbits(10), off=rng.getrandbits(10),
                          alt=rng.getrandbits(10), yaw=rng.getrandbits(16),
                          dir=rng.getrandbits(4), dist=rng.getrandbits(8),
                          sel=[rng.getrandbits(8) for _ in range(2)],
                          selA=rng.getrandbits(8),
                          rem=[rng.getrandbits(8) for _ in range(2)],
                          extra=rng.getrandbits(11))
                want = dict(to)
                # Optional groups are only transmitted while their button bit
                # is set; otherwise the decoder keeps the delta-base value.
                if not to['buttons'] & 0x20000:
                    want['sel'], want['selA'] = list(frm['sel']), frm['selA']
                if not to['buttons'] & 0x200000:
                    want['rem'] = list(frm['rem'])
                if not to['buttons'] & 4:
                    want.update(extra=0, yaw=frm['yaw'], dist=frm['dist'])
            to['mode'] = mode
            to['changed'] = set(range(0, 43)) if mode == 'full' else (
                {0, 1, 8} if mode == 'partial' else set())
            out.append((mode, frm, to, want))
        return out

    def test_codec_matches_independent_oracle_and_harness(self):
        cases, lines = self.vectors(), []
        for mode, frm, to, _want in cases:
            key = KEY
            w = W()
            enc(w, key, frm, to)
            raw = bytes(w.data)
            decoded, kind, m = oracle_decode(raw, key, as_oracle(frm))
            self.assertEqual(kind, mode, 'writer/oracle disagreement')
            self.assertFalse(m.overflow)
            self.assertEqual(m.rc, len(raw), 'vector not fully consumed by oracle')
            lines.append('U %d %s %s' % (key, ' '.join(str(x) for x in base_tuple(frm)), raw.hex()))
        got = run(lines)
        self.assertEqual(len(got), len(cases))
        for (mode, frm, to, want), line in zip(cases, got):
            self.assertNotEqual(line, 'FAIL', line)
            p = [int(x) for x in line.split()[1:]]
            self.assertEqual(len(p), 17, line)
            self.assertEqual(p[0], want['time'], mode)
            self.assertEqual(p[1], want['buttons'], mode)
            self.assertEqual(p[2:5], want['a'], mode)
            self.assertEqual((p[5], p[6], p[7]), (want['w'], want['off'], want['alt']), mode)
            self.assertEqual((p[8], p[9], p[10]), (want['yaw'], want['dir'], want['dist']), mode)
            self.assertEqual(p[11:13], want['sel'], mode)
            self.assertEqual((p[13], p[14:16]), (want['selA'], want['rem']), mode)
            self.assertEqual(p[16], want['extra'] if mode == 'full' else 0, mode)

    def test_extra_field_absent_when_melee_group_is_clear(self):
        rng = random.Random(9)
        frm = newcmd(rng)
        to = dict(frm, a=list(frm['a']), sel=list(frm['sel']), rem=list(frm['rem']))
        to.update(mode='full', changed=set(range(0, 43)), buttons=0x00010000,
                  extra=rng.getrandbits(11))
        w = W()
        enc(w, 5, frm, to)
        line = run(['U 5 %s %s' % (' '.join(str(x) for x in base_tuple(frm)), bytes(w.data).hex())])[0]
        self.assertEqual(int(line.split()[-1]), 0)

    def test_move_body_carries_five_trailing_words(self):
        rng = random.Random(7)
        frm = newcmd(rng)
        # The caller consumes the u8 count (SV_UserMove does); the reader
        # starts at the first command.
        cmds, w = [], W()
        cur = frm
        for _ in range(3):
            to = dict(cur, a=list(cur['a']), sel=list(cur['sel']), rem=list(cur['rem']))
            b = rng.getrandbits(32)
            to.update(mode='full', changed=set(range(0, 43)),
                      time=cur['time'] + 5,
                      buttons=((b >> 1) & ((1 << 29) - 1)) << 1 | (b & 1),
                      a=[rng.getrandbits(16) for _ in range(3)],
                      w=rng.getrandbits(10), off=rng.getrandbits(10),
                      alt=rng.getrandbits(10), yaw=rng.getrandbits(16),
                      dir=rng.getrandbits(4), dist=rng.getrandbits(8),
                      sel=[rng.getrandbits(8) for _ in range(2)],
                      selA=rng.getrandbits(8),
                      rem=[rng.getrandbits(8) for _ in range(2)],
                      extra=rng.getrandbits(11))
            enc(w, KEY, cur, to)
            cmds.append(to)
            cur = to
        origin = [1.0, -2.5, 300.25]
        w.u32(struct.unpack('<I', struct.pack('<f', origin[0]))[0])
        w.u32(struct.unpack('<I', struct.pack('<f', origin[1]))[0])
        w.u32(struct.unpack('<I', struct.pack('<f', origin[2]))[0])
        w.u32(4242)
        w.u32(0xA5A5)          # QA-only fifth word
        raw = bytes(w.data)
        head = 'M %d 3 %s %s' % (KEY, ' '.join(str(x) for x in base_tuple(frm)), raw.hex())
        out = run([head])
        self.assertEqual(out[0], 'MOK 4242 42405 3 %d %d %d' % tuple(
            struct.unpack('<I', struct.pack('<f', v))[0] for v in origin))
        self.assertEqual(len(out), 4)
        for line, want in zip(out[1:], cmds):
            parts = [int(x) for x in line.split()[1:]]
            self.assertEqual(parts[0], want['time'])
            self.assertEqual(parts[1], want['buttons'])

    def test_truncation_is_atomic(self):
        rng = random.Random(11)
        frm = newcmd(rng)
        to = dict(frm, a=list(frm['a']), sel=list(frm['sel']), rem=list(frm['rem']))
        to.update(mode='full', changed=set(range(0, 43)),
                  buttons=rng.getrandbits(32) | 4, extra=rng.getrandbits(11))
        w = W()
        enc(w, KEY, frm, to)
        raw = bytes(w.data)
        lines = ['T %d %d %s %s' % (KEY, cut, ' '.join(str(x) for x in base_tuple(frm)), raw.hex())
                 for cut in range(0, len(raw))]
        self.assertEqual(set(run(lines)), {'FAIL'})


def key_of(cmd):
    return KEY


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--oracle', type=Path, required=True)
    parser.add_argument('--analysis', type=Path,
                        default=Path(__file__).resolve().parents[1] / 'tests' / 'qa_oracle')
    parser.add_argument('--cc', default='C:/msys64/mingw32/bin/gcc.exe')
    args, rest = parser.parse_known_args()
    os.environ['PATH'] = str(Path(args.cc).parent) + os.pathsep + os.environ['PATH']
    sys.path.insert(0, str(args.analysis))
    spec = importlib.util.spec_from_file_location('independent_qa_move', args.oracle)
    ORACLE = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(ORACLE)
    import decode_session as MSGMOD
    ORACLE.VARIANT.update(flag3=0x20000, flag2=0x200000, field34=True)
    scratch = os.environ.get('TMPDIR') or str(Path.home() / 'AppData/Local/hermes/cache/scratch')
    with tempfile.TemporaryDirectory(prefix='qa-usermove-', dir=scratch) as tmp:
        EXE = Path(tmp) / 'qa-usermove.exe'
        src = ROOT / 'src'
        cmd = [args.cc, '-std=c11', '-Wall', '-Wextra', '-Werror', '-O2',
               '-I' + str(src), *['-I' + str(d) for d in sorted((src / 'codol').iterdir()) if d.is_dir()],
               str(ROOT / 'tests/test_codol_qa_usermove.c'),
               str(src / 'codol/net/codol_qa_usermove.c'),
               str(src / 'codol/snapshot/codol_319_csmap.c'),
               str(src / 'codol/net/codol_msg.c'),
               '-o', str(EXE)]
        print('COMPILE:', subprocess.list2cmdline(cmd), flush=True)
        try:
            subprocess.run(cmd, check=True)
        except subprocess.CalledProcessError:
            raise SystemExit('compile failed')
        raw = EXE.read_bytes()
        pe = struct.unpack_from('<I', raw, 0x3c)[0]
        assert struct.unpack_from('<H', raw, pe + 4)[0] == 0x14c, 'not PE32'
        suite = unittest.main(argv=[__file__] + rest, exit=False)
        raise SystemExit(not suite.result.wasSuccessful())
