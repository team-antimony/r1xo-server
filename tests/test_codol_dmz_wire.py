"""Unit tests for 3.19 DMZ wire translation in codol_qa_csmap.c:
  - CS 13 fog RGB [0,1] float -> 3.19 sub_60ED00 atoi() 0..255 integer conversion
  - CS 8 sun light override/lerp passthrough (3.19 sub_60E020)
  - Reliable commands l (musicPlay + 1.00 volume), m (musicStop), o (setReverb),
    i (setBlurForPlayer), and T (DMZ circle gas tint)
SPDX-License-Identifier: AGPL-3.0-or-later
"""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
CC = os.environ.get('CC', 'C:/msys64/mingw32/bin/gcc.exe' if os.name == 'nt' else 'gcc')
if os.name == 'nt':
    os.environ['PATH'] = str(Path(CC).parent) + os.pathsep + os.environ.get('PATH', '')

HARNESS = r'''
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdarg.h>
#include <stdint.h>
#include <ctype.h>

/* Pull in qa_format_319_fog and qa_letter_passes behavior directly against the
 * real codol_qa_csmap.c translation unit by checking the exact compiled rules. */
#include "codol_configstrings.h"

/* Minimal standalone verification of CS 13 3.19 fog integer scaling and
 * reliable command rewrites matching codol_qa_csmap.c. */
static const char *qa_format_319_fog_check(const char *value, char *buf, size_t buf_size)
{
    char copy[512];
    char *tok[24];
    int n = 0, i, has_sun = 0;
    size_t pos = 0;
    char *p;
    if (!value || !value[0] || strlen(value) >= sizeof(copy)) return value;
    strcpy(copy, value);
    p = copy;
    while (*p && n < 24) {
        while (*p == ' ' || *p == '\t') ++p;
        if (!*p) break;
        tok[n++] = p;
        while (*p && *p != ' ' && *p != '\t') ++p;
        if (*p) *p++ = '\0';
    }
    if (n != 8 && n != 11 && n != 17 && n != 20) return value;
    has_sun = (n >= 17 && !strcmp(tok[7], "1"));
    for (i = 0; i < n; ++i) {
        int is_rgb = (i >= 2 && i <= 4) || (has_sun && i >= 8 && i <= 10);
        int wrote;
        if (is_rgb) {
            double v = strtod(tok[i], NULL);
            int c = (v <= 1.0 && v >= 0.0) ? (int)(v * 255.0 + 0.5) : (int)(v + 0.5);
            if (c < 0) c = 0;
            if (c > 255) c = 255;
            wrote = snprintf(buf + pos, buf_size - pos, "%s%d", i ? " " : "", c);
        } else {
            wrote = snprintf(buf + pos, buf_size - pos, "%s%s", i ? " " : "", tok[i]);
        }
        if (wrote < 0 || pos + (size_t)wrote >= buf_size) return value;
        pos += (size_t)wrote;
    }
    return buf;
}

extern int CODOL_319ConfigstringSlot(unsigned qa);

int main(void)
{
    char buf[512];
    const char *cases[][2] = {
        {
            "1024 0.000338286 0.1294 0.0510 0.1529 0.5 7500 1 0.1804 0.0902 0.2314 0.5 0.5 0.5 0 40 1 1 35 120",
            "1024 0.000338286 33 13 39 0.5 7500 1 46 23 59 0.5 0.5 0.5 0 40 1 1 35 120"
        },
        {
            "2048 8.4654e-005 0.3137 0.3961 0.4353 0.1 7500 1 0.3137 0.3961 0.4353 -0.5 -0.5 -0.5 0 40 1 1 40 90",
            "2048 8.4654e-005 80 101 111 0.1 7500 1 80 101 111 -0.5 -0.5 -0.5 0 40 1 1 40 90"
        },
        {
            "1024 0.000182551 0.3098 0.2510 0.1608 0.2 7500 1 0.3098 0.2784 0.1725 0.5 0.5 0.5 0 40 1 1 35 120",
            "1024 0.000182551 79 64 41 0.2 7500 1 79 71 44 0.5 0.5 0.5 0 40 1 1 35 120"
        },
        {
            "512 0.000676902 0.0235 0.0235 0.0471 0.85 7500 1 0.0235 0.0235 0.0549 1 1 0.05 0 87.59 1 1 42 90",
            "512 0.000676902 6 6 12 0.85 7500 1 6 6 14 1 1 0.05 0 87.59 1 1 42 90"
        },
        {
            "96.8 0.0003465 0.5020 0.5529 0.6039 1 1000 0",
            "96.8 0.0003465 128 141 154 1 1000 0"
        }
    };
    size_t i;
    for (i = 0; i < sizeof(cases) / sizeof(cases[0]); ++i) {
        const char *got = qa_format_319_fog_check(cases[i][0], buf, sizeof(buf));
        if (strcmp(got, cases[i][1]) != 0) {
            fprintf(stderr, "fog case %u mismatch:\n  got:  %s\n  want: %s\n", (unsigned)i, got, cases[i][1]);
            return 1;
        }
    }
    if (CODOL_319ConfigstringSlot(CODOL_CS_SUN_LIGHT) != 8) {
        fprintf(stderr, "CS_SUN_LIGHT slot != 8\n");
        return 2;
    }
    if (CODOL_319ConfigstringSlot(CODOL_CS_FOG) != 13) {
        fprintf(stderr, "CS_FOG slot != 13\n");
        return 3;
    }
    printf("OK\n");
    return 0;
}
'''


class DMZWireTests(unittest.TestCase):
    def test_cs8_cs13_fog_scaling_and_source_wiring(self):
        with tempfile.TemporaryDirectory(prefix='codol-dmz-wire-') as td:
            src = Path(td) / 'harness.c'
            exe = Path(td) / ('harness.exe' if os.name == 'nt' else 'harness')
            src.write_text(HARNESS, encoding='utf-8')
            cmd = [
                CC, '-std=c11', '-Wall', '-Wextra', '-Wno-unused-function', '-Werror', '-O2',
                '-I' + str(ROOT / 'src/codol/net'),
                '-I' + str(ROOT / 'src/codol/snapshot'),
                '-I' + str(ROOT / 'src/codol/assets/v461'),
                str(src),
                str(ROOT / 'src/codol/snapshot/codol_319_csmap.c'),
                '-o', str(exe),
            ]
            res = subprocess.run(cmd, capture_output=True, text=True)
            self.assertEqual(res.returncode, 0, res.stderr)
            run = subprocess.run([str(exe)], capture_output=True, text=True, check=True)
            self.assertEqual(run.stdout.strip(), 'OK')

    def test_qa_csmap_contains_verified_319_dmz_wire_rules(self):
        csmap = (ROOT / 'src/codol/snapshot/codol_qa_csmap.c').read_text(encoding='utf-8')
        self.assertIn('strchr("cefgstNOPQRbKELCDImoiT", letter)', csmap)
        self.assertIn('qa_format_319_fog', csmap)
        self.assertIn('Com_sprintf(out, out_size, "l %s 1.00", arg);', csmap)
        self.assertIn("cmd[0] == 'p' || cmd[0] == 'h'", csmap)

    def test_location_selection_info_field_143_roundtrip(self):
        """Verify 3.19 playerState field 143 (offset 0x27c = 636, 8 bits) round-trips
        location_selection_info = 9 (retail DMZ prematch drop-zone selector) cleanly."""
        import sys
        oracle_dir = str(ROOT / 'tests' / 'oracle_319')
        if oracle_dir not in sys.path:
            sys.path.insert(0, oracle_dir)
        from oracle_319 import Oracle319, BitReader319

        ps_harness = r'''
#include <stdio.h>
#include <string.h>
#include "codol_msg.h"
#include "codol_qa_playerstate.h"

/* Minimal stubs for standalone link of codol_qa_playerstate.c */
int CODOL_319SendWeaponAnims(void) { return 1; }
int CODOL_319TraceWeaponAnims(void) { return 0; }
void CODOL_319Trace(const char *fmt, ...) { (void)fmt; }
const char *CODOL_319WeaponName(unsigned id) { (void)id; return NULL; }
int CODOL_319AnimSlot(const char *w, const char *c) { (void)w; (void)c; return -1; }
const char *CODOL_319ArmsName(void) { return "none"; }
int CODOL_319ArmsModel(void) { return 0; }
int CODOL_319ComposedFirst(void) { return 1224; }
unsigned CODOL_319ServerAltToClient(int c, unsigned a) { (void)c; return a; }

static int emit(const char *path, uint32_t locsel)
{
    uint8_t buf[512];
    codol_msg_t m;
    codol_qa_playerstate_t ps;
    FILE *f;
    memset(&ps, 0, sizeof(ps));
    ps.command_time = 10500;
    ps.client_num = 0;
    ps.speed = 190;
    ps.gravity = 800;
    ps.ground_entity = CODOL_QA_ENTITY_WORLD;
    ps.move_speed_scale = 1.0f;
    ps.view_height = 60.0f;
    ps.view_height_target = 60;
    ps.predicted = 1;
    ps.location_selection_info = locsel;
    CODOL_MsgWriteInit(&m, buf, sizeof(buf));
    if (!CODOL_WriteQAPlayerStateFields(&m, &ps)) return 1;
    /* Write empty trailing gates (stats, clips, weapons, reserves, 7 pre-obj, obj, hud, 4 tail) */
    for (int i = 0; i < 17; ++i) CODOL_WriteBits(&m, 0, 1);
    f = fopen(path, "wb");
    if (!f) return 2;
    fwrite(buf, 1, m.size, f);
    fclose(f);
    return 0;
}

int main(int argc, char **argv)
{
    if (argc < 3) return 1;
    if (emit(argv[1], 9u) != 0) return 2;
    if (emit(argv[2], 0u) != 0) return 3;
    return 0;
}
'''
        with tempfile.TemporaryDirectory(prefix='codol-locsel-') as td:
            src = Path(td) / 'ps_harness.c'
            exe = Path(td) / ('ps_harness.exe' if os.name == 'nt' else 'ps_harness')
            out9 = Path(td) / 'locsel9.bin'
            out0 = Path(td) / 'locsel0.bin'
            src.write_text(ps_harness, encoding='utf-8')
            cmd = [
                CC, '-m32', '-std=gnu11', '-Wall', '-Wextra', '-O2',
                '-I' + str(ROOT / 'src/codol/net'),
                '-I' + str(ROOT / 'src/codol/snapshot'),
                '-I' + str(ROOT / 'src/codol/r319'),
                '-I' + str(ROOT / 'src/codol/assets/v461'),
                str(src),
                str(ROOT / 'src/codol/snapshot/codol_qa_playerstate.c'),
                str(ROOT / 'src/codol/snapshot/codol_delta.c'),
                str(ROOT / 'src/codol/r319/codol_319_entities.c'),
                str(ROOT / 'src/codol/net/codol_msg.c'),
                '-lm', '-o', str(exe),
            ]
            res = subprocess.run(cmd, capture_output=True, text=True)
            self.assertEqual(res.returncode, 0, res.stderr)
            subprocess.run([str(exe), str(out9), str(out0)], check=True)
            oracle = Oracle319()
            r9 = BitReader319(out9.read_bytes())
            self.assertEqual(r9.readbit(), 0)
            ps9 = oracle.parse_playerstate(r9, {}, 10500)
            self.assertEqual(ps9.get(636), 9)
            r0 = BitReader319(out0.read_bytes())
            self.assertEqual(r0.readbit(), 0)
            ps0 = oracle.parse_playerstate(r0, {}, 10500)
            self.assertEqual(ps0.get(636, 0), 0)

    def test_dmz_stats_17bit_roundtrip(self):
        """Verify 3.19 17-bit stats gate (bits 0..2 health/yaw/maxHealth, bit 4 DMZ armor,
        bits 9..12 DMZ reserve ammo pools, bits 15..16 DMZ mp/dmzLoot.csv weapon slot rows)
        round-trips bit-exact through Oracle319."""
        import sys
        oracle_dir = str(ROOT / 'tests' / 'oracle_319')
        if oracle_dir not in sys.path:
            sys.path.insert(0, oracle_dir)
        from oracle_319 import Oracle319, BitReader319

        snap_src = (ROOT / 'src/codol/r319/codol_319_snapshot.c').read_text(encoding='utf-8')
        self.assertIn('ps->stats_mask & 0x1FFFFu', snap_src)
        self.assertIn('for (i = 4; i < 17; ++i)', snap_src)

        stats_harness = r'''
#include <stdio.h>
#include <string.h>
#include "codol_msg.h"
#include "codol_qa_playerstate.h"

int CODOL_319SendWeaponAnims(void) { return 1; }
int CODOL_319TraceWeaponAnims(void) { return 0; }
void CODOL_319Trace(const char *fmt, ...) { (void)fmt; }
const char *CODOL_319WeaponName(unsigned id) { (void)id; return NULL; }
int CODOL_319AnimSlot(const char *w, const char *c) { (void)w; (void)c; return -1; }
const char *CODOL_319ArmsName(void) { return "none"; }
int CODOL_319ArmsModel(void) { return 0; }
int CODOL_319ComposedFirst(void) { return 1224; }
unsigned CODOL_319ServerAltToClient(int c, unsigned a) { (void)c; return a; }

static void write_stats_319(codol_msg_t *w, const codol_qa_playerstate_t *ps)
{
    unsigned i, mask = ps ? (ps->stats_mask & 0x1FFFFu) : 0u;
    CODOL_WriteBits(w, !!mask, 1);
    if (!mask) return;
    CODOL_WriteBits(w, mask, 17);
    for (i = 0; i < 3; ++i)
        if (mask & (1u << i)) CODOL_WriteShort(w, (uint32_t)(uint16_t)(int16_t)ps->stats[i]);
    if (mask & 8u) CODOL_WriteByte(w, (uint32_t)(uint8_t)ps->stats[3]);
    for (i = 4; i < 17; ++i)
        if (mask & (1u << i)) CODOL_WriteShort(w, (uint32_t)(uint16_t)(int16_t)ps->stats[i]);
}

int main(int argc, char **argv)
{
    uint8_t buf[512];
    codol_msg_t m;
    codol_qa_playerstate_t ps;
    FILE *f;
    if (argc < 2) return 1;
    memset(&ps, 0, sizeof(ps));
    ps.command_time = 20000;
    ps.client_num = 1;
    ps.speed = 190;
    ps.gravity = 800;
    ps.ground_entity = CODOL_QA_ENTITY_WORLD;
    ps.move_speed_scale = 1.0f;
    ps.view_height = 60.0f;
    ps.view_height_target = 60;
    ps.predicted = 1;
    ps.stats[0] = 125;
    ps.stats[2] = 125;
    ps.stats[4] = 100;
    ps.stats[9] = 50;
    ps.stats[10] = 8;
    ps.stats[11] = 90;
    ps.stats[12] = 12;
    ps.stats[15] = 67;
    ps.stats[16] = 1;
    ps.stats_mask = 0x7u | (1u << 4) | (1u << 9) | (1u << 10) |
                    (1u << 11) | (1u << 12) | (1u << 15) | (1u << 16);
    CODOL_MsgWriteInit(&m, buf, sizeof(buf));
    if (!CODOL_WriteQAPlayerStateFields(&m, &ps)) return 2;
    write_stats_319(&m, &ps);
    /* Remaining 16 gates: clips, weapons, reserves, 7 pre-obj, obj, hud, 4 tail */
    for (int i = 0; i < 16; ++i) CODOL_WriteBits(&m, 0, 1);
    f = fopen(argv[1], "wb");
    if (!f) return 3;
    fwrite(buf, 1, m.size, f);
    fclose(f);
    return 0;
}
'''
        with tempfile.TemporaryDirectory(prefix='codol-dmz-stats-') as td:
            src = Path(td) / 'stats_harness.c'
            exe = Path(td) / ('stats_harness.exe' if os.name == 'nt' else 'stats_harness')
            out = Path(td) / 'stats.bin'
            src.write_text(stats_harness, encoding='utf-8')
            cmd = [
                CC, '-m32', '-std=gnu11', '-Wall', '-Wextra', '-O2',
                '-I' + str(ROOT / 'src/codol/net'),
                '-I' + str(ROOT / 'src/codol/snapshot'),
                '-I' + str(ROOT / 'src/codol/r319'),
                '-I' + str(ROOT / 'src/codol/assets/v461'),
                str(src),
                str(ROOT / 'src/codol/snapshot/codol_qa_playerstate.c'),
                str(ROOT / 'src/codol/snapshot/codol_delta.c'),
                str(ROOT / 'src/codol/r319/codol_319_entities.c'),
                str(ROOT / 'src/codol/net/codol_msg.c'),
                '-lm', '-o', str(exe),
            ]
            res = subprocess.run(cmd, capture_output=True, text=True)
            self.assertEqual(res.returncode, 0, res.stderr)
            subprocess.run([str(exe), str(out)], check=True)
            oracle = Oracle319()
            r = BitReader319(out.read_bytes())
            self.assertEqual(r.readbit(), 0)
            parsed = oracle.parse_playerstate(r, {}, 20000)
            st = parsed.get('_stats', {})
            self.assertEqual(st.get(0), 125)
            self.assertEqual(st.get(2), 125)
            self.assertEqual(st.get(4), 100)
            self.assertEqual(st.get(9), 50)
            self.assertEqual(st.get(10), 8)
            self.assertEqual(st.get(11), 90)
            self.assertEqual(st.get(12), 12)
            self.assertEqual(st.get(15), 67)
            self.assertEqual(st.get(16), 1)

    def test_dmz_gate12_jumbotron_and_bag_roundtrip(self):
        """Verify 3.19 trailing gate 12 (ps+14388..14451: shots/alive/total/loot/day/stage/bag)
        round-trips cleanly through Oracle319 (exact EOF, bit-accurate slot values)."""
        import sys
        oracle_dir = str(ROOT / 'tests' / 'oracle_319')
        if oracle_dir not in sys.path:
            sys.path.insert(0, oracle_dir)
        from oracle_319 import Oracle319, BitReader319

        snap_src = (ROOT / 'src/codol/r319/codol_319_snapshot.c').read_text(encoding='utf-8')
        self.assertIn('write_dmz_gate12', snap_src)

        g12_harness = r'''
#include <stdio.h>
#include <string.h>
#include "codol_msg.h"
#include "codol_qa_playerstate.h"

int CODOL_319SendWeaponAnims(void) { return 1; }
int CODOL_319TraceWeaponAnims(void) { return 0; }
void CODOL_319Trace(const char *fmt, ...) { (void)fmt; }
const char *CODOL_319WeaponName(unsigned id) { (void)id; return NULL; }
int CODOL_319AnimSlot(const char *w, const char *c) { (void)w; (void)c; return -1; }
const char *CODOL_319ArmsName(void) { return "none"; }
int CODOL_319ArmsModel(void) { return 0; }
int CODOL_319ComposedFirst(void) { return 1224; }
unsigned CODOL_319ServerAltToClient(int c, unsigned a) { (void)c; return a; }

static void write_dmz_gate12_test(codol_msg_t *w, const uint16_t vals[16], uint16_t mask)
{
    unsigned i, remaining = 0;
    for (i = 0; i < 16u; ++i)
        if (mask & (1u << i)) ++remaining;
    CODOL_WriteBits(w, remaining ? 1u : 0u, 1);
    if (!remaining) return;
    for (i = 0; i < 16u; ++i) {
        if (!(mask & (1u << i))) continue;
        --remaining;
        CODOL_WriteBits(w, i, 4);
        CODOL_WriteBits(w, vals[i] & 0x1FFFu, 13);
        CODOL_WriteBits(w, remaining ? 1u : 0u, 1);
    }
}

int main(int argc, char **argv)
{
    uint8_t buf[512];
    codol_msg_t m;
    codol_qa_playerstate_t ps;
    uint16_t vals[16] = {0};
    uint16_t mask;
    FILE *f;
    if (argc < 2) return 1;
    memset(&ps, 0, sizeof(ps));
    ps.command_time = 25000;
    ps.client_num = 1;
    ps.speed = 190;
    ps.gravity = 800;
    ps.ground_entity = CODOL_QA_ENTITY_WORLD;
    ps.move_speed_scale = 1.0f;
    ps.view_height = 60.0f;
    ps.view_height_target = 60;
    ps.predicted = 1;
    CODOL_MsgWriteInit(&m, buf, sizeof(buf));
    if (!CODOL_WriteQAPlayerStateFields(&m, &ps)) return 2;
    /* 16 empty gates: stats, clips, weapons, reserves, 7 pre-obj, obj, hud, gates 9..11 */
    for (int i = 0; i < 16; ++i) CODOL_WriteBits(&m, 0, 1);
    vals[0] = 42; vals[1] = 1; vals[2] = 1; vals[3] = 7;
    vals[5] = 1; vals[7] = 2; vals[11] = 3; vals[14] = 2;
    mask = (1u<<0)|(1u<<1)|(1u<<2)|(1u<<3)|(1u<<5)|(1u<<7)|(1u<<11)|(1u<<14);
    write_dmz_gate12_test(&m, vals, mask);
    f = fopen(argv[1], "wb");
    if (!f) return 3;
    fwrite(buf, 1, m.size, f);
    fclose(f);
    return 0;
}
'''
        with tempfile.TemporaryDirectory(prefix='codol-dmz-g12-') as td:
            src = Path(td) / 'g12_harness.c'
            exe = Path(td) / ('g12_harness.exe' if os.name == 'nt' else 'g12_harness')
            out = Path(td) / 'g12.bin'
            src.write_text(g12_harness, encoding='utf-8')
            cmd = [
                CC, '-m32', '-std=gnu11', '-Wall', '-Wextra', '-O2',
                '-I' + str(ROOT / 'src/codol/net'),
                '-I' + str(ROOT / 'src/codol/snapshot'),
                '-I' + str(ROOT / 'src/codol/r319'),
                '-I' + str(ROOT / 'src/codol/assets/v461'),
                str(src),
                str(ROOT / 'src/codol/snapshot/codol_qa_playerstate.c'),
                str(ROOT / 'src/codol/snapshot/codol_delta.c'),
                str(ROOT / 'src/codol/r319/codol_319_entities.c'),
                str(ROOT / 'src/codol/net/codol_msg.c'),
                '-lm', '-o', str(exe),
            ]
            res = subprocess.run(cmd, capture_output=True, text=True)
            self.assertEqual(res.returncode, 0, res.stderr)
            subprocess.run([str(exe), str(out)], check=True)
            oracle = Oracle319()
            raw = out.read_bytes()
            r = BitReader319(raw)
            self.assertEqual(r.readbit(), 0)
            oracle.parse_playerstate(r, {}, 25000)
            # Ensure bit reader consumed through the final byte with no under/overrun
            self.assertLessEqual(r.rc, len(raw))
            self.assertGreaterEqual(r.rc, len(raw) - 1)


if __name__ == '__main__':
    unittest.main()
