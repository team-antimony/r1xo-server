"""QA empty-snapshot writer checked against the independent QA snapshot decoder
(tests/qa_oracle/codol_snapshot.py, itself verified against live QA captures).
No client execution; this proves the wire layout only, not gameplay compatibility.
"""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from test_codol_qa_configstrings import CC, ROOT

TOOLS = Path(os.environ.get('CODOL_QA_TOOLS', Path(__file__).resolve().parents[1] / 'tests' / 'qa_oracle'))

HARNESS = r'''
#include "codol_qa_gamestate.h"
#include "msg.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#ifdef _WIN32
#include <fcntl.h>
#include <io.h>
#endif
static int playerdata(const char *path, int as_message) {
    static unsigned char blob[32768];
    static char texts[32][CODOL_QA_BINCMD_TEXT_MAX];
    static unsigned char out[4096];
    codol_qa_bincmd_t cmds[8];
    size_t count = 0, i, n;
    FILE *f = fopen(path, "rb");
    if(!f) return 3;
    n = fread(blob, 1, sizeof(blob), f); fclose(f);
    if(!CODOL_QAPlayerDataCommands(blob, n, texts, 32, &count)) { fputc(0, stdout); return 0; }
    fputc(1, stdout);
    if(!as_message) {
        for(i = 0; i < count; ++i) { fputs(texts[i] + 1, stdout); fputc(10, stdout); }
        return 0;
    }
    for(i = 0; i < count && i < 8; ++i) {
        cmds[i].seq = (uint32_t)(128 + i);
        cmds[i].len = (uint16_t)CODOL_QADecodeBinaryCommand(texts[i], cmds[i].data, sizeof(cmds[i].data));
    }
    {
        msg_t engine; int ok;
        memset(&engine, 0, sizeof(engine));
        engine.data = out; engine.maxsize = sizeof(out);
        ok = CODOL_WriteQASnapshotMessageEx(&engine, 7, 99, 0, 1, cmds, count < 8 ? count : 8);
        fputc(ok, stdout);
        fwrite(out, 1, (size_t)engine.cursize, stdout);
    }
    return 0;
}
int main(int argc, char **argv) {
    unsigned char data[2048]; msg_t engine; int ok, prefix;
#ifdef _WIN32
    _setmode(_fileno(stdout), _O_BINARY);
#endif
    if(argc == 3 && !strcmp(argv[1], "cmds")) return playerdata(argv[2], 0);
    if(argc == 3 && !strcmp(argv[1], "msg")) return playerdata(argv[2], 1);
#ifdef _WIN32
    _setmode(_fileno(stdout), _O_BINARY);
#endif
    if(argc < 5) return 4;
    memset(&engine, 0, sizeof(engine));
    engine.data = data; engine.maxsize = sizeof(data);
    prefix = atoi(argv[4]);
    if(prefix) engine.cursize = 1;
    ok = CODOL_WriteQASnapshotMessage(&engine,
        (uint32_t)strtoul(argv[1], NULL, 0), (uint32_t)strtoul(argv[2], NULL, 0),
        (uint8_t)atoi(argv[3]), argc == 6 ? atoi(argv[5]) : 0);
    fputc(ok, stdout); fputc(engine.overflowed, stdout);
    fwrite(data, 1, (size_t)engine.cursize, stdout);
    return 0;
}
'''


def dummy_tables():
    """Only table lengths matter for an empty snapshot (playerState width = bitlen(235 + 1))."""
    row = [0, 0, 0]
    slots = ['G'] + ['E%d' % i for i in range(16)]
    tables = {'playerState': [row] * 235, 'clients': [row] * 78, 'newClient24': [row] * 24,
              'objective': [row] * 6, 'hudelem': [row] * 20,
              'entity_slots': [[s] for s in slots]}
    for s in slots:
        tables['entity_' + s] = [row] * 61
    return tables


@unittest.skipUnless((TOOLS / 'codol_snapshot.py').exists(), 'QA decoder oracle not available')
class QAEmptySnapshot(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        sys.path.insert(0, str(TOOLS))
        import codol_snapshot
        import decode_session
        cls.cs, cls.ds = codol_snapshot, decode_session
        cls.temp = tempfile.TemporaryDirectory(prefix='qa-snap-', dir=os.environ.get('TMPDIR'))
        folder = Path(cls.temp.name)
        cls.exe = folder / ('snap.exe' if os.name == 'nt' else 'snap')
        source = folder / 'snap.c'
        source.write_text(HARNESS)
        built = subprocess.run([CC, '-std=c11', '-Wall', '-Wextra', '-Werror', '-O2',
            '-I' + str(ROOT / 'src'), '-I' + str(ROOT / 'src/codol/net'),
            '-I' + str(ROOT / 'src/codol/snapshot'), str(source),
            str(ROOT / 'src/codol/net/codol_msg.c'),
            str(ROOT / 'src/codol/snapshot/codol_configstrings.c'), str(ROOT / 'src/codol/snapshot/codol_319_csmap.c'),
            str(ROOT / 'src/codol/snapshot/codol_qa_gamestate.c'),
            str(ROOT / 'src/codol/snapshot/codol_qa_playerstate.c'), str(ROOT / 'src/codol/snapshot/codol_qa_entities.c'), str(ROOT / 'src/codol/snapshot/codol_delta.c'), str(ROOT / 'src/codol/snapshot/codol_player_arrays.c'), '-o', str(cls.exe)],
            capture_output=True)
        if built.returncode:
            raise AssertionError(built.stderr.decode(errors='replace'))

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def write(self, ack=0x89abcdef, time=123456, flags=0, prefix=0, client0=0):
        out = subprocess.run([str(self.exe), hex(ack), str(time), str(flags), str(prefix), str(client0)],
                             capture_output=True, check=True).stdout
        return out[0], out[1], out[2:]

    def decode(self, data):
        snaps = self.cs.Snapshots(self.cs.load_profile_from_tables(dummy_tables())
                                  if hasattr(self.cs, 'load_profile_from_tables')
                                  else self.cs.Profile(dummy_tables(), ps_tail='qa'))
        m = self.ds.Msg(data, 4)
        self.assertEqual(m.byte(), 0)                     # svc_snapshot
        info = snaps.snapshot(m, 1)
        self.assertEqual(m.byte(), 6)                     # svc_EOF
        self.assertEqual(m.rc, len(data))                 # nothing left over
        self.assertFalse(m.overflow)
        return info

    def test_decodes_as_empty_full_snapshot(self):
        ok, overflowed, data = self.write(time=123456, flags=0x08)
        self.assertEqual((ok, overflowed), (1, 0))
        self.assertEqual(data[:4], bytes.fromhex('efcdab89'))   # reliableAcknowledge
        info = self.decode(data)
        self.assertEqual(info['time'], 123456)
        self.assertEqual(info['delta'], 0)
        self.assertEqual(info['flags'], 0x08)
        self.assertEqual((info['entities'], info['clients'], info['anim']), (0, 0, 0))

    def test_client0_present_as_zero_struct(self):
        ok, overflowed, data = self.write(client0=1)
        self.assertEqual((ok, overflowed), (1, 0))
        info = self.decode(data)
        self.assertEqual((info['entities'], info['clients']), (0, 1))

    # --- playerdata ('J') commands: oracle mirrors QA CL_BinCmd_PlayerStats 0x57BF70 ---
    LIMIT = 0x7FFC

    @staticmethod
    def apply_commands(payloads):
        buf = bytearray(32768)
        for payload in payloads:
            assert payload[0:1] == b'J' and len(payload) <= 1020
            i = 1
            while i < len(payload):
                offset = int.from_bytes(payload[i:i + 4], 'little'); length = payload[i + 4]; i += 5
                assert offset < QAEmptySnapshot.LIMIT and offset + length <= QAEmptySnapshot.LIMIT, 'client rejects'
                assert i + length <= len(payload), 'truncated patch'
                buf[offset:offset + length] = payload[i:i + length]; i += length
        return buf

    def run_blob(self, blob, mode):
        path = Path(self.temp.name) / 'blob.bin'
        path.write_bytes(blob)
        return subprocess.run([str(self.exe), mode, str(path)], capture_output=True, check=True).stdout

    def commands_for(self, blob):
        out = self.run_blob(blob, 'cmds')
        self.assertEqual(out[0], 1)
        texts = out[1:].decode().split()
        for t in texts:
            self.assertLess(len(t) + 2, 1024)       # 0x01 + hex + NUL fits a 1024-byte ring slot
        return [bytes.fromhex(t) for t in texts]

    def test_playerdata_roundtrip_synthetic(self):
        blob = bytearray(32768)
        blob[0:4] = bytes.fromhex('f847ea5e')
        blob[100:103] = bytes([1, 2, 3])
        blob[104] = 9                        # short zero gap is merged
        blob[3000:3600] = bytes(range(1, 256)) * 3 + bytes(range(1, 46))[:0]   # spans several patches
        blob[0x7FF0:0x7FFC] = bytes([0xaa]) * 12  # last patchable bytes
        blob[0x7FFC:0x8000] = bytes([0xbb]) * 4   # beyond the client's limit: must NOT be sent
        applied = self.apply_commands(self.commands_for(bytes(blob)))
        self.assertEqual(applied[:self.LIMIT], blob[:self.LIMIT])
        self.assertEqual(applied[self.LIMIT:], bytes(32768 - self.LIMIT))

    def test_playerdata_roundtrip_real_upload(self):
        import zlib
        upload = Path(os.environ.get('CODOL_C1_INSTALL', '')) / 'CODOL_Server' / 'dedicated' / 'bin' / 'qa_stats_upload.bin'
        if not upload.exists():
            self.skipTest('no captured QA upload')
        blob = zlib.decompress(upload.read_bytes())
        self.assertEqual(len(blob), 32768)
        cmds = self.commands_for(blob)
        applied = self.apply_commands(cmds)
        self.assertEqual(applied[:self.LIMIT], blob[:self.LIMIT])
        self.assertLessEqual(len(cmds), 16)

    def test_message_carries_binary_commands_before_snapshot(self):
        blob = bytearray(32768); blob[10:20] = b'0123456789'; blob[5000:5300] = bytes([7]) * 300
        out = self.run_blob(bytes(blob), 'msg')
        self.assertEqual(out[0], 1); self.assertEqual(out[1], 1)
        data = out[2:]
        snaps = self.cs.Snapshots(self.cs.Profile(dummy_tables(), ps_tail='qa'))
        m = self.ds.Msg(data, 4)
        payloads = []
        while True:
            op = m.byte()
            if op != 2:
                break
            seq = m.long(); n = int.from_bytes(m.raw(2), 'little')
            payloads.append(bytes(m.raw(n)))
            self.assertEqual(seq, 128 + len(payloads) - 1)
        self.assertEqual(op, 0)
        info = snaps.snapshot(m, 1)
        self.assertEqual(m.byte(), 6); self.assertEqual(m.rc, len(data))
        applied = self.apply_commands(payloads)
        self.assertEqual(applied[:self.LIMIT], blob[:self.LIMIT])
        self.assertEqual(info['clients'], 1)

    def test_rejects_non_fresh_message(self):
        ok, overflowed, _ = self.write(prefix=1)
        self.assertEqual((ok, overflowed), (0, 1))


if __name__ == '__main__':
    unittest.main()
