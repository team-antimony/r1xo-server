/* QA 3.3.3.3 configstring namespace translation. See codol_qa_csmap.h.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include <ctype.h>
#include "codol_qa_csmap.h"
#include "codol_319_csmap.h"
#include "v461_ncs.h"
#include "v461_tables.h"
#include "codol_configstrings.h"
#include "codol_vehicle_assets.h"
#include "codol_sv_state.h"
#include "codol_player_arrays.h"
#include "codol_usercmd.h"
#include "codol_sv_weapons.h"
#include "codol_qa_inventory.h"
#include "codol_assets.h"
#include "q_shared.h"
#include "qcommon.h"
#include "qcommon_io.h"
#include "cvar.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

void __cdecl SV_GameSendServerCommand(int clientnum, int svscmd_type, const char *text);

#define QA_CS_COUNT 7058
#define QA_UNTYPED 255
#define QA_FREE_TEXT 19         /* the other type CL_ConfigstringModified accepts */

static char *qa_dup(const char *text)
{
    size_t n = strlen(text) + 1;
    char *copy = malloc(n);
    if (copy) memcpy(copy, text, n);
    return copy;
}

/* C1 category ranges (codol_configstrings.h) and the QA layout row (base, count, offset)
 * they land in. Slot 0 of a C1 range is its sentinel and maps to the QA base itself. */
static const struct {
    const char *cat;
    unsigned c1_base, c1_slots, qa_base, qa_count;
} ranges[] = {
    {"hnt", CODOL_CS_HINTSTRINGS,      CODOL_HINTSTRING_SLOTS,   856, 96},
    {"loc", CODOL_CS_LOCALIZEDSTRINGS, CODOL_LOCALIZED_SLOTS,    952, 1023},
    {"mdl", CODOL_CS_MODELS,           CODOL_MODEL_SLOTS,        2051, 1024},
    /* QA local sounds: CG_ServerCommand 'p' (0x57B500 -> 0x444910) plays the alias named by
     * configstring 3107+n for n < 512 (3107..3618 are all untyped); n >= 512 are net-consts. */
    /* QA vehicle definitions: layout row 2 (3075, 32), net-const 3076 defaultvehicle. */
    {"veh", CODOL_CS_VEHICLES,         CODOL_VEHICLE_SLOTS,      3075, 32},
    {"snd", CODOL_CS_SOUNDS,           CODOL_SOUND_SLOTS,        3107, 512},
    {"vfx", CODOL_CS_EFFECTS,          CODOL_EFFECT_SLOTS,       3619, 400},
    {"shk", CODOL_CS_SHELLSHOCKS,      CODOL_SHELLSHOCK_SLOTS,   4275, 16},
    {"mnu", CODOL_CS_MENUS,            CODOL_MENU_SLOTS,         4291, 64},
    {"mat", CODOL_CS_MATERIALS,        CODOL_HUD_MATERIAL_SLOTS, 4355, 1024},
    {"tag", CODOL_CS_TAGS,             CODOL_TAG_SLOTS - 1,          5379, 64},
    {"wep", CODOL_CS_WEAPONS,          CODOL_WEAPON_SLOTS,       5443, 900},
    {"sts", CODOL_CS_STATUS_ICONS,     8,                        6343, 8},
    {"hic", CODOL_CS_HEAD_ICONS,       15,                       6351, 16},
    {"mic", CODOL_CS_MINIMAP_ICONS,    CODOL_MINIMAP_ICON_SLOTS, 6367, 16},
};
#define RANGE_COUNT (sizeof(ranges) / sizeof(ranges[0]))

static int loaded;
/* Bumped whenever constants[] or dynamic[] change; qa_lookup's cache is valid for one generation. */
static unsigned qa_names_generation = 1;
static const char *qa_weapon_count_value(void);
#define QA_CS_WEAPON_COUNT 6800
#define QA_CS_PLAYERNAMES 1975          /* 1995+n is the clan tag ("[%s]%s" in sub_4FADD0) */
/* composed weapons, see load_composed */
#define QA_COMPOSED_MAX 400
#define QA_WEAPON_BASE 5443
static unsigned composed_base[QA_COMPOSED_MAX];
static unsigned composed_count, composed_first;
static int composed_loaded;
static void load_composed(void);
/* Attachment part ids appended to the composed name ("** <base> 0 0 <part>..."). Parts are the
 * client's part-table indices (dword_17E5848, e.g. 3048 = red_rmracr for the ACR); the parser
 * sub_42E3B0 rejects any index whose entry is null, so only ids the client knows are usable. */
#define QA_COMPOSED_PARTS 4
static unsigned short composed_parts[QA_COMPOSED_MAX][QA_COMPOSED_PARTS];
static unsigned char composed_nparts[QA_COMPOSED_MAX];
static unsigned short composed_parts_any[QA_COMPOSED_PARTS];
static unsigned char composed_nparts_any;
static void composed_name(unsigned k, char *out, size_t n);
/* composed variants (gun + its parts), see CODOL_QAComposedVariant */
#define QA_VARIANT_MAX 200
#define QA_VARIANT_PARTS 12
static unsigned variant_base[QA_VARIANT_MAX];
static unsigned short variant_parts[QA_VARIANT_MAX][QA_VARIANT_PARTS];
static unsigned char variant_nparts[QA_VARIANT_MAX];
/* 1: the slot the client fills with the composed alt of the variant before it (see CODOL_QAComposedVariant) */
static unsigned char variant_alt_slot[QA_VARIANT_MAX];
/* camo index (composed name field 3, qa3333 sub_42E3B0 -> assembly +144): selects the body and part rows of
 * that index in mp/coweapmodels / mp/coweapitems, e.g. 72 = cam_valentinetommygunevent's pink Thompson */
static unsigned char variant_camo[QA_VARIANT_MAX];
static unsigned variant_count;
static void variant_name(unsigned v, char *out, size_t n);
static unsigned char types[QA_CS_COUNT];
/* constants[i] = net-const name at QA index i (typed slots), from the ncs dump */
static char *constants[QA_CS_COUNT];
/* dynamic[i] = name this server put in untyped QA slot i */
static char *dynamic[QA_CS_COUNT];

static unsigned loaded_v461_gen;
static unsigned qa_hud_team_placed[5];
static void load(void);
static void reset_dynamic_state(void);

static void ensure_ncs_current(void)
{
    if (!loaded) {
        load();
        return;
    }
    if (V461_NcsIsLoaded() && V461_NcsGeneration() != loaded_v461_gen) {
        reset_dynamic_state();
        load();
    }
}

static void sync_from_v461_if_loaded(void)
{
    unsigned gen, cat, qa;
    const uint8_t *t319;
    if (!V461_NcsIsLoaded()) {
        const cvar_t *map = Cvar_FindVar("mapname");
        const cvar_t *zt = Cvar_FindVar("codol_zoneType");
        V461_NcsBuildFromCvars(zt && zt->string[0] ? zt->string : "mp", map ? map->string : "");
    }
    if (!V461_NcsIsLoaded())
        return;
    gen = V461_NcsGeneration();
    if (gen == loaded_v461_gen && gen != 0u)
        return;
    loaded_v461_gen = gen;
    t319 = V461_NcsTypes();
    for (qa = 0; qa < QA_CS_COUNT; ++qa) {
        int s319 = CODOL_319ConfigstringSlot(qa);
        free(constants[qa]);
        constants[qa] = NULL;
        if (s319 >= 0 && s319 < (int)V461_CS_COUNT && t319) {
            uint8_t tc = t319[s319];
            types[qa] = (tc == 21u) ? QA_FREE_TEXT : (tc < 23u ? tc : QA_UNTYPED);
        } else {
            types[qa] = QA_UNTYPED;
        }
    }
    /* Reverse-populate constants[qa] for every 3.19 net-const slot that maps into QA intermediate slots */
    for (cat = 0; cat < V461_NCS_CAT_COUNT; ++cat) {
        int cnt = V461_NcsCategoryCount(cat), p;
        if (cat == V461_CAT_WEP || cat == V461_CAT_CODINFO_DVAR || cat == V461_CAT_CODINFOVALUE_DVAR)
            continue;
        for (p = 0; p < cnt; ++p) {
            int cs319 = -1;
            const char *s = V461_NcsCategoryString(cat, (unsigned)p, &cs319);
            if (!s || !s[0] || cs319 < 0)
                continue;
            for (qa = 0; qa < QA_CS_COUNT; ++qa) {
                if (CODOL_319ConfigstringSlot(qa) == cs319) {
                    free(constants[qa]);
                    constants[qa] = qa_dup(s);
                    break;
                }
            }
        }
    }
    ++qa_names_generation;
    loaded = 1;
}

static void load(void)
{
    const cvar_t *ncs;
    const cvar_t *tp;
    FILE *f;
    char line[1024];
    sync_from_v461_if_loaded();
    if (loaded_v461_gen != 0u)
        return;
    ncs = Cvar_FindVar("codol_qaNcsPath");
    tp = Cvar_FindVar("codol_qaTypesPath");
    loaded = 1;
    memset(types, QA_UNTYPED, sizeof(types));
    if (tp && tp->string[0] && (f = fopen(tp->string, "rb"))) {
        if (fread(types, 1, sizeof(types), f) != sizeof(types))
            memset(types, QA_UNTYPED, sizeof(types));
        fclose(f);
    }
    if (!ncs || !ncs->string[0] || !(f = fopen(ncs->string, "rb"))) {
        Com_PrintWarning(CON_CHANNEL_SERVER, "QA configstring map: no codol_qaNcsPath; net-const names unknown\n");
        return;
    }
    while (fgets(line, sizeof(line), f)) {
        char *cat, *name, *end;
        long index = strtol(line, &cat, 10);
        if (*cat != '\t' || index < 0 || index >= QA_CS_COUNT) continue;
        name = strchr(cat + 1, '\t');
        if (!name) continue;
        ++name;
        end = strpbrk(name, "\t\r\n");
        if (end) *end = 0;
        free(constants[index]);
        constants[index] = qa_dup(name);
        ++qa_names_generation;
    }
    fclose(f);
}

/* QA replicated dvars: CG init (sub_448070 -> sub_579250, every map load) sets the dvar named by
 * CS 24+k to CS 344+k. Names always come from the client's own net-consts (type 18); a value
 * slot (type 19) takes the server's string when it is non-empty. C1 keeps names 24..223 and
 * values 224..423 and this server appends its own after each map's inherited list, so passing
 * C1 indices through put C1 values on whichever QA dvar shared the slot, a different one per
 * map: on mp_crash_tropical inertiaMax 50 became timescale dvar 1867 and bg_bob* landed on BG
 * pmove dvars (sub_410710). Values now travel only between same-named dvars; numbered names are
 * never matched, the two builds number their dvars independently (codol_qaReplicatedPath:
 * k<TAB>name<TAB>default, from r1-mod tools\data\repldvars.py). */
#define QA_REPL_VALUES 344
#define QA_REPL_MAX 320
static char *repl_names[QA_REPL_MAX];
static int repl_loaded;

static void load_replicated(void)
{
    const cvar_t *path;
    FILE *f;
    char line[512];
    unsigned n = 0;
    repl_loaded = 1;
    if (V461_NcsIsLoaded()) {
        int cnt = V461_NcsCategoryCount(V461_CAT_CODINFO_DVAR), p;
        for (p = 0; p < cnt; ++p) {
            int cs319 = -1;
            const char *nm = V461_NcsCategoryString(V461_CAT_CODINFO_DVAR, (unsigned)p, &cs319);
            int k = cs319 - 24;
            if (!nm || !nm[0] || (nm[0] >= '0' && nm[0] <= '9') || k < 0 || k >= QA_REPL_MAX)
                continue;
            free(repl_names[k]);
            repl_names[k] = qa_dup(nm);
            ++n;
        }
        if (n > 0) {
            Com_Printf(CON_CHANNEL_SERVER, "3.19 replicated dvars: %u native named slot(s)\n", n);
            return;
        }
    }
    path = Cvar_FindVar("codol_qaReplicatedPath");
    if (!path || !path->string[0] || !(f = fopen(path->string, "rb"))) {
        Com_PrintWarning(CON_CHANNEL_SERVER, "QA replicated dvars: no codol_qaReplicatedPath; "
                         "C1 replicated dvars are not sent\n");
        return;
    }
    while (fgets(line, sizeof(line), f)) {
        char *name, *end;
        long k = strtol(line, &name, 10);
        if (*name != '\t' || k < 0 || k >= QA_REPL_MAX) continue;
        ++name;
        end = strpbrk(name, "\t\r\n");
        if (end) *end = 0;
        if (!name[0] || (name[0] >= '0' && name[0] <= '9')) continue;
        free(repl_names[k]);
        repl_names[k] = qa_dup(name);
        ++n;
    }
    fclose(f);
    Com_Printf(CON_CHANNEL_SERVER, "QA replicated dvars: %u named slot(s)\n", n);
}

/* QA value slot for C1 replicated dvar j, 0 when QA replicates no dvar of that name */
static unsigned qa_replicated_value_slot(unsigned j)
{
    const char *name = CODOL_GetEffectiveConfigstring(CODOL_ServerConfigstrings(),
        CODOL_ServerInheritedConfigstrings(), CODOL_CS_DVAR_NAMES + j);
    unsigned k;
    ensure_ncs_current();
    if (!repl_loaded) load_replicated();
    if (!name || !name[0]) return 0;
    for (k = 0; k < QA_REPL_MAX; ++k)
        if (repl_names[k] && !Q_stricmp(repl_names[k], name)) return QA_REPL_VALUES + k;
    return 0;
}

static int find_range(unsigned c1_index)
{
    unsigned r;
    for (r = 0; r < RANGE_COUNT; ++r)
        if (c1_index >= ranges[r].c1_base && c1_index < ranges[r].c1_base + ranges[r].c1_slots)
            return (int)r;
    return -1;
}

static int qa_translate(unsigned c1_index, const char *value, unsigned *qa_index,
    int *already_constant, int allocate);
int CODOL_QATranslateConfigstring(unsigned c1_index, const char *value, unsigned *qa_index,
    int *already_constant)
{
    return qa_translate(c1_index, value, qa_index, already_constant, 1);
}

/* QA slot a C1 slot's name already has on the client: a QA net-const, or a slot this server
 * placed (gamestate overlay or a translated "d"). The name is the server's own or, failing that,
 * the C1 inherited one. Nothing is allocated: a fresh slot would be empty on the client. */
/* The snapshot writer asks this for the model of every entity it sends, every snapshot, for every client, and
 * qa_translate answers by comparing the name with up to 1024 constants and then the placed names: 4-5 % of the
 * server's time with one QA client in a sampling profile (2026-11-10). The answer for a C1 slot only changes when
 * the slot's name or the name tables change, so it is kept per slot with the name it was worked out for and the
 * table generation; one strcmp then replaces the search. Slots with a name too long to keep are not cached. */
static int qa_lookup(unsigned c1_index, unsigned qa_base, unsigned *qa_slot)
{
    static struct { unsigned generation, qa; char name[60]; } cache[CODOL_MAX_CONFIGSTRINGS];
    const char *name = CODOL_GetEffectiveConfigstring(CODOL_ServerConfigstrings(),
        CODOL_ServerInheritedConfigstrings(), c1_index);
    unsigned qa = 0;
    if (!name || !name[0]) return 0;
    ensure_ncs_current();
    if (c1_index < CODOL_MAX_CONFIGSTRINGS && cache[c1_index].generation == qa_names_generation &&
        !strcmp(cache[c1_index].name, name)) {
        qa = cache[c1_index].qa;
    } else {
        if (!loaded) load();
        if (!qa_translate(c1_index, name, &qa, NULL, 0)) qa = 0;
        if (c1_index < CODOL_MAX_CONFIGSTRINGS && strlen(name) < sizeof(cache[0].name)) {
            /* after qa_translate: a first call loads the constants, which bumps the generation */
            cache[c1_index].generation = qa_names_generation;
            cache[c1_index].qa = qa;
            strcpy(cache[c1_index].name, name);
        }
    }
    if (!qa || qa <= qa_base) return 0;
    *qa_slot = qa - qa_base;
    return 1;
}

static int qa_translate(unsigned c1_index, const char *value, unsigned *qa_index,
    int *already_constant, int allocate)
{
    int r;
    unsigned i, first, last;
    ensure_ncs_current();
    if (already_constant) *already_constant = 0;
    if (!qa_index || !value) return 0;
    if (c1_index == CODOL_CS_SLOWMOTION) { *qa_index = CODOL_QA_CS_SLOWMOTION; return 1; }
    /* replicated dvars by name (see load_replicated); C1's names, and whatever it keeps in
     * 424..583, have no QA counterpart */
    if (c1_index >= CODOL_CS_DVAR_VALUES &&
        c1_index < CODOL_CS_DVAR_VALUES + CODOL_MAX_REPLICATED_DVARS) {
        unsigned slot = qa_replicated_value_slot(c1_index - CODOL_CS_DVAR_VALUES);
        if (!slot) return 0;
        *qa_index = slot;
        return 1;
    }
    if (c1_index >= CODOL_CS_DVAR_NAMES && c1_index < CODOL_CS_HINTSTRINGS) return 0;
    /* serverinfo, systeminfo, server id, scores: same slots */
    if (c1_index < CODOL_CS_HINTSTRINGS) { *qa_index = c1_index; return 1; }
    /* ambient 1300, ac130 ambient, north yaw, minimap, thermal body, vision sets 1305..1310:
     * QA CG_ConfigStringModified (0x57A300) reads the same block at 2035..2045 */
    if (c1_index >= CODOL_CS_AMBIENT && c1_index <= CODOL_CS_VISIONSET + CODOL_VISIONSET_SLOTS - 1) {
        *qa_index = c1_index + 735;
        return 1;
    }
    /* player names, one slot per client: QA's client-info update reads the name of client n from
     * configstring 1975+n (0x5253F4, CL_GetConfigString(clientIndex + 0x7B7)) into clientinfo +12,
     * which the killfeed (sub_4FADD0) and scoreboard print; 1995+n (0x52564D) is the clan tag.
     * Without it the killfeed showed only weapon icons and the scoreboard listed nobody. */
    if (c1_index >= CODOL_CS_PLAYERNAMES && c1_index < CODOL_CS_PLAYERNAMES + CODOL_PLAYERNAME_SLOTS) {
        *qa_index = QA_CS_PLAYERNAMES + (c1_index - CODOL_CS_PLAYERNAMES);
        return 1;
    }
    r = find_range(c1_index);
    if (r < 0) return 0;
    first = ranges[r].qa_base;
    last = ranges[r].qa_base + ranges[r].qa_count;
    if (last > QA_CS_COUNT) last = QA_CS_COUNT;
    if (!value[0]) return 0;            /* clearing a slot: QA keeps its own */
    /* a QA net-const of the same name: the client already holds it. Menus are the exception:
     * the client answered "mr N bad" to u/v on a constant menu slot (CL_GetConfigString of a typed
     * slot is empty for the menu handlers), so menus always get a dynamic slot with their name. */
    if (strcmp(ranges[r].cat, "mnu"))
    for (i = first; i < last; ++i)
        if (constants[i] && !Q_stricmp(constants[i], value)) {
            *qa_index = i;
            if (already_constant) *already_constant = 1;
            return 1;
        }
    /* QA CG_ConfigStringModified (0x57A300) registers a weapon slot's name on arrival and
     * drops the client unless it becomes weapon index slot-5443 ("181 %s %d %d"); a name the
     * QA zones lack registers as 0. Only QA's own net-const weapons are safe. */
    if (!strcmp(ranges[r].cat, "wep")) return 0;
    /* 3.19: a sound slot's name is registered by the client on arrival, and an alias it does not have plays as a
     * null alias list: 3.19's sound player (0x4DAE70 via 0x4DB270) read +0x18 of it and the client crashed on
     * mp_nuked's emitter sounds (emt_wind_flat_surface and four more, 2026-11-17 23:42). Only names a mounted 3.19
     * zone defines as a sound (asset type 11) get a slot; the rest are not published, and their sound events are
     * dropped like any other name without a slot. With no 3.19 zone mounted nothing can be checked: as before. */
    if (!strcmp(ranges[r].cat, "snd") && CODOL_319ZoneHasAsset(11, value) == 0) {
        static char reported[64][64];
        static unsigned nreported;
        unsigned k;
        for (k = 0; k < nreported && Q_stricmp(reported[k], value); ++k) {}
        if (k == nreported && nreported < 64) {
            Q_strncpyz(reported[nreported++], value, sizeof(reported[0]));
            Com_Printf(CON_CHANNEL_SERVER, "3.19: sound '%s' is in no mounted 3.19 zone; not sent (it crashed the client)\n", value);
        }
        return 0;
    }
    /* 3.19: only publish dynamic VFX that exist in a mounted 3.19 zone (asset type 30 = FxEffectDef) so missing
     * effects do not consume the 400-entry cgs.fxs table or register as null on the client. */
    if (!strcmp(ranges[r].cat, "vfx") && CODOL_319ZoneHasAsset(30, value) == 0) {
        static char reported[64][64];
        static unsigned nreported;
        unsigned k;
        for (k = 0; k < nreported && Q_stricmp(reported[k], value); ++k) {}
        if (k == nreported && nreported < 64) {
            Q_strncpyz(reported[nreported++], value, sizeof(reported[0]));
            Com_Printf(CON_CHANNEL_SERVER, "3.19: effect '%s' is in no mounted 3.19 zone; not sent\n", value);
        }
        return 0;
    }
    /* this server already placed the name */
    for (i = first; i < last; ++i)
        if (dynamic[i] && !Q_stricmp(dynamic[i], value)) { *qa_index = i; return 1; }
    if (!allocate) return 0;
    /* next free untyped slot of the category (slot 0 of a range is the sentinel) */
    for (i = first + 1; i < last; ++i)
        if ((types[i] == QA_UNTYPED || types[i] == QA_FREE_TEXT) && !constants[i] && !dynamic[i]) {
            dynamic[i] = qa_dup(value);
            ++qa_names_generation;
            *qa_index = i;
            return 1;
        }
    return 0;
}

/* QA CG_ServerCommand (0x57D560) letters whose meaning matches C1 and that carry no C1 index:
 * e/f prints, s replicated dvars, t disconnect reason, P vision (the N..R string slots),
 * E <client> <score> (case 69 -> sub_578CC0 patches that client's scoreboard row, as in C1),
 * and b/K, which QA ignores. Everything else either means something different in QA (H reaches
 * the end-of-match UI, p/S write unrelated client state) or carries a C1 index. */
static int qa_letter_passes(char letter)
{
    /* I: QA CG_ServerCommand case 73 (0x57D560) sets cl.viewangles from three ANGLE2SHORT ints
     * (sub_57C810); the server uses it to set the camera at spawn instead of delta_angles. */
    /* L <client> <slot>: QA CG_ServerCommand case 76 (0x57DC12) copies that client's card (name, clan tag,
     * rank, icon, title, background from its client info) into card slot <slot> of 19 (sub_6889C0).
     * setCardDisplaySlot( attacker, 7 ) is the card the killcam shows: HUD_PlayerCardView state 3
     * (sub_5D3E70, in a killcam) reads slot 7, the spectator states slot 6. Dropped, the killcam had no card. */
    /* N O P Q R "<vision>" <ms>: QA CG_ServerCommand cases 78..82 (0x57D560) are its five per-player vision
     * slots in C1's order (N naked ... P thermal), name and blend time as C1 sends them. Only P passed, so
     * VisionSetNakedForPlayer never arrived: the final killcam kept the grey mpOutro vision the round end
     * sets for everyone, because its reset to the map's vision (N "mp_afghan" 0) was dropped (2026-11-10). */
    /* c / g "<text>": bold game messages (iPrintLnBold is g here). QA CG_ServerCommand handles 99 and 103 with
     * one handler (sub_442EF0), as it handles e and f with another. Dropped, no script's bold message reached a QA
     * client: seen 2026-11-10 with IW4M-Admin's alert (QA reliable drop -> g "Alert ..."). */
    /* C <score> / D <score>: 3.19 Cmd_ExecuteString cases 'C' (0x614123) and 'D' (0x614164) store the two
     * team scores at cg+0xC6A38/+0xC6A3C. The bridge dropped them because no QA case carries the same meaning, so a
     * 3.19 client never received the team scoreboard (QA reliable drop -> C 111, 2026-12-04). They are plain
     * one-int writes in 3.19 and are safe to pass through for this client. */
    /* m <fadeMs> (0x81C800 musicStop), o <prio> "<room>" <dry> <wet> <fade> (sub_611500 setReverb),
     * i <ms> <blur> <sel> <prio> (sub_611920 setBlurForPlayer), T <on> <ms> (sub_6127B0 DMZ gas tint):
     * verified 1:1 wire match in 3.19 Cmd_ExecuteString (0x613A40) and all 11 retail DMZ demos. */
    return letter && strchr("cefgstNOPQRbKELCDImoiT", letter) != NULL;
}

/* 3.19 CG_ParseFog (sub_60ED00) parses fog RGB (tokens 2..4) and sun fog RGB
 * (tokens 8..10 when token 7 == "1") with atoi() as 0..255 integers, whereas
 * CODOL_Scr_SetExponentialFog stores C1's [0,1] floats in CODOL_CS_FOG.
 * Convert RGB floats to 0..255 integers on the 3.19 wire without altering C1 storage. */
static const char *qa_format_319_fog(const char *value, char *buf, size_t buf_size)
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

/* QA's mp/splashTable.csv (518 rows; 1.1.1.13's has 914 in another order). It lives in QA's
 * code_post_gfx_mp.ff, whose cells are pooled strings only the zone replay resolves, and that zone
 * does not replay here; so it is read from codol_qaSplashTablePath, a CSV dumped from the running
 * client (r1-mod tools\data\dump_stringtable.py mp/splashTable.csv), as codol_qaMarketplacePath is.
 * Only column 0, the splash name, is kept: the row is all the client needs. */
static char **qa_splash_names;
static int qa_splash_count;
static char qa_splash_path[MAX_OSPATH];

static int qa_splash_row(const char *name)
{
    const cvar_t *cv;
    int row;
    if (!name || !name[0]) return -1;
    if (V461_TablesIsLoaded() || V461_TablesBuild())
        return V461_TablesSplashRow(name);
    cv = Cvar_FindVar("codol_qaSplashTablePath");
    if (!cv || !cv->string[0]) return -1;
    if (strcmp(cv->string, qa_splash_path)) {
        FILE *f;
        char line[2048];
        int cap = 0;
        for (row = 0; row < qa_splash_count; ++row) free(qa_splash_names[row]);
        free(qa_splash_names);
        qa_splash_names = NULL;
        qa_splash_count = 0;
        Q_strncpyz(qa_splash_path, cv->string, sizeof(qa_splash_path));
        if (!(f = fopen(qa_splash_path, "rb"))) {
            Com_PrintWarning(CON_CHANNEL_SERVER, "QA splash: cannot open codol_qaSplashTablePath %s\n", qa_splash_path);
            return -1;
        }
        while (fgets(line, sizeof(line), f)) {
            char **grown;
            line[strcspn(line, ",\r\n")] = 0;
            if (qa_splash_count == cap) {
                cap = cap ? cap * 2 : 1024;
                if (!(grown = realloc(qa_splash_names, (size_t)cap * sizeof(*grown)))) break;
                qa_splash_names = grown;
            }
            qa_splash_names[qa_splash_count++] = strdup(line);
        }
        fclose(f);
        Com_Printf(CON_CHANNEL_SERVER, "QA splash: %d rows from %s\n", qa_splash_count, qa_splash_path);
    }
    /* as C1 0x0061ed00 and IW4 0x004ac180: backwards, case-insensitive */
    for (row = qa_splash_count - 1; row >= 0; --row)
        if (qa_splash_names[row] && !Q_stricmp(qa_splash_names[row], name)) return row;
    return -1;
}

/* w <slot> <row> <value>: ShowHudSplash (medals, killstreak and challenge splashes). The row is
 * the server's mp/splashTable.csv row; QA CG_ServerCommand case 'w' (0x57D560 -> sub_57C860)
 * indexes the client's own table, which has other rows, so the name is looked up again in QA's.
 * Dropped, no medal reached a QA client. */
static int qa_rewrite_splash(const char *cmd, char *out, size_t out_size)
{
    const codol_engine_table_t *server = NULL;
    int slot, row, value, qa_row;
    const char *name;
    if (sscanf(cmd + 2, "%d %d %d", &slot, &row, &value) != 3) return 0;
    if (CODOL_LoadEngineStringTable("mp/splashTable.csv", &server) != 1 || !server ||
        row < 0 || row >= server->rowCount || server->columnCount < 1)
        return 0;
    name = server->values[(size_t)row * server->columnCount];
    if ((qa_row = qa_splash_row(name)) < 0) {
        static int reported;
        if (reported++ < 16)
            Com_Printf(CON_CHANNEL_SERVER, "QA splash: '%s' is not in QA's mp/splashTable.csv; not shown\n",
                       name ? name : "?");
        return 0;
    }
    Com_sprintf(out, out_size, "w %d %d %d", slot, qa_row, value);
    return 1;
}

/* the client a command is being rewritten for, -1 when not known (CODOL_QASetRewriteClient) */
static int qa_rewrite_client = -1;
void CODOL_QASetRewriteClient(int client)
{
    qa_rewrite_client = client;
}

static int qa_rewrite_configstring_command(const char *cmd, char *out, size_t out_size);

int CODOL_QARewriteServerCommand(const char *cmd, char *out, size_t out_size)
{
    int rewritten;
    if (!cmd || !cmd[0]) return 0;
    if (cmd[1] != ' ' && cmd[1] != '\0') return 0;     /* multi-letter: not a C1 command */
    rewritten = qa_rewrite_configstring_command(cmd, out, out_size);
    if (rewritten >= 0) return rewritten;
    /* p <n> / h <n>: C1 local sound play/stop (ScrCmd_PlayLocalSound / ScrCmd_StopLocalSound).
     * 3.19 Cmd_ExecuteString 'p' (sub_611830) and 'h' (sub_6118C0) take the translated sound slot. */
    if ((cmd[0] == 'p' || cmd[0] == 'h') && cmd[1] == ' ') {
        unsigned long slot = strtoul(cmd + 2, NULL, 10);
        unsigned qa;
        if (!slot || slot >= CODOL_SOUND_SLOTS || !qa_lookup(CODOL_CS_SOUNDS + (unsigned)slot, 3107, &qa) ||
            qa >= 512)
            return 0;
        Com_sprintf(out, out_size, "%c %u", cmd[0], qa);
        return 1;
    }
    /* l <alias> [<vol>]: 3.19 Cmd_ExecuteString case 'l' reads Cmd_Argv(2) with atof() as volume
     * (0x81C860); retained Scr_MusicPlay omits the volume, which would play silent (0.0) on 3.19. */
    if (cmd[0] == 'l' && cmd[1] == ' ') {
        const char *arg = cmd + 2;
        while (*arg == ' ') ++arg;
        if (!*arg) return 0;
        if (strchr(arg, ' '))
            Q_strncpyz(out, cmd, out_size);
        else
            Com_sprintf(out, out_size, "l %s 1.00", arg);
        return 1;
    }
    /* a <n>: select weapon n (C1 wire id), sent when a pickup or script switches the held gun.
     * QA CG_ServerCommand case 'a' (0x562260) sets the weapon selection to QA id n, so a dropped
     * 'a' left the old gun in hand until a manual swap. Guns use the composed id QA holds. */
    if (cmd[0] == 'a' && cmd[1] == ' ') {
        unsigned long raw = strtoul(cmd + 2, NULL, 10);
        int engine = raw ? (CODOL_DirectNativeWeaponsEnabled() ? (int)raw
                                                               : CODOL_WeaponToEngine((unsigned)raw))
                         : 0;
        {
            /* 3.19: its own weapon number for the same name (codol_319_csmap.h) */
            int id = engine > 0 ? CODOL_319WeaponForClient(qa_rewrite_client, (unsigned)engine) : 0;
            if (id <= 0) return 0;
            Com_sprintf(out, out_size, "a %d", id);
            return 1;
        }
    }
    /* r closes every menu in both builds (QA CG_ServerCommand case 'r' -> sub_57B090 with no
     * slot argument). C1 sends a bare v to close the popup it opened with q; QA's v wants the
     * slot, so a bare v becomes r. */
    if (cmd[0] == 'r' && cmd[1] == '\0') { Q_strncpyz(out, "r", out_size); return 1; }
    /* V / W "<line>": C1's all-chat and team-chat lines (G_SayTo, the console's say and tell). QA keeps the
     * letters (cases 86 and 87 fill the IW4 chat ring, sub_57A830), but its HUD is Scaleform and its own chat box
     * talks to the lobby's chat channels, so a ring line is not drawn. codol_qaChatMode 1 (default) sends the
     * line as a game message (f, the feed that shows joins and server prints), 2 sends V/W unchanged, 0 drops
     * it as before. The line already carries the sender's name ("<name>^7: <text>"). */
    if ((cmd[0] == 'V' || cmd[0] == 'W') && cmd[1] == ' ') {
        int mode;
        /* 3.19 draws chat itself: CG_ServerCommand 0x613A40 cases V (unless the dvar at 0x1C24DE8 hides all chat)
         * and W copy the line and push it to its chat display (sub_6114D0, sub_6103A0). */
        { Q_strncpyz(out, cmd, out_size); return 1; }
        mode = Cvar_VariableIntegerValue("codol_qaChatMode");
        if (mode <= 0) return 0;
        Q_strncpyz(out, cmd, out_size);
        if (mode == 1) out[0] = 'f';
        return 1;
    }
    if (cmd[0] == 'w' && cmd[1] == ' ') return qa_rewrite_splash(cmd, out, out_size);
    if (cmd[0] == 'v' && cmd[1] == 0) {
        /* C1 closes the class popup with a bare v after a class pick; QA's v wants the slot of
         * the menu to close, and r did not take the loadout screen down. Name the class menu. */
        {
            int n = CODOL_319MenuSlot("changeclass");
            if (n >= 0) Com_sprintf(out, out_size, "v %d", n);
            else Q_strncpyz(out, "r", out_size);
        }
        return 1;
    }
    /* q/u open and v closes the menu in configstring slot n: QA reads slot 4291+n */
    if (cmd[0] == 'q' || cmd[0] == 'u' || cmd[0] == 'v') {
        unsigned long slot;
        const char *name;
        unsigned qa;
        int constant;
        if (cmd[1] != ' ') return 0;
        slot = strtoul(cmd + 2, NULL, 10);
        name = CODOL_ServerMenuName((unsigned)slot);
        {
            /* 3.19 numbers its own fixed menu list (codol_319_csmap.c); a menu it lacks is not sent */
            int n = name ? CODOL_319MenuSlot(name) : -1;
            if (n < 0) return 0;
            Com_sprintf(out, out_size, "%c %d", cmd[0] == 'v' ? 'v' : 'u', n);
            return 1;
        }
        if (!name || !name[0] ||
            !CODOL_QATranslateConfigstring(CODOL_CS_MENUS + (unsigned)slot, name, &qa, &constant) ||
            qa < 4291 || qa >= 4291 + 64)
            return 0;
        /* QA has no separate 'q' popup verb: open it like 'u' */
        Com_sprintf(out, out_size, "%c %u", cmd[0] == 'v' ? 'v' : 'u', qa - 4291);
        return 1;
    }
    if (!qa_letter_passes(cmd[0])) return 0;
    Q_strncpyz(out, cmd, out_size);
    return 1;
}

size_t CODOL_QAOverlayServerConfigstrings(char **values, const unsigned char *qa_types, size_t count)
{
    const codol_configstrings_t *bank = CODOL_ServerConfigstrings();
    size_t written = 0;
    unsigned i, qa;
    int constant;
    if (!values || !qa_types || !bank) return 0;
    for (i = 0; i < CODOL_MAX_CONFIGSTRINGS; ++i) {
        const char *value = CODOL_GetConfigstring(bank, i);
        char *copy;
        size_t n;
        /* Vehicle definitions C1 inherits as net-consts (the helicopter's) are never published
         * with a "d", and QA holds only defaultvehicle; give QA every live vehicle name here so
         * the entity's definition slot (+88) resolves. */
        if (!value && i >= CODOL_CS_VEHICLES && i < CODOL_CS_VEHICLES + CODOL_VEHICLE_SLOTS)
            value = CODOL_GetConfigstring(CODOL_ServerInheritedConfigstrings(), i);
        /* serverinfo, server id and map center are set by the gamestate writer itself */
        if (!value || !value[0] || i == 0 || i == CODOL_CS_SERVER_ID || i == CODOL_CS_MAP_CENTER)
            continue;
        if (i == CODOL_CS_WEAPON_COUNT) { value = qa_weapon_count_value(); qa = QA_CS_WEAPON_COUNT; }
        else if (!CODOL_QATranslateConfigstring(i, value, &qa, &constant) || constant || qa >= count)
            continue;
        if (qa_types[qa] != QA_UNTYPED && qa_types[qa] != QA_FREE_TEXT) continue;
        {
            char fog_buf[512];
            if (i == CODOL_CS_FOG)
                value = qa_format_319_fog(value, fog_buf, sizeof(fog_buf));
            n = strlen(value) + 1;
            if (n > CODOL_CONFIGSTRING_VALUE_CHARS) continue;
            copy = malloc(n);
            if (!copy) continue;
            memcpy(copy, value, n);
        }
        free(values[qa]);
        values[qa] = copy;
        ++written;
        Com_DPrintf(CON_CHANNEL_SERVER, "QA gamestate cs %u -> %u: %.70s\n", i, qa, value);
    }
    /* composed weapons, in slot order (see load_composed) */
    if (!composed_loaded) load_composed();
    for (i = 0; i < composed_count; ++i) {
        char text[160];
        char *copy;
        qa = QA_WEAPON_BASE + composed_first + i;
        if (qa >= count || (qa_types[qa] != QA_UNTYPED && qa_types[qa] != QA_FREE_TEXT)) break;
        composed_name(i, text, sizeof(text));
        copy = qa_dup(text);
        if (!copy) break;
        free(values[qa]);
        values[qa] = copy;
        ++written;
        Com_Printf(CON_CHANNEL_SERVER, "QA gamestate composed weapon %u: cs %u \"%s\"\n",
                   composed_first + i, qa, text);
    }
    /* then the variants added so far, in their slots (see CODOL_QAComposedVariant) */
    for (i = 0; i < variant_count; ++i) {
        char text[200];
        char *copy;
        qa = QA_WEAPON_BASE + composed_first + composed_count + i;
        if (qa >= count || (qa_types[qa] != QA_UNTYPED && qa_types[qa] != QA_FREE_TEXT)) break;
        variant_name(i, text, sizeof(text));
        copy = qa_dup(text);
        if (!copy) break;
        free(values[qa]);
        values[qa] = copy;
        ++written;
    }
    /* composed-gun model slots ("** ..." names, CODOL_QAWeaponModelSlot) placed so far */
    for (i = 2051; i < 2051 + 1024 && i < count && i < QA_CS_COUNT; ++i) {
        char *copy;
        if (!dynamic[i] || dynamic[i][0] != '*' || dynamic[i][1] != '*') continue;
        copy = qa_dup(dynamic[i]);
        if (!copy) break;
        free(values[i]);
        values[i] = copy;
        ++written;
    }
    /* localized strings placed for HUD elements (qa_place_hud_string); bank-derived ones are already in */
    for (i = 953; i < 952 + 1023 && i < count && i < QA_CS_COUNT; ++i) {
        char *copy;
        if (!dynamic[i] || values[i]) continue;
        copy = qa_dup(dynamic[i]);
        if (!copy) break;
        values[i] = copy;
        ++written;
    }
    /* the fallback first-person arms model, when it is not a net-const */
    {
        unsigned arms = CODOL_QADefaultArmsModel();
        const char *name = arms ? CODOL_QADefaultArmsName() : NULL;
        if (arms && name && arms < count && !(constants[arms] && !Q_stricmp(constants[arms], name)) &&
            (qa_types[arms] == QA_UNTYPED || qa_types[arms] == QA_FREE_TEXT)) {
            char *copy = qa_dup(name);
            if (copy) { free(values[arms]); values[arms] = copy; ++written; }
            Com_Printf(CON_CHANNEL_SERVER, "QA gamestate arms model: cs %u \"%s\"\n", arms, name);
        }
    }
    /* the count must cover them even when the C1 bank has no count slot set */
    if (composed_count && QA_CS_WEAPON_COUNT < count) {
        char *copy = qa_dup(qa_weapon_count_value());
        if (copy) { free(values[QA_CS_WEAPON_COUNT]); values[QA_CS_WEAPON_COUNT] = copy; }
    }
    return written;
}

/* QA registers its weapon HUD records (display name, cg_weaponInfos) in CG_Init and on the
* configstring-modified path as `for (i = 1; i < atoi(CL_GetConfigString(6800)); ++i) CG_RegisterWeapon(i)`
* (0x443050, 0x5597D0). The weapons are net-consts, so the count is the whole constant window:
* highest "wep" constant id + 1. Without it a never-raised secondary has a NULL display name and
* the HUD weapon-name element crashes on a weapon switch (0x449C10 -> 0xAA61A4). */
static unsigned qa_max_constant_weapon(void)
{
    unsigned i, max_id = 0;
    ensure_ncs_current();
    for (i = 1; i < 900 && QA_WEAPON_BASE + i < QA_CS_COUNT; ++i)
        if (constants[QA_WEAPON_BASE + i]) max_id = i;
    return max_id;
}

/* Composed weapons. A plain QA weapon definition ("vector_mp") carries a placeholder
 * viewmodel: the gun and hands come from the assembly QA builds for a weapon named
 * "** <base> <camo> <x> <part>..." (sub_42C5C0 -> sub_42E3B0; the viewmodel builder 0x5587E0
 * takes the assembly's models instead of def+16 when the name starts with '*'). The client
 * registers such a name at the next weapon index, so composed weapon k must sit at QA weapon
 * id first+k (configstring 5443+first+k) with first = highest net-const weapon + 1, in order.
 * The 2.6.9.7 server sends these as "d <cs> ** ..." configstrings and holds the composed id.
 *
 * codol_qaComposeWeapons lists the plain QA ids to publish this way (space separated). */
/* codol_qaWeaponParts "<id|*>:<part>[/<part>...],..." attaches client part ids to the composed
 * names, so sights/mags/grips render on the viewmodel. "*" applies to every published gun (for
 * weapons debugging); a per-id entry wins over the shared one. Ids the client does not know are
 * kept only if the client accepted them at registration time (an empty dword_17E5848 entry makes
 * sub_42E3B0 skip that part), so a bad id costs the part, not the weapon. */
static void load_parts(void)
{
    const cvar_t *cv = Cvar_FindVar("codol_qaWeaponParts");
    const char *p;
    memset(composed_nparts, 0, sizeof(composed_nparts));
    composed_nparts_any = 0;
    if (!cv || !cv->string[0]) return;
    for (p = cv->string; *p; ) {
        char *end;
        unsigned long id = 0;
        unsigned char *cnt;
        unsigned short *dst;
        unsigned k;
        int any = 0;
        while (*p == ' ' || *p == ',' || *p == ';') ++p;
        if (!*p) break;
        if (*p == '*') { any = 1; ++p; }
        else {
            id = strtoul(p, &end, 10);
            if (end == p) { while (*p && *p != ',') ++p; continue; }
            p = end;
        }
        if (*p != ':') { while (*p && *p != ',') ++p; continue; }
        ++p;
        if (any) { dst = composed_parts_any; cnt = &composed_nparts_any; }
        else {
            for (k = 0; k < composed_count; ++k) if (composed_base[k] == (unsigned)id) break;
            if (k >= composed_count) { while (*p && *p != ',') ++p; continue; }
            dst = composed_parts[k]; cnt = &composed_nparts[k];
        }
        while (*p && *p != ',' && *p != ';') {
            unsigned long part = strtoul(p, &end, 10);
            if (end == p) { ++p; continue; }
            p = end;
            if (part && part < 16384 && *cnt < QA_COMPOSED_PARTS)
                dst[(*cnt)++] = (unsigned short)part;
            while (*p == '/' || *p == ' ') ++p;
        }
    }
}

/* The full composed name: "** <base> <camo> <x> <part>..." (tag "*", base, camo 0, x 0, then
 * the per-weapon parts and the shared ones). */
static void composed_name(unsigned k, char *out, size_t n)
{
    unsigned i;
    int len;
    Com_sprintf(out, n, "** %u 0 0", composed_base[k]);
    len = (int)strlen(out);
    for (i = 0; i < composed_nparts[k] && len + 12 < (int)n; ++i)
        len += Com_sprintf(out + len, n - (size_t)len, " %u", composed_parts[k][i]);
    for (i = 0; i < composed_nparts_any && len + 12 < (int)n; ++i)
        len += Com_sprintf(out + len, n - (size_t)len, " %u", composed_parts_any[i]);
}

/* codol_qaGunBasesPath: the QA weapon ids the client itself assembles (those with an
 * allowed-parts row, word_17F8248[128*id]; tools: build\tmp\qaguns.py), one "id<TAB>name"
 * per line. A plain QA gun def has no gun model of its own (only tag_origin), so a gun left
 * out of the composed set is drawn as bare hands. The list must leave out bases with an
 * alternate weapon (csg12ss, g36css): composing one registers a composed alt weapon in the
 * next client slot, every later composed id is then off by one and the client drops with
 * "181 %s %d %d". Returns the number of ids read. */
static unsigned char gun_bases[900];

static unsigned load_gun_bases(void)
{
    const cvar_t *path = Cvar_FindVar("codol_qaGunBasesPath");
    FILE *f;
    char line[256];
    unsigned n = 0;
    memset(gun_bases, 0, sizeof(gun_bases));
    if (!path || !path->string[0] || !(f = fopen(path->string, "rb"))) return 0;
    while (fgets(line, sizeof(line), f)) {
        char *end;
        unsigned long id = strtoul(line, &end, 10);
        if (end == line || id == 0 || id >= sizeof(gun_bases)) continue;
        gun_bases[id] = 1;
        ++n;
    }
    fclose(f);
    return n;
}

static void load_composed(void)
{
    const cvar_t *cv = Cvar_FindVar("codol_qaComposeWeapons");
    const char *p;
    unsigned k;
    composed_loaded = 1;
    composed_count = 0;
    composed_first = qa_max_constant_weapon() + 1;
    if (!cv || !cv->string[0]) return;
    /* "all": every net-const gun. With the client's own gun list, every gun it assembles:
     * the server's definitions only cover weapons loaded so far, and a bot's gun loads after
     * the first gamestate (its killcam then showed hands with no gun). Without the list,
     * every net-const weapon this server has loaded as a hand-held gun. */
    if (!Q_stricmp(cv->string, "all")) {
        unsigned id, listed = load_gun_bases();
        for (id = 1; id < composed_first && composed_count < QA_COMPOSED_MAX &&
                     composed_first + composed_count < 900; ++id)
            if (constants[QA_WEAPON_BASE + id] &&
                (listed ? id < sizeof(gun_bases) && gun_bases[id] : CODOL_QAWeaponIsGun(id)))
                composed_base[composed_count++] = id;
        load_parts();
        Com_Printf(CON_CHANNEL_SERVER, "QA composed weapons: %u guns published from weapon id %u (%s)\n",
                   composed_count, composed_first, listed ? "client gun list" : "loaded server guns");
        return;
    }
    for (p = cv->string; *p && composed_count < QA_COMPOSED_MAX; ) {
        char *end;
        unsigned long id = strtoul(p, &end, 10);
        if (end == p) { ++p; continue; }
        p = end;
        if (!id || id >= composed_first || !constants[QA_WEAPON_BASE + id]) continue;
        if (composed_first + composed_count >= 900) break;
        for (k = 0; k < composed_count; ++k) if (composed_base[k] == id) break;
        if (k < composed_count) continue;
        composed_base[composed_count++] = (unsigned)id;
    }
    load_parts();
    Com_Printf(CON_CHANNEL_SERVER, "QA composed weapons: %u published from weapon id %u\n",
               composed_count, composed_first);
}

int CODOL_QAComposedWeapon(unsigned plain)
{
    unsigned k;
    if (!composed_loaded) load_composed();
    for (k = 0; k < composed_count; ++k)
        if (composed_base[k] == plain) return (int)(composed_first + k);
    return (int)plain;
}

/* Composed variants: a gun with its attachment parts ("** <base> 0 0 <part>..."), one per
 * distinct (base, parts) a held weapon has needed, in the slots after the per-base composed
 * guns. They are added mid-match (the client registers a weapon configstring at slot - 5443
 * and needs it to be the next index, which an append always is) and kept for the process, so
 * every later gamestate carries them in the same slots. */
/* a plain weapon name in a variant slot (CODOL_QAPlainVariant): a skin only the client defines (r1-mod's private
 * 3.19 module clones deserteaglewargod_mp from deserteaglejade_mp), registered by the client under that name */
static char variant_plain[QA_VARIANT_MAX][48];

static void variant_name(unsigned v, char *out, size_t n)
{
    unsigned i;
    int len;
    if (variant_plain[v][0]) {
        Q_strncpyz(out, variant_plain[v], (int)n);
        return;
    }
    /* The client's own composed alt (qa3333 sub_42DFF0): "*<tag> <alt> <camo> <parent assembly> <parent parts>",
     * the parent's assembly being its index among the composed guns (first composed id 0); observed
     * "** 31 0 166 9641 1690" for "** 65 0 0 9641 1690" at id 455 with composed ids from 289. The same name
     * announced in the slot gives the client the assembled model it draws the alt with (sub_42E6D0). */
    /* That name is one of two (sub_42DFF0): the form above when the alt is a mode of the same gun, and
     * "** <alt> 0 <parent assembly>" with no camo and none of the parent's parts when it is another weapon
     * (mcsevent_mp with a camo and attachments: the client registered "** 108 0 167", the slot said
     * "** 108 16 167 16031 2385 ...", a second weapon at the next index, and that join and every later one
     * ended in "181 ** 108 16 167 ... 458 457", 2026-11-15). The client registers its alt by itself in the
     * slot after the gun and skips an empty weapon configstring (0x57A358, 0x445C5F), so the slot is left
     * without a name: the client's own stands. */
    if (variant_alt_slot[v] && v > 0) {
        out[0] = 0;
        return;
    }
    Com_sprintf(out, n, "** %u %u 0", variant_base[v], variant_camo[v]);
    len = (int)strlen(out);
    for (i = 0; i < variant_nparts[v] && len + 12 < (int)n; ++i)
        len += Com_sprintf(out + len, n - (size_t)len, " %u", variant_parts[v][i]);
}

int CODOL_QAComposedVariant(unsigned plain, const unsigned short *parts, unsigned nparts, unsigned alt_plain,
                            unsigned camo, int *created, int *alt_id)
{
    unsigned v, i, first, need = alt_plain ? 2u : 1u;
    if (created) *created = 0;
    if (alt_id) *alt_id = 0;
    if (!composed_loaded) load_composed();
    if (camo > 255) camo = 0;
    if ((!parts || !nparts) && !camo) return CODOL_QAComposedWeapon(plain);
    if (!parts) nparts = 0;
    if (nparts > QA_VARIANT_PARTS) nparts = QA_VARIANT_PARTS;
    first = composed_first + composed_count;
    for (v = 0; v < variant_count; ++v) {
        if (variant_plain[v][0] || variant_alt_slot[v] || variant_base[v] != plain || variant_nparts[v] != nparts ||
            variant_camo[v] != camo) continue;
        for (i = 0; i < nparts && variant_parts[v][i] == parts[i]; ++i) {}
        if (i == nparts) {
            if (alt_id && v + 1 < variant_count && variant_alt_slot[v + 1]) *alt_id = (int)(first + v + 1);
            return (int)(first + v);
        }
    }
    /* client limits: 400 assembled guns (0x18178C0, 0x1CA340 / 4692), weapon ids below 900 */
    if (variant_count + need > QA_VARIANT_MAX || composed_count + variant_count + need > QA_COMPOSED_MAX ||
        first + variant_count + need > 900)
        return CODOL_QAComposedWeapon(plain);
    v = variant_count++;
    variant_base[v] = plain;
    variant_nparts[v] = (unsigned char)nparts;
    variant_alt_slot[v] = 0;
    variant_camo[v] = (unsigned char)camo;
    for (i = 0; i < nparts; ++i) variant_parts[v][i] = parts[i];
    if (alt_plain) {
        /* the client's own composed alt lands here; its plain id maps requests back to the alt */
        unsigned a = variant_count++;
        variant_base[a] = alt_plain;
        variant_camo[a] = (unsigned char)camo;
        variant_nparts[a] = (unsigned char)nparts;    /* the client copies the gun's parts */
        for (i = 0; i < nparts; ++i) variant_parts[a][i] = parts[i];
        variant_alt_slot[a] = 1;
        if (alt_id) *alt_id = (int)(first + a);
    }
    if (created) *created = 1;
    return (int)(first + v);
}

int CODOL_QAComposedVariantCommands(unsigned id, char *slot_cmd, size_t slot_size,
                                    char *count_cmd, size_t count_size)
{
    char name[200];
    unsigned first;
    if (!composed_loaded) load_composed();
    first = composed_first + composed_count;
    if (id < first || id >= first + variant_count) return 0;
    variant_name(id - first, name, sizeof(name));
    Com_sprintf(slot_cmd, slot_size, "d %u %s", QA_WEAPON_BASE + id, name);
    Com_sprintf(count_cmd, count_size, "d %u %s", QA_CS_WEAPON_COUNT, qa_weapon_count_value());
    return 1;
}

/* mp part table of the client (dword_17E5848: index -> name "<attachment><base>"), from
 * codol_qaPartsPath (index<TAB>name; build\tmp\parts.py dump). */
#define QA_PART_NAMES 16384
static char *part_name[QA_PART_NAMES];
static int parts_loaded;

int CODOL_QAPartIndex(const char *name)
{
    unsigned i;
    if (!parts_loaded) {
        const cvar_t *path = Cvar_FindVar("codol_qaPartsPath");
        FILE *f;
        char line[256];
        parts_loaded = 1;
        if (path && path->string[0] && (f = fopen(path->string, "rb")) != NULL) {
            while (fgets(line, sizeof(line), f)) {
                char *tab, *end;
                unsigned long index = strtoul(line, &tab, 10);
                if (*tab != '\t' || !index || index >= QA_PART_NAMES) continue;
                end = strpbrk(tab + 1, "\r\n");
                if (end) *end = 0;
                free(part_name[index]);
                part_name[index] = qa_dup(tab + 1);
            }
            fclose(f);
        }
    }
    if (!name || !name[0]) return 0;
    for (i = 1; i < QA_PART_NAMES; ++i)
        if (part_name[i] && !Q_stricmp(part_name[i], name)) return (int)i;
    return 0;
}

/* QA part (attachment) name of a QA part number, NULL when unknown */
const char *CODOL_QAPartNameOf(unsigned index)
{
    (void)CODOL_QAPartIndex(NULL);   /* loads the table */
    return index && index < QA_PART_NAMES ? part_name[index] : NULL;
}

unsigned CODOL_QAPlainWeapon(unsigned qa)
{
    unsigned first;
    if (!composed_loaded) load_composed();
    if (qa >= composed_first && qa < composed_first + composed_count)
        return composed_base[qa - composed_first];
    first = composed_first + composed_count;
    if (qa >= first && qa < first + variant_count)
        return variant_base[qa - first];
    return qa;
}

/* First-person arms when the server has none of its own (QA player arms come from the
 * character customisation items, e.g. hands "han_basic_ss_m_vmchar_wht"; the MW2 net-const
 * "viewhands_player_tf141" has a different rig and the CoDOL weapon animations twist it).
 * codol_qaDefaultArms names the model; it gets a QA model slot (2051..3074) by name. */
const char *CODOL_QADefaultArmsName(void)
{
    const cvar_t *cv = Cvar_FindVar("codol_qaDefaultArms");
    /* A jacket item's first-person model is the arms rig root (it carries tag_weapon); a hands
     * item ("han_*_vmchar") merges onto it and alone drops the client with "1073 tag_weapon". */
    return cv && cv->string[0] ? cv->string : "fja_redsnake_ss_f_vmchar";
}

unsigned CODOL_QADefaultArmsModel(void)
{
    unsigned qa = 0;
    int constant = 0;
    if (!CODOL_QATranslateConfigstring(CODOL_CS_MODELS + 1, CODOL_QADefaultArmsName(), &qa, &constant))
        return 0;
    return qa > 2051 && qa < 2051 + 1024 ? qa : 0;
}

static const char *qa_weapon_count_value(void)
{
    static char text[16];
    {
        /* 3.19 (cgame sub_590A60, configstring 12246): CG_RegisterWeapon (sub_58F370)
         * for 1 .. count - 1 at load and for each new id when it grows. Base net-consts
         * occupy 1 .. CODOL_319_COMPOSED_FIRST - 1 (1223), and composed guns occupy
         * CODOL_319_COMPOSED_FIRST .. + CODOL_319ComposedCount() - 1. Including composed
         * slots here ensures CG_RegisterWeapon populates dword_1C1DBEC[w] (pickup/HUD icon)
         * and cg_weaponsArray[w] (display name) for both streaming and non-streaming
         * composed weapons (sub_59B560 only queues streaming marketplace items). */
        unsigned total = (unsigned)CODOL_319_COMPOSED_FIRST + CODOL_319ComposedCount();
        if (total > 1700u) total = 1700u;
        Com_sprintf(text, sizeof(text), "%u", total);
        return text;
    }
    if (!composed_loaded) load_composed();
    Com_sprintf(text, sizeof(text), "%u", composed_first + composed_count + variant_count);
    return text;
}
const char *CODOL_QAWeaponName(unsigned qa_id)
{
    unsigned index = QA_WEAPON_BASE + qa_id;
    ensure_ncs_current();
    if (!qa_id || qa_id >= 900) return NULL;
    return constants[index] ? constants[index] : dynamic[index];
}

/* name -> QA weapon id, remembered: the search compares up to 900 slots twice each, and start-up asks it for every
 * weapon (about a third of the start-up time, 2026-11-16). A hit is checked against the slot's current name, so a
 * slot renamed since only costs the search again; a name not found is never remembered. */
#define QA_NAME_CACHE 2048
static struct { unsigned hash; unsigned short id; } qa_name_cache[QA_NAME_CACHE];
static unsigned qa_name_hash(const char *name)
{
    unsigned h = 2166136261u;
    for (; *name; ++name) h = (h ^ (unsigned char)tolower((unsigned char)*name)) * 16777619u;
    return h ? h : 1u;
}
static int qa_weapon_slot_is(unsigned id, const char *name)
{
    unsigned i = QA_WEAPON_BASE + id;
    return id && id < 900 && i < QA_CS_COUNT &&
           ((constants[i] && !Q_stricmp(constants[i], name)) || (dynamic[i] && !Q_stricmp(dynamic[i], name)));
}

int CODOL_QAWeaponIdForName(const char *name)
{
    unsigned i, h, k, slot;
    ensure_ncs_current();
    if (!name || !name[0]) return 0;
    h = qa_name_hash(name);
    for (k = 0; k < 8; ++k) {
        slot = (h + k) & (QA_NAME_CACHE - 1);
        if (qa_name_cache[slot].hash == h && qa_weapon_slot_is(qa_name_cache[slot].id, name))
            return qa_name_cache[slot].id;
    }
    for (i = QA_WEAPON_BASE + 1; i < QA_WEAPON_BASE + 900 && i < QA_CS_COUNT; ++i)
        if ((constants[i] && !Q_stricmp(constants[i], name)) ||
            (dynamic[i] && !Q_stricmp(dynamic[i], name))) {
            unsigned id = i - QA_WEAPON_BASE;
            for (k = 0, slot = h & (QA_NAME_CACHE - 1); k < 8; ++k) {
                unsigned s2 = (h + k) & (QA_NAME_CACHE - 1);
                if (!qa_name_cache[s2].hash || qa_name_cache[s2].hash == h) { slot = s2; break; }
            }
            qa_name_cache[slot].hash = h;
            qa_name_cache[slot].id = (unsigned short)id;
            return (int)id;
        }
    return -1;
}

/* QA 3.3.3.3 sends its player name base64-encoded in the connect userinfo and every userinfo
 * update ("YUNsaWVudA==" is "aClient"). Decode in place when the whole value is valid base64;
 * anything else (a C1 client, a plain name) is left alone. Returns 1 when decoded. */
int CODOL_QADecodeBase64Name(const char *in, char *out, size_t out_size)
{
    static const char alphabet[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    size_t n = in ? strlen(in) : 0, i, o = 0;
    unsigned bits = 0, acc = 0, pad = 0;
    if (!in || !out || out_size < 2 || n < 4 || (n & 3)) return 0;
    for (i = 0; i < n; ++i) {
        const char *p;
        if (in[i] == '=') { if (i < n - 2) return 0; ++pad; continue; }
        if (pad) return 0;
        p = strchr(alphabet, in[i]);
        if (!p || !in[i]) return 0;
        acc = (acc << 6) | (unsigned)(p - alphabet);
        bits += 6;
        if (bits >= 8) {
            unsigned c = (acc >> (bits - 8)) & 0xFF;
            bits -= 8;
            if (c < 32 || c == 127 || o + 1 >= out_size) return 0;
            out[o++] = (char)c;
        }
    }
    if (!o) return 0;
    out[o] = 0;
    {
        /* A name cannot hold ';': userinfo refuses it and it separates the game log's fields. The IW4x colour code
         * ^; (r1-mod: the server's colour) becomes ^<, which r1-mod draws the same way; any other ';' goes. */
        size_t r, w2 = 0;
        for (r = 0; out[r]; ++r) {
            if (out[r] == ';') {
                if (w2 && out[w2 - 1] == '^') out[w2++] = '<';
                continue;
            }
            out[w2++] = out[r];
        }
        out[w2] = 0;
        if (!w2) return 0;
    }
    return 1;
}

const char *CODOL_QAMenuName(unsigned qa_slot)
{
    unsigned index = 4291 + qa_slot;
    ensure_ncs_current();
    if (qa_slot >= 64) return NULL;
    return constants[index] ? constants[index] : dynamic[index];
}

static int qa_rewrite_configstring_command(const char *cmd, char *out, size_t out_size)
{
    const char *p, *value;
    unsigned long index;
    unsigned qa;
    int constant;
    if (!cmd || cmd[0] != 'd' || cmd[1] != ' ') return -1;
    p = cmd + 2;
    if (*p < '0' || *p > '9') return -1;
    index = strtoul(p, (char **)&p, 10);
    if (*p != ' ' && *p != '\0') return -1;
    value = *p ? p + 1 : p;
    if (index == CODOL_CS_WEAPON_COUNT) {
        int slot = CODOL_319ConfigstringIndex(QA_CS_WEAPON_COUNT);
        if (slot < 0) return 0;
        if (Com_sprintf(out, out_size, "d %u %s", (unsigned)slot, qa_weapon_count_value()) < 0) return 0;
        return 1;
    }
    if (!CODOL_QATranslateConfigstring((unsigned)index, value, &qa, &constant) || constant) return 0;
    {
        /* 3.19.26.22 clients: the QA slot renumbered (codol_319_csmap.h); none, or a 3.19 net-const: dropped */
        int slot = CODOL_319ConfigstringIndex(qa);
        char fog_buf[512];
        if (slot < 0) return 0;
        qa = (unsigned)slot;
        if (index == CODOL_CS_FOG)
            value = qa_format_319_fog(value, fog_buf, sizeof(fog_buf));
    }
    if (Com_sprintf(out, out_size, "d %u %s", qa, value) < 0) return 0;
    return 1;
}

/* A HUD label or text whose localized string the client was never given: an inherited C1 constant
 * (MP_PLUS, the score popup's "+" label, precached by _rank.gsc) is not in the server bank, so the
 * gamestate overlay never placed it and the popup showed a bare number. Place it in a free QA "loc"
 * slot and announce it; the overlay replays placed slots to later clients. 0 when it cannot. */
static unsigned qa_place_hud_string(unsigned c1_index)
{
    const char *name = CODOL_GetEffectiveConfigstring(CODOL_ServerConfigstrings(),
        CODOL_ServerInheritedConfigstrings(), c1_index);
    unsigned qa;
    int constant = 0;
    char cmd[MAX_STRING_CHARS];
    if (name) {
        /* 3.19 localizes only the short faction names (Ember Forge's dedrun takes MP_TASKFORCE_SHORT_NAME /
         * MP_OPFORCE_COMPOSITE_SHORT_NAME from 3.19's mp/scriptClientData.csv); the long ones from C1's
         * factiontable showed as raw keys at the top of the screen when a match began (2026-11-17) */
        static const char *const team[][2] = {
            {"MP_TASKFORCE_NAME", "MP_TASKFORCE_SHORT_NAME"}, {"MP_OPFORCE_COMPOSITE_NAME", "MP_OPFORCE_COMPOSITE_SHORT_NAME"},
            {"MP_MILITIA_NAME", "MP_MILITIA_SHORT_NAME"}, {"MP_SEALS_UDT_NAME", "MP_SEALS_UDT_SHORT_NAME"},
            {"MP_US_ARMY_NAME", "MP_US_ARMY_SHORT_NAME"},
        };
        unsigned t;
        for (t = 0; t < sizeof(team) / sizeof(team[0]); ++t)
            if (!strcmp(name, team[t][0])) {
                /* placed once: the lookup by the renamed string never finds it again and re-sent the "d" on every
                 * frame (545 reliable commands in a minute, 2026-11-17) */
                if (qa_hud_team_placed[t]) return qa_hud_team_placed[t];
                name = team[t][1];
                if (qa_translate(c1_index, name, &qa, &constant, 1) && qa > 952 && qa <= 952 + 1023) {
                    if (!constant) {
                        Com_sprintf(cmd, sizeof(cmd), "%cd %u %s", 2, qa, name);
                        SV_GameSendServerCommand(-1, 1, cmd);
                    }
                    qa_hud_team_placed[t] = qa - 952;
                    return qa_hud_team_placed[t];
                }
                return 0;
            }
    }
    if (!name || !name[0] || !qa_translate(c1_index, name, &qa, &constant, 1) || qa <= 952 || qa > 952 + 1023)
        return 0;
    if (!constant) {
        Com_sprintf(cmd, sizeof(cmd), "%cd %u %s", 2, qa, name);
        SV_GameSendServerCommand(-1, 1, cmd);
        Com_DPrintf(CON_CHANNEL_SERVER, "QA hud string placed: cs %u -> %u %s\n", c1_index, qa, name);
    }
    return qa - 952;
}

/* C1 hudelem wire fields that index configstrings (codol_engine_state.c CODOL_BuildEngineHudElement),
 * by table index: 4 material (+0x4c, cs 4275+n), 22 text and 33 label (+0x84/+0x40, cs 680+n). */
int CODOL_QATranslateHud(codol_hud_state_t *hud, unsigned *missing)
{
    static const struct { unsigned field, c1_base, qa_base, limit; } refs[] = {
        {4, CODOL_CS_MATERIALS, 4355, CODOL_HUD_MATERIAL_SLOTS},
        {22, CODOL_CS_LOCALIZEDSTRINGS, 952, CODOL_LOCALIZED_SLOTS},
        {33, CODOL_CS_LOCALIZEDSTRINGS, 952, CODOL_LOCALIZED_SLOTS},
    };
    unsigned a, e, r, lost = 0;
    if (!hud) return 0;
    for (a = 0; a < 2; ++a)
        for (e = 0; e < hud->count[a] && e < CODOL_HUD_SLOTS; ++e)
            for (r = 0; r < sizeof(refs) / sizeof(refs[0]); ++r) {
                uint32_t *v = &hud->elements[a][e].field[refs[r].field];
                unsigned qa = 0;
                if (!*v) continue;
                if (refs[r].field == 4 && *v < refs[r].limit) {
                    /* 3.19 numbers its HUD materials itself (net-consts from 4873): the QA slot named another
                     * material or none there, and the hitmarker never showed (2026-11-17) */
                    const char *name = CODOL_GetEffectiveConfigstring(CODOL_ServerConfigstrings(),
                        CODOL_ServerInheritedConfigstrings(), refs[r].c1_base + *v);
                    int id = CODOL_319MaterialId(name);
                    if (id <= 0) ++lost;
                    *v = id > 0 ? (uint32_t)id : 0;
                    continue;
                }
                if (*v < refs[r].limit && !qa_lookup(refs[r].c1_base + *v, refs[r].qa_base, &qa) &&
                    refs[r].qa_base == 952)
                    qa = qa_place_hud_string(refs[r].c1_base + *v);
                if (*v >= refs[r].limit || !qa || qa > 1023) {
                    qa = 0;
                    ++lost;
                }
                *v = qa;
            }
    for (e = 0; e < CODOL_OBJECTIVE_SLOTS; ++e) {
        uint32_t icon = hud->objectives[e].field[3];
        if (!hud->objectives[e].state || !icon) continue;
        if (icon < CODOL_HUD_MATERIAL_SLOTS) {
            const char *name = CODOL_GetEffectiveConfigstring(CODOL_ServerConfigstrings(),
                CODOL_ServerInheritedConfigstrings(), CODOL_CS_MATERIALS + icon);
            int id = CODOL_319MaterialId(name);
            hud->objectives[e].field[3] = id > 0 ? (uint32_t)id : 0;
        } else {
            hud->objectives[e].field[3] = 0;
        }
    }
    if (missing) *missing = lost;
    return 1;
}

static void reset_dynamic_state(void)
{
    unsigned i;
    for (i = 0; i < QA_CS_COUNT; ++i) {
        free(dynamic[i]);
        dynamic[i] = NULL;
    }
    memset(qa_name_cache, 0, sizeof(qa_name_cache));
    memset(qa_hud_team_placed, 0, sizeof(qa_hud_team_placed));
    repl_loaded = 0;
    composed_loaded = 0;
    composed_count = 0;
    variant_count = 0;
    ++qa_names_generation;
}

void CODOL_QACsmapResetForSpawn(void)
{
    reset_dynamic_state();
    if (V461_NcsIsLoaded() && V461_NcsGeneration() != loaded_v461_gen)
        sync_from_v461_if_loaded();
}

int CODOL_QALookupSlot(unsigned c1_index, unsigned qa_base, unsigned *qa_slot)
{
    return qa_slot ? qa_lookup(c1_index, qa_base, qa_slot) : 0;
}

int CODOL_QALookupConstantSlot(unsigned c1_index, unsigned qa_base, unsigned *qa_slot)
{
    const char *name = CODOL_GetEffectiveConfigstring(CODOL_ServerConfigstrings(),
        CODOL_ServerInheritedConfigstrings(), c1_index);
    unsigned qa;
    int constant = 0;
    if (!qa_slot || !name || !name[0] || !qa_translate(c1_index, name, &qa, &constant, 0) ||
        !constant || qa <= qa_base)
        return 0;
    *qa_slot = qa - qa_base;
    return 1;
}
