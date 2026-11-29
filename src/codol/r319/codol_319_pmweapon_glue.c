/* Glue for the generated 3.19 PM_Weapon (codol_319_pmweapon_gen.c): the client globals and the functions outside
 * its call tree, bound to codoMP_319. docs/CODOMP319_WEAPONS.md.
 *
 * First pass: every global has storage sized from the client's own offsets and starts at zero; dvars carry the
 * client's defaults once they are known (live dump pending); math and CRT helpers are the client's own semantics;
 * the XAnim queries and the pmove trace handlers are neutral stubs until the server holds 3.19 animation data.
 * r319_Com_Error leaves the frame: CODOL_319PmWeaponRun() catches it and the player keeps the state it had.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_319_idadefs.h"
#include "codol_319_pmweapon_ext.h"
#include "codol_319_pmweapon.h"
#include <setjmp.h>
#include <stdarg.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

/* ---- dvars: the client keeps a pointer per dvar and reads the value at +12 ---- */
typedef struct { char name[8]; int flags; union { int i; float f; const char *s; unsigned char b; } value; int pad[16]; } r319_dvar_t;
static r319_dvar_t dvars[16];
static int dvar_cell(int index, int value) { dvars[index].value.i = value; return (int)&dvars[index]; }
static int dvar_cellf(int index, float value) { memcpy(&dvars[index].value.i, &value, 4); return (int)&dvars[index]; }

int r319_dword_1974518, r319_dword_19745A0, r319_dword_19759E0, r319_dword_1975A04, r319_dword_1975A20,
    r319_dword_1975B6C, r319_dword_1975B78, r319_dword_197823C, r319_dword_1978294, r319_dword_32A78C0,
    r319_dword_19782E8;
int CODOL_TurretAdsAllowed(void);   /* codol_weapon_turret_ads.h */

/* ---- tables and state ---- */
#define R319_WEAPONS 2048
int r319_dword_1988B50[R319_WEAPONS];          /* weapon definitions (pointers to 4,124-byte 3.19 records) */
int r319_dword_827F738;                        /* weapon count */
static unsigned char level_state[0x100000];    /* client level / game-mode state: +717648 + 1104 * client, +785704 + client */
int r319_dword_827F730;
static unsigned char anim_table[0x1A000 + 16]; /* player animation records (104 bytes), count at +0x1A000 */
int r319_dword_827F734;                        /* -> anim_table */
int r319_dword_1988634, r319_dword_19784A8, r319_dword_19784AC, r319_dword_1BE2630, r319_dword_198A5F0;
int r319_dword_198A5E0[24 * 64];
/* per weapon 12 bytes (client 0x19DE0C0, 1700 records, filled by sub_432130 from mp/gametypeWeaponCustomTable.csv):
 * +0 clip-size multiplier (default 1.0), +4 / +8 integers (default 0). Was 256 records of zero: every clip size
 * came out 0, so reloads added nothing (live 2026-11-17), and ids above 255 read past the array. */
float r319_flt_19DE0C0[3 * R319_WEAPONS];
int r319_dword_19DE0C4[3 * R319_WEAPONS];
float r319_flt_81AE7D0[14 * 256];
unsigned char r319_unk_19E30F0[5236 * 8];
unsigned char r319_unk_DA4508[64];
unsigned char r319_byte_DAE030;
int r319_dword_E601D4[3 * 64];
int r319_dword_E608C8[2 * 64];
int r319_dword_779583C, r319_dword_7795840, r319_dword_7795844, r319_dword_7795848;
unsigned short r319_word_779584C[256];
unsigned short r319_word_32B37F0, r319_word_32B37F2, r319_word_32B37F4, r319_word_32B3800;
int r319_dword_1C1D188[4];
int r319_dword_82C3B58;
int r319_dword_E60B74, r319_dword_E60B78;      /* obfuscation keys: 0, the glue stores plain pointers */

/* ---- errors leave the frame ---- */
static jmp_buf frame_exit;
static int in_frame;
static char last_error[160];
int r319_Com_Error(int code, const char *fmt, ...)
{
    snprintf(last_error, sizeof(last_error), "Com_Error(%d, %s)", code, fmt ? fmt : "");
    if (in_frame) longjmp(frame_exit, 1);
    return 0;
}
const char *CODOL_319PmWeaponError(void) { return last_error; }

static r319_dvar_t gametype_dvar;
int r319_Dvar_FindVar(int name) { (void)name; return (int)&gametype_dvar; }
int r319_nullsub_3(void) { return 0; }

/* ---- math / CRT (the client's own semantics) ---- */
double r319_sub_4E83C0(float a1) { return (float)floor(a1); }
double r319_sub_7642F0(float a1, float a2, float a3, float a4)
{
    /* 3.19 0x7642F0: a1 target, a2 current, a3 rate per second, a4 frame time. One step of (target - current) *
     * rate * dt from the current value; the target itself once within 0.001 or when the step would pass it. This
     * returned the target minus the step (and the current value once there), so the hold-breath scale ps+664 (its
     * only caller, 0x422D90) jumped almost straight to 0 on holding and to the gasp value on release, and every
     * snapshot put the jump over the client's own smooth prediction ("snaps it steady", 2026-11-28). */
    float d = a1 - a2, step = d * a3 * a4;
    if (fabsf(d) <= 0.001f || fabsf(step) > fabsf(d)) return a1;
    return step + a2;
}
double r319_sub_764710(float *a1, float *a2)
{
    float len = sqrtf(a1[0] * a1[0] + a1[1] * a1[1] + a1[2] * a1[2]);
    if (len > 0.0f) { a2[0] = a1[0] / len; a2[1] = a1[1] / len; a2[2] = a1[2] / len; }
    else { a2[0] = a2[1] = a2[2] = 0.0f; }
    return len;
}
double r319_sub_764AA0(float *a1)
{
    if (a1[1] == 0.0f && a1[0] == 0.0f) return a1[2] > 0.0f ? 90.0f : 270.0f;
    {
        float yaw = (float)(atan2(a1[1], a1[0]) * 57.295776f);
        return yaw < 0.0f ? yaw + 360.0f : yaw;
    }
}
float *r319_sub_764E00(float *a1, float *a2, float a3)
{
    float r = a3 * 0.01745329238474369f, c = cosf(r), s = sinf(r);
    float x = a2[0], y = a2[1];
    a1[0] = x * c - y * s;
    a1[1] = x * s + y * c;
    return a1;
}
int r319_sub_7679D0(void *a1, int a2) { (void)a1; (void)a2; return 0; }
/* StringTable_LookupRowNumForValue (client 0x76B350): the last row whose cell in `column` equals `value`
 * (case-insensitive, sub_7745E0), -1 when none; the table is the client layout {name, columns, rows, cells of
 * {text, hash}} r319_sub_49CF30 builds. The stub returned `column` itself, so every ability lookup read row 0. */
int r319_sub_76B350(_DWORD *a1, int column, int value)
{
    int row;
    if (!a1 || !a1[1] || column < 0 || column >= (int)a1[1] || !value) return -1;
    for (row = (int)a1[2] - 1; row >= 0; --row) {
        const char *cell = ((const char **)a1[3])[2 * (row * (int)a1[1] + column)];
        if (cell && !_stricmp(cell, (const char *)value)) return row;
    }
    return -1;
}
/* client sub_7745E0: case-insensitive compare of at most n characters */
int r319_sub_7745E0(int n, unsigned __int8 *a, int b) { return _strnicmp((const char *)a, (const char *)b, (size_t)(unsigned)n); }
int r319_sub_774900(char *buf, signed int size, char *fmt, ...)
{
    va_list ap;
    int n;
    va_start(ap, fmt);
    n = vsnprintf(buf, (size_t)size, fmt, ap);
    va_end(ap);
    if (size > 0) buf[size - 1] = 0;
    return n;
}
static int is_coop_gametype(const char *g);
BOOL r319_sub_775AD0(int a1) { return is_coop_gametype((const char *)a1); }   /* coop / zm / zombie modes */
DWORD r319_sub_77FFB0(void) { return (DWORD)CODOL_319PmWeaponTime(); }
signed int r319_sub_B73F40(signed int *state)
{
    signed int r = 16807 * (*state % 0x1F31D) - 2836 * (*state / 0x1F31D);
    if (r <= 0) r += 0x7FFFFFFF;
    return *state = r;
}
void *r319_sub_B73FC0(void *state) { return state; }

/* ---- item / asset lookups: none known to the server yet ---- */
int r319_sub_660C90(unsigned __int16 a1) { (void)a1; return 0; }
/* DB_FindXAssetHeader (client 0x49CF30) for the one asset the port asks for: stringtable (type 37)
 * mp/coAbilityModifiersTable.csv, which sub_404100 reads to turn an ability id into its value slot (ps+1448 +
 * 4 * column 2). The server's table (3.19's own with codol_319Tables) in the client's layout, built once. */
typedef struct { const char *name; int columnCount, rowCount; const char **values; } r319_engine_table_t;
int CODOL_LoadEngineStringTable(const char *name, const r319_engine_table_t **out);   /* codol_assets.h */
void Com_Printf(int channel, const char *fmt, ...);   /* qcommon_io.h */
int r319_sub_49CF30(int a1, char *name, int a3)
{
    static int table[4];
    static const char **cells;
    static int reported;
    (void)a3;
    if (a1 != 37 || !name || _stricmp(name, "mp/coAbilityModifiersTable.csv")) return 0;
    /* Retried until it loads: one early miss used to disable every ability lookup for the server's life.
     * Reference and zone tables are cached by the loader, so a retry is a cache walk. */
    if (!table[3]) {
        const r319_engine_table_t *t = NULL;
        if (CODOL_LoadEngineStringTable("mp/coAbilityModifiersTable.csv", &t) == 1 && t && t->columnCount > 0 &&
            t->rowCount > 0 && (cells = calloc((size_t)t->rowCount * (size_t)t->columnCount * 2, sizeof(*cells)))) {
            int i;
            for (i = 0; i < t->rowCount * t->columnCount; ++i) cells[2 * i] = t->values[i];
            table[0] = (int)"mp/coAbilityModifiersTable.csv";
            table[1] = t->columnCount;
            table[2] = t->rowCount;
            table[3] = (int)cells;
        } else if (!reported) {
            reported = 1;
            Com_Printf(0xF, "3.19 PM_Weapon: mp/coAbilityModifiersTable.csv not available yet; ability modifiers off until it loads\n");
        }
    }
    return table[3] ? (int)table : 0;
}

/* sub_404100's question (ability id -> slot in column 2) answered from a map of plain numbers built once from the
 * table, instead of searching string cells on every call. 2026-11-18 18:24 the server died in that search: a cell
 * pointer of the copied table was garbage (0x787fbfe5) although nothing had freed the table, so something overwrote
 * the copy. A map holds no pointers, so damage gives a wrong modifier, not a crash; the checksum reports damage once
 * (with the server time, to hunt the writer) and the map is rebuilt.
 * Returns 1 and *slot, or 0 with the failure reason of CODOL_319AbilityLookupFailed (0 no table, 1 too few
 * columns, 2 no row, 3 empty cell). Like StringTable_LookupRowNumForValue, the LAST row with the id wins. */
#define R319_ABILITY_IDS 1024
static struct {
    int state;                      /* 0 not built, 1 built, -1 too few columns */
    int16_t slot[R319_ABILITY_IDS]; /* >= 0 slot, -2 no row, -3 empty cell */
    uint32_t sum;
} ability_map;
static uint32_t ability_map_sum(void)
{
    uint32_t s = 0x9E3779B9u ^ (uint32_t)ability_map.state;
    int i;
    for (i = 0; i < R319_ABILITY_IDS; ++i) s = (s << 5 | s >> 27) ^ (uint16_t)ability_map.slot[i];
    return s;
}
static int ability_map_build(void)
{
    const r319_engine_table_t *t = NULL;
    int row, i;
    for (i = 0; i < R319_ABILITY_IDS; ++i) ability_map.slot[i] = -2;
    if (CODOL_LoadEngineStringTable("mp/coAbilityModifiersTable.csv", &t) != 1 || !t || !t->values ||
        t->columnCount <= 0 || t->rowCount <= 0) {
        ability_map.state = 0;
        return 0;
    }
    ability_map.state = t->columnCount <= 2 ? -1 : 1;
    if (ability_map.state == 1)
        for (row = 0; row < t->rowCount; ++row) {
            const char *id = t->values[row * t->columnCount], *cell = t->values[row * t->columnCount + 2];
            char *end;
            long n;
            if (!id || !*id) continue;
            n = strtol(id, &end, 10);
            if (*end || n < 0 || n >= R319_ABILITY_IDS) continue;
            ability_map.slot[n] = (int16_t)(cell && *cell ? atoi(cell) : -3);
        }
    ability_map.sum = ability_map_sum();
    return 1;
}
int CODOL_319AbilitySlot(int id, int *slot)
{
    static int damage_reported;
    int v;
    if (ability_map.state != 0 && ability_map_sum() != ability_map.sum) {
        if (!damage_reported) {
            damage_reported = 1;
            Com_Printf(0xF, "3.19 PM_Weapon: ability map DAMAGED at server time %d (lookup %d); rebuilt. Something "
                       "overwrites glue memory near ability_map.\n", (int)CODOL_319PmWeaponTime(), id);
        }
        ability_map.state = 0;
    }
    if (ability_map.state == 0 && !ability_map_build()) return 0;
    if (ability_map.state < 0) return -1;
    v = id >= 0 && id < R319_ABILITY_IDS ? ability_map.slot[id] : -2;
    if (v < 0) return v;
    *slot = v;
    return 1;
}

/* ---- XAnim queries: neutral until 3.19 animation data is loaded ---- */
int r319_sub_788010(int a1, int a2, int a3) { (void)a1; (void)a2; (void)a3; return 0; }
double r319_sub_7880B0(int a1, int a2) { (void)a1; (void)a2; return 0.0; }
float *r319_sub_788450(int a1, int a2, float *a3, float *a4, float a5)
{
    (void)a1; (void)a2; (void)a5;
    if (a3) a3[0] = a3[1] = a3[2] = 0.0f;
    if (a4) a4[0] = a4[1] = a4[2] = 0.0f;
    return a3;
}
double r319_sub_789E20(int a1, int a2, int a3, double a4) { (void)a1; (void)a2; (void)a3; (void)a4; return -1.0; }

/* ---- pmove handlers (off_E5FCD0, indexed by pm->handler at +296): trace and a second callback ---- */
static int handler_trace(int a, int b, int c, int d, int e, int f)
{
    (void)a; (void)b; (void)c; (void)d; (void)e; (void)f;
    return 0;
}
void *r319_handler_table[16] = {handler_trace, handler_trace, handler_trace, handler_trace,
                                handler_trace, handler_trace, handler_trace, handler_trace,
                                handler_trace, handler_trace, handler_trace, handler_trace,
                                handler_trace, handler_trace, handler_trace, handler_trace};

/* ---- the protected value at ps+16: getter (key dword_E60B78) and setter (key dword_E60B74), plain here ---- */
static void value_get(const int *src, int *out) { out[0] = src[0]; out[1] = src[1]; }
static void value_set(const float *in, int *dst) { memcpy(&dst[1], in, 4); }   /* the value lives in the second word, where the getter reads it */
void CODOL_319PmWeaponEncodeValue(unsigned char *ps)
{
    uint32_t base = (uint32_t)ps;
    *(uint32_t *)(ps + 36) = (uint32_t)value_get ^ (base + 32);
    *(uint32_t *)(ps + 32) = (uint32_t)value_set ^ (base + 36);
}

/* ---- 3.19 weapon definitions (dword_1988B50[id] -> 4,124-byte record) ----
 * Built from the QA-layout records the server already loads (r1-mod cx_weapdefs319 -> r1-mod_weapdefs319.bin,
 * CODOL_319WeaponRecord) by r1-mod's own offset runs (QA offset -> 3.19 offset = QA + shift, g_runs319 in r1-mod
 * checksum.c). The client's pointers in the record mean nothing here: every word that looks like a client address
 * points at an empty string instead (the 3.19 code only tests the names it follows, e.g. "has this animation"),
 * and the animation-name table at +0x7C (slots 1..61) gets the weapon's real names from
 * r1-mod_weapon_anims319.tsv. A composed weapon (ids from 1224, "** base ...") uses its base gun's record.
 * The raw dump (r1-mod_weapdefs319_raw.bin) replaces this once it exists. */
#define DEF319_SIZE 4124
#define DEF319_ANIMS 0x7C
#define DEF319_ALT_LINK 3720   /* the alternate-fire weapon index (v1[930]) */
static unsigned char *defs319[R319_WEAPONS];
static const char empty_name[4];
static unsigned defs_loaded, defs_raw, defs_zone;
static unsigned char def_from_dump[R319_WEAPONS];   /* the record came from the client dump (load_raw_defs) */
static char att_dir[260];   /* the directory CODOL_319PmWeaponLoadDefs read the definitions from */
#ifdef CODOL_SERVER
#include "codol_319_csmap.h"
static const struct { unsigned short qa, shift; } runs319[] = {
    {0x000, 0},   {0x038, 4},   {0x08c, 12},  {0x158, 28},  {0x16c, 36},  {0x238, 52},  {0x24c, 60},  {0x318, 76},
    {0x478, 268}, {0x4a4, 288}, {0x578, 308}, {0x6d8, 312}, {0x700, 316}, {0x70c, 317}, {0x713, 319}, {0x716, 320},
    {0x8c0, 324}, {0x8fc, 336}, {0xa6c, 344}, {0xb80, 348}, {0xc6c, 352}, {0xd20, 356}, {0xd43, 360}, {0xd84, 361},
    {0xd85, 362}, {0xd8c, 363}, {0xd9e, 364}, {0xda9, 365}, {0xdb2, 402}, {0xdb8, 408}, {0xe1c, 416}};
#define QA_DEF_SIZE 3624

static int looks_like_client_pointer(uint32_t v) { return v >= 0x00400000u && v < 0x30000000u; }
/* The 3.19 weapon record's pointer fields: 3.19's own reading order (sub_490170; codol_load_blocks.c
 * replay_weapon_461 walks the same list). Only these hold client addresses to replace. Sweeping every dword that
 * looked like an address also hit packed flag bytes: +3804 (01 01 at +3806, read as 0x01010000) became a pointer,
 * its low byte 188 set the bolt-action flag, and every composed gun rechambered after each shot (2026-11-17). */
static int is_pointer_field(unsigned off)
{
    static const unsigned short fields[][2] = {
        {0,4},{16,10},{124,62},{372,62},{620,62},{1028,16},{1124,16},{1188,16},{1316,16},{1444,5},
        {1464,1},{1472,1},{1476,53},{1688,5},{1708,2},{1716,4},{1732,2},{1952,6},{1980,1},{1988,1},{2000,4},
        {2024,1},{2032,1},{2048,1},{2332,4},{2544,1},{2548,1},{2656,1},{2664,2},{2672,2},{2952,2},{2984,1},
        {2988,1},{2992,5},{3196,1},{3204,1},{3200,1},{3208,1},{3292,2},{3328,2},{3488,2},{3496,3},{3532,1},
        {3536,1},{3540,1},{3556,1},{3560,4},{3576,4},{3592,2},{3664,6},{3716,1},{3732,2},{3744,4},{3784,1},
        {3788,1},{3880,3},{4000,1},{4016,1}};
    unsigned i;
    for (i = 0; i < sizeof(fields) / sizeof(fields[0]); ++i)
        if (off >= fields[i][0] && off < fields[i][0] + 4u * fields[i][1] && !((off - fields[i][0]) & 3)) return 1;
    return 0;
}

/* The two animation-name tables (right / left hand, 62 pointers each from +0x7C): the 3.19 code tests names there
 * by dereferencing them (**(char **)(def + 212 / 356 / 376 / 460 / 604)), so an unnamed slot must point at "" and
 * never be null: a weapon with no QA name in such a slot crashed the server on a switch (0x424470, live 2026-11-17,
 * slot 3 with the Liberty). */
#define DEF319_ANIM_SLOTS 124
static void fill_anim_names(unsigned char *d)
{
    unsigned i;
    for (i = 0; i < DEF319_ANIM_SLOTS; ++i) {
        uint32_t v;
        memcpy(&v, d + DEF319_ANIMS + 4 * i, 4);
        if (!v) { v = (uint32_t)empty_name; memcpy(d + DEF319_ANIMS + 4 * i, &v, 4); }
    }
}

static unsigned char *build_def(const unsigned char *qa)
{
    unsigned char *d = calloc(1, DEF319_SIZE);
    unsigned r, n = sizeof(runs319) / sizeof(runs319[0]), off;
    if (!d) return NULL;
    for (r = 0; r < n; ++r) {
        unsigned start = runs319[r].qa, stop = r + 1 < n ? runs319[r + 1].qa : QA_DEF_SIZE;
        unsigned dst = start + runs319[r].shift;
        if (dst + (stop - start) > DEF319_SIZE) stop = start + (DEF319_SIZE - dst);
        memcpy(d + dst, qa + start, stop - start);
    }
    for (off = 0; off + 4 <= DEF319_SIZE; off += 4) {
        uint32_t v;
        memcpy(&v, d + off, 4);
        if (is_pointer_field(off) && looks_like_client_pointer(v)) { v = (uint32_t)empty_name; memcpy(d + off, &v, 4); }
    }
    fill_anim_names(d);
    return d;
}

static void load_anim_names(const char *dir)
{
    char path[300], line[512];
    FILE *f;
    snprintf(path, sizeof(path), "%sr1-mod_weapon_anims319.tsv", dir);
    if (!(f = fopen(path, "rb"))) return;
    while (fgets(line, sizeof(line), f)) {
        char *slot_s = strchr(line, '\t'), *anim, *end;
        int id, slot;
        if (!slot_s) continue;
        *slot_s++ = 0;
        anim = strchr(slot_s, '\t');
        if (!anim) continue;
        *anim++ = 0;
        if ((end = strpbrk(anim, "\r\n"))) *end = 0;
        slot = atoi(slot_s);
        id = CODOL_319WeaponId(line);
        if (id > 0 && id < R319_WEAPONS && defs319[id] && slot > 0 && slot < 62 && anim[0]) {
            uint32_t p = (uint32_t)strdup(anim);
            memcpy(defs319[id] + DEF319_ANIMS + 4 * slot, &p, 4);
        }
    }
    fclose(f);
}

/* r1-mod cx_weapdefs319's r1-mod_weapdefs319_raw.bin: "R1WR", count, per weapon a 64-byte name + the client's own
 * 4,124-byte record. Native records carry every 3.19 field; the QA-layout rebuild (build_def) leaves the ~400 bytes
 * 3.19 added as zero, and each such difference from the client's prediction showed as a correction (swaps, ADS and
 * fire stuttering against QA 3.3.3.3, live 2026-11-17). Returns the number of records taken. */
static unsigned load_raw_defs(const char *dir)
{
    char path[300], name[65];
    unsigned char head[8];
    unsigned count, i, taken = 0, off;
    FILE *f;
    snprintf(path, sizeof(path), "%sr1-mod_weapdefs319_raw.bin", dir ? dir : "");
    if (!(f = fopen(path, "rb"))) return 0;
    if (fread(head, 1, 8, f) != 8 || memcmp(head, "R1WR", 4)) { fclose(f); return 0; }
    memcpy(&count, head + 4, 4);
    for (i = 0; i < count; ++i) {
        unsigned char *d = calloc(1, DEF319_SIZE);
        int id;
        if (!d) break;
        if (fread(name, 1, 64, f) != 64 || fread(d, 1, DEF319_SIZE, f) != DEF319_SIZE) { free(d); break; }
        name[64] = 0;
        id = CODOL_319WeaponId(name);
        if (id <= 0 || id >= R319_WEAPONS || id >= (int)CODOL_319_COMPOSED_FIRST) { free(d); continue; }
        for (off = 0; off + 4 <= DEF319_SIZE; off += 4) {
            uint32_t v;
            memcpy(&v, d + off, 4);
            if (is_pointer_field(off) && looks_like_client_pointer(v)) { v = (uint32_t)empty_name; memcpy(d + off, &v, 4); }
        }
        fill_anim_names(d);
        free(defs319[id]);
        defs319[id] = d;
        def_from_dump[id] = 1;
        ++taken;
    }
    fclose(f);
    return taken;
}

/* ---- 3.19 weapon records from the server's own 3.19 zones (CODOL_319ZoneWeaponRecord, codol_asset_registry.c) ----
 * The client's runtime record is the zone's 461 weapon asset as loaded (4,124 bytes), so the zone gives every field
 * the client dump did without a client running cx_weapdefs319. Pointer fields: a string field gets its text (the
 * internal name at +0, both animation-name tables, ...), any other non-null reference points at "" as the dump path
 * does, null stays null; unnamed animation slots then get "" (fill_anim_names). */
int CODOL_319ZoneWeaponRecord(const char *name, unsigned char *out, const char **strings);   /* codol_assets.h */
void Com_Printf(int channel, const char *fmt, ...);   /* qcommon_io.h, not included next to the client code */
#ifndef GLUE_CHANNEL_SERVER
#define GLUE_CHANNEL_SERVER 0xF                       /* CON_CHANNEL_SERVER */
#endif

/* sub_404100 (ability id -> ps+1448 slot) failed; the port's callers assume success. Once per id and reason. */
void CODOL_319AbilityLookupFailed(int id, int reason)
{
    static unsigned char seen[256];
    static const char *const why[] = {"no ability table", "table has too few columns", "no row for the id", "empty slot cell"};
    unsigned key = (unsigned)id & 0xFF;
    if (reason < 0 || reason > 3 || (seen[key] & (1u << reason))) return;
    seen[key] |= (unsigned char)(1u << reason);
    Com_Printf(GLUE_CHANNEL_SERVER, "3.19 PM_Weapon: ability lookup %d failed (%s); modifier skipped\n", id, why[reason]);
}
static unsigned char *zone_def(const char *name)
{
    static unsigned char raw[DEF319_SIZE];
    static const char *strings[DEF319_SIZE / 4];
    unsigned char *d;
    unsigned off;
    if (!name || CODOL_319ZoneWeaponRecord(name, raw, strings) != 1) return NULL;
    if (!(d = malloc(DEF319_SIZE))) return NULL;
    memcpy(d, raw, DEF319_SIZE);
    for (off = 0; off + 4 <= DEF319_SIZE; off += 4) {
        uint32_t v;
        if (!is_pointer_field(off)) continue;
        memcpy(&v, d + off, 4);
        if (strings[off / 4]) v = (uint32_t)strdup(strings[off / 4]);
        else if (v) v = (uint32_t)empty_name;
        memcpy(d + off, &v, 4);
    }
    fill_anim_names(d);
    return d;
}

/* zone record against the client dump, every byte outside the pointer fields: per offset how many weapons differ.
 * Two u16 arrays hold script-string ids, which the zone keeps as indices into its own string table and the client
 * turns into its global ids at load (first comparison 2026-11-17 20:23: every weapon differed there and nowhere
 * else): the hide tags (+60, 32) and the notetrack name maps (+868, 64). Neither number means anything to the
 * server's PM_Weapon, so they are left out of the comparison. */
static int zone_string_id_byte(unsigned b)
{
    /* hide tags, notetrack name maps, and three more id runs (+1252, +1284, +1380: zone 480 / client 1096 on
     * axezom_mp, zone 553 / client 2366 on aa12ss_mp) */
    return (b >= 60 && b < 124) || (b >= 868 && b < 1028) || (b >= 1092 && b < 1124) ||
           (b >= 1252 && b < 1262) || (b >= 1284 && b < 1296) || (b >= 1380 && b < 1382);
}
static unsigned short zone_diff_at[DEF319_SIZE];
static unsigned zone_compare(const unsigned char *zone, const unsigned char *dump)
{
    unsigned off, b, n = 0;
    for (off = 0; off + 4 <= DEF319_SIZE; off += 4) {
        if (is_pointer_field(off) || zone_string_id_byte(off)) continue;
        for (b = off; b < off + 4; ++b)
            if (zone[b] != dump[b]) { ++n; if (zone_diff_at[b] < 0xFFFF) ++zone_diff_at[b]; }
    }
    return n;
}

/* Fields the client fills in when it registers the weapons, by name (the zone holds no index): the ammo key (u16
 * +2028, ammo name +2024), the clip key (+2036, clip name +2032) and +2052 (name +2048, -1 when none) are the lowest
 * weapon id with the same name; the alternate-fire link (+3720) is the id of the weapon named at +3716. Checked
 * against the client dump (aa12_mp ammo 2 clip 2, csg12ssblk_mp ammo 140 clip 307 alt 140, every +2052 -1). */
#define ZONE_NAMES 4
static const unsigned short zone_name_field[ZONE_NAMES] = {2024, 2032, 2048, 3716};
static const char *zone_names[R319_WEAPONS][ZONE_NAMES];
static const char *zone_effective_name(unsigned id, unsigned k)
{
    const char *s = zone_names[id][k];
    if (s && *s) return s;
    return k < 2 ? CODOL_319WeaponName(id) : NULL;
}
static void zone_fill_indices(void)
{
    unsigned id, j, k;
    for (id = 1; id < CODOL_319_COMPOSED_FIRST && id < R319_WEAPONS; ++id) {
        unsigned char *d = defs319[id];
        int found[3] = {-1, -1, -1}, alt = 0;
        uint32_t v;
        if (!d || def_from_dump[id]) continue;
        for (k = 0; k < 3; ++k) {
            /* an empty ammo / clip name is the weapon's own name (aa12anniversarya_mp: ammo key 3, its own id);
             * +2048 has no such default (-1 on every weapon in the dump) */
            const char *want = zone_effective_name(id, k);
            if (!want) continue;
            for (j = 1; j <= id; ++j) {
                const char *have = zone_effective_name(j, k);
                if (have && !strcmp(have, want)) { found[k] = (int)j; break; }
            }
        }
        if (zone_names[id][3] && *zone_names[id][3]) alt = CODOL_319WeaponId(zone_names[id][3]);
        {
            unsigned short ammo = (unsigned short)(found[0] > 0 ? found[0] : 0);
            memcpy(d + 2028, &ammo, 2);
        }
        v = (uint32_t)(found[1] > 0 ? found[1] : 0); memcpy(d + 2036, &v, 4);
        v = (uint32_t)found[2]; memcpy(d + 2052, &v, 4);
        v = (uint32_t)(alt > 0 ? alt : 0); memcpy(d + 3720, &v, 4);
        /* the clip key as sub_42EE90 gives it: the weapon's own index unless a shared-clip flag is set (then the
         * lowest index by clip name, above) */
        if (!d[3866] && !d[3794] && !d[3792]) { v = id; memcpy(d + 2036, &v, 4); }
        /* +3892 / +3896 / +3900: the indices of the weapons named at +3880 / +3884 / +3888 (uni_gl_acr_mp: 384
         * frag_grenade_mp, 369 ...; the zone holds 0) */
        for (k = 0; k < 3; ++k) {
            uint32_t p;
            int w = 0;
            memcpy(&p, d + 3880 + 4 * k, 4);
            if (p && p != (uint32_t)empty_name && *(const char *)p) w = CODOL_319WeaponId((const char *)p);
            v = (uint32_t)(w > 0 ? w : 0);
            memcpy(d + 3892 + 4 * k, &v, 4);
        }
    }
    /* an alternate-fire weapon shares the clip key of the gun that links it (client dump: ak47ssaltfire_mp 105 has
     * 104, altfirecsg12ssblk_mp 140 has csg12ssblk_mp's 307); the lowest such gun when several link the same one */
    for (id = CODOL_319_COMPOSED_FIRST - 1; id >= 1; --id) {
        unsigned char *d = defs319[id];
        uint32_t alt_id, clip;
        if (!d || def_from_dump[id]) continue;
        memcpy(&alt_id, d + 3720, 4);
        if (!alt_id || alt_id == id || alt_id >= CODOL_319_COMPOSED_FIRST || !defs319[alt_id] || def_from_dump[alt_id]) continue;
        memcpy(&clip, d + 2036, 4);
        memcpy(defs319[alt_id] + 2036, &clip, 4);
    }
    /* sub_42EE90: no clip at all (-1) when +2020 is set, unless the weapon is an alternate fire (+1416 == 3):
     * melee weapons (bonesaw_mp, chainsword_mp, cnsword_mp in the client dump) */
    for (id = 1; id < CODOL_319_COMPOSED_FIRST && id < R319_WEAPONS; ++id) {
        unsigned char *d = defs319[id];
        int type;
        if (!d || def_from_dump[id]) continue;
        memcpy(&type, d + 1416, 4);
        if (d[2020] && type != 3) { uint32_t none = UINT32_MAX; memcpy(d + 2036, &none, 4); }
    }
}

static void load_zone_defs(void)
{
    unsigned id, compared = 0, differing = 0, taken = 0, shown = 0, b;
    static unsigned char *dump_copy[R319_WEAPONS];
    memset(zone_diff_at, 0, sizeof(zone_diff_at));
    memset(zone_names, 0, sizeof(zone_names));
    for (id = 1; id < CODOL_319_COMPOSED_FIRST && id < R319_WEAPONS; ++id) {
        const char *name = CODOL_319WeaponName(id);
        unsigned char *d = zone_def(name);
        unsigned k;
        if (!d) continue;
        for (k = 0; k < ZONE_NAMES; ++k) {
            uint32_t p;
            memcpy(&p, d + zone_name_field[k], 4);
            zone_names[id][k] = p && p != (uint32_t)empty_name ? (const char *)p : NULL;
        }
        if (def_from_dump[id] && defs319[id]) { dump_copy[id] = defs319[id]; defs319[id] = NULL; }
        else free(defs319[id]);
        defs319[id] = d;
        def_from_dump[id] = 0;
        ++taken;
    }
    zone_fill_indices();
    for (id = 1; id < CODOL_319_COMPOSED_FIRST && id < R319_WEAPONS; ++id) {
        const char *name = CODOL_319WeaponName(id);
        unsigned char *d = defs319[id];
        if (!dump_copy[id]) continue;
        if (d && !def_from_dump[id]) {
            unsigned n = zone_compare(d, dump_copy[id]);
            ++compared;
            if (n) {
                ++differing;
                if (shown < 8) {
                    unsigned off, at = 0;
                    ++shown;
                    for (off = 0; off < DEF319_SIZE; ++off)
                        if (!is_pointer_field(off & ~3u) && !zone_string_id_byte(off) && d[off] != dump_copy[id][off]) { at = off & ~3u; break; }
                    Com_Printf(GLUE_CHANNEL_SERVER, "3.19 PM_Weapon: zone record of %d %s differs from the client dump in %u byte(s), first +%u zone 0x%08x dump 0x%08x\n",
                               id, name, n, at, *(const uint32_t *)(d + at), *(const uint32_t *)(dump_copy[id] + at));
                }
            }
        }
        free(dump_copy[id]);
        dump_copy[id] = NULL;
    }
    defs_zone = taken;
    Com_Printf(GLUE_CHANNEL_SERVER, "3.19 PM_Weapon: %u weapon definitions from the 3.19 zones; %u compared with the client dump, %u differ\n",
               taken, compared, differing);
    if (differing) {
        /* runs of differing bytes as +first..last:most weapons */
        char line[900];
        int len = 0;
        for (b = 0; b < DEF319_SIZE && len < (int)sizeof(line) - 32; ++b) {
            unsigned e = b, most = 0;
            if (!zone_diff_at[b]) continue;
            while (e < DEF319_SIZE && zone_diff_at[e]) { if (zone_diff_at[e] > most) most = zone_diff_at[e]; ++e; }
            len += snprintf(line + len, sizeof(line) - len, " +%u..%u:%u", b, e - 1, most);
            b = e;
        }
        Com_Printf(GLUE_CHANNEL_SERVER, "3.19 PM_Weapon: differing bytes (+first..last:weapons):%s\n", line);
    }
}

void CODOL_319PmWeaponLoadDefs(const char *dir)
{
    unsigned id, c, raw;
    snprintf(att_dir, sizeof(att_dir), "%s", dir ? dir : "");
    defs_loaded = 0;
    if (!defs319[0]) defs319[0] = calloc(1, DEF319_SIZE);
    if (defs319[0]) fill_anim_names(defs319[0]);   /* the record of every weapon without one of its own */
    for (id = 1; id < CODOL_319_COMPOSED_FIRST && id < R319_WEAPONS; ++id) {
        const char *name = CODOL_319WeaponName(id);
        const unsigned char *qa = name ? CODOL_319WeaponRecord(name) : NULL;
        if (!qa) continue;
        free(defs319[id]);
        defs319[id] = build_def(qa);
        if (defs319[id]) ++defs_loaded;
    }
    /* the client's own records replace the rebuilt ones wherever the raw dump has them */
    raw = load_raw_defs(dir);
    defs_raw = raw;
    /* the server's own 3.19 zones replace both wherever they hold the weapon; the dump stays the fallback */
    load_zone_defs();
    defs_loaded = 0;
    for (id = 1; id < R319_WEAPONS; ++id) if (defs319[id]) ++defs_loaded;
    for (c = 0; c < CODOL_319ComposedCount(); ++c) {
        const char *text = CODOL_319ComposedText(c);
        unsigned base = 0, slot = CODOL_319_COMPOSED_FIRST + c;
        if (text && sscanf(text, "** %u", &base) == 1 && base < R319_WEAPONS && slot < R319_WEAPONS)
            defs319[slot] = defs319[base];
    }
    if (dir) load_anim_names(dir);
    for (id = 0; id < R319_WEAPONS; ++id)
        r319_dword_1988B50[id] = (int)(defs319[id] ? defs319[id] : defs319[0]);
    r319_dword_827F738 = R319_WEAPONS - 1;
}

/* ---- attachment overrides (3.19 sub_42E520 / sub_42E3F0 / sub_42DD70), from r1-mod cx_attach319 ----
 * Per (base gun, part slot) a block of 12-byte entries: +0 type, +1 op, +4 u16 field offset in the definition,
 * +8 value (a float; an int / bool / byte for some types). A composed gun is its base record with every part's
 * entries applied: ops 0..5 grouped per field (sub_42E3F0), then ops 6..9 in (field, op) order. Numeric types only:
 * strings and assets (0..3, 0xA..0xF, '(' ...) are the client's own concern. */
typedef struct { unsigned short weapon, slot; unsigned count; unsigned char *entries; } att_block_t;
static att_block_t *att;
static unsigned att_count, att_default_count;
static unsigned char *att_default;
static int att_tried;


void Com_Printf(int channel, const char *fmt, ...);   /* qcommon_io.h, not included next to the client code */
#define GLUE_CHANNEL_SERVER 0xF                       /* CON_CHANNEL_SERVER */

static void load_attach(void)
{
    char path[300];
    unsigned char head[4];
    FILE *f;
    unsigned cap = 0;
    att_tried = 1;
    snprintf(path, sizeof(path), "%sr1-mod_attach319.bin", att_dir);
    if (!(f = fopen(path, "rb"))) return;
    if (fread(head, 1, 4, f) != 4 || memcmp(head, "R1AT", 4) || fread(&att_default_count, 4, 1, f) != 1 ||
        att_default_count > 512) { fclose(f); att_default_count = 0; return; }
    att_default = malloc(12 * att_default_count + 1);
    if (!att_default || fread(att_default, 12, att_default_count, f) != att_default_count) att_default_count = 0;
    for (;;) {
        unsigned short w, slot;
        unsigned count;
        if (fread(&w, 2, 1, f) != 1 || !w || fread(&slot, 2, 1, f) != 1 || fread(&count, 4, 1, f) != 1 || count > 512) break;
        if (att_count == cap) {
            att_block_t *grown = realloc(att, (cap = cap ? 2 * cap : 1024) * sizeof(*att));
            if (!grown) break;
            att = grown;
        }
        att[att_count].weapon = w; att[att_count].slot = slot; att[att_count].count = count;
        att[att_count].entries = malloc(12 * count + 1);
        if (!att[att_count].entries || fread(att[att_count].entries, 12, count, f) != count) break;
        ++att_count;
    }
    fclose(f);
}

typedef struct { unsigned offset, op; const unsigned char *e; } att_entry_t;

static int att_cmp(const void *a, const void *b)
{
    const att_entry_t *x = a, *y = b;
    if (x->offset != y->offset) return (int)x->offset - (int)y->offset;
    return (int)x->op - (int)y->op;
}

static float op_apply(unsigned op, float base, float current, float value)
{
    switch (op) {   /* sub_42DC60 / sub_42DCF0 */
    case 7: return current + value;
    case 8: return base * value + current;
    case 9: return current * value;
    default: return value;
    }
}

/* sub_42DD70 for the numeric types: def is the copy, base the base gun's record */
static void att_apply_one(unsigned char *def, const unsigned char *base, const unsigned char *e)
{
    unsigned type = e[0], op = e[1], off = (unsigned)e[4] | (unsigned)e[5] << 8;
    float value, fb, fc;
    int ib, ic, iv;
    memcpy(&value, e + 8, 4);
    if (off + 4 > DEF319_SIZE) return;
    switch (type) {
    case 4:   /* int */
        memcpy(&ib, base + off, 4); memcpy(&ic, def + off, 4);
        iv = (int)op_apply(op, (float)ib, (float)ic, value); memcpy(def + off, &iv, 4);
        break;
    case 5:   /* byte, written as four copies (16843009 * byte) */
        iv = 16843009 * e[8]; memcpy(def + off, &iv, 4);
        break;
    case 6:   /* bool */
        memcpy(&iv, e + 8, 4); def[off] = iv != 0;
        break;
    case 7:   /* float */
        memcpy(&fb, base + off, 4); memcpy(&fc, def + off, 4);
        fc = op_apply(op, fb, fc, value); memcpy(def + off, &fc, 4);
        break;
    case 8:   /* float in 17.6 units unless the op scales */
        if (op != 8 && op != 9) value *= 17.6f;
        memcpy(&fb, base + off, 4); memcpy(&fc, def + off, 4);
        fc = op_apply(op, fb, fc, value); memcpy(def + off, &fc, 4);
        break;
    case 16: case 17: case 18: case 19: case 20: case 32: case 39:
        /* enum fields, set outright (op 6): +1416 / +1420 / +1424 / +1432 (fire type) / +2348 (the scope's zoom mode:
         * the CheyTac's sco_default sets 1, and without it the server ran another ADS branch than the client,
         * no hardscope) / +3692 / +3700. Skipped before, so no attachment changed scope or fire mode (2026-11-17). */
        memcpy(&iv, e + 8, 4); memcpy(def + off, &iv, 4);
        break;
    case 9:   /* milliseconds given in seconds unless the op scales */
        if (op != 8 && op != 9) value *= 1000.0f;
        memcpy(&ib, base + off, 4); memcpy(&ic, def + off, 4);
        iv = (int)op_apply(op, (float)ib, (float)ic, value); memcpy(def + off, &iv, 4);
        break;
    default:
        break;
    }
}

static const att_block_t *att_find(unsigned weapon, unsigned slot)
{
    unsigned i;
    for (i = 0; i < att_count; ++i) if (att[i].weapon == weapon && att[i].slot == slot) return &att[i];
    return NULL;
}

/* returns how many entries were applied */
/* set by apply_attachments when a part overrides the clip name (+2032): the composed gun then keeps a clip of its
 * own (the client's lowest-index-by-clip-name rule finds no earlier weapon with that name) */
static int att_renames_clip;
static unsigned apply_attachments(unsigned char *def, const unsigned char *base, unsigned base_id,
                                  const unsigned *slots, unsigned nslots)
{
    att_entry_t a[512], b[512];
    unsigned na = 0, nb = 0, i, k, applied = 0;
    if (!att_count && !att_default_count) return 0;
    for (k = 0; k < nslots; ++k) {
        const att_block_t *blk = att_find(base_id, slots[k]);
        unsigned count = blk ? blk->count : att_default_count;
        const unsigned char *entries = blk ? blk->entries : att_default;
        for (i = 0; i < count && entries; ++i) {
            const unsigned char *e = entries + 12 * i;
            att_entry_t x;
            x.offset = (unsigned)e[4] | (unsigned)e[5] << 8; x.op = e[1]; x.e = e;
            if (x.offset == 2032) att_renames_clip = 1;
            if (x.op >= 6 && x.op <= 9) { if (nb < 512) b[nb++] = x; }
            else if (na < 512) a[na++] = x;
        }
    }
    qsort(a, na, sizeof(a[0]), att_cmp);
    for (i = 0; i < na;) {
        unsigned end = i + 1, v = i;
        while (end < na && a[end].offset == a[i].offset) ++end;
        if (a[i].op <= 2) {           /* sub_42E3F0: a plain group applies its first entry only */
            att_apply_one(def, base, a[i].e); ++applied;
        } else {
            if (a[v].op == 3) { att_apply_one(def, base, a[v].e); ++applied; ++v; }
            while (v < end && a[v].op == 3) ++v;
            while (v < end && a[v].op == 4) { att_apply_one(def, base, a[v].e); ++applied; ++v; }
            for (; v < end; ++v) { att_apply_one(def, base, a[v].e); ++applied; }
        }
        i = end;
    }
    qsort(b, nb, sizeof(b[0]), att_cmp);
    for (i = 0; i < nb; ++i) { att_apply_one(def, base, b[i].e); ++applied; }
    return applied;
}

/* A composed weapon (ids from CODOL_319_COMPOSED_FIRST) appears during the match, after the definitions were
 * loaded, and had the empty record: the 3.19 code ran a composed Liberty / CheyTac on a blank weapon (live
 * 2026-11-17). "*<tag> <base> ..." / "** <base> ..." takes its base gun's record (parts not applied); a reserved
 * slot (empty text, the client's own composition of the gun before it's alternate fire) takes the record of the
 * gun's "altfire<name>" weapon. 1 when the id now has a record of its own. */
/* The override file may only appear mid-match (r1-mod cx_attach319 runs in a match): look for it every few seconds
 * until it loads, then drop every composed record so each is rebuilt with its parts' overrides. */
static void attach_poll(void)
{
    static int last;
    int now = (int)clock() / (CLOCKS_PER_SEC / 1000 ? CLOCKS_PER_SEC / 1000 : 1);
    unsigned id;
    if (att_count || att_default_count) return;
    if (att_tried && now - last < 5000) return;
    last = now;
    load_attach();
    if (!att_count && !att_default_count) return;
    Com_Printf(GLUE_CHANNEL_SERVER, "3.19 PM_Weapon: %u attachment override block(s) loaded; composed weapons rebuilt\n", att_count);
    for (id = CODOL_319_COMPOSED_FIRST; id < R319_WEAPONS; ++id)
        if (defs319[id]) {
            free(defs319[id]);
            defs319[id] = NULL;
            r319_dword_1988B50[id] = (int)defs319[0];
        }
}

/* The client's part slot of the part on base gun `weapon` whose override writes record offset `offset` (r1-mod
 * cx_attach319 dump, keyed by the client's own slots), 0 when none. The akimbo part (+3820) is one per gun; its slot
 * is not always the name's hash: cqc_akimbomagnumgold hashes to 1684 (taken by mag_fastakak47puppy) and the client
 * placed it at 1970. */
int CODOL_319AttachSlotSetting(unsigned weapon, unsigned offset)
{
    unsigned i, k;
    attach_poll();
    for (i = 0; i < att_count; ++i) {
        if (att[i].weapon != weapon) continue;
        for (k = 0; k < att[i].count; ++k)
            if (((unsigned)att[i].entries[12 * k + 4] | (unsigned)att[i].entries[12 * k + 5] << 8) == offset)
                return (int)att[i].slot;
    }
    return 0;
}

/* The alternate-fire link (+3720) of a record: the client names a gun's alternate fire either as its own composed
 * slot or as the plain "altfire<name>" weapon, and 3.19's PM_Weapon only switches to the one the held gun links
 * (live 2026-11-17: the client asked for 142 while holding composed 1231, linked to 1232, and raised weapon 0). */
void CODOL_319PmWeaponSetAltLink(int id, int link)
{
    if (id > 0 && id < R319_WEAPONS && defs319[id] && defs319[id] != defs319[0])
        memcpy(defs319[id] + DEF319_ALT_LINK, &link, 4);
}

/* Records built for composed numbers (ids from the first composed slot at the time) */
static unsigned char def_is_composed[R319_WEAPONS];
static unsigned composed_defs_generation;
/* The composed table starts over when the first composed slot moves (codol_319_csmap.c): a record built for a number
 * belongs to the text that had it then, so free them all; they are rebuilt from the new table on first use. */
static void composed_defs_sync(void)
{
    unsigned id, gen = CODOL_319ComposedGeneration();
    if (gen == composed_defs_generation) return;
    composed_defs_generation = gen;
    for (id = 1; id < R319_WEAPONS; ++id)
        if (def_is_composed[id]) {
            if (defs319[id]) free(defs319[id]);
            defs319[id] = NULL;
            r319_dword_1988B50[id] = (int)defs319[0];
            def_is_composed[id] = 0;
        }
}

int CODOL_319PmWeaponEnsureDef(int id)
{
    composed_defs_sync();
    attach_poll();
    const char *text, *gun;
    char tag[16], alt[96];
    unsigned base = 0;
    int target = 0;
    if (id < (int)CODOL_319_COMPOSED_FIRST || id >= R319_WEAPONS) return id > 0 && id < R319_WEAPONS && defs319[id];
    if (defs319[id]) return 1;
    text = CODOL_319ComposedText((unsigned)(id - CODOL_319_COMPOSED_FIRST));
    if (!text) return 0;
    if (text[0]) {
        if (sscanf(text, "%15s %u", tag, &base) == 2 && base > 0 && base < CODOL_319_COMPOSED_FIRST) target = (int)base;
    } else if (id > (int)CODOL_319_COMPOSED_FIRST) {
        const char *parent = CODOL_319ComposedText((unsigned)(id - 1 - CODOL_319_COMPOSED_FIRST));
        if (parent && sscanf(parent, "%15s %u", tag, &base) == 2 && (gun = CODOL_319WeaponName(base)) != NULL) {
            snprintf(alt, sizeof(alt), "altfire%s", gun);
            target = CODOL_319WeaponId(alt);
        }
    }
    if (target <= 0 || target >= R319_WEAPONS || !defs319[target]) return 0;
    /* a record of its own (the attachment overrides change it per composition), with the alternate-fire link
     * (+3720, v1[930] set by registration, sub_42EF60) in composed numbers: the gun names its reserved alt slot,
     * the alt names its gun. A shared base record kept the plain link (309's alt 142) and every alt switch of a
     * composed Liberty raised weapon 0 (live 2026-11-17). */
    {
        unsigned char *copy = malloc(DEF319_SIZE);
        int link = 0;
        const char *next;
        if (!copy) return 0;
        memcpy(copy, defs319[target], DEF319_SIZE);
        if (text[0]) {
            next = CODOL_319ComposedText((unsigned)(id + 1 - CODOL_319_COMPOSED_FIRST));
            if (next && !next[0]) link = id + 1;
        } else {
            link = id - 1;
        }
        if (text[0]) {
            /* "*<tag> <base> <flag> <int> <part slot>..." (sub_431810): the parts' attachment overrides */
            unsigned slots[32], nslots = 0, field = 0, applied;
            const char *c = text;
            while (*c && nslots < 32) {
                while (*c == ' ') ++c;
                if (!*c) break;
                if (field >= 4) slots[nslots++] = (unsigned)strtoul(c, NULL, 10);
                while (*c && *c != ' ') ++c;
                ++field;
            }
            att_renames_clip = 0;
            applied = apply_attachments(copy, defs319[target], (unsigned)target, slots, nslots);
            if (nslots)
                Com_Printf(GLUE_CHANNEL_SERVER, "3.19 PM_Weapon: composed weapon %d (%s) built from %d, %u part(s), %u override(s)\n",
                           id, text, target, nslots, applied);
        }
        if (link) memcpy(copy + DEF319_ALT_LINK, &link, 4);
        {
            /* the clip key the client gives this registration (sub_42EE90): -1 for the kinds that keep none, the
             * shared key when the clip is shared by name (+3794 / +3792: the base gun's, registered earlier), else
             * the weapon's own index. The ammo key (+2028) of a composed gun is its base gun's (sub_42EC80), which the
             * copy already holds. The base's clip key left on the copy made the composed CheyTac's clip record
             * vanish every other frame: endless reloads from empty (live 2026-11-17). */
            int clip_key;
            memcpy(&clip_key, copy + 2036, 4);
            if (!(copy[2020] == 0 || *(const int *)(copy + 1416) == 3)) clip_key = -1;
            else if (!copy[3866] && !copy[3794] && !copy[3792]) clip_key = id;
            else if (text[0] && att_renames_clip) clip_key = id;   /* a part renamed the clip (1238 live: 299 -> 1238) */
            if (!text[0] && link > 0) {
                /* a composed gun's alternate fire whose plain alt shares the plain gun's clip (142's key is 309, the
                 * Liberty itself): the client's lowest-index-by-clip-name rule lands on the composed gun (1228), so
                 * the alt fires from the gun's own magazine (client dump vs server dump, 2026-11-17) */
                const char *parent = CODOL_319ComposedText((unsigned)(link - CODOL_319_COMPOSED_FIRST));
                int plain_key;
                memcpy(&plain_key, defs319[target] + 2036, 4);
                if (parent && sscanf(parent, "%15s %u", tag, &base) == 2 && plain_key == (int)base) clip_key = link;
            }
            memcpy(copy + 2036, &clip_key, 4);
        }
        defs319[id] = copy;
        def_is_composed[id] = 1;
    }
    r319_dword_1988B50[id] = (int)defs319[id];
    return 1;
}
#endif /* CODOL_SERVER */
unsigned CODOL_319PmWeaponDefsLoaded(void) { return defs_loaded; }
unsigned CODOL_319PmWeaponDefsNative(void) { return defs_raw; }
const unsigned char *CODOL_319PmWeaponDef(int id) { return id > 0 && id < R319_WEAPONS ? defs319[id] : NULL; }

static int initialized;
static void init(void)
{
    if (!defs319[0]) defs319[0] = calloc(1, DEF319_SIZE);   /* weapon 0: an empty record, never a null pointer */
    {
        unsigned i;
        for (i = 0; i < R319_WEAPONS; ++i) r319_flt_19DE0C0[3 * i] = 1.0f;   /* sub_432130's default */
    }
    r319_dword_1974518 = dvar_cell(0, 1);   /* "2332" bool, default 1 */
    r319_dword_19745A0 = dvar_cell(1, 0);
    r319_dword_19759E0 = dvar_cell(2, 0);
    r319_dword_1975A04 = dvar_cell(3, 0);
    r319_dword_1975A20 = dvar_cell(4, 0);   /* camera_thirdPerson 0 */
    /* the client's own registered defaults (3.19 sub_40E570 / sub_40FAF0); 0 here ran other branches than the
     * client predicts with (2026-11-17): "210" 250.0 (the ADS fraction's rate in one mode: 0 made it jump),
     * "3356" bool 1 (rounds per action for fire types 4..6), "168" 110.0 (a threshold choosing player anims 153..155) */
    r319_dword_1975B6C = dvar_cellf(5, 250.0f);
    r319_dword_1975B78 = dvar_cell(6, 1);
    r319_dword_197823C = dvar_cell(7, 0);
    r319_dword_1978294 = dvar_cellf(8, 110.0f);
    r319_dword_32A78C0 = dvar_cell(9, 0);
    r319_dword_19782E8 = dvar_cell(10, 0);   /* turret ADS (PM_IsAdsAllowed on a turret), set from the engine per run */
    gametype_dvar.value.s = "dm";
    r319_dword_827F730 = (int)level_state;
    r319_dword_827F734 = (int)anim_table;
    r319_dword_E60B74 = r319_dword_E60B78 = 0;
    initialized = 1;
}

void *CODOL_319PmWeaponHandlerTable(void) { return r319_handler_table; }
unsigned char *CODOL_319PmWeaponAnimTable(void) { return anim_table; }   /* 104-byte records, count at +0x1A000 */

/* The level's game-mode bytes as the 3.19 client derives them from the gametype at every gamestate (sub_514E70,
 * called from 0x5154D6; cg+0x180C1C = level_state+717596): PM_Weapon branches on 1, 2, 3, 5, 7, 8, 9 and 12, the
 * coop flag (+717599) gates other rules, and sub_418A80 reads g_gametype itself. Comparisons are case-insensitive
 * prefixes of the given length (sub_7745E0); "td" is an exact match. The server held "dm" and 0, right for standard
 * modes only. +717597 (clash sub-mode, sub_775D40) stays 0; 13 (a low-gravity lobby mode) is not chosen by name. */
static int prefix(const char *s, const char *p, size_t n)
{
    size_t len = strlen(p) + 1;
    if (n > len) n = len;
    return s && _strnicmp(s, p, n) == 0;
}
static int is_zombie_mode(const char *g)   /* sub_775B20 */
{
    return prefix(g, "zarena", 6) || prefix(g, "zsurv", 5) || prefix(g, "zchamp", 6) || prefix(g, "zhunt", 5) ||
           prefix(g, "td", (size_t)-1);
}
static int is_coop_gametype(const char *g)   /* client sub_775AD0 */
{
    return g && (prefix(g, "coop", 4) || prefix(g, "zm", 2) || is_zombie_mode(g));
}
void CODOL_319PmWeaponSetGameMode(const char *gametype, const char *mapname)
{
    static char last_g[64], last_m[64];
    static int set;
    unsigned char mode;
    const char *g = gametype ? gametype : "", *m = mapname ? mapname : "";
    if (!initialized) init();
    if (set && !strcmp(last_g, g) && !strcmp(last_m, m)) return;
    set = 1;
    snprintf(last_g, sizeof(last_g), "%s", g);
    snprintf(last_m, sizeof(last_m), "%s", m);
    if (prefix(g, "asym", 4) || prefix(g, "borg", 4)) mode = 1;
    else if (prefix(g, "clash", 5)) mode = 2;
    else if (*g && prefix(g, "spy", 3)) mode = 3;
    else if (*g && prefix(g, "chicken", 7)) mode = 4;
    else if (prefix(g, "zhunt", 5)) mode = 9;
    else if (prefix(g, "td", (size_t)-1)) mode = 12;
    else if (prefix(g, "nftbl", 5)) mode = 10;
    else if (*g && prefix(g, "vip", 3)) mode = 11;
    else if (prefix(g, "dmz", 3) || prefix(g, "tdmz", 4)) mode = 8;
    else if (is_zombie_mode(g)) mode = 5;
    else if (prefix(g, "dm", 2) || prefix(g, "oic", 3) || prefix(g, "gun", 3) || prefix(g, "sas", 3) ||
             prefix(g, "jugg", 4)) mode = 6;
    else if (prefix(m, "mp_shootingrange", 16) || prefix(m, "mp_cqbtraining", 14) ||
             prefix(m, "mp_trainingground", 17) || prefix(m, "coop_train_mp_firingrange", 25)) mode = 7;
    else mode = 0;
    level_state[717596] = mode;
    level_state[717597] = 0;
    level_state[717599] = is_coop_gametype(g) ? 1 : 0;
    gametype_dvar.value.s = last_g;
}

static int now_ms;
void CODOL_319PmWeaponSetTime(int ms) { now_ms = ms; }
int CODOL_319PmWeaponTime(void) { return now_ms; }

int CODOL_319TraceAdsOn(void);
void CODOL_319TraceAdsLine(const char *fmt, ...);
int CODOL_319PmWeaponRun(void *pm, void *pml)
{
    if (!initialized) init();
    last_error[0] = 0;
    in_frame = 1;
    if (setjmp(frame_exit)) { in_frame = 0; return 0; }
    /* 3.19's PM_UpdateAimDownSightFlag (0x421DE0, with PM_IsAdsAllowed 0x421C60): the block's ADS bit (pm_flags
     * 0x10) by the client's own rules, as its pmove sets it before PM_Weapon. The bit used to come in from the
     * engine, whose rule could not classify a 3.19 drop and held ADS through weapon swaps (server ADS 1.0 while
     * the client lerped out: the FOV jumps on swaps, prediction log 2026-11-17). */
    dvars[10].value.i = CODOL_TurretAdsAllowed();
    {
        /* codol_319TraceAds 1: around a reload (states 7..12), the block's ADS inputs and result per command (the
         * post-reload ADS stutter, 2026-11-25) */
        unsigned char *ps = *(unsigned char **)pm;
        int st0 = *(int *)(ps + 716), t0 = *(int *)(ps + 704);
        float a0 = *(float *)(ps + 1028);
        float s0 = *(float *)(ps + 1032);
        r319_sub_421DE0((int)pm);
        {
            unsigned flags = *(unsigned *)(ps + 12);
            r319_sub_42B4E0((int *)pm, (int)pml);
            {
                /* codol_319TraceAds 2: every 100th command the block's aim spread before / after the frame (prone checks) */
                static int calls[64];
                int c = *(int *)(ps + 344), now = *(int *)(ps + 0);
                if (CODOL_319TraceAdsOn() == 2 && c >= 0 && c < 64 && ++calls[c] % 100 == 0) {
                    CODOL_319TraceAdsLine("3.19 spread: client %d time %d pmf 0x%x state %d spread %.1f->%.1f ads %.3f\n",
                                          c, now, flags, *(int *)(ps + 716), s0, *(float *)(ps + 1032), *(float *)(ps + 1028));
                }
            }
            if (CODOL_319TraceAdsOn() && ((st0 >= 7 && st0 <= 12) || (*(int *)(ps + 716) >= 7 && *(int *)(ps + 716) <= 12)))
                CODOL_319TraceAdsLine("3.19 ads: client %d msec %d state %d->%d time %d->%d pmf 0x%x ads %.3f->%.3f weapon %d trans %d flags %d %d %d wflags 0x%x\n",
                           *(int *)(ps + 344), *(int *)((unsigned char *)pml + 40), st0, *(int *)(ps + 716), t0,
                           *(int *)(ps + 704), flags, a0, *(float *)(ps + 1028), *(int *)(ps + 1016), r319_dword_1988B50[*(int *)(ps + 1016)] ? *(int *)(r319_dword_1988B50[*(int *)(ps + 1016)] + 3216) : -1, r319_dword_1988B50[*(int *)(ps + 1016)] ? *(unsigned char *)(r319_dword_1988B50[*(int *)(ps + 1016)] + 3806) : -1, r319_dword_1988B50[*(int *)(ps + 1016)] ? *(unsigned char *)(r319_dword_1988B50[*(int *)(ps + 1016)] + 3808) : -1, r319_dword_1988B50[*(int *)(ps + 1016)] ? *(unsigned char *)(r319_dword_1988B50[*(int *)(ps + 1016)] + 3824) : -1, *(unsigned *)(ps + 1024));
        }
    }
    in_frame = 0;
    return 1;
}

#ifdef CODOL_SSP
/* make CODOL_SSP=1 only: a stack canary in the ported 3.19 weapon code failed. Name the function (its return site)
 * and the 3.19 weapon held, then fault so the crash catcher records the stack (akimbo switch, 2026-11-25). */
void __stack_chk_fail(void)
{
    void *at = __builtin_return_address(0);
    fprintf(stderr, "SSP: stack canary failed, return site %p\n", at);
    fflush(stderr);
    {
        FILE *f = fopen("ssp_hit.txt", "a");
        if (f) { fprintf(f, "SSP: stack canary failed, return site %p\n", at); fclose(f); }
    }
    *(volatile int *)0 = 0x55505353;
    for (;;) {}
}
#endif
