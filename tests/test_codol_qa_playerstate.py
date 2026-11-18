"""QA placement playerState writer vs the independent QA snapshot decoder.

The C writer builds a complete QA snapshot; the research decoder
(tests/qa_oracle/codol_snapshot.py) parses it with the QA field
table. No engine, client, or network is used.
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

ROOT = Path(__file__).resolve().parents[1]
EXE = ORACLE = MSG = None
PS_TABLE = Path(os.environ.get('R1MOD_DATA', Path(__file__).resolve().parents[2] / 'r1-mod' / 'data')) / 'server' / 'qa_ps_fields.json'
CLIENT_TABLE = Path(os.environ.get('R1MOD_DATA', Path(__file__).resolve().parents[2] / 'r1-mod' / 'data')) / 'server' / 'qa_client_fields.json'


def profile():
    from types import SimpleNamespace
    entity = json.loads((Path(__file__).resolve().parents[1] / 'tests' / 'qa_oracle' / 'qa_netfields_partial.json').read_text())['entity_C525A8']
    return SimpleNamespace(
        ps_fields=[tuple(r) for r in json.loads(PS_TABLE.read_text())],
        clients=[tuple(r) for r in json.loads(CLIENT_TABLE.read_text())],
        new24=[], ent_slots=[entity], etype_clamp=0, ps_tail='qa',
        ammo_bits=(10, 9), clip_bits=(10, 11), anim_format='qa',
        ent_lc_bits=None, trailing_gates=1, objective=(), hud=())


def fbits(v):
    return struct.unpack('<I', struct.pack('<f', v))[0]


class PlacementSnapshot(unittest.TestCase):
    vectors = [
        (1000, 3596.0, -230.0, 48.0, 90.0, 0.0, 60.0, 60, 190, 800),
        (0xFFFFFF00, -1.5, 2.25, 300.5, -45.0, 30.0, 40.0, 40, 0, 800),
        (7, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, -128, 1, 1),
    ]

    def test_snapshot_decodes_with_independent_qa_decoder(self):
        lines = [' '.join(str(x) for x in v) for v in self.vectors]
        out = subprocess.run([str(EXE)], input='\n'.join(lines) + '\n', text=True,
                             capture_output=True, check=True).stdout.splitlines()
        self.assertEqual(len(out), len(self.vectors))
        dec = ORACLE.Snapshots(profile())
        for v, line in zip(self.vectors, out):
            hexs, bit = line.split(' bit=')
            raw = bytes.fromhex(hexs)
            # The body starts with the 32-bit reliableAck, as every server
            # message does; the service stream follows it.
            self.assertEqual(struct.unpack_from('<I', raw)[0], 0, 'reliableAck')
            m = MSG(raw[4:])
            self.assertEqual(m.byte(), 0, 'snapshot opcode')
            info = dec.snapshot(m, 1)
            self.assertEqual(info['entities'], 0)
            self.assertEqual(info['clients'], 0)
            self.assertEqual(info['time'], v[0])
            self.assertEqual(m.byte(), 6, 'svc_EOF must follow the snapshot')
            self.assertFalse(m.overflow, 'decoder overran the message')
            ps = dec.frames[1]['ps']
            self.assertEqual(ps[0], v[0], 'commandTime')
            self.assertEqual(ps[28], fbits(v[1]), 'origin x')
            self.assertEqual(ps[32], fbits(v[2]), 'origin y')
            self.assertEqual(ps[36], fbits(v[3]), 'origin z')
            # Angles are 16-bit quantized (360/65536 per step).
            self.assertLess(abs(ORACLE.u2f(ps[332]) - v[5]), 0.006, 'pitch')
            self.assertLess(abs(ORACLE.u2f(ps[336]) - v[4]), 0.006, 'yaw')
            self.assertEqual(ps[348], fbits(v[6]), 'viewHeightCurrent')
            signed = ps[344] - (1 << 32) if ps[344] & 0x80000000 else ps[344]
            self.assertEqual(signed, v[7], 'viewHeightTarget (sign-extended -8)')
            self.assertEqual(ps[156], v[8], 'speed')
            self.assertEqual(ps[144], v[9], 'gravity')
            self.assertEqual(ps[152], fbits(1.0), 'player scale (QA field 217)')
            self.assertEqual(ps[600], fbits(1.0), 'moveSpeedScaleMultiplier (QA field 58)')
            self.assertEqual(ps.get(24, 0), (v[0] * 7) & 0xFF, 'bobCycle (QA field 12)')
            _ = bit

    def test_client_entries_carry_teams(self):
        v = (5000, 100.0, 200.0, 30.0, 45.0, 0.0, 60.0, 60, 190, 800)
        cases = [[(0, 2)], [(0, 1)], [(3, 2)], [(0, 1), (1, 2), (3, 2)],
                 [(0, 2), (2, 1), (7, 2), (11, 1)]]
        for case in cases:
            args = [str(EXE)] + [str(x) for pair in case for x in pair]
            out = subprocess.run(args, input=' '.join(str(x) for x in v) + '\n',
                                 text=True, capture_output=True, check=True).stdout.splitlines()
            hexs = out[0].split(' bit=')[0]
            m = MSG(bytes.fromhex(hexs)[4:])
            self.assertEqual(m.byte(), 0)
            dec = ORACLE.Snapshots(profile())
            info = dec.snapshot(m, 1)
            self.assertEqual(info['clients'], len(case), case)
            for slot, team in case:
                self.assertEqual(dec.frames[1]['clients'][slot][4], team, case)
            self.assertEqual(sorted(dec.frames[1]['clients']), sorted(s for s, _ in case))
            self.assertEqual(m.byte(), 6)
            self.assertFalse(m.overflow)

    def test_shellshock_reaches_the_client(self):
        # QA ps+1452 shellshockIndex (105), +1456 shellshockTime (103), +1460 shellshockDuration
        # (104, hint 2): what QA PM_CmdScale 0x416AA0 reads to slow a shocked player as the server does.
        v = (90000, 10.0, 20.0, 4.0, 0.0, 0.0, 60.0, 60, 190, 800)
        for index, start, duration in [(3, 88000, 4500), (15, 89950, 65535), (0, 0, 0)]:
            out = subprocess.run([str(EXE), 'shock', str(index), str(start), str(duration)],
                                 input=' '.join(str(x) for x in v) + '\n', text=True,
                                 capture_output=True, check=True).stdout.splitlines()
            m = MSG(bytes.fromhex(out[0].split(' bit=')[0])[4:])
            self.assertEqual(m.byte(), 0)
            dec = ORACLE.Snapshots(profile())
            dec.snapshot(m, 1)
            ps = dec.frames[1]['ps']
            self.assertEqual(ps.get(1452, 0), index, 'shellshockIndex')
            self.assertEqual(ps.get(1456, 0), start, 'shellshockTime')
            self.assertEqual(ps.get(1460, 0), duration, 'shellshockDuration')
            self.assertEqual(ps[0], v[0], 'commandTime')
            self.assertEqual(m.byte(), 6)
            self.assertFalse(m.overflow)

    def test_client_entry_carries_abilities(self):
        # QA CG 0x525940 copies client offsets 136..152 (masks) and 156.. (30 values) into the
        # playerState of the entry whose slot is ps.clientNum; its pmove scales the gun's clock by them.
        v = (5000, 100.0, 200.0, 30.0, 45.0, 0.0, 60.0, 60, 190, 800)
        cases = [(0, ['40100000', '0', '0', '0', '0'], 6, 1.25),      # reload + weapon recovery, slot 6
                 (6, ['200', '8000', '1', '80000000', '0'], 12, 0.5),  # switch speed, rate of fire slot 12
                 (3, ['0', '0', '0', '0', '0'], 22, 2.0)]              # a value with no mask, slot 22
        for slot, masks, value_slot, value in cases:
            out = subprocess.run([str(EXE), 'abil', str(slot), '2', *masks, str(value_slot), str(value)],
                                 input=' '.join(str(x) for x in v) + '\n', text=True,
                                 capture_output=True, check=True).stdout.splitlines()
            m = MSG(bytes.fromhex(out[0].split(' bit=')[0])[4:])
            self.assertEqual(m.byte(), 0)
            dec = ORACLE.Snapshots(profile())
            info = dec.snapshot(m, 1)
            self.assertEqual(info['clients'], 1)
            entry = dec.frames[1]['clients'][slot]
            self.assertEqual(entry[4], 2, 'team')
            for w, mask in enumerate(masks):
                self.assertEqual(entry.get(136 + 4 * w, 0), int(mask, 16), f'mask word {w}')
            offset = 156 + 4 * value_slot if value_slot < 9 else 192 + 4 * (value_slot - 9)
            self.assertEqual(entry.get(offset, 0), fbits(value), f'value slot {value_slot}')
            self.assertEqual(m.byte(), 6)
            self.assertFalse(m.overflow)

    def test_full_scene_carries_entities(self):
        center = (-35.25, 72.0, 112.0)
        ents = [(0, 0, 100.0, 200.0, 30.0), (1, 0, -35.25, 72.0, 112.0),
                (9, 0, 500.0, -400.0, 64.0)]
        v = (5000, 100.0, 200.0, 30.0, 45.0, 0.0, 60.0, 60, 190, 800)
        stdin = '\n'.join('%d %d %f %f %f' % e for e in ents) + '\n' + \
                ' '.join(str(x) for x in v) + '\n'
        out = subprocess.run([str(EXE), 'scene'] + [str(x) for x in center] + [str(len(ents))],
                             input=stdin, text=True, capture_output=True, check=True).stdout.splitlines()
        raw = bytes.fromhex(out[0].split(' bit=')[0])
        m = MSG(raw[4:])
        self.assertEqual(m.byte(), 0)
        dec = ORACLE.Snapshots(profile(), map_center=center)
        info = dec.snapshot(m, 1)
        self.assertEqual(info['entities'], len(ents), info)
        self.assertEqual(info['clients'], 1, info)
        frame = dec.frames[1]
        for number, _etype, x, y, z in ents:
            got = frame['ents'][number]
            self.assertEqual(got[4], 0, number)
            self.assertEqual(got[24], fbits(float(int(x))), (number, 'x'))
            self.assertEqual(got[28], fbits(float(int(y))), (number, 'y'))
            self.assertEqual(got[32], fbits(float(int(z))), (number, 'z'))
        self.assertEqual(m.byte(), 6)     # svc_EOF after the whole snapshot
        self.assertFalse(m.overflow)

    def test_unsorted_client_slots_fail_closed(self):
        v = (5000, 100.0, 200.0, 30.0, 45.0, 0.0, 60.0, 60, 190, 800)
        for case in ([(2, 1), (1, 2)], [(1, 1), (1, 2)]):
            args = [str(EXE)] + [str(x) for pair in case for x in pair]
            out = subprocess.run(args, input=' '.join(str(x) for x in v) + '\n',
                                 text=True, capture_output=True, check=True).stdout.strip()
            self.assertEqual(out, 'FAIL', case)

    def test_unrepresentable_values_fail_closed(self):
        bad = ['1 0 0 0 0 0 nan 60 190 800',
               '1 0 0 0 0 0 60 128 190 800',
               '1 0 0 0 0 0 60 60 70000 800']
        out = subprocess.run([str(EXE)], input='\n'.join(bad) + '\n', text=True,
                             capture_output=True, check=True).stdout.splitlines()
        self.assertEqual(out, ['FAIL', 'FAIL', 'FAIL'])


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
    with tempfile.TemporaryDirectory(prefix='qa-ps-', dir=scratch) as tmp:
        EXE = Path(tmp) / 'qa-playerstate.exe'
        src = ROOT / 'src'
        cmd = [args.cc, '-std=c11', '-Wall', '-Wextra', '-Werror', '-O2',
               '-I' + str(src), *['-I' + str(d) for d in sorted((src / 'codol').iterdir()) if d.is_dir()],
               str(ROOT / 'tests/test_codol_qa_playerstate.c'),
               str(src / 'codol/snapshot/codol_qa_gamestate.c'),
               str(src / 'codol/snapshot/codol_qa_playerstate.c'),
               str(src / 'codol/snapshot/codol_qa_entities.c'), str(src / 'codol/snapshot/codol_delta.c'), str(src / 'codol/snapshot/codol_player_arrays.c'),
               str(src / 'codol/snapshot/codol_configstrings.c'), str(src / 'codol/snapshot/codol_319_csmap.c'),
               str(src / 'codol/net/codol_msg.c'),
               '-o', str(EXE)]
        print('COMPILE:', subprocess.list2cmdline(cmd), flush=True)
        subprocess.run(cmd, check=True)
        suite = unittest.main(argv=[__file__] + rest, exit=False)
        raise SystemExit(not suite.result.wasSuccessful())
