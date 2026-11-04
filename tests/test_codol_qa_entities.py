"""QA entity-list writer vs the independent QA snapshot decoder.

The decoder's entities() method parses the section directly, so no snapshot
header is needed. No engine, client or network is used.
"""
import argparse
import importlib.util
import json
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import unittest
from types import SimpleNamespace

ROOT = Path(__file__).resolve().parents[1]
EXE = ORACLE = MSG = None
CENTER = (-35.25, 72.0, 112.0)     # configstring 16 of the Killhouse bank
ENTITY_TABLE = Path(__file__).resolve().parents[1] / 'tests' / 'qa_oracle' / 'qa_netfields_partial.json'


def profile():
    table = json.loads(ENTITY_TABLE.read_text())['entity_C525A8']
    return SimpleNamespace(ps_fields=[], clients=[], new24=[], ent_slots=[table],
                           etype_clamp=0, ps_tail='qa', ammo_bits=(10, 9),
                           clip_bits=(10, 11), anim_format='qa', ent_lc_bits=None,
                           trailing_gates=1, objective=(), hud=())


def fbits(v):
    return struct.unpack('<I', struct.pack('<f', v))[0]


class Entities(unittest.TestCase):
    def decode(self, entities):
        lines = [' '.join(str(x) for x in CENTER), str(len(entities))]
        lines += ['%d %d %f %f %f' % e for e in entities]
        out = subprocess.run([str(EXE)] + [str(x) for x in CENTER] + [str(len(entities))],
                             input='\n'.join('%d %d %f %f %f' % e for e in entities) + '\n',
                             text=True, capture_output=True, check=True).stdout.strip()
        self.assertNotEqual(out, 'FAIL')
        raw = bytes.fromhex(out)
        dec = ORACLE.Snapshots(profile(), map_center=CENTER)
        m = MSG(raw)
        got = dec.entities(m, {}, 1000)
        self.assertFalse(m.overflow, 'decoder overran the entity list')
        self.assertEqual(m.rc, len(raw), 'entity list not fully consumed')
        return got

    def test_entities_round_trip(self):
        cases = [
            [(0, 0, 100.0, 200.0, 30.0)],
            [(5, 0, -35.25, 72.0, 112.0)],
            [(0, 0, 3596.0, -230.0, 48.0), (1, 0, 3600.5, -220.25, 50.0),
             (2, 0, 3700.0, -100.0, 60.0)],
            [(17, 0, -1000.0, 500.0, -20.0), (30, 0, 2000.0, -900.0, 400.0)],
        ]
        for case in cases:
            got = self.decode(case)
            self.assertEqual(sorted(got), [c[0] for c in case], case)
            for number, etype, x, y, z in case:
                entity = got[number]
                self.assertEqual(entity[4], etype, (case, number))
                # The absolute origin form carries integer coordinates.
                self.assertEqual(entity[24], fbits(float(int(x))), (case, number, 'x'))
                self.assertEqual(entity[28], fbits(float(int(y))), (case, number, 'y'))
                self.assertEqual(entity[32], fbits(float(int(z))), (case, number, 'z'))

    def test_rejections_fail_closed(self):
        def run(entities):
            out = subprocess.run([str(EXE)] + [str(x) for x in CENTER] + [str(len(entities))],
                                 input='\n'.join('%d %d %f %f %f' % e for e in entities) + '\n',
                                 text=True, capture_output=True, check=True).stdout.strip()
            return out
        self.assertEqual(run([(5, 2, 0.0, 0.0, 0.0)]), 'FAIL')       # unmapped eType (1 is ET_PLAYER)
        # An origin the 16-bit form cannot carry leaves that entity out of the frame, not the
        # whole list: the rest is written exactly as if it were absent.
        self.assertEqual(run([(5, 0, 1e9, 0.0, 0.0)]), run([]))
        self.assertEqual(run([(4, 0, 0.0, 0.0, 0.0), (5, 0, 1e9, 0.0, 0.0)]), run([(4, 0, 0.0, 0.0, 0.0)]))
        self.assertEqual(run([(2047, 0, 0.0, 0.0, 0.0)]), 'FAIL')    # ENTITYNUM_NONE
        self.assertEqual(run([(5, 0, 0.0, 0.0, 0.0), (4, 0, 0.0, 0.0, 0.0)]), 'FAIL')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--oracle', type=Path, required=True)
    parser.add_argument('--analysis', type=Path, default=Path(__file__).resolve().parents[1] / 'tests' / 'qa_oracle')
    parser.add_argument('--cc', default='C:/msys64/mingw32/bin/gcc.exe')
    args, rest = parser.parse_known_args()
    os.environ['PATH'] = str(Path(args.cc).parent) + os.pathsep + os.environ['PATH']
    sys.path.insert(0, str(args.analysis))
    spec = importlib.util.spec_from_file_location('independent_qa_snapshot', args.oracle)
    ORACLE = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(ORACLE)
    from decode_session import Msg as MSG
    scratch = os.environ.get('TMPDIR') or str(Path.home() / 'AppData/Local/hermes/cache/scratch')
    with tempfile.TemporaryDirectory(prefix='qa-ent-', dir=scratch) as tmp:
        EXE = Path(tmp) / 'qa-entities.exe'
        src = ROOT / 'src'
        cmd = [args.cc, '-std=c11', '-Wall', '-Wextra', '-Werror', '-O2',
               '-I' + str(src), *['-I' + str(d) for d in sorted((src / 'codol').iterdir()) if d.is_dir()],
               str(ROOT / 'tests/test_codol_qa_entities.c'),
               str(src / 'codol/snapshot/codol_qa_entities.c'), str(src / 'codol/snapshot/codol_delta.c'),
               str(src / 'codol/net/codol_msg.c'),
               '-o', str(EXE)]
        print('COMPILE:', subprocess.list2cmdline(cmd), flush=True)
        subprocess.run(cmd, check=True)
        suite = unittest.main(argv=[__file__] + rest, exit=False)
        raise SystemExit(not suite.result.wasSuccessful())
