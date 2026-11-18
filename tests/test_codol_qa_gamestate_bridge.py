"""Opt-in QA gamestate probe: real PE32 bridge + independent QA wire oracle.
No client execution or gameplay-compatibility assertion. Systeminfo is omitted:
its QA contents have not been justified. Only dynamic slots 0,2,3,16 are sent.
"""
import os
from pathlib import Path
import struct
import subprocess
import tempfile
import unittest
from test_codol_qa_configstrings import CC, QAReader, ROOT

HARNESS = r'''
#include "codol_qa_gamestate.h"
#include "msg.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#include <fcntl.h>
#include <io.h>
#endif
int main(int argc, char **argv) {
    unsigned char data[16384]; codol_msg_t msg; int ok;
    codol_qa_gamestate_t state = {"mp_test", "mp", "\\mapname\\mp_test", "123", "1 2 3", 127, 3, 0x12345678};
#ifdef _WIN32
    _setmode(_fileno(stdout), _O_BINARY);
#endif
    if(argc != 5) return 4;
    if(!strcmp(argv[4], "noinfo")) state.serverinfo = NULL;
    if(!strcmp(argv[4], "noid")) state.server_id = NULL;
    if(!strcmp(argv[4], "keepalive")) {
        msg_t engine;
        memset(&engine, 0, sizeof(engine));
        engine.data = data; engine.maxsize = sizeof(data);
        ok = CODOL_WriteQAKeepaliveMessage(&engine, 0x89abcdefu);
        fputc(ok, stdout); fputc(engine.overflowed, stdout);
        fwrite(data, 1, (size_t)engine.cursize, stdout);
        return 0;
    }
    CODOL_MsgWriteInit(&msg, data, sizeof(data));
    if(atoi(argv[3])) { CODOL_WriteBits(&msg, 5, 3); CODOL_WriteByte(&msg, 0xa5); }
    if(!strcmp(argv[4], "engine")) {
        msg_t engine;
        memset(&engine, 0, sizeof(engine));
        engine.data = data; engine.maxsize = sizeof(data);
        engine.cursize = (int)msg.size; engine.bit = (int)msg.bit;
        ok = CODOL_WriteQAGamestateProbeMessage(&engine, argv[1], argv[2], &state);
        msg.size = (size_t)engine.cursize; msg.failed = engine.overflowed;
    } else ok = CODOL_WriteQAGamestateProbe(&msg, argv[1], argv[2], &state);
    fputc(ok, stdout); fputc(msg.failed, stdout);
    if(fwrite(data, 1, msg.size, stdout) != msg.size) return 3;
    return 0;
}
'''

class QABridge(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory(prefix='qa-bridge-', dir=os.environ.get('TMPDIR'))
        cls.folder = Path(cls.temp.name)
        cls.exe = cls.folder / ('bridge.exe' if os.name == 'nt' else 'bridge')
        source = cls.folder / 'bridge.c'
        source.write_text(HARNESS)
        cls.compile_command = [CC, '-std=c11', '-Wall', '-Wextra', '-Werror', '-O2',
            '-I'+str(ROOT/'src'), '-I'+str(ROOT/'src/codol/net'), '-I'+str(ROOT/'src/codol/snapshot'),
            str(source), str(ROOT/'src/codol/net/codol_msg.c'),
            str(ROOT/'src/codol/snapshot/codol_configstrings.c'), str(ROOT/'src/codol/snapshot/codol_319_csmap.c'),
            str(ROOT/'src/codol/snapshot/codol_qa_gamestate.c'),
            str(ROOT/'src/codol/snapshot/codol_qa_playerstate.c'), str(ROOT/'src/codol/snapshot/codol_qa_entities.c'), str(ROOT/'src/codol/snapshot/codol_delta.c'), str(ROOT/'src/codol/snapshot/codol_player_arrays.c'), '-o', str(cls.exe)]

        built = subprocess.run(cls.compile_command, capture_output=True)
        if built.returncode:
            raise AssertionError(built.stderr.decode(errors='replace'))

    def native(self, types=None, checksum='962763178', missing=False, prefix=False, mode='qa'):
        path = self.folder / ('missing.bin' if missing else 'types.bin')
        if not missing:
            path.write_bytes(bytes([255])*7058 if types is None else types)
        result = subprocess.run([str(self.exe), str(path), checksum, str(int(prefix)), mode],
                                capture_output=True, check=True)
        return result.stdout[:2], result.stdout[2:]

    def test_keepalive_is_only_ack_and_qa_eof_not_a_snapshot(self):
        self.assertEqual(self.native(mode='keepalive'),
                         (b'\x01\x00', bytes.fromhex('efcdab8906')))

    def test_type_file_must_be_exactly_7058_bytes(self):
        for size in (0, 1, 7057, 7059, 14116):
            with self.subTest(size=size):
                self.assertEqual(self.native(bytes([255])*size), (b'\x00\x01', b''))
        self.assertEqual(self.native(missing=True), (b'\x00\x01', b''))

    def test_checksum_is_explicit_unsigned_decimal_u32(self):
        for checksum in ('', '-1', '+1', ' 1', '1 ', '0x10', '1x', '4294967296', '999999999999999999999999'):
            with self.subTest(checksum=checksum):
                self.assertEqual(self.native(checksum=checksum), (b'\x00\x01', b''))
        for checksum in ('0', '1', '962763178', '4294967295'):
            status, wire = self.native(checksum=checksum)
            self.assertEqual(status, b'\x01\x00')
            self.assertEqual(QAReader(wire).gamestate()[0][3], int(checksum))

    def test_missing_required_dynamic_values_fail_closed(self):
        for mode in ('noinfo', 'noid'):
            with self.subTest(mode=mode):
                self.assertEqual(self.native(mode=mode), (b'\x00\x01', b''))

    def test_type_gate_applies_to_each_published_dynamic_slot(self):
        for slot in (0, 2, 3, 16):
            for kind in range(21):
                types = bytearray([255])*7058
                types[slot] = kind
                with self.subTest(slot=slot, kind=kind):
                    status, data = self.native(types)
                    if kind == 19:
                        self.assertEqual(status, b'\x01\x00')
                        self.assertEqual(len(QAReader(data).gamestate()[1]), 4)
                    else:
                        self.assertEqual((status, data), (b'\x00\x01', b''))
        # The other 7054 slots are not transmitted, even when typed constants.
        types = bytearray(7058)
        for slot in (0, 2, 3, 16):
            types[slot] = 255
        self.assertEqual(self.native(types)[0], b'\x01\x00')

    def test_engine_bridge_preserves_interleaved_prefix(self):
        self.assertEqual(self.native(prefix=True, mode='engine'), self.native(prefix=True))
        status, data = self.native(prefix=True, mode='engine')
        self.assertEqual(status, b'\x01\x00')
        reader = QAReader(data)
        self.assertEqual(reader.bits(3), 5)
        self.assertEqual(reader.integer(1), 0xa5)
        self.assertEqual(reader.gamestate()[2], [4, 0, 0])

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def test_exact_file_and_whitelisted_slots_round_trip(self):
        self.assertTrue((ROOT/'src/codol/snapshot/codol_qa_gamestate.h').exists(),
                        'missing opt-in QA gamestate bridge')
        built = subprocess.run(self.compile_command, capture_output=True)
        self.assertEqual(built.returncode, 0, built.stderr.decode(errors='replace'))
        image = self.exe.read_bytes()
        if os.name == 'nt':
            offset = struct.unpack_from('<I', image, 0x3c)[0]
            self.assertEqual(image[offset:offset+4], b'PE\0\0')
            self.assertEqual(struct.unpack_from('<H', image, offset+4)[0], 0x14c)
        path = self.folder/'types.bin'
        path.write_bytes(bytes([255])*7058)
        result = subprocess.run([str(self.exe), str(path), '962763178', '1', 'qa'], capture_output=True, check=True)
        self.assertEqual(result.stdout[:2], b'\x01\x00')
        reader = QAReader(result.stdout[2:])
        self.assertEqual(reader.bits(3), 5)
        self.assertEqual(reader.integer(1), 0xa5)
        header, values, counts, tail = reader.gamestate()
        self.assertEqual(header, (127, b'mp_test', b'mp', 962763178))
        self.assertEqual(values, {0:b'\\mapname\\mp_test', 2:b'cod', 3:b'123', 16:b'1 2 3'})
        self.assertEqual(counts, [4,0,0])
        self.assertEqual(tail, (3,0x12345678))

if __name__ == '__main__':
    unittest.main()
