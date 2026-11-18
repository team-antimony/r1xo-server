"""QA appearance packing and complete snapshot wire regression tests.

Compiles the production C writer; decodes with the independent QA decoder and
client netfield table. No game launch, network, or live-client acceptance claim.
Run: python tests/test_codol_qa_appearance.py -v
"""
import importlib.util
import json
import os
from pathlib import Path
import random
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(os.environ.get('CODOL_TEST_ROOT', Path(__file__).resolve().parents[1]))
TOOLS = Path(os.environ.get('CODOL_QA_TOOLS', Path(__file__).resolve().parents[1] / 'tests' / 'qa_oracle'))
CLIENT_TABLE = Path(os.environ.get('R1MOD_DATA', Path(__file__).resolve().parents[2] / 'r1-mod' / 'data')) / 'server' / 'qa_client_fields.json'
CC = os.environ.get('CODOL_TEST_CC', 'C:/msys64/mingw32/bin/gcc.exe')
SLOT_BITS = (7, 4, 8, 8, 6, 7, 8, 5, 0, 8, 0)
# QA sub_40CBD0's field reconstruction order, not network field order.
LOOK_OFFSETS = (24, 28, 32, 20, 36, 40, 44, 68, 72, 76, 84, 64, 80,
                48, 52, 56, 60, 88, 92, 96, 100)
HARNESS = r'''
#include "codol_qa_gamestate.h"
#include "msg.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
int main(int argc, char **argv) {
    unsigned char data[16384];
    codol_qa_client_t clients[32] = {{0}};
    uint16_t keys[11];
    msg_t msg;
    unsigned i, k, count;
    if (argc == 3 && !strcmp(argv[1], "parse")) {
        codol_qa_client_t before;
        count = 1;
        clients[0].slot = 0; clients[0].team = 2;
        before = clients[0];
        if (!CODOL_QAParseAppearance(argv[2], &clients[0])) {
            puts(memcmp(&before, &clients[0], sizeof(before)) ? "MUTATED" : "REJECT");
            return 0;
        }
    } else {
    if (argc != 17) return 4;
    count = (unsigned)strtoul(argv[1], NULL, 10);
    if (!count || count > 32) return 4;
    for (i = 0; i < 11; ++i) keys[i] = (uint16_t)strtoul(argv[6+i], NULL, 10);
    for (k = 0; k < count; ++k) {
        clients[k].slot = (uint8_t)k;
        clients[k].team = (uint8_t)strtoul(argv[2], NULL, 10);
        clients[k].appearance = 1;
        clients[k].char_type = (uint8_t)strtoul(argv[3], NULL, 10);
        clients[k].gender = (uint8_t)strtoul(argv[4], NULL, 10);
        clients[k].skin = (uint8_t)strtoul(argv[5], NULL, 10);
        if (!CODOL_QAPackAppearance(keys, clients[k].look)) { puts("REJECT"); return 0; }
    }
    }
    memset(&msg, 0, sizeof(msg));
    msg.data = data; msg.maxsize = sizeof(data);
    if (!CODOL_WriteQASnapshotMessageClients(&msg, 7, 123456, 8, NULL,
                                            clients, count, NULL, 0)) {
        puts("REJECT"); return 0;
    }
    for (i = 0; i < (unsigned)msg.cursize; ++i) printf("%02x", data[i]);
    puts("");
    return 0;
}
'''

CACHE_HARNESS = r'''
#include "codol_qa_gamestate.h"
#include <assert.h>
#include <stdlib.h>
#include <string.h>
typedef struct { const char *string; } cvar_t;
static cvar_t config;
static unsigned parses, logs;
static const cvar_t *Cvar_FindVar(const char *name) { (void)name; return &config; }
#define CON_CHANNEL_SERVER 0
static void Com_Printf(int channel, const char *format, ...) {
    (void)channel; (void)format; ++logs;
}
static int tracked_parse(const char *spec, codol_qa_client_t *client) {
    ++parses;
    return CODOL_QAParseAppearance(spec, client);
}
#define CODOL_QAParseAppearance tracked_parse
/* PRODUCTION_CACHE */
int main(void) {
    const codol_qa_client_t *value;
    unsigned i;
    config.string = "1 0 0 1";
    value = SV_QAAppearance();
    assert(value && value->appearance && value->char_type == 1 && parses == 1);
    for (i = 0; i < 64; ++i) assert(SV_QAAppearance() == value);
    assert(parses == 1 && logs == 1);
    config.string = "1 2 0";
    value = SV_QAAppearance();
    assert(value && !value->appearance && parses == 2);
    assert(SV_QAAppearance() == value && parses == 2);
    config.string = "2 1 3";
    value = SV_QAAppearance();
    assert(value && value->appearance && value->char_type == 2 && value->gender == 1);
    assert(value->skin == 3 && parses == 3);
    config.string = "";
    value = SV_QAAppearance();
    assert(value && value->appearance && value->char_type == 1 && value->gender == 0);
    assert(value->skin == 0 && parses == 4 && logs == 4);
    return 0;
}
'''

class Appearance(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        sys.path.insert(0, str(TOOLS))
        sys.path.insert(0, str(ROOT / 'tests'))
        import codol_snapshot
        from decode_session import Msg
        from test_codol_qa_playerstate import profile
        cls.decoder, cls.Msg, cls.profile = codol_snapshot, Msg, staticmethod(profile)
        cls.fields = [tuple(row) for row in json.loads(CLIENT_TABLE.read_text())]
        cls.widths = {row[0]: row[1] for row in cls.fields}
        cls.temp = tempfile.TemporaryDirectory(prefix='qa-appearance-', dir=os.environ.get('TMPDIR'))
        folder = Path(cls.temp.name)
        source = folder / 'appearance.c'
        source.write_text(HARNESS)
        cls.exe = folder / 'appearance.exe'
        src = ROOT / 'src'
        # Optional scratch source makes the historical encoding regression reproducible.
        gamestate = Path(os.environ.get('CODOL_QA_GAMESTATE_SOURCE', str(src / 'codol/snapshot/codol_qa_gamestate.c')))
        command = [CC, '-std=c11', '-Wall', '-Wextra', '-Werror', '-O2',
                   '-I' + os.environ.get('CODOL_QA_TEST_INCLUDE', str(src / 'codol/snapshot')),
                   '-I' + str(src), *['-I' + str(d) for d in sorted((src / 'codol').iterdir()) if d.is_dir()],
                   str(source), str(gamestate),
                   str(src / 'codol/snapshot/codol_qa_playerstate.c'),
                   str(src / 'codol/snapshot/codol_qa_entities.c'), str(src / 'codol/snapshot/codol_delta.c'), str(src / 'codol/snapshot/codol_player_arrays.c'),
                   str(src / 'codol/snapshot/codol_configstrings.c'), str(src / 'codol/snapshot/codol_319_csmap.c'),
                   str(src / 'codol/net/codol_msg.c'), '-o', str(cls.exe)]
        result = subprocess.run(command, capture_output=True, text=True)
        if result.returncode:
            cls.temp.cleanup()
            raise AssertionError(result.stderr)
        # Compile the actual server cache function with cvar/logging adapters.
        server = Path(os.environ.get('CODOL_QA_SNAPSHOT_SOURCE', str(src / 'sv_snapshot.c'))).read_text()
        start = server.index('static const codol_qa_client_t *SV_QAAppearance(void)')
        # SV_QAAppearance alone: the per-player operator looks after it need the server state
        end = server.index('const char *CODOL_QAClientOperator(unsigned client);', start)
        cache_source = folder / 'appearance_cache.c'
        cache_source.write_text(CACHE_HARNESS.replace('/* PRODUCTION_CACHE */', server[start:end]))
        cls.cache_exe = folder / 'appearance_cache.exe'
        cache_command = [str(cache_source) if arg == str(source) else
                         str(cls.cache_exe) if arg == str(cls.exe) else arg for arg in command]
        result = subprocess.run(cache_command, capture_output=True, text=True)
        if result.returncode:
            cls.temp.cleanup()
            raise AssertionError(result.stderr)

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def emit(self, keys, count=1, team=2, char_type=1, gender=0, skin=0):
        return subprocess.run([str(self.exe), *map(str, (count, team, char_type, gender, skin, *keys))],
                              capture_output=True, text=True, check=True).stdout.strip()

    def check_roundtrip(self, keys, **kwargs):
        text = self.emit(keys, **kwargs)
        self.assertNotEqual(text, 'REJECT')
        raw = bytes.fromhex(text)
        self.assertEqual(int.from_bytes(raw[:4], 'little'), 7)
        msg = self.Msg(raw[4:])
        self.assertEqual(msg.byte(), 0)
        decoder = self.decoder.Snapshots(self.profile())
        info = decoder.snapshot(msg, 1)
        self.assertEqual(info['clients'], kwargs.get('count', 1))
        self.assertEqual(msg.byte(), 6, 'appearance must not consume glass gate / svc_EOF')
        self.assertFalse(msg.overflow)
        self.assertEqual(msg.rc, len(raw) - 4, 'complete message must be consumed exactly')
        for client in decoder.frames[1]['clients'].values():
            for offset, value in ((4, kwargs.get('team', 2)), (292, kwargs.get('char_type', 1)),
                                  (300, kwargs.get('gender', 0)), (304, kwargs.get('skin', 0))):
                self.assertEqual(client.get(offset, 0), value)
            bits = []
            for offset in LOOK_OFFSETS:
                value = client.get(offset, 0)
                bits.extend((value >> i) & 1 for i in range(self.widths[offset]))
            cursor, unpacked = 0, []
            for width in SLOT_BITS:
                present = bits[cursor]
                cursor += 1
                key = 0
                if present:
                    key = 1 + sum(bits[cursor + i] << i for i in range(width))
                    cursor += width
                unpacked.append(key)
            self.assertEqual(unpacked, list(keys), 'QA customization keys after full wire decode')

    def test_default_jacket_and_hands_survive_complete_packet(self):
        self.check_roundtrip([0, 0, 71, 54, 0, 0, 0, 0, 0, 0, 0])

    def test_empty_and_boundary_keys(self):
        for keys in ([0] * 11, [1] * 11, [1 << n for n in SLOT_BITS]):
            with self.subTest(keys=keys):
                self.check_roundtrip(keys, team=0, char_type=15, gender=1, skin=3)

    def test_multiple_clients_share_packet_without_channel_drift(self):
        self.check_roundtrip([1 << n for n in SLOT_BITS], count=32, team=7, gender=1, skin=2)

    def test_seeded_sparse_key_vectors(self):
        rng = random.Random(3333)
        for case in range(100):
            keys = [rng.randint(0, 1 << n) if rng.randrange(2) else 0 for n in SLOT_BITS]
            with self.subTest(case=case):
                self.check_roundtrip(keys, gender=case % 2, skin=case % 4)

    def test_out_of_range_key_rejected(self):
        for slot, width in enumerate(SLOT_BITS):
            keys = [0] * 11
            keys[slot] = (1 << width) + 1
            with self.subTest(slot=slot):
                self.assertEqual(self.emit(keys), 'REJECT')

    def parse(self, spec):
        return subprocess.run([str(self.exe), 'parse', spec], capture_output=True,
                              text=True, check=True).stdout.strip()

    def test_config_parser_preserves_default_and_optional_empty_keys(self):
        keys = [0, 0, 71, 54, 0, 0, 0, 0, 0, 0, 0]
        self.assertEqual(self.parse('1 0 0 ' + ' '.join(map(str, keys))), self.emit(keys))
        self.assertEqual(self.parse('1 0 0'), self.emit([0] * 11))
        self.assertEqual(self.parse(' \t15 1 3\n' + ' '.join(str(1 << n) for n in SLOT_BITS)),
                         self.emit([1 << n for n in SLOT_BITS], char_type=15, gender=1, skin=3))

    def test_config_cache_refreshes_and_recovers_without_reparsing_unchanged_values(self):
        subprocess.run([str(self.cache_exe)], capture_output=True, text=True, check=True)

    def test_config_parser_rejects_malformed_and_narrowing_inputs_atomically(self):
        bad = ['', '1', '1 0', '0 0 0', '16 0 0', '1 2 0', '1 0 4',
               '-1 0 0', '+1 0 0', '1 0 0 -1', '1 0 0 1x', '1 0 0 0x10',
               '1 0 0 65537', '1 0 0 4294967297', '1 0 0 ' + '9' * 100,
               '1 0 0 ' + '0 ' * 11 + '0', '1 0 0 ' + '0 ' * 11 + 'junk']
        for slot, width in enumerate(SLOT_BITS):
            keys = [0] * 11
            keys[slot] = (1 << width) + 1
            bad.append('1 0 0 ' + ' '.join(map(str, keys)))
        for spec in bad:
            with self.subTest(spec=spec):
                self.assertEqual(self.parse(spec), 'REJECT')

if __name__ == '__main__':
    os.environ['PATH'] = str(Path(CC).parent) + os.pathsep + os.environ['PATH']
    unittest.main()
