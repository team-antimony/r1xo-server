/* CoD Online 3.19.26.22 configstring numbering; see codol_319_csmap.h.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_319_csmap.h"
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef CODOL_SERVER
#include "cvar.h"
#include "qcommon_io.h"
#endif

/* 3.19 CL_ConfigstringModified / sub_514880 treat a slot as a net-const when its category is below 23 and not 21
 * (codinfovalue_dvar); 255 = free. */
#ifdef CODOL_SERVER
#include <time.h>
#include <sys/stat.h>

/* A table file's change check, at most once every 5 s per caller. These lookups run for every weapon of every
 * player on every command; a stat() of the file on each call cost ~1.5 ms a command and held a 20 Hz server at
 * ~8 frames a second with one 3.19 player (live 2026-11-17). */
static int reload_check_due(time_t *last)
{
    time_t now = time(NULL);
    if (*last && now - *last < 5) return 0;
    *last = now;
    return 1;
}
static unsigned char types[CODOL_319_MAX_CONFIGSTRINGS];
static int types_state; /* 0 not tried, 1 loaded, -1 unavailable (tried again after a few seconds: r1-mod writes
                         * the file when a 3.19 client first parses a gamestate, so it can appear mid-run) */
static time_t types_tried;
static time_t types_mtime; /* the loaded file's; r1-mod rewrites it whenever the client builds its tables */
static char types_path[260];
#endif

static const unsigned char *load_types(void)
{
#ifdef CODOL_SERVER
    const cvar_t *path = Cvar_FindVar("codol_319TypesPath");
    const char *want = path ? path->string : "";
    if (strcmp(want, types_path)) {
        strncpy(types_path, want, sizeof(types_path) - 1);
        types_path[sizeof(types_path) - 1] = 0;
        types_state = 0;
    }
    if (types_state > 0 && time(NULL) - types_tried >= 5) {
        struct stat st;
        types_tried = time(NULL);
        if (!stat(want, &st) && st.st_mtime != types_mtime) types_state = 0;
    }
    if (types_state == 0 || (types_state < 0 && want[0] && time(NULL) - types_tried >= 5)) {
        /* The client builds the table at every join from the net-const assets it has loaded then, and the result
         * moves from join to join (5577..5621 strings and four checksums in four joins on one map, 2026-11-16).
         * A reloaded file is merged into the slots already held: a slot that was a net-const in any build stays
         * one, so a slot is sent only when no build so far has claimed it. */
        static unsigned char fresh[CODOL_319_MAX_CONFIGSTRINGS];
        struct stat st;
        FILE *file = want[0] ? fopen(want, "rb") : NULL;
        size_t n = file ? fread(fresh, 1, sizeof(fresh), file) : 0, k;
        int first = types_state == 0, had = types_mtime != 0;
        if (file) fclose(file);
        types_tried = time(NULL);
        if (n == sizeof(fresh))
            for (k = 0; k < sizeof(types); ++k)
                if (!had || !(types[k] < 23 && types[k] != 21)) types[k] = fresh[k];
        types_state = n == sizeof(types) || had ? 1 : -1;
        if (n == sizeof(fresh)) types_mtime = !stat(want, &st) ? st.st_mtime : 1;
        if (types_state < 0 && first)
            Com_PrintWarning(CON_CHANNEL_SERVER, "3.19 configstrings: no codol_319TypesPath types (%s); every mapped "
                "slot is sent, and a slot 3.19 holds as a net-const ends the client's join\n",
                want[0] ? want : "not set");
        else if (types_state > 0)
            Com_Printf(CON_CHANNEL_SERVER, "3.19 configstrings: net-const types loaded from %s\n", want);
    }
    return types_state > 0 ? types : NULL;
#else
    return NULL;
#endif
}

/* 3.19's menus are net-consts: the client's own list at 4808.. (r1-mod_ncs319.tsv rows "<index>\tmnu\t<name>\t
 * <asset>", e.g. 4808 ac130timer .. 4843 vip_vote_info). Its q/u/v menu commands take n for slot 4808 + n
 * (cgame 'v' sub_610FE0: n <= 63, CL_GetConfigString(4808 + n)), where QA reads its own dynamic slot 4291 + n, so a
 * QA menu number names some other 3.19 menu (it closed sdp_purchase, whose Scaleform movie is not loaded, and the
 * client crashed at 0x6F7E3D). Menus are looked up by name in the file next to codol_319TypesPath. */
#define CODOL_319_MENU_BASE 4808
#define CODOL_319_MENUS 64
/* Weapons likewise: 3.19's weapon n is configstring 5960 + n (cgame sub_612640, sub_59B560; QA 5443 + n), all of
 * them net-consts (5961 defaultweapon_mp .. 7183 on mp_killhouse_sh), so a QA weapon number is some other 3.19
 * weapon: the player was given a smoke-grenade projectile and dropped with "1073 tag_weapon
 * projectile_us_smoke_grenade". Weapons are named both ways by name. */
#define CODOL_319_WEAPON_BASE 5960
#define CODOL_319_WEAPONS 2048
#define CODOL_319_MODEL_BASE 2568
#define CODOL_319_MODELS 1024
/* 3.19 HUD materials: QA 4355 + 517, net-consts 4873..5300 (damage_feedback 5010, the _headshot markers beside it) */
#define CODOL_319_MATERIAL_BASE 4872
#define CODOL_319_MATERIALS 1024
/* effects: 3.19's effect n is configstring 4136 + n (QA 3619 + n); net-consts 4137 .. 4362 on mp_killhouse_sh */
#define CODOL_319_EFFECT_BASE 4136
#define CODOL_319_EFFECTS 512
#ifdef CODOL_SERVER
static char effect_names[CODOL_319_EFFECTS][64];
static char menu_names[CODOL_319_MENUS][64];
static char weapon_names[CODOL_319_WEAPONS][48];
static char model_names[CODOL_319_MODELS][64];
static char material_names[CODOL_319_MATERIALS][64];
static void ncs_load(void)
{
    static time_t loaded_mtime;
    static char loaded_path[260];
    const cvar_t *path = Cvar_FindVar("codol_319TypesPath");
    char tsv[260], line[512];
    const char *slash;
    struct stat st;
    if (!path || !path->string[0]) return;
    slash = strrchr(path->string, '\\');
    if (!slash) slash = strrchr(path->string, '/');
    snprintf(tsv, sizeof(tsv), "%.*sr1-mod_ncs319.tsv", slash ? (int)(slash - path->string + 1) : 0, path->string);
    static time_t checked_ncs;
    if (reload_check_due(&checked_ncs) && !stat(tsv, &st) && (st.st_mtime != loaded_mtime || strcmp(tsv, loaded_path))) {
        FILE *file = fopen(tsv, "rb");
        if (file) {
            memset(menu_names, 0, sizeof(menu_names));
            memset(weapon_names, 0, sizeof(weapon_names));
            memset(model_names, 0, sizeof(model_names));
            memset(material_names, 0, sizeof(material_names));
            memset(effect_names, 0, sizeof(effect_names));
            while (fgets(line, sizeof(line), file)) {
                char *cat, *str, *end;
                long index = strtol(line, &cat, 10);
                int menu, weapon, model, effect, material;
                if (*cat != '\t') continue;
                menu = !strncmp(cat + 1, "mnu\t", 4);
                weapon = !strncmp(cat + 1, "wep\t", 4);
                model = !strncmp(cat + 1, "mdl\t", 4);
                effect = !strncmp(cat + 1, "vfx\t", 4);
                material = !strncmp(cat + 1, "mat\t", 4);
                if (!menu && !weapon && !model && !effect && !material) continue;
                str = cat + 5;
                end = strchr(str, '\t');
                if (end) *end = 0;
                end = strpbrk(str, "\r\n");
                if (end) *end = 0;
                if (menu && index >= CODOL_319_MENU_BASE && index < CODOL_319_MENU_BASE + CODOL_319_MENUS)
                    snprintf(menu_names[index - CODOL_319_MENU_BASE], sizeof(menu_names[0]), "%s", str);
                if (weapon && index > CODOL_319_WEAPON_BASE && index < CODOL_319_WEAPON_BASE + CODOL_319_WEAPONS)
                    snprintf(weapon_names[index - CODOL_319_WEAPON_BASE], sizeof(weapon_names[0]), "%s", str);
                if (model && index > CODOL_319_MODEL_BASE && index < CODOL_319_MODEL_BASE + CODOL_319_MODELS)
                    snprintf(model_names[index - CODOL_319_MODEL_BASE], sizeof(model_names[0]), "%s", str);
                if (material && index > CODOL_319_MATERIAL_BASE && index < CODOL_319_MATERIAL_BASE + CODOL_319_MATERIALS)
                    snprintf(material_names[index - CODOL_319_MATERIAL_BASE], sizeof(material_names[0]), "%s", str);
                if (effect && index > CODOL_319_EFFECT_BASE && index < CODOL_319_EFFECT_BASE + CODOL_319_EFFECTS)
                    snprintf(effect_names[index - CODOL_319_EFFECT_BASE], sizeof(effect_names[0]), "%s", str);
            }
            fclose(file);
            loaded_mtime = st.st_mtime;
            snprintf(loaded_path, sizeof(loaded_path), "%s", tsv);
        }
    }
}
#endif

int CODOL_319MenuSlot(const char *name)
{
#ifdef CODOL_SERVER
    int i;
    if (!name || !name[0]) return -1;
    ncs_load();
    for (i = 0; i < CODOL_319_MENUS; ++i)
        if (menu_names[i][0] && !strcmp(menu_names[i], name)) return i;
#else
    (void)name;
#endif
    return -1;
}

int CODOL_319WeaponId(const char *name)
{
#ifdef CODOL_SERVER
    static char last_name[48];
    static int last_id;
    int i;
    if (!name || !name[0]) return 0;
    ncs_load();
    if (last_id && !strcmp(last_name, name) && !strcmp(weapon_names[last_id], name)) return last_id;
    for (i = 1; i < CODOL_319_WEAPONS; ++i)
        if (weapon_names[i][0] && !strcmp(weapon_names[i], name)) {
            snprintf(last_name, sizeof(last_name), "%s", name);
            return last_id = i;
        }
#else
    (void)name;
#endif
    return 0;
}

/* 3.19's model n is configstring 2568 + n (QA 2051 + n); its net-const models are 2569 .. 2970 on mp_killhouse_sh,
 * 2971 .. 3592 are free. QA's dynamic model slots land on 3.19 constants (QA model 96, the server's arms
 * fja_redsnake_ss_f_vmchar, is 3.19's projectile_us_smoke_grenade: "1073 tag_weapon projectile_us_smoke_grenade").
 * Until models are renumbered by name, the first-person arms are a 3.19 net-const model: codol_319Arms. */
int CODOL_319ModelId(const char *name)
{
#ifdef CODOL_SERVER
    int i;
    if (!name || !name[0]) return 0;
    ncs_load();
    for (i = 1; i < CODOL_319_MODELS; ++i)
        if (model_names[i][0] && !strcmp(model_names[i], name)) return i;
#else
    (void)name;
#endif
    return 0;
}

/* 3.19's HUD material number of a material name (hudelem materialIndex), 0 when 3.19 holds no such net-const */
int CODOL_319MaterialId(const char *name)
{
#ifdef CODOL_SERVER
    int i;
    if (!name || !name[0]) return 0;
    ncs_load();
    for (i = 1; i < CODOL_319_MATERIALS; ++i)
        if (material_names[i][0] && !strcmp(material_names[i], name)) return i;
#else
    (void)name;
#endif
    return 0;
}

int CODOL_319EffectId(const char *name)
{
#ifdef CODOL_SERVER
    int i;
    if (!name || !name[0]) return 0;
    ncs_load();
    for (i = 1; i < CODOL_319_EFFECTS; ++i)
        if (effect_names[i][0] && !strcmp(effect_names[i], name)) return i;
#else
    (void)name;
#endif
    return 0;
}

/* The first-person arms: CoDOL guns are animated on the character arms rig (a jacket "fja_*_vmchar" carries
 * tag_weapon; hands alone drop the client with 1073, MW2's viewhands_player_tf141 twisted the gun and the camera,
 * 2026-11-16). 3.19 holds no jacket as a net-const, so a name 3.19 does not hold goes into its last free model slot,
 * model 1023 = configstring 3591 (the field is 10 bits; 2971 .. 3592 are free on mp_killhouse_sh). */
#define CODOL_319_ARMS_DYNAMIC 1023
const char *CODOL_319ArmsName(void)
{
#ifdef CODOL_SERVER
    const cvar_t *arms = Cvar_FindVar("codol_319Arms");
    return arms && arms->string[0] ? arms->string : "fja_redsnake_ss_f_vmchar";
#else
    return "";
#endif
}

int CODOL_319ArmsModel(void)
{
    int id = CODOL_319ModelId(CODOL_319ArmsName());
    return id > 0 ? id : CODOL_319_ARMS_DYNAMIC;
}

/* The 3.19 configstring the gamestate must name for the arms, or -1 when the arms are a 3.19 net-const. */
int CODOL_319ArmsConfigstring(void)
{
    if (!_stricmp(CODOL_319ArmsName(), "none")) return -1;   /* viewmodelIndex 0: nothing to register */
    return CODOL_319ModelId(CODOL_319ArmsName()) > 0 ? -1 : CODOL_319_MODEL_BASE + CODOL_319_ARMS_DYNAMIC;
}

const char *CODOL_319WeaponName(unsigned id)
{
#ifdef CODOL_SERVER
    if (!id || id >= CODOL_319_WEAPONS) return NULL;
    ncs_load();
    return weapon_names[id][0] ? weapon_names[id] : NULL;
#else
    (void)id;
    return NULL;
#endif
}

/* codol_319WeaponAnims (default 1): 0 leaves the weapon timing/animation fields out of 3.19 player states */
int CODOL_319SendWeaponAnims(void)
{
#ifdef CODOL_SERVER
    const cvar_t *anims = Cvar_FindVar("codol_319WeaponAnims");
    return !anims || anims->integer != 0;
#else
    return 1;
#endif
}

/* codol_319TraceAnims 1: log the weapon animation slots sent to 3.19 clients (codol_qa_playerstate.c) */
int CODOL_319TraceWeaponAnims(void)
{
#ifdef CODOL_SERVER
    const cvar_t *trace = Cvar_FindVar("codol_319TraceAnims");
    return trace && trace->integer;
#else
    return 0;
#endif
}

void CODOL_319Trace(const char *format, ...)
{
#ifdef CODOL_SERVER
    char text[512];
    va_list args;
    va_start(args, format);
    vsnprintf(text, sizeof(text), format, args);
    va_end(args);
    Com_Printf(CON_CHANNEL_SERVER, "%s", text);
#else
    (void)format;
#endif
}

/* 3.19's animation slot of a clip in a weapon's first animation table (r1-mod cx_weaptimes319 writes
 * r1-mod_weapon_anims319.tsv next to codol_319TypesPath: "weapon<TAB>slot<TAB>clip"); the lowest slot naming the
 * clip; -1 when unknown. */
#define ANIM_HASH 65536
#ifdef CODOL_SERVER
static struct { unsigned hash; short slot; char key[80]; } *anim_table;
static unsigned anim_key_hash(const char *weapon, const char *clip)
{
    unsigned h = 2166136261u;
    for (; *weapon; ++weapon) h = (h ^ (unsigned char)*weapon) * 16777619u;
    h = (h ^ '\t') * 16777619u;
    for (; *clip; ++clip) h = (h ^ (unsigned char)*clip) * 16777619u;
    return h ? h : 1u;
}
#endif

int CODOL_319AnimSlot(const char *weapon, const char *clip)
{
#ifdef CODOL_SERVER
    static time_t loaded_mtime;
    static int tried;
    const cvar_t *path = Cvar_FindVar("codol_319TypesPath");
    char file[260], line[512], key[80];
    const char *slash;
    struct stat st;
    unsigned h, k;
    if (!weapon || !clip || !weapon[0] || !clip[0] || !path || !path->string[0]) return -1;
    slash = strrchr(path->string, '\\');
    if (!slash) slash = strrchr(path->string, '/');
    snprintf(file, sizeof(file), "%.*sr1-mod_weapon_anims319.tsv", slash ? (int)(slash - path->string + 1) : 0,
             path->string);
    static time_t checked_0;
    if (reload_check_due(&checked_0) && !stat(file, &st) && st.st_mtime != loaded_mtime) {
        FILE *f = fopen(file, "rb");
        if (f) {
            unsigned rows = 0;
            if (!anim_table) anim_table = calloc(ANIM_HASH, sizeof(*anim_table));
            else memset(anim_table, 0, ANIM_HASH * sizeof(*anim_table));
            while (anim_table && fgets(line, sizeof(line), f)) {
                char *w = line, *sl, *c, *e;
                long slot;
                sl = strchr(w, '\t'); if (!sl) continue; *sl++ = 0;
                slot = strtol(sl, &c, 10); if (*c != '\t') continue; ++c;
                e = strpbrk(c, "\r\n"); if (e) *e = 0;
                snprintf(key, sizeof(key), "%s\t%s", w, c);
                h = anim_key_hash(w, c);
                for (k = 0; k < 64; ++k) {
                    unsigned i = (h + k) & (ANIM_HASH - 1);
                    if (!anim_table[i].hash) {
                        anim_table[i].hash = h; anim_table[i].slot = (short)slot;
                        snprintf(anim_table[i].key, sizeof(anim_table[i].key), "%s", key);
                        ++rows; break;
                    }
                    if (anim_table[i].hash == h && !strcmp(anim_table[i].key, key)) break;   /* lowest slot wins */
                }
            }
            fclose(f);
            loaded_mtime = st.st_mtime;
            Com_Printf(CON_CHANNEL_SERVER, "3.19 weapon animations: %u clip slot(s) from %s\n", rows, file);
        }
    } else if (!tried && stat(file, &st)) {
        tried = 1;
        Com_PrintWarning(CON_CHANNEL_SERVER, "3.19 weapon animations: %s missing (run cx_weaptimes319 in the client)\n", file);
    }
    if (!anim_table) return -1;
    snprintf(key, sizeof(key), "%s\t%s", weapon, clip);
    h = anim_key_hash(weapon, clip);
    for (k = 0; k < 64; ++k) {
        unsigned i = (h + k) & (ANIM_HASH - 1);
        if (!anim_table[i].hash) return -1;
        if (anim_table[i].hash == h && !strcmp(anim_table[i].key, key)) return anim_table[i].slot;
    }
#else
    (void)weapon; (void)clip;
#endif
    return -1;
}

/* The 3.19 weapon definitions in QA's 3,624-byte layout (r1-mod cx_weapdefs319: r1-mod_weapdefs319.bin next to
 * codol_319TypesPath, "R1WD" u32 count, then a 64-byte name and 3,624 bytes each); NULL when absent. Loaded once
 * and again when the file changes. */
#define WEAPDEF_RECORD 3624
#ifdef CODOL_SERVER
static unsigned char *weapdef_data;
static unsigned weapdef_count;
#endif
const unsigned char *CODOL_319WeaponRecord(const char *name)
{
#ifdef CODOL_SERVER
    static time_t loaded_mtime;
    const cvar_t *path = Cvar_FindVar("codol_319TypesPath");
    char file[260];
    const char *slash;
    struct stat st;
    unsigned i;
    if (!name || !name[0] || !path || !path->string[0]) return NULL;
    slash = strrchr(path->string, '\\');
    if (!slash) slash = strrchr(path->string, '/');
    snprintf(file, sizeof(file), "%.*sr1-mod_weapdefs319.bin", slash ? (int)(slash - path->string + 1) : 0,
             path->string);
    static time_t checked_1;
    if (reload_check_due(&checked_1) && !stat(file, &st) && st.st_mtime != loaded_mtime) {
        FILE *f = fopen(file, "rb");
        if (f) {
            char magic[4]; unsigned count = 0;
            if (fread(magic, 1, 4, f) == 4 && !memcmp(magic, "R1WD", 4) && fread(&count, 4, 1, f) == 1 &&
                count && count < 8192) {
                unsigned char *data = malloc((size_t)count * (64 + WEAPDEF_RECORD));
                if (data && fread(data, 64 + WEAPDEF_RECORD, count, f) == count) {
                    free(weapdef_data); weapdef_data = data; weapdef_count = count;
                    Com_Printf(CON_CHANNEL_SERVER, "3.19 weapon definitions: %u from %s\n", count, file);
                } else free(data);
            }
            fclose(f);
            loaded_mtime = st.st_mtime;
        }
    }
    for (i = 0; weapdef_data && i < weapdef_count; ++i) {
        const unsigned char *rec = weapdef_data + (size_t)i * (64 + WEAPDEF_RECORD);
        if (!strncmp((const char *)rec, name, 63)) return rec + 64;
    }
#else
    (void)name;
#endif
    return NULL;
}

/* A 3.19 weapon's ammo and clip pool keys (r1-mod cx_weapdefs319 writes r1-mod_weapon_keys319.tsv next to
 * codol_319TypesPath: "id name ammoKey clipKey ..."); 0 when unknown (the caller then uses the weapon's own id). */
int CODOL_319WeaponKeys(unsigned id, int *ammo_key, int *clip_key)
{
#ifdef CODOL_SERVER
    static short ammo[2048], clipk[2048];
    static time_t loaded_mtime;
    const cvar_t *path = Cvar_FindVar("codol_319TypesPath");
    char file[260], line[256];
    const char *slash;
    struct stat st;
    if (!path || !path->string[0] || id >= 2048) return 0;
    slash = strrchr(path->string, 92);
    if (!slash) slash = strrchr(path->string, '/');
    snprintf(file, sizeof(file), "%.*sr1-mod_weapon_keys319.tsv", slash ? (int)(slash - path->string + 1) : 0,
             path->string);
    static time_t checked_2;
    if (reload_check_due(&checked_2) && !stat(file, &st) && st.st_mtime != loaded_mtime) {
        FILE *f = fopen(file, "rb");
        if (f) {
            memset(ammo, 0, sizeof(ammo)); memset(clipk, 0, sizeof(clipk));
            while (fgets(line, sizeof(line), f)) {
                char *p = line, *q;
                long i = strtol(p, &q, 10), a, c;
                if (q == p || *q != 9 || i <= 0 || i >= 2048) continue;
                q = strchr(q + 1, 9); if (!q) continue;
                a = strtol(q + 1, &q, 10); if (*q != 9) continue;
                c = strtol(q + 1, &q, 10);
                ammo[i] = (short)a; clipk[i] = (short)c;
            }
            fclose(f);
            loaded_mtime = st.st_mtime;
            Com_Printf(CON_CHANNEL_SERVER, "3.19 weapon keys: loaded from %s\n", file);
        }
    }
    if (!ammo[id] && !clipk[id]) return 0;
    if (ammo_key) *ammo_key = ammo[id];
    if (clip_key) *clip_key = clipk[id];
    return 1;
#else
    (void)id; (void)ammo_key; (void)clip_key;
    return 0;
#endif
}

/* 3.19 weapon part numbers by name (r1-mod cx_parts319: r1-mod_parts319.tsv next to codol_319TypesPath) */
int CODOL_319PartIndex(const char *name)
{
    /* 3.19 keeps part names in a 16,381-slot hash table (dword_1978640, sub_42F4C0): slot = h % 0x3FFD with
     * h = c ^ 16777619 * h over the name's bytes (0 -> 1), probing forward on a collision. The slot is the part's
     * number in a composed weapon string. Collisions depend on the client's load order and are not modelled. */
    uint32_t h = 0;
    const unsigned char *c;
    if (!name || !name[0]) return 0;
    for (c = (const unsigned char *)name; *c; ++c) h = (uint32_t)*c ^ (16777619u * h);
    h %= 0x3FFDu;
    return h ? (int)h : 1;
}

/* Composed 3.19 weapons published by the server: weapon slot 5960 + id with ids from 1224 (3.19's net-const
 * weapons end at 7183 = id 1223 on mp_killhouse_sh; 7184..7660 are free). */
#define COMPOSED319_FIRST 1224
#define COMPOSED319_MAX 400
static char composed319[COMPOSED319_MAX][160];
static unsigned composed319_count;
int CODOL_319ComposedSlot(const char *text, int *created)
{
    unsigned i;
    if (created) *created = 0;
    if (!text || !text[0]) return 0;
    for (i = 0; i < composed319_count; ++i)
        if (!strcmp(composed319[i], text)) return (int)(COMPOSED319_FIRST + i);
    if (composed319_count >= COMPOSED319_MAX) return 0;
    snprintf(composed319[composed319_count], sizeof(composed319[0]), "%s", text);
    if (created) *created = 1;
    i = composed319_count++;
    {
        /* The client registers a composed gun's alternate fire itself, right after the gun (sub_42F1E0 ->
         * sub_42EF60 -> sub_431490 composes it from the gun's assembly), taking the next weapon index. The server
         * leaves that slot unnamed so its numbering stays the client's: without it the next weapon announced landed
         * one index early and the client stopped with "181 <name> <its index> <ours>" (live 2026-11-17). */
        unsigned base = 0;
        char tag[16], alt[96];
        const char *gun;
        if (sscanf(text, "%15s %u", tag, &base) == 2 && (gun = CODOL_319WeaponName(base)) != NULL && gun[0]) {
            snprintf(alt, sizeof(alt), "altfire%s", gun);
            if (CODOL_319WeaponId(alt) > 0 && composed319_count < COMPOSED319_MAX)
                composed319[composed319_count++][0] = 0;
        }
    }
    return (int)(COMPOSED319_FIRST + i);
}
unsigned CODOL_319ComposedCount(void) { return composed319_count; }
/* entries the gamestate names: the reserved alternate-fire slots stay empty */
unsigned CODOL_319ComposedNamedCount(void)
{
    unsigned i, n = 0;
    for (i = 0; i < composed319_count; ++i) if (composed319[i][0]) ++n;
    return n;
}
const char *CODOL_319ComposedText(unsigned i) { return i < composed319_count ? composed319[i] : NULL; }

int CODOL_319ConfigstringSlot(unsigned qa)
{
    if (qa < 1975) return (int)qa;
    if (qa < 1995) return (int)qa + 477;
    if (qa < 2035) return -1;
    if (qa < 6343) return (int)qa + 517;
    if (qa < 6351) return (int)qa + 1317;
    if (qa < 7058) return (int)qa + 5446;
    return -1;
}

int CODOL_319ConfigstringIndex(unsigned qa)
{
    const unsigned char *t;
    int slot = CODOL_319ConfigstringSlot(qa);
    if (slot < 0 || slot >= CODOL_319_MAX_CONFIGSTRINGS) return -1;
    t = load_types();
    if (t && t[slot] < 23 && t[slot] != 21) return -1;
    return slot;
}
