/* Regression test for CoD Online 3.19 transforming & UATT alt-fire reload,
 * composed alt-fire client wire aliasing, and class-change weapon cleanup.
 *
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "q_shared.h"
#include "qcommon_io.h"
#include "cmd.h"
#include "server.h"
#include "g_shared.h"
#include "player.h"
#include "bg_public.h"
#include "xassets/weapondef.h"
#include "cvar.h"
#include "codol_assets.h"
#include "codol_engine_state.h"
#include "codol_319_csmap.h"
#include "codol_319_entities.h"
#include "codol_319_pmweapon.h"
#include "codol_319_snapshot.h"
#include "codol_319_weapon_state_map.h"
#include "codol_glass_snapshot.h"
#include "codol_player_arrays.h"
#include "codol_playerstate_ext.h"
#include "codol_usercmd.h"
#include "codol_weapon_input.h"
#include "codol_qa_inventory.h"
#include "codol_qa_loadout.h"
#include "codol_qa_playerstate.h"
#include "codol_qa_weapon_native.h"
#include "codol_sv_weapons.h"
#include "codol_weapon_bits.h"
#include "codol_weapon_compose.h"
#include "codol_weapon_registry.h"
#include "codol_weapon_state.h"
#include "v461_attach.h"
#include "v461_ncs.h"
#include "v461_tables.h"
#include "v461_weapon.h"
#include "pm319_defs.h"
#include "pm319_types.h"

#include <assert.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifndef _WIN32
#include <strings.h>
#endif

static int test_stricmp(const char *a, const char *b)
{
#ifdef _WIN32
    return _stricmp(a, b);
#else
    return strcasecmp(a, b);
#endif
}

static int test_strnicmp(const char *a, const char *b, int n)
{
#ifdef _WIN32
    return _strnicmp(a, b, (size_t)n);
#else
    return strncasecmp(a, b, (size_t)n);
#endif
}

/* ---- Minimal cvar / common / engine environment stubs ---- */
typedef struct {
    const char *name;
    cvar_t cv;
    const char *init;
    int kind;
    char buf[128];
} test_cvar_t;

static test_cvar_t g_cvars[] = {
    { "codol_319WeaponAnims", {0}, "0", 0, {0} },
    { "codol_319Arms", {0}, "none", 1, {0} },
    { "codol_319TracePmWeapon", {0}, "0", 0, {0} },
    { "bg_weaponTraceAds", {0}, "0", 0, {0} },
    { "codol_319TraceAds", {0}, "0", 0, {0} },
    { "bg_weaponDispatch", {0}, "0", 0, {0} },
    { "bg_legacyTimings", {0}, "0", 0, {0} },
    { "bg_legacyAnims", {0}, "0", 0, {0} },
    { "bg_legacyDoubleTap", {0}, "0", 0, {0} },
    { "codol_iw4SpawnRaise", {0}, "0", 0, {0} },
    { "perk_weapReloadMultiplier", {0}, "0.5", 2, {0} },
    { "perk_weapRateMultiplier", {0}, "0.75", 2, {0} },
    { "perk_weapSpreadMultiplier", {0}, "0.65", 2, {0} },
    { "codol_319TypesPath", {0}, "", 1, {0} },
    { "mapname", {0}, "mp_nuked", 1, {0} },
    { "g_gametype", {0}, "dm", 1, {0} },
};
static test_cvar_t g_dyn_cvars[32];
static size_t g_dyn_cvar_count;

static void init_cvars(void)
{
    size_t i;
    for (i = 0; i < sizeof(g_cvars) / sizeof(g_cvars[0]); ++i) {
        snprintf(g_cvars[i].buf, sizeof(g_cvars[i].buf), "%s", g_cvars[i].init);
        g_cvars[i].cv.name = (char *)g_cvars[i].name;
        if (g_cvars[i].kind == 1) g_cvars[i].cv.string = g_cvars[i].buf;
        else if (g_cvars[i].kind == 2) g_cvars[i].cv.value = (float)atof(g_cvars[i].buf);
        else g_cvars[i].cv.integer = atoi(g_cvars[i].buf);
    }
}

cvar_t *Cvar_FindVar(const char *name)
{
    size_t i;
    if (!name) return NULL;
    for (i = 0; i < sizeof(g_cvars) / sizeof(g_cvars[0]); ++i) {
        if (!test_stricmp(g_cvars[i].name, name)) return &g_cvars[i].cv;
    }
    for (i = 0; i < g_dyn_cvar_count; ++i) {
        if (!test_stricmp(g_dyn_cvars[i].name, name)) return &g_dyn_cvars[i].cv;
    }
    return NULL;
}

cvar_t *Cvar_RegisterInt(const char *name, int value, int minv, int maxv, unsigned short flags, const char *desc)
{
    cvar_t *found = Cvar_FindVar(name);
    test_cvar_t *slot;
    (void)minv; (void)maxv; (void)flags; (void)desc;
    if (found) return found;
    assert(g_dyn_cvar_count < sizeof(g_dyn_cvars) / sizeof(g_dyn_cvars[0]));
    slot = &g_dyn_cvars[g_dyn_cvar_count++];
    slot->name = name ? name : "";
    snprintf(slot->buf, sizeof(slot->buf), "%d", value);
    slot->cv.name = (char *)slot->name;
    slot->cv.integer = value;
    return &slot->cv;
}

cvar_t *CODOL_319TypesPathCvar(void) { return Cvar_FindVar("codol_319TypesPath"); }
cvar_t *com_developer = NULL;
void QDECL Com_DPrintf(conChannel_t ch, const char *fmt, ...) { (void)ch; (void)fmt; }
void QDECL Com_Printf(conChannel_t ch, const char *fmt, ...) { (void)ch; (void)fmt; }
void QDECL Com_PrintWarning(conChannel_t ch, const char *fmt, ...) { (void)ch; (void)fmt; }
int Sys_MicrosecondsLong(void) { return 0; }
int Q_stricmpn(const char *s1, const char *s2, int n) { return test_strnicmp(s1, s2, n); }
int Q_stricmp(const char *s1, const char *s2) { return test_stricmp(s1, s2); }
int Q_strncmp(const char *s1, const char *s2, int n) { return strncmp(s1, s2, (size_t)n); }
void Q_strncpyz(char *dest, const char *src, int destsize)
{
    if (!dest || destsize <= 0) return;
    if (!src) { dest[0] = 0; return; }
    strncpy(dest, src, (size_t)destsize - 1);
    dest[destsize - 1] = 0;
}
int QDECL Com_sprintf(char *dest, int size, const char *fmt, ...)
{
    va_list ap;
    int r;
    va_start(ap, fmt);
    r = vsnprintf(dest, (size_t)size, fmt, ap);
    va_end(ap);
    return r;
}
char * QDECL va(const char *fmt, ...)
{
    static char b[4][1024];
    static int idx;
    char *s = b[(idx++) & 3];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(s, 1024, fmt, ap);
    va_end(ap);
    return s;
}
qboolean Cmd_AddCommand(const char *n, xcommand_t f) { (void)n; (void)f; return qtrue; }
int Cmd_Argc(void) { return 0; }
char *Cmd_Argv(int i) { (void)i; return ""; }
void MSG_WriteBit0(msg_t *sb) { (void)sb; }
void MSG_WriteBit1(msg_t *sb) { (void)sb; }
void MSG_WriteBits(msg_t *sb, int c, int bits) { (void)sb; (void)c; (void)bits; }
void MSG_WriteLong(msg_t *sb, int c) { (void)sb; (void)c; }
int MSG_ReadBit(msg_t *msg) { (void)msg; return 0; }
int MSG_ReadBits(msg_t *msg, int bits) { (void)msg; (void)bits; return 0; }
int MSG_ReadLong(msg_t *msg) { (void)msg; return 0; }

const char *g_playerAnimTypeNames[64] = { "none", "other" };
int g_playerAnimTypeNamesCount = 2;
gentity_t g_entities[MAX_GENTITIES];
static cvar_t sv_maxclients_cv = { .integer = 18 };
cvar_t *sv_maxclients = &sv_maxclients_cv;
serverStatic_t svs;
level_locals_t level;
static gclient_t g_clients[MAX_CLIENTS];
static codol_ps_ext_t g_ps_ext[MAX_CLIENTS];
playerState_t *SV_GameClientNum(int num) { return (num >= 0 && num < MAX_CLIENTS) ? &g_clients[num].ps : NULL; }
static int ps_client_slot(const playerState_t *ps)
{
    int idx;
    if (!ps) return -1;
    idx = (int)(((const uint8_t *)ps - (const uint8_t *)g_clients) / (ptrdiff_t)sizeof(g_clients[0]));
    return (idx >= 0 && idx < MAX_CLIENTS) ? idx : -1;
}
codol_ps_ext_t *CODOL_PlayerStateExt(const playerState_t *ps)
{
    int idx = ps_client_slot(ps);
    return (idx >= 0) ? &g_ps_ext[idx] : NULL;
}
const codol_ps_ext_t *CODOL_PlayerStateExtConst(const playerState_t *ps) { return CODOL_PlayerStateExt(ps); }
void CODOL_PlayerStateExtFetch(codol_ps_ext_t *out, const playerState_t *src)
{
    const codol_ps_ext_t *e = CODOL_PlayerStateExtConst(src);
    if (!out) return;
    if (e) *out = *e;
    else memset(out, 0, sizeof(*out));
}
codol_ps_hand_t *CODOL_PlayerStateHandMutable(const playerState_t *ps)
{
    codol_ps_ext_t *e = CODOL_PlayerStateExt(ps);
    return e ? &e->hand : NULL;
}
void SV_GameSendServerCommand(int cl, int type, const char *txt) { (void)cl; (void)type; (void)txt; }
void CODOL_ResetScriptProfiles(void) {}
void CODOL_ClearPerks(codol_perk_state_t *s) { (void)s; }
void CODOL_ResetPerkRuntime(void) {}
int BG_LegacyAnimsEnabled(void) { return 0; }
int BG_LegacyDoubleTapEnabled(void) { return 0; }
int BG_LegacyTimingsEnabled(void) { return 0; }
int CODOL_TurretAdsAllowed(void) { return 0; }
int CODOL_319EventFromEngine(unsigned e) { return (int)e; }
const char *CODOL_319EventName(unsigned e) { (void)e; return "ev"; }
int CODOL_319PlayerAnim(unsigned i) { return (int)i; }
int CODOL_319PlayerAnimByName(const char *n) { (void)n; return 0; }
int CODOL_AnimationCount(void) { return 0; }
void *CODOL_AnimationRecords(void) { return NULL; }
unsigned CODOL_ServerMeleeRow(int c) { (void)c; return 0; }
int CODOL_WeaponStateOffhandSlot(const playerState_t *ps, unsigned slot, unsigned *w) { (void)ps; (void)slot; if (w) *w = 0; return 0; }
int CODOL_PublishStockWeapon(const char *n, unsigned *slot) { (void)n; if (slot) *slot = 0; return 0; }
int CODOL_WeaponIsDualWieldFor(const playerState_t *ps, unsigned weapon) { (void)ps; (void)weapon; return 0; }
int CODOL_OverlayEngineHealth(codol_player_array_updates_t *u, const playerState_t *ps) { (void)u; (void)ps; return 1; }
int CODOL_QAGamestateProbeEnabled(void) { return 0; }
int CODOL_ExecutedWeaponInput(unsigned c, codol_weapon_input_t *out) { (void)c; if (out) memset(out, 0, sizeof(*out)); return 0; }
void CODOL_FilterUsercmd(const codol_usercmd_t *wire, codol_usercmd_t *game)
{
    if (game) {
        if (wire) *game = *wire;
        else memset(game, 0, sizeof(*game));
    }
}
gentity_t *G_FireGrenade(gentity_t *p, float *s, float *d, int w, unsigned char m, int t, int x) { (void)p; (void)s; (void)d; (void)w; (void)m; (void)t; (void)x; return NULL; }
void __cdecl BG_AddPredictableEventToPlayerstate(int ev, unsigned parm, playerState_t *ps) { (void)ev; (void)parm; (void)ps; }
int __cdecl BG_AnimScriptEvent(playerState_t *ps, int ev, int cont, int force) { (void)ps; (void)ev; (void)cont; (void)force; return 0; }
void __cdecl BG_SetConditionValue(int c, int k, int v) { (void)c; (void)k; (void)v; }
unsigned int __cdecl SL_GetString(const char *str, int type) { (void)str; (void)type; return 1u; }
void __cdecl SL_RemoveRefToString(unsigned int stringValue) { (void)stringValue; }
void __cdecl Scr_AddString(const char *string) { (void)string; }
void __cdecl Scr_Notify(gentity_t *ent, unsigned short stringValue, unsigned int paramcount) { (void)ent; (void)stringValue; (void)paramcount; }

/* ---- Synthetic engine + 3.19 + QA weapon registry ---- */
static struct WeaponDef g_eng_defs[64];
static int g_num_eng_weapons = 32;
int BG_GetNumWeapons(void) { return g_num_eng_weapons; }
struct WeaponDef *BG_GetWeaponDef(int w) { return (w >= 0 && w < g_num_eng_weapons) ? &g_eng_defs[w] : NULL; }
int G_GetWeaponIndexForName(const char *name)
{
    int i;
    if (!name) return 0;
    for (i = 1; i < g_num_eng_weapons; ++i) {
        if (g_eng_defs[i].szInternalName && !test_stricmp(g_eng_defs[i].szInternalName, name)) return i;
    }
    return 0;
}

typedef struct {
    int id;
    const char *name;
    const char *composed_text; /* "** <plain> 0 0 <part_slot>" for composed parents; "" for alt */
    const char *alt_name;      /* synthetic CODOL_319ComposedAltName when parent is composed */
    const char *part_name;
    int part_slot;
    int attach_eng;
} synth_wep_t;

#define SYNTH_MAX 40
static synth_wep_t g_synth[SYNTH_MAX];
static int g_synth_count;
static unsigned g_qa_gen = 1u;
static unsigned g_comp_gen = 1u;
static unsigned g_req_w, g_req_w2, g_req_off;

unsigned CODOL_QAAttachGeneration(void) { return g_qa_gen; }
unsigned CODOL_319RequestedWeapon(int c) { (void)c; return g_req_w; }
unsigned CODOL_319RequestedWeapon2(int c) { (void)c; return g_req_w2; }
unsigned CODOL_319RequestedOffhand(int c) { (void)c; return g_req_off; }

int CODOL_319ComposedFirst(void) { return 1224; }
unsigned CODOL_319ComposedGeneration(void) { return g_comp_gen; }
int CODOL_319WeaponId(const char *name)
{
    int i;
    if (!name) return 0;
    for (i = 0; i < g_synth_count; ++i) {
        if (g_synth[i].id < 1224 && g_synth[i].name && !test_stricmp(g_synth[i].name, name)) {
            return g_synth[i].id;
        }
    }
    return 0;
}
const char *CODOL_319WeaponName(unsigned id)
{
    int i;
    for (i = 0; i < g_synth_count; ++i) {
        if ((unsigned)g_synth[i].id == id) return g_synth[i].name ? g_synth[i].name : "";
    }
    return "";
}
const char *CODOL_319ComposedText(unsigned i)
{
    int id = 1224 + (int)i;
    int j;
    for (j = 0; j < g_synth_count; ++j) {
        if (g_synth[j].id == id) return g_synth[j].composed_text ? g_synth[j].composed_text : "";
    }
    return "";
}
const char *CODOL_319ComposedAltName(const char *text)
{
    int i;
    if (!text || !text[0]) return NULL;
    for (i = 0; i < g_synth_count; ++i) {
        if (g_synth[i].composed_text && !strcmp(g_synth[i].composed_text, text)) {
            return g_synth[i].alt_name;
        }
    }
    return NULL;
}
int CODOL_319ComposedSlot(const char *text, int *created)
{
    int i;
    if (created) *created = 0;
    if (!text || !text[0]) return 0;
    for (i = 0; i < g_synth_count; ++i) {
        if (g_synth[i].composed_text && !strcmp(g_synth[i].composed_text, text)) {
            return g_synth[i].id;
        }
    }
    return 0;
}
const unsigned char *CODOL_319WeaponRecord(const char *n) { (void)n; return NULL; }
int CODOL_319WeaponKeys(unsigned id, int *ak, int *ck) { (void)id; if (ak) *ak = 0; if (ck) *ck = 0; return 0; }
int CODOL_319PartIndex(const char *name)
{
    int i;
    if (!name) return 0;
    for (i = 0; i < g_synth_count; ++i) {
        if (g_synth[i].part_name && !test_stricmp(g_synth[i].part_name, name)) {
            return g_synth[i].part_slot;
        }
    }
    return 1;
}
int CODOL_QAPlayerAttachments(int client, unsigned engine, const char **out_parts,
                              unsigned max_parts, unsigned *out_count, unsigned *out_camo)
{
    int i;
    (void)client;
    if (out_camo) *out_camo = 0;
    if (out_count) *out_count = 0;
    for (i = 0; i < g_synth_count; ++i) {
        if (g_synth[i].attach_eng == (int)engine && g_synth[i].part_name && max_parts > 0) {
            out_parts[0] = g_synth[i].part_name;
            if (out_count) *out_count = 1u;
            return 1;
        }
    }
    return 0;
}
const char *CODOL_QAPlayerAkimboPart(int c, unsigned e) { (void)c; (void)e; return NULL; }
const char *CODOL_QAPlayerSkin(int c, unsigned e) { (void)c; (void)e; return NULL; }

/* Remaining unused V461 / QA registry / native loader stubs required by codol_qa_inventory.c / pm319_defs.c */
int CODOL_319ZoneWeaponRecord(const char *name, uint8_t *out, const char **strings) { (void)name; (void)out; (void)strings; return 0; }
int CODOL_319ResolveDataFile(const char *dir, const char *filename, char *out, size_t out_sz) { (void)dir; (void)filename; (void)out; (void)out_sz; return 0; }
unsigned CODOL_319ComposedCount(void) { return 0; }
int CODOL_LoadEngineStringTable(const char *name, const codol_engine_table_t **out) { (void)name; if (out) *out = NULL; return 0; }
const uint8_t *V461_AttachDefaultEntries(uint32_t *out_count) { if (out_count) *out_count = 0; return NULL; }
const uint8_t *V461_AttachWeaponSlotEntries(unsigned weapon_id, unsigned part_slot, uint32_t *out_count) { (void)weapon_id; (void)part_slot; if (out_count) *out_count = 0; return NULL; }
unsigned V461_AttachTotalPairs(void) { return 0; }
int V461_AttachSlotSetting(unsigned weapon_id, unsigned offset) { (void)weapon_id; (void)offset; return -1; }
int V461_AttachBuild(void) { return 0; }
int V461_AttachIsLoaded(void) { return 1; }
unsigned V461_AttachCamoIndex(const char *c) { (void)c; return 0; }
const char *V461_AttachPartTag(const char *w, const char *p) { (void)w; (void)p; return "tag_flash"; }
unsigned V461_AttachWeaponDefaultCamo(const char *g) { (void)g; return 0; }
int V461_AttachWeaponDefaults(const char *g, char items[][48], int max) { (void)g; (void)items; (void)max; return 0; }
int V461_WeaponBuild(void) { return 0; }
int V461_WeaponIsLoaded(void) { return 1; }
int V461_TablesBuild(void) { return 0; }
int V461_TablesIsLoaded(void) { return 1; }
unsigned V461_TablesPlayerAnimCount(void) { return 0; }
const char *V461_TablesPlayerAnimName(unsigned i) { (void)i; return NULL; }
codol_weapon_registry_t *CODOL_CreateWeaponRegistry(void) { static char dummy_reg; return (codol_weapon_registry_t *)&dummy_reg; }
void CODOL_DestroyWeaponRegistry(codol_weapon_registry_t *r) { (void)r; }
int CODOL_RegisterWeaponKeys(codol_weapon_registry_t *r, unsigned w, const char *n,
                             const char *ammo, const char *clip, unsigned deduplicate,
                             unsigned no_clip, int base)
{
    (void)r; (void)w; (void)n; (void)ammo; (void)clip; (void)deduplicate; (void)no_clip; (void)base;
    return 1;
}
int CODOL_RegisterMountedWeaponKeys(codol_weapon_registry_t *r, unsigned w, const char *n) { (void)r; (void)w; (void)n; return 0; }
int CODOL_ApplyQANativeWeaponScalars(const uint8_t *q, size_t s, struct WeaponDef *o, codol_qa_weapon_extras_t *e) { (void)q; (void)s; (void)o; (void)e; return 0; }
unsigned CODOL_QANativeWeaponFailureOffset(void) { return 0; }
int CODOL_ParseComposedWeaponName(const char *n, codol_composed_weapon_t *o) { (void)n; (void)o; return 0; }
int CODOL_ComposedWeaponBaseName(unsigned i, const char **n) { (void)i; (void)n; return 0; }
int CODOL_ComposedAttachmentItemName(unsigned i, const char **n) { (void)i; (void)n; return 0; }
const char *CODOL_QAWeaponName(unsigned i) { return (i == 1u) ? "defaultweapon_mp" : NULL; }
int CODOL_QAWeaponIdForName(const char *n) { (void)n; return 0; }
int CODOL_QAComposedWeapon(unsigned p) { (void)p; return 0; }
unsigned CODOL_QAPlainWeapon(unsigned q) { (void)q; return 0; }
int CODOL_QAComposedVariant(unsigned p, const unsigned short *parts, unsigned np, unsigned ap,
                            unsigned c, int *cr, int *alt_id) { (void)p; (void)parts; (void)np; (void)ap; (void)c; (void)cr; (void)alt_id; return 0; }
int CODOL_QAComposedVariantCommands(unsigned i, char *s, size_t ss, char *c, size_t cs) { (void)i; (void)s; (void)ss; (void)c; (void)cs; return 0; }
int CODOL_QAPartIndex(const char *n) { (void)n; return 0; }
const char *CODOL_QAPartNameOf(unsigned i) { (void)i; return NULL; }

/* ---- Synthetic definition builder helpers ---- */
static void def_wr_i32(uint8_t *raw, size_t off, int32_t v) { memcpy(raw + off, &v, 4); }
static void def_wr_f32(uint8_t *raw, size_t off, float v) { memcpy(raw + off, &v, 4); }
static void def_wr_ptr(uint8_t *raw, size_t off, const char *s) { memcpy(raw + off, &s, sizeof(s)); }

static void init_pm319_def(int id, const char *name, const char *alt_name,
                           int inv, int weap_type, int weap_class, int fire_type,
                           int alt_id, int clip_id, int ammo_id, int clip_size,
                           int ammo_per_shot, int ads_fire, int seg_reload,
                           int rechamber_t, int alt_drop_t, int alt_raise_t, int b3866)
{
    pm319_env_t *env = pm319_default_env();
    pm319_weapdef_t *d = env->defs[id];
    int i;
    if (!d) {
        d = (pm319_weapdef_t *)calloc(1, sizeof(*d));
        assert(d != NULL);
        env->defs[id] = d;
    } else {
        memset(d, 0, sizeof(*d));
    }
    def_wr_ptr(d->raw, DEF319_OFF_NAME, name);
    for (i = 0; i < 62; ++i) def_wr_ptr(d->raw, DEF319_OFF_ANIMS_RIGHT + 4u * (unsigned)i, "vm_idle");
    def_wr_i32(d->raw, DEF319_OFF_WEAP_TYPE, weap_type);
    def_wr_i32(d->raw, DEF319_OFF_WEAP_CLASS, weap_class);
    def_wr_i32(d->raw, DEF319_OFF_INVENTORY_TYPE, inv);
    def_wr_i32(d->raw, DEF319_OFF_FIRE_TYPE, fire_type);
    def_wr_i32(d->raw, 2000, 180);                        /* maxAmmo */
    def_wr_i32(d->raw, 2004, 120);                        /* startAmmo */
    def_wr_i32(d->raw, DEF319_OFF_AMMO_INDEX, ammo_id);
    def_wr_i32(d->raw, DEF319_OFF_CLIP_INDEX, clip_id);
    def_wr_i32(d->raw, 2060, ammo_per_shot);
    def_wr_i32(d->raw, 2064, 1);                          /* shotCount */
    def_wr_i32(d->raw, DEF319_OFF_RECHAMBER_TIME, rechamber_t);
    def_wr_i32(d->raw, 2128, 150);                        /* melee/alt time */
    def_wr_i32(d->raw, 3696, 150);                        /* fireTime (pm319_scaled_fire_time) */
    def_wr_i32(d->raw, 2140, 1200);                       /* reloadTime */
    def_wr_i32(d->raw, 2152, 1400);                       /* reloadEmptyTime */
    def_wr_i32(d->raw, 2160, 800);                        /* reloadAddTime */
    def_wr_i32(d->raw, 2176, seg_reload ? 300 : 0);       /* reloadStartTime */
    def_wr_i32(d->raw, 2180, seg_reload ? 300 : 0);       /* reloadStartAddTime */
    def_wr_i32(d->raw, 2184, seg_reload ? 300 : 0);       /* reloadEndTime */
    def_wr_i32(d->raw, 2188, 250);                        /* dropTime */
    def_wr_i32(d->raw, 2196, alt_drop_t);                 /* altDropTime */
    def_wr_i32(d->raw, 2204, 250);                        /* raiseTime */
    def_wr_i32(d->raw, 2564, seg_reload ? 1 : clip_size); /* reloadAdd */
    def_wr_i32(d->raw, DEF319_OFF_ADS_TRANS_IN_TIME, 200);
    def_wr_i32(d->raw, DEF319_OFF_ADS_TRANS_OUT_TIME, 200);
    def_wr_i32(d->raw, DEF319_OFF_POS_RELOAD_TRANS, 300);
    def_wr_f32(d->raw, DEF319_OFF_ADS_RATE_IN, 1.0f / 200.0f);
    def_wr_f32(d->raw, DEF319_OFF_ADS_RATE_OUT, 1.0f / 200.0f);
    def_wr_i32(d->raw, 3688, clip_size);                  /* clipSize */
    def_wr_ptr(d->raw, DEF319_OFF_ALT_WEAPON_NAME, alt_name ? alt_name : "");
    def_wr_i32(d->raw, DEF319_OFF_ALT_WEAPON_INDEX, alt_id);
    def_wr_i32(d->raw, 3724, alt_raise_t);                /* altRaiseTime */
    d->raw[DEF319_OFF_ADS_FIRE] = (uint8_t)ads_fire;
    d->raw[3808] = 1;                                     /* reload enabled (non-zero in ADS-reload path) */
    d->raw[3812] = 1;                                     /* reload permitted */
    d->raw[3816] = 0;                                     /* no drop on empty */
    d->raw[DEF319_OFF_SEGMENTED_RELOAD] = (uint8_t)seg_reload;
    d->raw[3866] = (uint8_t)b3866;
}

static void init_eng_def(int eng, const char *name, const char *alt_name,
                         int inv, int weap_type, int weap_class, int fire_type,
                         int clip_eng, int ammo_eng, int clip_size, int alt_eng)
{
    int i;
    memset(&g_eng_defs[eng], 0, sizeof(g_eng_defs[eng]));
    g_eng_defs[eng].szInternalName = name;
    g_eng_defs[eng].szAltWeaponName = alt_name;
    g_eng_defs[eng].weapType = weap_type;
    g_eng_defs[eng].weapClass = weap_class;
    g_eng_defs[eng].inventoryType = inv;
    g_eng_defs[eng].fireType = fire_type;
    g_eng_defs[eng].iAmmoIndex = ammo_eng;
    g_eng_defs[eng].iClipIndex = clip_eng;
    g_eng_defs[eng].iClipSize = clip_size;
    g_eng_defs[eng].iMaxAmmo = 180;
    g_eng_defs[eng].iStartAmmo = 120;
    g_eng_defs[eng].iReloadTime = 1200;
    g_eng_defs[eng].iFireTime = 150;
    g_eng_defs[eng].altWeaponIndex = (unsigned)alt_eng;
    for (i = 0; i < 33; ++i) g_eng_defs[eng].szXAnims[i] = "vm_idle";
}

static void register_synth(int id, const char *name, const char *composed_text,
                           const char *alt_name, const char *part_name, int part_slot, int attach_eng)
{
    assert(g_synth_count < SYNTH_MAX);
    g_synth[g_synth_count].id = id;
    g_synth[g_synth_count].name = name;
    g_synth[g_synth_count].composed_text = composed_text;
    g_synth[g_synth_count].alt_name = alt_name;
    g_synth[g_synth_count].part_name = part_name;
    g_synth[g_synth_count].part_slot = part_slot;
    g_synth[g_synth_count].attach_eng = attach_eng;
    ++g_synth_count;
}

static int find_ps_weapon(const pm319_ps_t *ps3, int w)
{
    int i;
    for (i = 0; i < PM319_MAX_SLOTS; ++i) {
        if (ps3->weapons[i] == w) return i;
    }
    return -1;
}

static int find_ps_clip(const pm319_ps_t *ps3, int clip_idx)
{
    int i;
    for (i = 0; i < PM319_MAX_SLOTS; ++i) {
        if (ps3->ammoClip[i].clipIndex == clip_idx) return ps3->ammoClip[i].ammo[0];
    }
    return -1;
}

static int find_ps_reserve(const pm319_ps_t *ps3, int ammo_idx)
{
    int i;
    for (i = 0; i < PM319_MAX_SLOTS; ++i) {
        if (ps3->ammo[i].ammoIndex == ammo_idx) return ps3->ammo[i].count;
    }
    return -1;
}

static void step_ticks(playerState_t *eps, struct pmove_t *pm, struct pml_t *pml,
                       int ticks, int eng_w, unsigned req_w, unsigned req_w2, unsigned buttons)
{
    int t;
    for (t = 0; t < ticks; ++t) {
        eps->commandTime += 50;
        pm->oldcmd = pm->cmd;
        pm->cmd.serverTime = eps->commandTime;
        pm->cmd.weapon = (byte)eng_w;
        pm->cmd.buttons = (int)buttons;
        g_req_w = req_w;
        g_req_w2 = req_w2;
        BG_WeaponFrame(pm, pml);
    }
}

/* ---- Test 1: CODOL_319RecordClientAltWire / ServerAltToClient / ClientAltToServer ---- */
static void test_alt_wire_mapping(void)
{
    unsigned i;
    svs.clients[0].state = CS_ACTIVE;
    svs.clients[1].state = CS_ACTIVE;

    /* Same-slot Match 1 case (server_alt == client_alt == 1368) MUST be recorded */
    CODOL_319RecordClientAltWire(0, 1368u, 1368u);
    assert(CODOL_319ServerAltToClient(0, 1368u) == 1368u);
    assert(CODOL_319ClientAltToServer(0, 1368u) == 1368u);

    /* Match 2+ remapped slot case (server_alt != client_alt) MUST overwrite and map cleanly */
    CODOL_319RecordClientAltWire(1, 1368u, 1450u);
    assert(CODOL_319ServerAltToClient(1, 1368u) == 1450u);
    assert(CODOL_319ClientAltToServer(1, 1450u) == 1368u);

    /* Capacity > 8 (ALT_WIRE_MAX == 32): 24 aliases without eviction */
    for (i = 0; i < 24u; ++i) {
        CODOL_319RecordClientAltWire(0, 1500u + 2u * i, 1600u + 2u * i);
    }
    for (i = 0; i < 24u; ++i) {
        assert(CODOL_319ServerAltToClient(0, 1500u + 2u * i) == 1600u + 2u * i);
        assert(CODOL_319ClientAltToServer(0, 1600u + 2u * i) == 1500u + 2u * i);
    }

    /* Generation change clears stale aliases */
    ++g_comp_gen;
    assert(CODOL_319ServerAltToClient(0, 1368u) == 0u);
    assert(CODOL_319ServerAltToClient(1, 1368u) == 0u);
}

/* ---- Test 2: Full alt-fire switch -> fire -> reload -> Class 2 cleanup lifecycle ---- */
static void run_alt_reload_and_class_change_case(
    const char *label, int client, int eng_b, int eng_a, int wire_b, int wire_a,
    unsigned client_alt, int eng_c2_primary, int eng_c2_knife, int wire_c2_primary,
    int clip_id, int ammo_id, int clip_size, int ammo_per_shot, int ads_fire)
{
    playerState_t *eps = &g_clients[client].ps;
    struct pmove_t pm;
    struct pml_t pml;
    const pm319_ps_t *ps3;
    int pre_clip, post_fire_clip, post_rel_clip, pre_res, post_rel_res;
    int i;
    int c2_w_found, c2_old_leak;

    (void)label;
    svs.clients[client].state = CS_ACTIVE;
    BG_WeaponReset(client);
    memset(&g_ps_ext[client], 0, sizeof(g_ps_ext[client]));
    memset(eps, 0, sizeof(*eps));
    eps->clientNum = client;
    eps->otherFlags = 0x1000;
    eps->stats[0] = 100;
    eps->commandTime = 50000;

    CODOL_WeaponBitsOwnedSet(eps, (unsigned)eng_b, 1);
    CODOL_WeaponBitsOwnedSet(eps, (unsigned)eng_a, 1);
    eps->ammo[g_eng_defs[eng_b].iAmmoIndex] = 120;
    eps->ammoclip[g_eng_defs[eng_b].iClipIndex] = clip_size;
    if (g_eng_defs[eng_a].iAmmoIndex != g_eng_defs[eng_b].iAmmoIndex) {
        eps->ammo[g_eng_defs[eng_a].iAmmoIndex] = 12;
    }
    if (g_eng_defs[eng_a].iClipIndex != g_eng_defs[eng_b].iClipIndex) {
        eps->ammoclip[g_eng_defs[eng_a].iClipIndex] = clip_size;
    }
    eps->weapon = eng_b;

    if (client_alt) {
        CODOL_319RecordClientAltWire(client, (unsigned)wire_a, client_alt);
    }

    memset(&pm, 0, sizeof(pm));
    memset(&pml, 0, sizeof(pml));
    pml.frametime = 0.050f;
    pml.msec = 50;
    pm.ps = eps;
    pm.handler = 1;

    /* 1. Spawn / settle on parent weapon */
    step_ticks(eps, &pm, &pml, 30, eng_b, (unsigned)wire_b, (unsigned)wire_b, 0u);
    ps3 = (const pm319_ps_t *)BG_WeaponState(client);
    assert(ps3->weapon == wire_b);
    assert(find_ps_weapon(ps3, wire_b) >= 0);
    assert(find_ps_weapon(ps3, wire_a) >= 0);

    /* 2. Switch to alt-fire mode (simulate client_alt alias if provided) */
    step_ticks(eps, &pm, &pml, 40, eng_a, client_alt ? client_alt : (unsigned)wire_a,
               (unsigned)wire_b, 0u);
    assert(ps3->weapon == wire_a);
    assert(ps3->weapState[0].weaponState == 0);
    assert(find_ps_weapon(ps3, wire_a) >= 0);

    /* 3. Fire once (holding ADS on ADS-capable sniper/seeker modes).
     * Single-shot tubes (clip_size == 1) auto-reload once empty, so sample
     * clip depletion before reload finishes and verify auto-reload enters
     * a reload state without getting stuck. */
    pre_clip = find_ps_clip(ps3, clip_id);
    pre_res = find_ps_reserve(ps3, ammo_id);
    assert(pre_clip == clip_size);
    step_ticks(eps, &pm, &pml, 1, eng_a, client_alt ? client_alt : (unsigned)wire_a,
               (unsigned)wire_b, ads_fire ? 0x801u : 0x1u);
    if (clip_size <= ammo_per_shot) {
        post_fire_clip = find_ps_clip(ps3, clip_id);
        assert(post_fire_clip == clip_size - ammo_per_shot);
        step_ticks(eps, &pm, &pml, 3, eng_a,
                   client_alt ? client_alt : (unsigned)wire_a,
                   (unsigned)wire_b, ads_fire ? 0x800u : 0u);
    } else {
        step_ticks(eps, &pm, &pml, 35, eng_a,
                   client_alt ? client_alt : (unsigned)wire_a,
                   (unsigned)wire_b, ads_fire ? 0x800u : 0u);
        post_fire_clip = find_ps_clip(ps3, clip_id);
        assert(post_fire_clip == clip_size - ammo_per_shot);
    }

    /* 4. Reload (while holding ADS if ads_fire, mirroring Destroyer sniper bug) */
    step_ticks(eps, &pm, &pml, 3, eng_a, client_alt ? client_alt : (unsigned)wire_a,
               (unsigned)wire_b, ads_fire ? 0x810u : 0x10u);
    assert(ps3->weapState[0].weaponState >= 8 && ps3->weapState[0].weaponState <= 15);
    assert(ps3->weapon == wire_a);

    step_ticks(eps, &pm, &pml, 80, eng_a, client_alt ? client_alt : (unsigned)wire_a,
               (unsigned)wire_b, ads_fire ? 0x800u : 0u);
    post_rel_clip = find_ps_clip(ps3, clip_id);
    post_rel_res = find_ps_reserve(ps3, ammo_id);
    assert(ps3->weapState[0].weaponState == 0);
    assert(ps3->weapon == wire_a);
    assert(post_rel_clip == clip_size);
    assert(post_rel_res == pre_res - ammo_per_shot);
    if (ads_fire) {
        assert(ps3->fWeaponPosFrac > 0.99f);
    }

    /* 5. Class 2 change (takeAll + give cheytac + knife), even with stale cmd_w / req / req2! */
    eps->weapon = 0;
    eps->weaponstate = 0;
    eps->weaponTime = 0;
    memset(eps->weapons, 0, sizeof(eps->weapons));
    CODOL_WeaponBitsOwnedSet(eps, (unsigned)eng_b, 0);
    CODOL_WeaponBitsOwnedSet(eps, (unsigned)eng_a, 0);
    CODOL_WeaponBitsOwnedSet(eps, (unsigned)eng_c2_primary, 1);
    CODOL_WeaponBitsOwnedSet(eps, (unsigned)eng_c2_knife, 1);
    eps->ammo[eng_c2_primary] = 42;
    eps->ammoclip[eng_c2_primary] = 7;
    eps->ammo[eng_c2_knife] = 2;
    eps->ammoclip[eng_c2_knife] = 1;
    eps->weapon = eng_c2_primary;

    /* Tick 1: client still sends stale req=wire_a and req2=wire_b (or client_alt) */
    step_ticks(eps, &pm, &pml, 1, eng_c2_primary,
               client_alt ? client_alt : (unsigned)wire_a,
               (unsigned)wire_a, 0u);

    /* Assert zero leaked old weapons / inv==3 alt weapons / stale clips or reserves */
    assert(ps3->weapon == wire_c2_primary);
    assert(ps3->weapon2 != wire_a);
    c2_w_found = 0;
    c2_old_leak = 0;
    for (i = 0; i < PM319_MAX_SLOTS; ++i) {
        int w = ps3->weapons[i];
        if (w == wire_c2_primary) c2_w_found = 1;
        if (w == wire_a || w == wire_b ||
            (w > 0 && pm319_def_i32(pm319_env_def(pm319_default_env(), w), DEF319_OFF_INVENTORY_TYPE) == 3)) {
            c2_old_leak = 1;
        }
        assert(ps3->ammoClip[i].clipIndex != clip_id);
        assert(ps3->ammo[i].ammoIndex != ammo_id);
    }
    assert(c2_w_found == 1);
    assert(c2_old_leak == 0);
}

int main(void)
{
    init_cvars();
    level.clients = g_clients;
    BG_WeaponDefEnsureLoaded();
    pm319_default_env()->defs_loaded = 32u;

    /* Engine slots:
     * 10/11: plain Destroyer 899/167
     * 12/13: composed Destroyer Match 1 (1367/1368, cli_alt=1368)
     * 14/15: composed Destroyer Match 2 (1401/1402, cli_alt=1450)
     * 16/17: CheyTac Seeker separate clip (1271/1272)
     * 18/19: ACR + GL UATT (1393/1394, clip 1)
     * 20/21: ACR + Shotgun UATT (1397/1398, seg reload, clip 4)
     * 22/23: Class 2 CheyTac + Knife (1237/1238)
     */
    init_eng_def(10, "scarsslava_plain_mp", "altfirescarsslava_plain_mp", 0, 0, 0, 0, 10, 10, 30, 11);
    init_eng_def(11, "altfirescarsslava_plain_mp", "scarsslava_plain_mp", 3, 0, 1, 1, 10, 10, 30, 10);
    init_pm319_def(899, "scarsslava_plain_mp", "altfirescarsslava_plain_mp", 0, 0, 0, 0, 167, 899, 166, 30, 1, 1, 0, 0, 0, 1400, 0);
    init_pm319_def(167, "altfirescarsslava_plain_mp", "scarsslava_plain_mp", 3, 0, 1, 1, 0, 899, 166, 30, 5, 1, 0, 800, 0, 1400, 1);
    register_synth(899, "scarsslava_plain_mp", NULL, NULL, NULL, 0, 0);
    register_synth(167, "altfirescarsslava_plain_mp", NULL, NULL, NULL, 0, 0);

    init_eng_def(12, "scarsslava_mp", "altfirescarsslava_mp", 0, 0, 0, 0, 12, 12, 30, 13);
    init_eng_def(13, "altfirescarsslava_mp", "scarsslava_mp", 3, 0, 1, 1, 12, 12, 30, 12);
    init_pm319_def(901, "scarsslava_mp", "altfirescarsslava_mp", 0, 0, 0, 0, 911, 901, 901, 30, 1, 1, 0, 0, 0, 1400, 0);
    init_pm319_def(911, "altfirescarsslava_mp", "scarsslava_mp", 3, 0, 1, 1, 0, 901, 901, 30, 5, 1, 0, 800, 0, 1400, 1);
    register_synth(901, "scarsslava_mp", NULL, NULL, NULL, 0, 0);
    register_synth(911, "altfirescarsslava_mp", NULL, NULL, NULL, 0, 0);
    register_synth(1367, "*scarsslava_m1", "** 901 0 0 101", "altfirescarsslava_mp", "part_m1", 101, 12);
    register_synth(1368, "*altfirescarsslava_m1", "", NULL, NULL, 0, 0);

    init_eng_def(14, "scarsslava_m2_mp", "altfirescarsslava_m2_mp", 0, 0, 0, 0, 14, 14, 30, 15);
    init_eng_def(15, "altfirescarsslava_m2_mp", "scarsslava_m2_mp", 3, 0, 1, 1, 14, 14, 30, 14);
    init_pm319_def(902, "scarsslava_m2_mp", "altfirescarsslava_m2_mp", 0, 0, 0, 0, 912, 902, 902, 30, 1, 1, 0, 0, 0, 1400, 0);
    init_pm319_def(912, "altfirescarsslava_m2_mp", "scarsslava_m2_mp", 3, 0, 1, 1, 0, 902, 902, 30, 5, 1, 0, 800, 0, 1400, 1);
    register_synth(902, "scarsslava_m2_mp", NULL, NULL, NULL, 0, 0);
    register_synth(912, "altfirescarsslava_m2_mp", NULL, NULL, NULL, 0, 0);
    register_synth(1401, "*scarsslava_m2", "** 902 0 0 102", "altfirescarsslava_m2_mp", "part_m2", 102, 14);
    register_synth(1402, "*altfirescarsslava_m2", "", NULL, NULL, 0, 0);

    init_eng_def(16, "cheytacseekerzc_mp", "cheytacseekerzcaltfire_mp", 0, 0, 1, 1, 16, 16, 24, 17);
    init_eng_def(17, "cheytacseekerzcaltfire_mp", "cheytacseekerzc_mp", 3, 0, 1, 1, 17, 16, 24, 16);
    init_pm319_def(276, "cheytacseekerzc_mp", "cheytacseekerzcaltfire_mp", 0, 0, 1, 1, 277, 276, 276, 24, 1, 1, 0, 0, 0, 1400, 0);
    init_pm319_def(277, "cheytacseekerzcaltfire_mp", "cheytacseekerzc_mp", 3, 0, 1, 1, 0, 277, 276, 24, 2, 1, 0, 0, 0, 1400, 0);
    register_synth(276, "cheytacseekerzc_mp", NULL, NULL, NULL, 0, 0);
    register_synth(277, "cheytacseekerzcaltfire_mp", NULL, NULL, NULL, 0, 0);
    register_synth(1271, "*cheytacseeker", "** 276 0 0 103", "cheytacseekerzcaltfire_mp", "part_seek", 103, 16);
    register_synth(1272, "*cheytacseeker_alt", "", NULL, NULL, 0, 0);

    init_eng_def(18, "acr_gl_mp", "gl_acr_mp", 0, 0, 0, 0, 18, 18, 30, 19);
    init_eng_def(19, "gl_acr_mp", "acr_gl_mp", 3, 2, 0, 0, 19, 19, 1, 18);
    init_pm319_def(903, "acr_gl_mp", "gl_acr_mp", 0, 0, 0, 0, 0, 903, 903, 30, 1, 1, 0, 0, 0, 600, 0);
    init_pm319_def(913, "gl_acr_mp", "acr_gl_mp", 3, 2, 0, 0, 0, 913, 913, 1, 1, 0, 0, 0, 0, 600, 0);
    register_synth(903, "acr_gl_mp", NULL, NULL, NULL, 0, 0);
    register_synth(913, "gl_acr_mp", NULL, NULL, NULL, 0, 0);
    register_synth(1393, "*acr_gl", "** 903 0 0 104", "gl_acr_mp", "part_gl", 104, 18);
    register_synth(1394, "*gl_acr", "", NULL, NULL, 0, 0);

    init_eng_def(20, "acr_sg_mp", "acr_shotgun_attach_mp", 0, 0, 0, 0, 20, 20, 30, 21);
    init_eng_def(21, "acr_shotgun_attach_mp", "acr_sg_mp", 3, 0, 0, 1, 21, 21, 4, 20);
    init_pm319_def(904, "acr_sg_mp", "acr_shotgun_attach_mp", 0, 0, 0, 0, 0, 904, 904, 30, 1, 1, 0, 0, 0, 600, 0);
    init_pm319_def(914, "acr_shotgun_attach_mp", "acr_sg_mp", 3, 0, 0, 1, 0, 914, 914, 4, 1, 0, 1, 0, 0, 600, 0);
    register_synth(904, "acr_sg_mp", NULL, NULL, NULL, 0, 0);
    register_synth(914, "acr_shotgun_attach_mp", NULL, NULL, NULL, 0, 0);
    register_synth(1397, "*acr_sg", "** 904 0 0 105", "acr_shotgun_attach_mp", "part_sg", 105, 20);
    register_synth(1398, "*acr_shotgun_attach", "", NULL, NULL, 0, 0);

    init_eng_def(22, "cheytacpink_mp", "", 0, 0, 1, 1, 22, 22, 7, 0);
    init_eng_def(23, "knifeballisticgold_mp", "", 0, 5, 5, 1, 23, 23, 1, 0);
    init_pm319_def(501, "cheytacpink_mp", "", 0, 0, 1, 1, 0, 501, 501, 7, 1, 1, 0, 0, 0, 0, 0);
    init_pm319_def(502, "knifeballisticgold_mp", "", 0, 5, 5, 1, 0, 502, 502, 1, 1, 0, 0, 0, 0, 0, 0);
    register_synth(501, "cheytacpink_mp", NULL, NULL, NULL, 0, 0);
    register_synth(502, "knifeballisticgold_mp", NULL, NULL, NULL, 0, 0);

    test_alt_wire_mapping();
    run_alt_reload_and_class_change_case("destroyer_plain", 0, 10, 11, 899, 167, 0u, 22, 23, 501, 899, 166, 30, 5, 1);
    run_alt_reload_and_class_change_case("destroyer_comp_m1", 1, 12, 13, 1367, 1368, 1368u, 22, 23, 501, 1367, 901, 30, 5, 1);
    run_alt_reload_and_class_change_case("destroyer_comp_m2", 2, 14, 15, 1401, 1402, 1450u, 22, 23, 501, 1401, 902, 30, 5, 1);
    run_alt_reload_and_class_change_case("seeker_sepclip", 3, 16, 17, 1271, 1272, 1272u, 22, 23, 501, 1272, 276, 24, 2, 1);
    run_alt_reload_and_class_change_case("uatt_gl", 4, 18, 19, 1393, 1394, 1394u, 22, 23, 501, 1394, 913, 1, 1, 0);
    run_alt_reload_and_class_change_case("uatt_shotgun", 5, 20, 21, 1397, 1398, 1398u, 22, 23, 501, 1398, 914, 4, 1, 0);

    printf("PASS: test_codol_319_altfire_reload (6 weapon cases + alt wire table)\n");
    return 0;
}
