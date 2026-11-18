"""QA scoreboard as 'J' playerdata patches (CODOL_QAScoreboardCommands).

The patches are applied to an empty 32 KB playerdata buffer the way CL_BinCmd_PlayerStats
(0x57BF70) does ({u32 offset, u8 len, bytes} after 'J'), then every value is read back through
QA's own mp/playerdata.def offset table (r1-mod's data/qa_playerdata_schema.json): the path
aarScoreboard[row].<field> resolves to offset-table entry 65 + 26 * row + field index
(sub_630940 / sub_62F990 / sub_62FA70), aarTeamScores[n] to 559 + n, aarScoreLimit to 64.
"""
import json
import os
from pathlib import Path
import struct
import subprocess
import tempfile
import unittest
from test_codol_qa_configstrings import CC, ROOT

SCHEMA = Path(os.environ.get('CODOL_QA_PLAYERDATA_SCHEMA', Path(os.environ.get('R1MOD_DATA', Path(__file__).resolve().parents[2] / 'r1-mod' / 'data')) / 'qa_playerdata_schema.json'))

HARNESS = r'''
#include "codol_qa_gamestate.h"
#include <stdio.h>
#include <stdlib.h>
int main(int argc, char **argv) {
    static char texts[16][CODOL_QA_BINCMD_TEXT_MAX];
    codol_qa_score_row_t rows[19];
    size_t n = 0, count = 0, i;
    int a;
    /* argv: team1 team2 limit then 9 integers per row */
    if (argc < 4) return 2;
    for (a = 4; a + 8 < argc && n < 19; a += 9, ++n) {
        rows[n].slot = atoi(argv[a]); rows[n].score = atoi(argv[a + 1]); rows[n].ping = atoi(argv[a + 2]);
        rows[n].deaths = atoi(argv[a + 3]); rows[n].kills = atoi(argv[a + 4]); rows[n].assists = atoi(argv[a + 5]);
        rows[n].headshots = atoi(argv[a + 6]); rows[n].objectives = atoi(argv[a + 7]); rows[n].skill = atoi(argv[a + 8]);
    }
    if (!CODOL_QAScoreboardCommands(rows, n, atoi(argv[1]), atoi(argv[2]), atoi(argv[3]), texts, 16, &count))
        return 3;
    for (i = 0; i < count; ++i) { fputs(texts[i] + 1, stdout); fputc(10, stdout); }
    return 0;
}
'''

FIELDS = ['score', 'ping', 'deaths', 'kills', 'assists', 'headshots', 'objectives', 'skill']


@unittest.skipUnless(SCHEMA.exists(), 'QA playerdata schema dump not available')
class QAScoreboard(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.schema = json.loads(SCHEMA.read_text())
        cls.temp = tempfile.TemporaryDirectory(prefix='qa-score-', dir=os.environ.get('TMPDIR'))
        folder = Path(cls.temp.name)
        cls.exe = folder / ('score.exe' if os.name == 'nt' else 'score')
        source = folder / 'score.c'
        source.write_text(HARNESS)
        built = subprocess.run([CC, '-std=c11', '-Wall', '-Wextra', '-Werror', '-O2',
            '-I' + str(ROOT / 'src'), '-I' + str(ROOT / 'src/codol/net'),
            '-I' + str(ROOT / 'src/codol/snapshot'), str(source),
            str(ROOT / 'src/codol/net/codol_msg.c'),
            str(ROOT / 'src/codol/snapshot/codol_configstrings.c'), str(ROOT / 'src/codol/snapshot/codol_319_csmap.c'),
            str(ROOT / 'src/codol/snapshot/codol_qa_gamestate.c'),
            str(ROOT / 'src/codol/snapshot/codol_qa_playerstate.c'), str(ROOT / 'src/codol/snapshot/codol_qa_entities.c'),
            str(ROOT / 'src/codol/snapshot/codol_delta.c'), str(ROOT / 'src/codol/snapshot/codol_player_arrays.c'),
            '-o', str(cls.exe)], capture_output=True)
        if built.returncode:
            raise AssertionError(built.stderr.decode(errors='replace'))

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def offset(self, index):
        return self.schema['offsets'][index]

    def field_index(self, name):
        props = {p['name']: p['offset'] for p in self.schema['structs'][3]['properties']}
        return props[name]

    def apply(self, team1, team2, limit, rows):
        args = [str(self.exe), str(team1), str(team2), str(limit)]
        for r in rows:
            args += [str(r['slot'])] + [str(r[f]) for f in FIELDS]
        out = subprocess.run(args, capture_output=True, check=True).stdout.decode().split()
        buf = bytearray(0x7FFC)
        for text in out:
            data = bytes.fromhex(text)
            self.assertEqual(data[0:1], b'J')
            self.assertLessEqual(len(data), 440)
            pos = 1
            while pos < len(data):
                off, ln = struct.unpack_from('<IB', data, pos)
                pos += 5
                self.assertLessEqual(off + ln, 0x7FFC)
                buf[off:off + ln] = data[pos:pos + ln]
                pos += ln
        return buf, len(out)

    def read_int(self, buf, index):
        return struct.unpack_from('<i', buf, self.offset(index))[0]

    def test_rows_land_on_schema_fields(self):
        rows = [dict(slot=0, score=150, ping=12, deaths=3, kills=2, assists=1, headshots=1, objectives=0, skill=7),
                dict(slot=1, score=50, ping=0, deaths=4, kills=1, assists=0, headshots=0, objectives=2, skill=0),
                dict(slot=2, score=-5, ping=999, deaths=0, kills=0, assists=9, headshots=0, objectives=0, skill=1)]
        buf, _ = self.apply(11, 22, 7500, rows)
        for r in rows:
            for f in FIELDS:
                index = 65 + 26 * r['slot'] + self.field_index(f)
                self.assertEqual(self.read_int(buf, index), r[f], (r['slot'], f))
        self.assertEqual(self.read_int(buf, 64), 7500)
        self.assertEqual(self.read_int(buf, 559 + 1), 11)
        self.assertEqual(self.read_int(buf, 559 + 2), 22)

    def test_names_and_other_fields_untouched(self):
        rows = [dict(slot=s, score=1, ping=1, deaths=1, kills=1, assists=1, headshots=1, objectives=1, skill=1)
                for s in range(19)]
        buf, count = self.apply(0, 0, 0, rows)
        self.assertGreater(count, 1)   # 19 rows need more than one 440-byte command
        for s in range(19):
            for f in ('name', 'clan', 'team', 'rank'):
                off = self.offset(65 + 26 * s + self.field_index(f))
                self.assertEqual(buf[off], 0, (s, f))

    def test_row_slot_out_of_range_skipped(self):
        buf, _ = self.apply(0, 0, 0, [dict(slot=19, score=5, ping=5, deaths=5, kills=5, assists=5,
                                           headshots=5, objectives=5, skill=5)])
        self.assertEqual(sum(buf[67:67 + 19 * 198]), 0)


if __name__ == '__main__':
    unittest.main()
