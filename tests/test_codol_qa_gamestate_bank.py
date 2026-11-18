"""QA configstring bank loader + gamestate writer vs independent QA parser.

The bank fixture is generated from the QA gamestate document the QA client
already accepted in the sandbox (r1-mod's data/server/gamestate_qa.json). The native
loader/writer emits the gamestate; tests/test_codol_qa_configstrings.py's
independent QAReader parses it back. No engine, network or client is used.
"""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tests'))
from test_codol_qa_configstrings import CC, QAReader  # noqa: E402

BANK = ROOT / 'tests/fixtures/qa_killhouse_bank.txt'
TYPES = Path(os.environ.get('R1MOD_DATA', Path(__file__).resolve().parents[2] / 'r1-mod' / 'data')) / 'server' / 'cs_types_qa.json'
EXE = None
CHECKSUM = '962763178'
MAP = 'mp_killhouse_sh'


def parse_bank(path):
    entries = {}
    for line in Path(path).read_text(encoding='utf-8').splitlines():
        index, value = line.split('\t', 1)
        entries[int(index)] = value
    return entries


class Bank(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory(prefix='qa-bank-', dir=os.environ.get('TMPDIR'))
        cls.exe = Path(cls.temp.name) / 'bank.exe'
        import json
        cls.types = Path(cls.temp.name) / 'types.bin'
        cls.types.write_bytes(bytes(json.loads(TYPES.read_text())))
        source = Path(cls.temp.name) / 'bank.c'
        source.write_text((ROOT / 'tests/test_codol_qa_gamestate_bank.c').read_text())
        build = subprocess.run([CC, '-std=c11', '-Wall', '-Wextra', '-Werror', '-O2',
            '-I' + str(ROOT / 'src'), '-I' + str(ROOT / 'src/codol/net'),
            '-I' + str(ROOT / 'src/codol/snapshot'), str(source),
            str(ROOT / 'src/codol/net/codol_msg.c'),
            str(ROOT / 'src/codol/snapshot/codol_configstrings.c'), str(ROOT / 'src/codol/snapshot/codol_319_csmap.c'),
            str(ROOT / 'src/codol/snapshot/codol_qa_gamestate.c'),
            str(ROOT / 'src/codol/snapshot/codol_qa_playerstate.c'),
            str(ROOT / 'src/codol/snapshot/codol_qa_entities.c'), str(ROOT / 'src/codol/snapshot/codol_delta.c'), str(ROOT / 'src/codol/snapshot/codol_player_arrays.c'),
            '-o', str(cls.exe)], capture_output=True)
        if build.returncode:
            raise AssertionError(build.stderr.decode(errors='replace'))

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def run_bank(self, bank):
        out = subprocess.run([str(self.exe), str(bank), str(self.types), CHECKSUM, MAP],
                             capture_output=True, text=True, check=True)
        return out.stdout.strip()

    def test_whole_bank_round_trips_through_independent_parser(self):
        expected = parse_bank(BANK)
        self.assertGreater(len(expected), 100)
        raw = bytes.fromhex(self.run_bank(BANK))
        header, values, counts, tail = QAReader(raw).gamestate()
        sequence, mapname, zone, checksum = header
        self.assertEqual(sequence, 7)
        self.assertEqual(mapname, MAP.encode())
        self.assertEqual(zone, b'mp')
        self.assertEqual(checksum, int(CHECKSUM))
        self.assertEqual(tail, (0, 0x11223344))
        want = {i: v.encode() for i, v in expected.items()}
        self.assertEqual(values, want)
        self.assertEqual(counts[0], len(want))

    def bad(self, text):
        folder = Path(self.temp.name)
        path = folder / 'bad.txt'
        path.write_text(text, encoding='utf-8')
        self.assertEqual(self.run_bank(path), 'FAIL')

    def test_malformed_banks_fail_closed(self):
        self.bad('5 no-tab-separator\n')
        self.bad('99999\tvalue\n')
        self.bad('5\t\n')
        self.bad('5\tone\n5\ttwo\n')
        self.bad('25\ttyped-slot\n')      # types[25] is 18, not string-capable
        self.bad('4000\t' + 'x' * 1100 + '\n')


if __name__ == '__main__':
    unittest.main()
