"""QA ET_PLAYER entity writer vs the independent QA snapshot decoder.

Builds tests/test_codol_qa_players.c with the entity writer, writes mixed ET_GENERAL / ET_PLAYER lists
and decodes them with tests/qa_oracle/codol_snapshot.py entities() using the QA tables for eType 0 (0xC525A8)
and eType 1 (0xC52888). No engine, client or network is used.

py -3 tests/test_codol_qa_players.py
"""
import importlib.util
import json
import math
import os
import struct
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace

ROOT = Path(__file__).resolve().parents[1]
ANALYSIS = Path(__file__).resolve().parents[1] / 'tests' / 'qa_oracle'
CC = 'C:/msys64/mingw32/bin/gcc.exe'
CENTER = (-35.25, 72.0, 112.0)
EXE = ORACLE = MSG = None


def tables():
    rows = json.loads((ANALYSIS / 'qa_netfields_aligned.json').read_text(encoding='utf-8'))
    general = [tuple(r[2:5]) for r in rows if r[0] == 'entity C525A8 (ET_GENERAL etc.)']
    # eType 1 reads g_entityFieldListsByEType[1] = 0xC52B68 (MSG_ReadDeltaEntity 0x5A3779);
    # 0xC52888 is entry 22, the event-entity table. Exported from the client binary.
    player = [tuple(r) for r in json.loads((Path(os.environ.get('R1MOD_DATA', Path(__file__).resolve().parents[2] / 'r1-mod' / 'data')) / 'server' / 'qa_entity_et1_fields.json').read_text())]
    return general, player


def profile():
    general, player = tables()
    return SimpleNamespace(ps_fields=[], clients=[], new24=[], ent_slots=[general, player],
                           etype_clamp=1, ps_tail='qa', ammo_bits=(10, 9), clip_bits=(10, 11),
                           anim_format='qa', ent_lc_bits=None, trailing_gates=1, objective=(), hud=())


def fbits(v):
    return struct.unpack('<I', struct.pack('<f', v))[0]


def run(entities):
    lines = '\n'.join('%d %d %f %f %f %f %f %d %d %d' % e for e in entities) + '\n'
    return subprocess.run([str(EXE)] + [str(x) for x in CENTER] + [str(len(entities))],
                          input=lines, text=True, capture_output=True, check=True).stdout.strip()


class Players(unittest.TestCase):
    def decode(self, entities):
        out = run(entities)
        self.assertNotEqual(out, 'FAIL')
        raw = bytes.fromhex(out)
        dec = ORACLE.Snapshots(profile(), map_center=CENTER)
        m = MSG(raw)
        got = dec.entities(m, {}, 1000)
        self.assertFalse(m.overflow, 'decoder overran the entity list')
        self.assertEqual(m.rc, len(raw), 'entity list not fully consumed')
        return got

    def test_players_round_trip(self):
        # number etype x y z pitch yaw clientNum ground eflags
        cases = [
            [(1, 1, 3020.0, 234.0, 4.0, 0.0, 90.0, 1, 2046, 0)],
            [(0, 1, 4250.0, -811.0, 4.0, -10.0, 180.0, 0, 2046, 0x200),
             (3, 1, 2980.0, 762.0, 4.0, 15.0, -45.0, 3, 0, 0),
             (9, 0, 100.0, 200.0, 30.0, 0, 0, 0, 0, 0),
             (17, 1, -500.0, 300.0, 60.0, 0.0, 0.0, 17, 400, 0x1000)],
        ]
        # entityState offsets: lerp.apos.trBase pitch/yaw, clientNum, groundEntityNum, lerp.eFlags
        off = {'pitch': 60, 'yaw': 64, 'client': 156, 'ground': 136, 'eflags': 8}
        for case in cases:
            got = self.decode(case)
            self.assertEqual(sorted(got), [c[0] for c in case], case)
            for number, etype, x, y, z, pitch, yaw, client, ground, eflags in case:
                e = got[number]
                self.assertEqual(e[4], etype)
                self.assertEqual(e[24], fbits(float(int(x))))
                self.assertEqual(e[28], fbits(float(int(y))))
                self.assertEqual(e[32], fbits(float(int(z))))
                if etype != 1:
                    continue
                for name, want in (('pitch', pitch), ('yaw', yaw)):
                    have = struct.unpack('<f', struct.pack('<I', e[off[name]]))[0]
                    self.assertTrue(math.isclose(((have - want + 180) % 360) - 180, 0, abs_tol=0.01),
                                    (number, name, have, want))
                self.assertEqual(e.get(off['client'], 0), client)
                self.assertEqual(e[off['ground']], ground)
                self.assertEqual(e[off['eflags']], eflags)

    def test_rejections(self):
        self.assertEqual(run([(1, 2, 0, 0, 0, 0, 0, 0, 0, 0)]), 'FAIL')     # unmapped eType
        self.assertEqual(run([(1, 1, 0, 0, 0, 0, 0, 64, 0, 0)]), 'FAIL')    # clientNum > 63


if __name__ == '__main__':
    sys.path.insert(0, str(ANALYSIS))
    spec = importlib.util.spec_from_file_location('oracle', ANALYSIS / 'codol_snapshot.py')
    ORACLE = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(ORACLE)
    from decode_session import Msg as MSG
    os.environ['PATH'] = str(Path(CC).parent) + os.pathsep + os.environ['PATH']
    with tempfile.TemporaryDirectory(prefix='qa-players-', dir=str(ROOT / 'obj')) as tmp:
        EXE = Path(tmp) / 'qa-players.exe'
        src = ROOT / 'src'
        cmd = [CC, '-std=c11', '-Wall', '-Wextra', '-Werror', '-O2', '-I' + str(src),
               *['-I' + str(d) for d in sorted((src / 'codol').iterdir()) if d.is_dir()],
               str(ROOT / 'tests/test_codol_qa_players.c'),
               str(src / 'codol/snapshot/codol_qa_entities.c'),
               str(src / 'codol/snapshot/codol_delta.c'),
               str(src / 'codol/net/codol_msg.c'), '-lm', '-o', str(EXE)]
        subprocess.run(cmd, check=True)
        result = unittest.main(argv=[sys.argv[0]], exit=False)
        raise SystemExit(not result.result.wasSuccessful())
