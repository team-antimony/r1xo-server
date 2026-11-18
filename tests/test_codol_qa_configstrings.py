"""Independent QA decoder oracle + native Win32 executable (no ctypes ABI).

Exact-build static evidence: IDA instance 7c64ba2e82f4, QA 3.3.3.3:
  46E020 gamestate: command sequence, two strings, explicit CRC, block4,
    inner EOF6, client number, feed; 46E6A0 outer svc3 / EOF6.
  46DB20: clears all 7058 offsets, i16 full count, 10-bit numeric count,
    10-bit packed count; previous index resets to -1 for each section.
  40C370 / 5A13A0: bit pool reserves bytes at read cursor; raw reads never
    align it. ReadBits(32) is raw (not used for packed fields here).
  5A16B0 bigstrings: '%' -> '.', 0x92 -> apostrophe; max8191 returned.
  46DA00 packed fields: 10,8,optional9,4,then n*14 bits.
  46DAA0 pool limit131072 INCLUDING empty strings and reserved byte.

This is a structural decoder, not execution of the client. Per-index runtime
csTypes rejects full strings of types0..20 except19; caller must supply a QA
namespace valid for full-string encoding, NOT legacy C1 constants. Type-table
validation and real-client acceptance remain separate integration checks.
"""
import os
from pathlib import Path
import struct
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
CC = os.environ.get('CC', 'C:/msys64/mingw32/bin/gcc.exe' if os.name == 'nt' else 'gcc')
if os.name == 'nt':
    os.environ['PATH'] = str(Path(CC).parent) + os.pathsep + os.environ.get('PATH', '')


class QAReader:
    def __init__(self, data):
        self.data, self.cursor, self.pool, self.left = data, 0, 0, 0

    def raw(self, n):
        if self.cursor + n > len(self.data):
            raise ValueError('truncated raw field')
        value = self.data[self.cursor:self.cursor+n]
        self.cursor += n
        return value

    def integer(self, n):
        return int.from_bytes(self.raw(n), 'little')

    def bits(self, n):
        if n == 32:
            return self.integer(4)
        value = 0
        for shift in range(n):
            if not self.left:
                self.pool, self.left = self.integer(1), 8
            value |= (self.pool & 1) << shift
            self.pool >>= 1
            self.left -= 1
        return value

    def string(self, big=False):
        value = bytearray()
        while True:
            c = self.integer(1)
            if not c:
                break
            value.append(46 if c == 37 else 39 if c == 0x92 else c)
        return bytes(value[:8191] if big else value)

    def sections(self, types=None):
        values, counts, used = {}, [], 1
        for section in range(3):
            count = struct.unpack('<h', self.raw(2))[0] if section == 0 else self.bits(10)
            if count < 0:
                raise ValueError('negative full count')
            counts.append(count)
            previous = -1
            for _ in range(count):
                index = previous + 1 if self.bits(1) else self.bits(13)
                if index >= 7058:
                    raise ValueError('QA configstring index')
                previous = index
                if section == 0:
                    value = self.string(big=True)
                    if types is not None and types[index] < 21 and types[index] != 19:
                        raise ValueError('unsupported fullstring type')
                elif section == 1:
                    value = ('* %d' % self.bits(10)).encode()
                else:
                    a, b = self.bits(10), self.bits(8)
                    c = self.bits(9) if self.bits(1) else 0
                    n = self.bits(4)
                    value = ('** %d %d %d' % (a, b, c) + ''.join(' %d' % self.bits(14) for _ in range(n))).encode()
                used += len(value) + 1
                if used > 131072:
                    raise ValueError('QA configstring pool')
                values[index] = value
        return values, counts

    def gamestate(self):
        if self.integer(1) != 3:
            raise ValueError('QA svc gamestate')
        header = self.integer(4), self.string(), self.string(), self.integer(4)
        if self.integer(1) != 4:
            raise ValueError('QA configstrings opcode')
        values, counts = self.sections()
        if self.integer(1) != 6:
            raise ValueError('inner EOF')
        tail = self.integer(4), self.integer(4)
        if self.integer(1) != 6 or self.cursor != len(self.data):
            raise ValueError('outer EOF / trailing bytes')
        return header, values, counts, tail


HARNESS = r'''
#include "codol_configstrings.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#include <fcntl.h>
#include <io.h>
#endif
int main(int argc, char **argv) {
    unsigned char data[262144], types[7059];
    const char *values[7059] = {0}; codol_msg_t msg;
    size_t count, capacity, i; unsigned crc, prefix, client; int ok;
#ifdef _WIN32
    _setmode(_fileno(stdin), _O_BINARY);
    _setmode(_fileno(stdout), _O_BINARY);
#endif
    if (argc != 7) return 4;
    count = strtoul(argv[1], NULL, 0); capacity = strtoul(argv[2], NULL, 0);
    crc = strtoul(argv[3], NULL, 0); prefix = strtoul(argv[4], NULL, 0);
    client = strtoul(argv[5], NULL, 0);
    if (count > 7059 || capacity > sizeof(data)) return 4;
    for (i=0; i<count; ++i) {
        unsigned char raw[4]; uint32_t n;
        if (fread(&types[i], 1, 1, stdin)!=1 || fread(raw, 1, 4, stdin)!=4) return 4;
        n = raw[0] | (uint32_t)raw[1]<<8 | (uint32_t)raw[2]<<16 | (uint32_t)raw[3]<<24;
        if (n == UINT32_MAX) continue;
        if (n > 131073) return 4;
        values[i] = malloc((size_t)n+1);
        if (!values[i] || fread((void *)values[i], 1, n, stdin)!=n) return 4;
        ((char *)values[i])[n] = 0;
    }
    memset(data, 0xcc, sizeof(data));
    CODOL_MsgWriteInit(&msg, data, capacity);
    if (prefix) { CODOL_WriteBits(&msg, 5, 3); CODOL_WriteByte(&msg, 0xa5); }
    if (!strcmp(argv[6], "legacy")) {
        codol_configstrings_t bank = {0};
        for(i=0; i<count; ++i) if(values[i]) CODOL_SetConfigstring(&bank, i, values[i]);
        ok = CODOL_WriteGamestate(&msg, &bank, "mp_test", "mp", crc, 127, client, 0x12345678u);
        CODOL_ClearConfigstrings(&bank);
    } else {
        ok = CODOL_WriteQAGamestate(&msg, count ? values : NULL,
            !strcmp(argv[6], "notypes") ? NULL : types, count,
            !strcmp(argv[6], "nullmap") ? NULL : !strcmp(argv[6], "emptymap") ? "" : "mp_test",
            !strcmp(argv[6], "nullzone") ? NULL : "mp", crc, 127, client, 0x12345678u);
    }
    fputc(ok, stdout); fputc(msg.failed, stdout);
    for(i=0; i<4; ++i) fputc((unsigned)(msg.size >> (8*i)) & 255, stdout);
    if (fwrite(data, 1, msg.size, stdout) != msg.size) return 3;
    for(i=0; i<count; ++i) free((void *)values[i]);
    return 0;
}
'''


class QANative(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory(prefix='codol-qa-', dir=os.environ.get('TMPDIR'))
        folder = Path(cls.temp.name)
        source, cls.executable = folder/'qa.c', folder/('qa.exe' if os.name == 'nt' else 'qa')
        source.write_text(HARNESS)
        result = subprocess.run([CC, '-std=c11', '-Wall', '-Wextra', '-Werror', '-O2',
            '-I'+str(ROOT/'src/codol/net'), '-I'+str(ROOT/'src/codol/snapshot'),
            str(source), str(ROOT/'src/codol/net/codol_msg.c'),
            str(ROOT/'src/codol/snapshot/codol_configstrings.c'), str(ROOT/'src/codol/snapshot/codol_319_csmap.c'), '-o', str(cls.executable)], capture_output=True)
        if result.returncode:
            raise AssertionError(result.stderr.decode(errors='replace'))

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def native(self, entries=None, count=7058, types=None, capacity=262144,
               crc=962763178, prefix=False, client=3, mode='qa'):
        entries, types = entries or {}, types or {}
        payload = bytearray()
        for index in range(count):
            value = entries.get(index)
            payload += bytes([types.get(index, 255)])
            payload += struct.pack('<I', 0xffffffff if value is None else len(value))
            if value is not None:
                payload += value
        result = subprocess.run([str(self.executable), str(count), str(capacity),
            str(crc), str(int(prefix)), str(client), mode], input=payload, capture_output=True, check=True)
        ok, failed = result.stdout[:2]
        size, = struct.unpack('<I', result.stdout[2:6])
        data = result.stdout[6:]
        self.assertEqual(len(data), size)
        return ok, failed, data

    def test_empty_gamestate_has_three_sections(self):
        ok, failed, data = self.native(count=0)
        self.assertEqual((ok, failed), (1, 0))
        header, values, counts, tail = QAReader(data).gamestate()
        self.assertEqual(header, (127, b'mp_test', b'mp', 962763178))
        self.assertEqual((values, counts, tail), ({}, [0, 0, 0], (3, 0x12345678)))

    def test_effective_full_values_support_qa_boundary_not_legacy_layout(self):
        entries = {0: b'\\\\g_gametype\\\\tdm', 2: b'base already merged by caller',
                   3: b'123', 16: b'0 0 0', 344: b'', 6519: b'QA only', 7057: b'last'}
        ok, failed, data = self.native(entries, types={344: 19})
        self.assertEqual((ok, failed), (1, 0))
        _, values, counts, _ = QAReader(data).gamestate()
        self.assertEqual(values, entries)
        self.assertEqual(counts, [len(entries), 0, 0])


    def test_typed_fullstrings_fail_closed_including_empty(self):
        for type_id in range(21):
            if type_id == 19:
                continue
            for value in (b'legacy asset', b''):
                with self.subTest(type=type_id, value=value):
                    self.assertEqual(self.native({24: value}, types={24: type_id}), (0, 1, b''))
        for type_id in (19, 21, 255):
            self.assertEqual(self.native({344: b'allowed'}, types={344: type_id})[:2], (1, 0))


    def test_pool_limit_counts_reserved_byte_and_explicit_empties(self):
        entries = {i: b'x'*8191 for i in range(15)}
        entries[15] = b'y'*8190  # 1 + 15*8192 +8191 ==131072
        self.assertEqual(self.native(entries)[:2], (1, 0))
        entries[16] = b''
        self.assertEqual(self.native(entries), (0, 1, b''))

    def test_bigstring_limit_rejects_client_truncation(self):
        self.assertEqual(self.native({0: b'x'*8191})[:2], (1, 0))
        self.assertEqual(self.native({0: b'x'*8192}), (0, 1, b''))


    def test_invalid_parameters_fail_before_output(self):
        for mode in ('notypes', 'nullmap', 'emptymap', 'nullzone'):
            with self.subTest(mode=mode):
                self.assertEqual(self.native(mode=mode), (0, 1, b''))
        self.assertEqual(self.native(count=7059), (0, 1, b''))
        self.assertEqual(self.native(client=19), (0, 1, b''))


    def test_interleaved_pool_survives_prefix_raw_strings_and_sections(self):
        entries = {i: b'v'+bytes([65+i]) for i in range(17)}
        for count in range(18):
            with self.subTest(count=count):
                subset = {i: v for i, v in entries.items() if i < count}
                ok, failed, data = self.native(subset, prefix=True)
                self.assertEqual((ok, failed), (1, 0))
                reader = QAReader(data)
                self.assertEqual(reader.bits(3), 5)
                self.assertEqual(reader.integer(1), 0xa5)
                _, values, counts, _ = reader.gamestate()
                self.assertEqual(values, subset)
                self.assertEqual(counts, [count, 0, 0])

    def test_explicit_checksum_not_replaced_by_c1_default(self):
        for crc in (0, 1, 962763178, 0xffffffff):
            ok, failed, data = self.native(crc=crc)
            self.assertEqual((ok, failed), (1, 0))
            self.assertEqual(QAReader(data).gamestate()[0][3], crc)

    def test_every_capacity_below_required_size_fails(self):
        entries = {0: b'abc', 1: b'', 2: b'next', 7057: b'last'}
        _, _, data = self.native(entries)
        for capacity in range(len(data)):
            with self.subTest(capacity=capacity):
                ok, failed, _ = self.native(entries, capacity=capacity)
                self.assertEqual((ok, failed), (0, 1))
        self.assertEqual(self.native(entries, capacity=len(data)), (1, 0, data))

    def test_decoder_golden_populated_numeric_and_packed_sections(self):
        # Hand-assembled from field widths at46DB20/46DA00; the full string
        # sits between the first two pool bytes and the remaining pool bytes.
        data = bytes.fromhex('0100208061626300000ff87f00ffffff5f0080ff1f')
        reader = QAReader(data)
        values, counts = reader.sections()
        self.assertEqual(values, {16: b'abc', 0: b'** 1023 255 511 0 16383', 1: b'* 1023'})
        self.assertEqual(counts, [1, 2, 1])
        self.assertEqual(reader.cursor, len(data))
        for cut in range(len(data)):
            with self.subTest(cut=cut), self.assertRaises(ValueError):
                QAReader(data[:cut]).sections()

    def test_legacy_writer_reference_bytes_and_6519_boundary(self):
        # Independent legacy protocol fixture, same contract as existing
        # test_codol_configstrings.py:2/3/5 opcodes, no secondary counts.
        for entries in ({}, {0: b'abc'}, {0: b'', 1: b'next', 6518: b'last'},
                        {0: b'abc', 1: b'', 2: b'cod', 5364: b'weapon', 6517: b'55', 6518: b'\xff%'},
                        {i: b'' if i % 3 else str(i).encode() for i in range(6519)}):
            block = bytearray(b'\x03'+struct.pack('<H', len(entries)))
            pool_position = 0
            for index, value in sorted(entries.items()):
                bits = index << 1
                for bit in range(14):
                    if not pool_position % 8:
                        pool_position = len(block)*8
                        block.append(0)
                    block[pool_position//8] |= ((bits >> bit)&1) << (pool_position%8)
                    pool_position += 1
                block += value+b'\0'
            block += b'\x05'
            expected = (b'\x02'+struct.pack('<I',127)+b'mp_test\0mp\0'+struct.pack('<I',962763178)
                        + block + struct.pack('<II',3,0x12345678)+b'\x05')
            self.assertEqual(self.native(entries, count=6519, mode='legacy'), (1, 0, expected))
        self.assertEqual(self.native({6519: b'out of legacy range'}, mode='legacy'),
                         self.native(count=0, mode='legacy'))


    def test_decoder_enforces_exact_build_fullstring_type_gate(self):
        data = bytes.fromhex('0100208061626300000ff87f00ffffff5f0080ff1f')
        types = [255]*7058
        types[16] = 18
        with self.assertRaisesRegex(ValueError, 'fullstring type'):
            QAReader(data).sections(types)
        types[16] = 19
        self.assertEqual(QAReader(data).sections(types)[1], [1, 2, 1])

    def test_all_qa_slots_fit_signed_full_count(self):
        entries = {i: b'' for i in range(7058)}
        ok, failed, data = self.native(entries)
        self.assertEqual((ok, failed), (1, 0))
        _, values, counts, _ = QAReader(data).gamestate()
        self.assertEqual(values, entries)
        self.assertEqual(counts, [7058, 0, 0])


    def test_decoder_readbits32_is_raw_and_preserves_pool(self):
        reader = QAReader(bytes.fromhex('fd78563412'))
        self.assertEqual(reader.bits(3), 5)
        self.assertEqual(reader.bits(32), 0x12345678)
        self.assertEqual(reader.bits(5), 31)


    def test_native_harness_is_pe32_with_mingw32(self):
        if os.name != 'nt' or 'mingw32' not in str(CC).lower():
            self.skipTest('PE32 check is specific to the Windows MinGW32 run')
        image = self.executable.read_bytes()
        pe_offset = struct.unpack_from('<I', image, 0x3c)[0]
        self.assertEqual(image[pe_offset:pe_offset+4], b'PE\0\0')
        self.assertEqual(struct.unpack_from('<H', image, pe_offset+4)[0], 0x14c)

    def test_bigstring_reader_normalization_is_explicit(self):
        ok, failed, data = self.native({0: b'100%\x92'})
        self.assertEqual((ok, failed), (1, 0))
        self.assertEqual(QAReader(data).gamestate()[1], {0: b"100.'"})


if __name__ == '__main__':
    unittest.main()
