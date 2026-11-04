"""QA ET_PLAYER full form (codol_qa_entities.c write_player_full) vs the independent decoder.

Compiles the production writer with a small harness that fills every kind of field a server
player entity carries (origins, angles, flags, animations, weapon pair, scale float, time,
event sequence, two events with parameters) and decodes the list with
tests/qa_oracle/codol_snapshot.py using the QA type-1 table exported from the client binary
(g_entityFieldListsByEType[1] = 0xC52B68) and QA's event parameter widths.

py -3 tests/test_codol_qa_player_full.py
"""
import importlib.util
import json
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
SERVER_TIME = 100000
EXE = ORACLE = MSG = None

HARNESS = r'''
#include "codol_qa_entities.h"
#include <stdio.h>
#include <string.h>
static unsigned qa_index(int offset) {
    unsigned i;
    for (i = 0; i < CODOL_QA_ET1_FIELDS; ++i) if (CODOL_QAEntityPlayerField(i)[0] == offset) return i;
    return 0;
}
static uint32_t fb(float f) { uint32_t u; memcpy(&u, &f, 4); return u; }
int main(void) {
    static codol_qa_entity_t e[2];
    unsigned char buf[4096];
    codol_msg_t m;
    float center[3] = {-35.25f, 72.0f, 112.0f};
    size_t i;
    memset(e, 0, sizeof(e));
    e[0].number = 1; e[0].etype = CODOL_QA_ET_PLAYER; e[0].full = 1; e[0].server_time = 100000;
    e[0].field[qa_index(24)] = fb(3020.0f);  e[0].field[qa_index(28)] = fb(234.0f);
    e[0].field[qa_index(32)] = fb(4.0f);     e[0].field[qa_index(64)] = fb(90.0f);
    e[0].field[qa_index(60)] = fb(-10.0f);   e[0].field[qa_index(8)] = 0x200;
    e[0].field[qa_index(136)] = 2046;        e[0].field[qa_index(156)] = 1;
    e[0].field[qa_index(212)] = 243;         e[0].field[qa_index(216)] = 1035;
    e[0].field[qa_index(208)] = 291u | (291u << 16);
    e[0].field[qa_index(84)] = fb(1.0f);     e[0].field[qa_index(12)] = 3;
    e[0].field[qa_index(48)] = 1;            e[0].field[qa_index(112)] = 99950;
    e[0].field[qa_index(172)] = 7;
    e[0].field[11] = 36; e[0].event_param[0] = 3;     /* EV_FIRE_WEAPON, 5-bit parameter */
    e[0].field[12] = 142; e[0].event_param[1] = 21;   /* EV_FOOTSTEP_RUN, 6-bit parameter */
    e[1].number = 4; e[1].etype = CODOL_QA_ET_GENERAL;
    e[1].origin[0] = 100.0f; e[1].origin[1] = 200.0f; e[1].origin[2] = 30.0f;
    for (i = 0; i < 2; ++i) if (e[i].etype == CODOL_QA_ET_PLAYER) {
        e[i].origin[0] = 3020.0f; e[i].origin[1] = 234.0f; e[i].origin[2] = 4.0f;
        e[i].client_num = 1;
    }
    CODOL_MsgWriteInit(&m, buf, sizeof(buf));
    if (!CODOL_WriteQAEntities(&m, center, e, 2) || m.failed) { puts("FAIL"); return 0; }
    for (i = 0; i < m.size; ++i) printf("%02x", buf[i]);
    puts("");
    return 0;
}
'''


def fbits(v):
    return struct.unpack('<I', struct.pack('<f', v))[0]


def profile():
    rows = json.loads((ANALYSIS / 'qa_netfields_aligned.json').read_text(encoding='utf-8'))
    general = [tuple(r[2:5]) for r in rows if r[0] == 'entity C525A8 (ET_GENERAL etc.)']
    player = [tuple(r) for r in json.loads((Path(os.environ.get('R1MOD_DATA', Path(__file__).resolve().parents[2] / 'r1-mod' / 'data')) / 'server' / 'qa_entity_et1_fields.json').read_text())]
    return SimpleNamespace(ps_fields=[], clients=[], new24=[], ent_slots=[general, player],
                           etype_clamp=1, ps_tail='qa', ammo_bits=(10, 9), clip_bits=(10, 11),
                           anim_format='qa', ent_lc_bits=None, trailing_gates=1, objective=(), hud=())


class PlayerFull(unittest.TestCase):
    def test_round_trip(self):
        out = subprocess.run([str(EXE)], capture_output=True, text=True, check=True).stdout.strip()
        self.assertNotEqual(out, 'FAIL')
        raw = bytes.fromhex(out)
        dec = ORACLE.Snapshots(profile(), map_center=CENTER)
        # the client's own widths (g_typeParamBits 0xC56D70), not the decoder's 2.6.9.7 list
        ORACLE.TYPE_BITS = json.loads((Path(os.environ.get('R1MOD_DATA', Path(__file__).resolve().parents[2] / 'r1-mod' / 'data')) / 'server' / 'qa_events.json').read_text())['bits']
        m = MSG(raw)
        got = dec.entities(m, {}, SERVER_TIME)
        self.assertFalse(m.overflow, 'decoder overran the entity list')
        self.assertEqual(m.rc, len(raw), 'entity list not fully consumed')
        self.assertEqual(sorted(got), [1, 4])
        e = got[1]
        want = {4: 1, 24: fbits(3020.0), 28: fbits(234.0), 32: fbits(4.0), 8: 0x200, 136: 2046,
                156: 1, 212: 243, 216: 1035, 208: 291 | (291 << 16), 84: fbits(1.0), 12: 3, 48: 1,
                112: 99950, 172: 7, 176: 36, 180: 3, 184: 142, 188: 21}
        for off, value in want.items():
            self.assertEqual(e.get(off, 0), value, 'offset %d' % off)
        yaw = struct.unpack('<f', struct.pack('<I', e[64]))[0]
        self.assertAlmostEqual(yaw, 90.0, places=1)


if __name__ == '__main__':
    sys.path.insert(0, str(ANALYSIS))
    spec = importlib.util.spec_from_file_location('oracle', ANALYSIS / 'codol_snapshot.py')
    ORACLE = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(ORACLE)
    from decode_session import Msg as MSG
    os.environ['PATH'] = str(Path(CC).parent) + os.pathsep + os.environ['PATH']
    with tempfile.TemporaryDirectory(prefix='qa-player-full-', dir=str(ROOT / 'obj')) as tmp:
        EXE = Path(tmp) / 'qa-player-full.exe'
        source = Path(tmp) / 'harness.c'
        source.write_text(HARNESS)
        src = ROOT / 'src'
        cmd = [CC, '-std=c11', '-Wall', '-Wextra', '-Werror', '-O2', '-I' + str(src),
               *['-I' + str(d) for d in sorted((src / 'codol').iterdir()) if d.is_dir()],
               str(source), str(src / 'codol/snapshot/codol_qa_entities.c'),
               str(src / 'codol/snapshot/codol_delta.c'),
               str(src / 'codol/net/codol_msg.c'), '-lm', '-o', str(EXE)]
        subprocess.run(cmd, check=True)
        result = unittest.main(argv=[sys.argv[0]], exit=False)
        raise SystemExit(not result.result.wasSuccessful())
