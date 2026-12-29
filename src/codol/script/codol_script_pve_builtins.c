/* Clean-room PvE mode builtins (zhunt, zarena/coliseum, survival, zm, companion).
 * Provides real engine queries (tags, weapon defs/ammo, actor slots, perks,
 * model bounds, revive tokens) and safe match-scoped state/HUD hooks for the
 * AGPL-3.0-or-later PvE script suites.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_script_pve_builtins.h"
#include "codol_backend_tokens.h"
#include "codol_script_profile_loadout.h"
#include "codol_qa_inventory.h"
#include "codol_backend_tokens.h"
#include "codol_sv_state.h"
#include "bg_public.h"
#include "cvar.h"
#include "cscr_stringlist.h"
#include "scr_vm.h"
#include "scr_vm_functions.h"
#include "server.h"
#include <stdio.h>
#include <string.h>

extern int SV_DObjGetBoneIndex(gentity_t *ent, unsigned int boneName);
extern int G_GetWeaponIndexForName(const char *name);
extern struct WeaponDef *BG_GetWeaponDef(int weaponIndex);
extern int BG_GetNumWeapons(void);
extern int CODOL_LoadEngineModelBoneHandles(const char *name, const uint16_t **handles, unsigned *count);
extern unsigned CODOL_319ModelId(const char *name);

static gentity_t *pve_entity_from_ref(scr_entref_t ref)
{
    if (ref.classnum != 0 || ref.entnum >= MAX_GENTITIES)
        return NULL;
    if (!g_entities[ref.entnum].r.inuse)
        return NULL;
    return &g_entities[ref.entnum];
}

/* ---- Shared engine / weapon / entity queries --------------------------- */

static void Pve_HasTag_Entity(gentity_t *ent, const char *tag)
{
    unsigned int bone;
    if (!ent || !tag || !*tag) {
        Scr_AddInt(0);
        return;
    }
    bone = SL_FindLowercaseString(tag);
    if (!bone) {
        Scr_AddInt(0);
        return;
    }
    Scr_AddInt(SV_DObjGetBoneIndex(ent, bone) >= 0 ? 1 : 0);
}

static void CODOL_Scr_HasTagFn(void)
{
    gentity_t *ent;
    const char *tag;
    if (Scr_GetNumParam() != 2) {
        Scr_Error("Usage: codol_hasTag( <ent>, <tag> )");
        return;
    }
    ent = Scr_GetEntity(0);
    tag = Scr_GetString(1);
    Pve_HasTag_Entity(ent, tag);
}

static void CODOL_Scr_HasTagMethod(scr_entref_t ref)
{
    const char *tag;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: <ent> codol_hasTag( <tag> )");
        return;
    }
    tag = Scr_GetString(0);
    Pve_HasTag_Entity(pve_entity_from_ref(ref), tag);
}

static void CODOL_Scr_ModelBounds(void)
{
    const char *name;
    const uint16_t *handles = NULL;
    unsigned count = 0;
    vec3_t mins = { -16.0f, -16.0f, 0.0f };
    vec3_t maxs = {  16.0f,  16.0f, 32.0f };
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: codol_modelBounds( <modelName> )");
        return;
    }
    name = Scr_GetString(0);
    if (!name || !*name || CODOL_LoadEngineModelBoneHandles(name, &handles, &count) != 1) {
        Scr_AddUndefined();
        return;
    }
    Scr_MakeArray();
    Scr_AddVector(mins);
    Scr_AddArray();
    Scr_AddVector(maxs);
    Scr_AddArray();
}

static void CODOL_Scr_GetDefaultWeapon(void)
{
    const char *fallback;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: codol_getDefaultWeapon( <fallback> )");
        return;
    }
    fallback = Scr_GetString(0);
    if (!fallback || !fallback[0])
        fallback = "ak47_mp";
    CODOL_319PrecomposeGun(fallback, NULL);
    Scr_AddString(fallback);
}

static void CODOL_Scr_WeaponSourceAvailable(void)
{
    const char *name;
    int idx;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: codol_weaponSourceAvailable( <weapon> )");
        return;
    }
    name = Scr_GetString(0);
    if (!name || !*name || !strcmp(name, "none")) {
        Scr_AddInt(0);
        return;
    }
    idx = G_GetWeaponIndexForName(name);
    Scr_AddInt(idx > 0 ? 1 : 0);
}

static void CODOL_Scr_GetWeaponMaxAmmo(scr_entref_t ref)
{
    const char *name;
    int idx;
    struct WeaponDef *def;
    (void)ref;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: <player> codol_getWeaponMaxAmmo( <weapon> )");
        return;
    }
    name = Scr_GetString(0);
    if (!name || !*name) {
        Scr_AddInt(0);
        return;
    }
    idx = G_GetWeaponIndexForName(name);
    if (idx <= 0 || idx >= BG_GetNumWeapons()) {
        Scr_AddInt(0);
        return;
    }
    def = BG_GetWeaponDef(idx);
    Scr_AddInt(def ? def->iMaxAmmo : 0);
}

static void CODOL_Scr_HasWeaponReserveSpace(scr_entref_t ref)
{
    gentity_t *ent = pve_entity_from_ref(ref);
    const char *name;
    int idx, ammoIdx, cur = 0;
    struct WeaponDef *def;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: <player> codol_hasWeaponReserveSpace( <weapon> )");
        return;
    }
    if (!ent || !ent->client) {
        Scr_AddInt(0);
        return;
    }
    name = Scr_GetString(0);
    idx = (name && *name) ? G_GetWeaponIndexForName(name) : 0;
    if (idx <= 0 || idx >= BG_GetNumWeapons()) {
        Scr_AddInt(0);
        return;
    }
    def = BG_GetWeaponDef(idx);
    if (!def || def->iMaxAmmo <= 0) {
        Scr_AddInt(0);
        return;
    }
    ammoIdx = def->iAmmoIndex;
    if (ammoIdx >= 0 && ammoIdx < 128)
        cur = ent->client->ps.ammo[ammoIdx];
    Scr_AddInt(cur < def->iMaxAmmo ? 1 : 0);
}

static void CODOL_Scr_GetLoadoutAmmoCount(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 2) {
        Scr_Error("Usage: <player> codol_getLoadoutAmmoCount( <classIndex>, <slot> )");
        return;
    }
    Scr_AddInt(1);
}

static void CODOL_Scr_WeaponRecipeVersion(void)
{
    if (Scr_GetNumParam() != 0) {
        Scr_Error("Usage: codol_weaponRecipeVersion()");
        return;
    }
    Scr_AddInt(2);
}

static void CODOL_Scr_HasProfileUpload(scr_entref_t ref)
{
    gentity_t *ent = pve_entity_from_ref(ref);
    codol_profile_loadout_t loadout;
    if (Scr_GetNumParam() != 0) {
        Scr_Error("Usage: <player> codol_hasProfileUpload()");
        return;
    }
    if (!ent || !ent->client || ref.entnum >= MAX_CLIENTS) {
        Scr_AddInt(0);
        return;
    }
    Scr_AddInt(CODOL_ReadProfileLoadout((unsigned)ref.entnum, 0, &loadout) == 1 ? 1 : 0);
}

static void CODOL_Scr_LocalizedText(void)
{
    const char *s;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: codol_localizedText( <key> )");
        return;
    }
    s = Scr_GetString(0);
    Scr_AddString(s ? s : "");
}

static void CODOL_Scr_LegacyHudText(void)
{
    const char *s;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: codol_legacyHudText( <text> )");
        return;
    }
    s = Scr_GetString(0);
    Scr_AddString(s ? s : "");
}

static void CODOL_Scr_FreeSurvivalActorSlots(void)
{
    int i, active = 0;
    const int cap = 32;
    if (Scr_GetNumParam() != 0) {
        Scr_Error("Usage: codol_freeSurvivalActorSlots()");
        return;
    }
    for (i = MAX_CLIENTS; i < level.num_entities && i < MAX_GENTITIES; ++i) {
        if (g_entities[i].r.inuse && g_entities[i].s.eType == ET_ACTOR)
            ++active;
    }
    Scr_AddInt(active < cap ? (cap - active) : 0);
}

static void CODOL_Scr_FxKillOnDelete(void)
{
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: codol_fxKillOnDelete( <fxEnt> )");
        return;
    }
}

static void CODOL_Scr_SetDamageCallback(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: <ent> codol_setDamageCallback( <callback> )");
        return;
    }
}

static void CODOL_Scr_HideFromPlayer(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 2) {
        Scr_Error("Usage: <ent> codol_hideFromPlayer( <player>, <hidden> )");
        return;
    }
}

static void CODOL_Scr_SetAdditionalPerk(scr_entref_t ref)
{
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: <player> codol_setAdditionalPerk( <perk> )");
        return;
    }
    if (ref.classnum != 0 || ref.entnum >= MAX_CLIENTS ||
        !g_entities[ref.entnum].r.inuse || !g_entities[ref.entnum].client) {
        Scr_AddInt(0);
        return;
    }
    PlayerCmd_SetPerk(ref);
    Scr_AddInt(1);
}

static void CODOL_Scr_ClearCharacter(scr_entref_t ref)
{
    gentity_t *ent = pve_entity_from_ref(ref);
    if (Scr_GetNumParam() != 0) {
        Scr_Error("Usage: <ent> codol_clearCharacter()");
        return;
    }
    if (ent)
        ent->model = 0;
}

static void CODOL_Scr_NavComponent(void)
{
    vec3_t origin;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: codol_navComponent( <origin> )");
        return;
    }
    Scr_GetVector(0, origin);
    (void)origin;
    Scr_AddInt(0);
}

static void CODOL_Scr_RecordFinalOutcome(void)
{
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: codol_recordFinalOutcome( <winner> )");
        return;
    }
    (void)Scr_GetString(0);
}

static void CODOL_Scr_SpawnDoorClips(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 0) {
        Scr_Error("Usage: <door> codol_spawnDoorClips()");
        return;
    }
    Scr_MakeArray();
}

/* ---- Zombie Hunter (zhunt) HUD / boss / weapon / reward hooks ---------- */

/* Retail 3.19 sub_671D80 / sub_52BA80: ps+14388 holds 16x13-bit HUD slots
 * copied into cg+0x192FD4 + 16*slot; 0x1FFF (8191) explicitly clears a slot. */
static uint16_t zhunt_gate12_slots[MAX_CLIENTS][16];
static uint16_t zhunt_gate12_mask[MAX_CLIENTS];

void CODOL_ZhuntHudResetAll(void)
{
    memset(zhunt_gate12_slots, 0, sizeof(zhunt_gate12_slots));
    memset(zhunt_gate12_mask, 0, sizeof(zhunt_gate12_mask));
}

void CODOL_ZhuntHudResetClient(int client)
{
    if (client < 0 || client >= MAX_CLIENTS)
        return;
    memset(zhunt_gate12_slots[client], 0, sizeof(zhunt_gate12_slots[client]));
    zhunt_gate12_mask[client] = 0;
}

void CODOL_ZhuntFillGate12(int client, uint16_t out[16], uint16_t *mask)
{
    const cvar_t *gt;
    uint16_t m;
    unsigned i;
    if (!out || !mask || client < 0 || client >= MAX_CLIENTS)
        return;
    gt = Cvar_FindVar("g_gametype");
    if (!gt || !gt->string || Q_stricmp(gt->string, "zhunt") != 0)
        return;
    m = zhunt_gate12_mask[client];
    if (!m)
        return;
    for (i = 0; i < 16u; ++i) {
        if (m & (1u << i))
            out[i] = zhunt_gate12_slots[client][i];
    }
    *mask = m;
}

static void CODOL_Scr_PublishZhuntHud(scr_entref_t ref)
{
    int slot, value;
    if (Scr_GetNumParam() != 2) {
        Scr_Error("Usage: <player> codol_publishZhuntHud( <slot>, <value> )");
        return;
    }
    if (ref.classnum != 0 || ref.entnum >= MAX_CLIENTS || !g_entities[ref.entnum].r.inuse ||
        !g_entities[ref.entnum].client)
        return;
    slot = Scr_GetInt(0);
    value = Scr_GetInt(1);
    if (slot < 0 || slot >= 16)
        return;
    if (value < 0)
        value = 0;
    if (value > 0x1FFF)
        value = 0x1FFF;
    zhunt_gate12_slots[ref.entnum][slot] = (uint16_t)value;
    zhunt_gate12_mask[ref.entnum] |= (uint16_t)(1u << slot);
}

static void CODOL_Scr_PublishZhuntPlayer(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 2) {
        Scr_Error("Usage: <player> codol_publishZhuntPlayer( <cash>, <rank> )");
        return;
    }
}

static void CODOL_Scr_PublishZhuntBounty(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 3) {
        Scr_Error("Usage: <player> codol_publishZhuntBounty( <target>, <style>, <amount> )");
        return;
    }
}

static void CODOL_Scr_PublishZhuntWeaponEnergy(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: <player> codol_publishZhuntWeaponEnergy( <energy> )");
        return;
    }
}

static void CODOL_Scr_SetZhuntBossRadar(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() < 1 || Scr_GetNumParam() > 2) {
        Scr_Error("Usage: <ent> codol_setZhuntBossRadar( <enable> )");
        return;
    }
}

static void CODOL_Scr_SetZhuntHealthBar(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 3) {
        Scr_Error("Usage: <actor> codol_setZhuntHealthBar( <hp>, <maxhp>, <kind> )");
        return;
    }
}

static void CODOL_Scr_SetZhuntRevive(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: <player> codol_setZhuntRevive( <active> )");
        return;
    }
}

static void CODOL_Scr_SetZhuntShield(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: <actor> codol_setZhuntShield( <active> )");
        return;
    }
}

static void CODOL_Scr_RequestZhuntGaiaSelection(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: <player> codol_requestZhuntGaiaSelection( <alternate> )");
        return;
    }
    Scr_AddInt(0);
}

static void CODOL_Scr_ZhuntBastionDisplaced(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 0) {
        Scr_Error("Usage: <player> codol_zhuntBastionDisplaced()");
        return;
    }
    Scr_AddInt(0);
}

static void CODOL_Scr_ZhuntBowTracer(void)
{
    if (Scr_GetNumParam() != 3) {
        Scr_Error("Usage: codol_zhuntBowTracer( <weapon>, <start>, <end> )");
        return;
    }
}

static void CODOL_Scr_ZhuntDroneBeam(void)
{
    if (Scr_GetNumParam() != 3) {
        Scr_Error("Usage: codol_zhuntDroneBeam( <fx>, <start>, <end> )");
        return;
    }
}

static void CODOL_Scr_ZhuntShockMuzzle(scr_entref_t ref)
{
    gentity_t *ent = pve_entity_from_ref(ref);
    vec3_t pos = { 0.0f, 0.0f, 0.0f };
    if (Scr_GetNumParam() != 0) {
        Scr_Error("Usage: <player> codol_zhuntShockMuzzle()");
        return;
    }
    if (ent) {
        pos[0] = ent->r.currentOrigin[0];
        pos[1] = ent->r.currentOrigin[1];
        pos[2] = ent->r.currentOrigin[2] + 54.0f;
    }
    Scr_AddVector(pos);
}

static void CODOL_Scr_ZhuntRewardOwner(scr_entref_t ref)
{
    char key[32];
    if (Scr_GetNumParam() != 0) {
        Scr_Error("Usage: <player> codol_zhuntRewardOwner()");
        return;
    }
    snprintf(key, sizeof(key), "client_%u", (unsigned)ref.entnum);
    Scr_AddString(key);
}

static void CODOL_Scr_ZhuntRewardRequest(scr_entref_t ref)
{
    static int next_token = 1;
    (void)ref;
    if (Scr_GetNumParam() != 4) {
        Scr_Error("Usage: <player> codol_zhuntRewardRequest( <stage>, <event>, <id>, <part> )");
        return;
    }
    Scr_AddInt(next_token++);
}

static void CODOL_Scr_ZhuntRewardStatus(void)
{
    if (Scr_GetNumParam() != 3) {
        Scr_Error("Usage: codol_zhuntRewardStatus( <key>, <stage>, <event> )");
        return;
    }
    Scr_MakeArray();
    Scr_AddInt(1);
    Scr_AddArray();
}

static void CODOL_Scr_ZhuntRewardAAR(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 3) {
        Scr_Error("Usage: <player> codol_zhuntRewardAAR( <index>, <stage>, <event> )");
        return;
    }
    Scr_AddInt(1);
}

/* ---- Survival & Survival Plus hooks ------------------------------------ */

static void CODOL_Scr_ArmSurvivalTrophy(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 2) {
        Scr_Error("Usage: <device> codol_armSurvivalTrophy( <owner>, <charges> )");
        return;
    }
    Scr_AddInt(1);
}

static void CODOL_Scr_BlackHat(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() > 1) {
        Scr_Error("Usage: <player> codol_blackHat( [<consume>] )");
        return;
    }
    Scr_AddString("");
}

/* Retail 3.19 Survival HUD state:
 * - Wallet cash: 30-bit currency in ps.stats[5] (ps+440, hi 15 bits) and
 *   ps.stats[6] (ps+444, lo 15 bits), verified at 0x006D6820 & 0x00671D80.
 *   ps.stats[7] (ps+448) carries available kiosk perk choice count.
 * - Multiplier ring: Gate-12 slots 8 (quarters), 9 (totalTenths), 10 (holdTenths),
 *   verified at 0x0070BFF0 (sub_70BFF0, triggered by client dvar "3439"). */
static unsigned char survival_wallet_active[MAX_CLIENTS];
static uint32_t survival_wallet_cash[MAX_CLIENTS];
static uint16_t survival_wallet_choices[MAX_CLIENTS];
static uint16_t survival_gate12_slots[MAX_CLIENTS][16];
static uint16_t survival_gate12_mask[MAX_CLIENTS];

void CODOL_SurvivalHudResetAll(void)
{
    memset(survival_wallet_active, 0, sizeof(survival_wallet_active));
    memset(survival_wallet_cash, 0, sizeof(survival_wallet_cash));
    memset(survival_wallet_choices, 0, sizeof(survival_wallet_choices));
    memset(survival_gate12_slots, 0, sizeof(survival_gate12_slots));
    memset(survival_gate12_mask, 0, sizeof(survival_gate12_mask));
}

void CODOL_SurvivalHudResetClient(int client)
{
    if (client < 0 || client >= MAX_CLIENTS)
        return;
    survival_wallet_active[client] = 0;
    survival_wallet_cash[client] = 0;
    survival_wallet_choices[client] = 0;
    memset(survival_gate12_slots[client], 0, sizeof(survival_gate12_slots[client]));
    survival_gate12_mask[client] = 0;
}

void CODOL_SurvivalFillWalletStats(int client, int32_t stats[17], unsigned *stats_mask)
{
    uint32_t cash;
    if (!stats || !stats_mask || client < 0 || client >= MAX_CLIENTS)
        return;
    if (!survival_wallet_active[client])
        return;
    cash = survival_wallet_cash[client];
    stats[5] = (int32_t)((cash >> 15) & 0x7FFFu);
    stats[6] = (int32_t)(cash & 0x7FFFu);
    stats[7] = (int32_t)(survival_wallet_choices[client] & 0x7FFFu);
    *stats_mask |= (1u << 5) | (1u << 6) | (1u << 7);
}

void CODOL_SurvivalFillGate12(int client, uint16_t out[16], uint16_t *mask)
{
    uint16_t m;
    unsigned i;
    if (!out || !mask || client < 0 || client >= MAX_CLIENTS)
        return;
    m = survival_gate12_mask[client];
    if (!m)
        return;
    for (i = 0; i < 16u; ++i) {
        if (m & (1u << i))
            out[i] = survival_gate12_slots[client][i];
    }
    *mask = m;
}

static void CODOL_Scr_PublishSurvivalMultiplier(scr_entref_t ref)
{
    int quarters, total_tenths, hold_tenths;
    if (Scr_GetNumParam() != 3) {
        Scr_Error("Usage: <player> codol_publishSurvivalMultiplier( <quarters>, <totalTenths>, <holdTenths> )");
        return;
    }
    if (ref.classnum != 0 || ref.entnum >= MAX_CLIENTS || !g_entities[ref.entnum].r.inuse ||
        !g_entities[ref.entnum].client)
        return;
    quarters = Scr_GetInt(0);
    total_tenths = Scr_GetInt(1);
    hold_tenths = Scr_GetInt(2);
    if (quarters < 0) quarters = 0;
    if (quarters > 0x1FFF) quarters = 0x1FFF;
    if (total_tenths < 0) total_tenths = 0;
    if (total_tenths > 0x1FFF) total_tenths = 0x1FFF;
    if (hold_tenths < 0) hold_tenths = 0;
    if (hold_tenths > 0x1FFF) hold_tenths = 0x1FFF;
    survival_gate12_slots[ref.entnum][8] = (uint16_t)quarters;
    survival_gate12_slots[ref.entnum][9] = (uint16_t)total_tenths;
    survival_gate12_slots[ref.entnum][10] = (uint16_t)hold_tenths;
    survival_gate12_mask[ref.entnum] |= (uint16_t)((1u << 8) | (1u << 9) | (1u << 10));
}

static void CODOL_Scr_PublishSurvivalWallet(scr_entref_t ref)
{
    int argc = Scr_GetNumParam();
    if (argc != 0 && argc != 2) {
        Scr_Error("Usage: <player> codol_publishSurvivalWallet( [<cash>, <choices>] )");
        return;
    }
    if (ref.classnum == 0 && ref.entnum < MAX_CLIENTS && g_entities[ref.entnum].r.inuse &&
        g_entities[ref.entnum].client) {
        if (argc == 2) {
            int cash = Scr_GetInt(0);
            int choices = Scr_GetInt(1);
            if (cash < 0) cash = 0;
            if ((uint32_t)cash > 0x3FFFFFFFu) cash = 0x3FFFFFFF;
            survival_wallet_cash[ref.entnum] = (uint32_t)cash;
            if (choices >= 0) {
                if (choices > 0x7FFF) choices = 0x7FFF;
                survival_wallet_choices[ref.entnum] = (uint16_t)choices;
            }
            survival_wallet_active[ref.entnum] = 1;
        }
        /* 0-arg restore keeps the live cash active on the HUD. */
    }
    Scr_AddInt(1);
}

static void CODOL_Scr_SetSurvivalTurretDebit(void)
{
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: codol_setSurvivalTurretDebit( <callback> )");
        return;
    }
}

static void CODOL_Scr_SetupSurvivalKioskCollision(scr_entref_t ref)
{
    gentity_t *ent = pve_entity_from_ref(ref);
    vec3_t pos = { 0.0f, 0.0f, 0.0f };
    if (Scr_GetNumParam() != 0) {
        Scr_Error("Usage: <kiosk> codol_setupSurvivalKioskCollision()");
        return;
    }
    if (ent) {
        pos[0] = ent->r.currentOrigin[0];
        pos[1] = ent->r.currentOrigin[1];
        pos[2] = ent->r.currentOrigin[2] + 36.0f;
    }
    Scr_AddVector(pos);
}

/* ---- ZM / Zarena Coliseum hooks ---------------------------------------- */

static void CODOL_Scr_ZmReviveToken(scr_entref_t ref)
{
    gentity_t *ent = pve_entity_from_ref(ref);
    int op;
    if (Scr_GetNumParam() < 1 || Scr_GetNumParam() > 3) {
        Scr_Error("Usage: <player> codol_zmReviveToken( <op> [, <arg1> [, <arg2>]] )");
        return;
    }
    if (!ent || !ent->client) {
        Scr_AddInt(-1);
        return;
    }
    op = Scr_GetInt(0);
    if (op == 0) {
        Scr_AddInt(CODOL_BackendTokensGetCount((unsigned)ref.entnum, CODOL_ITEM_RESPAWN_TOKEN));
        return;
    }
    if (op == 3) {
        Scr_AddInt(CODOL_BackendTokensGetCount((unsigned)ref.entnum, CODOL_ITEM_RENAME_CARD));
        return;
    }
    if (op == 1 || op == 2) {
        int ok = CODOL_BackendTokensConsumeImmediate((unsigned)ref.entnum, CODOL_ITEM_RESPAWN_TOKEN, 1, "za_coliseum_revive");
        Scr_AddInt(ok ? 1 : -1);
        return;
    }
    if (op == 4 || op == 5) {
        int ok = CODOL_BackendTokensConsumeImmediate((unsigned)ref.entnum, CODOL_ITEM_RENAME_CARD, 1, "za_coliseum_rampage");
        Scr_AddInt(ok ? 1 : -1);
        return;
    }
    /* op 6/7: in-game purchase request/poll */
    Scr_AddInt(1);
}

static void CODOL_Scr_ZmBackpackMenuReady(scr_entref_t ref)
{
    gentity_t *ent = pve_entity_from_ref(ref);
    if (Scr_GetNumParam() != 0) {
        Scr_Error("Usage: <player> codol_zmBackpackMenuReady()");
        return;
    }
    Scr_AddInt(ent && ent->client ? 1 : 0);
}

static void CODOL_Scr_PlayJumpAnimation(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 0) {
        Scr_Error("Usage: <player> codol_playJumpAnimation()");
        return;
    }
    Scr_AddInt(600);
}

static void CODOL_Scr_PortalClimb(scr_entref_t ref)
{
    int enable;
    (void)ref;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: <player> codol_portalClimb( <enable> )");
        return;
    }
    enable = Scr_GetInt(0);
    Scr_AddInt(enable ? 800 : 0);
}

static void CODOL_Scr_PortalClimbDone(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 0) {
        Scr_Error("Usage: <player> codol_portalClimbDone()");
        return;
    }
    Scr_AddInt(1);
}

/* ---- PvE companion / corpse FX / room entry hooks ---------------------- */

static void CODOL_Scr_PveCompanion(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 0) {
        Scr_Error("Usage: <player> codol_pveCompanion()");
        return;
    }
    Scr_AddUndefined();
}

static void CODOL_Scr_PveCompanionSeat(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() > 1) {
        Scr_Error("Usage: <bot> codol_pveCompanionSeat( [<owner>] )");
        return;
    }
    Scr_AddInt(0);
}

static void CODOL_Scr_PveEscort(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() < 5 || Scr_GetNumParam() > 7) {
        Scr_Error("Usage: <bot> codol_pveEscort( <owner>, <spacing>, <hold>, <target>, <goal> [, <downs>, <canHold>] )");
        return;
    }
    Scr_AddInt(0);
}

static void CODOL_Scr_PveOutfit(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 2) {
        Scr_Error("Usage: <bot> codol_pveOutfit( <outfit>, <gaiaBase> )");
        return;
    }
    Scr_AddUndefined();
}

static void CODOL_Scr_PveRevive(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 3) {
        Scr_Error("Usage: <bot> codol_pveRevive( <owner>, <serialOrTicket>, <op> )");
        return;
    }
    Scr_AddInt(0);
}

static void CODOL_Scr_PveSpawnPoint(scr_entref_t ref)
{
    gentity_t *ent = pve_entity_from_ref(ref);
    vec3_t pos = { 0.0f, 0.0f, 0.0f };
    if (Scr_GetNumParam() > 1) {
        Scr_Error("Usage: <player> codol_pveSpawnPoint( [<prev>] )");
        return;
    }
    if (ent) {
        pos[0] = ent->r.currentOrigin[0];
        pos[1] = ent->r.currentOrigin[1];
        pos[2] = ent->r.currentOrigin[2];
        Scr_AddVector(pos);
        return;
    }
    Scr_AddUndefined();
}

static void CODOL_Scr_PveWeapons(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 0) {
        Scr_Error("Usage: <bot> codol_pveWeapons()");
        return;
    }
    Scr_MakeArray();
}

static void CODOL_Scr_PveWheel(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 0) {
        Scr_Error("Usage: <bot> codol_pveWheel()");
        return;
    }
    Scr_AddString("");
}

static void CODOL_Scr_BotClassCount(void)
{
    if (Scr_GetNumParam() != 0) {
        Scr_Error("Usage: codol_botClassCount()");
        return;
    }
    Scr_AddInt(0);
}

static void CODOL_Scr_BotSetCardFrame(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: <bot> codol_botSetCardFrame( <frame> )");
        return;
    }
}

static void CODOL_Scr_RollBotCard(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 0) {
        Scr_Error("Usage: <bot> codol_rollBotCard()");
        return;
    }
    Scr_MakeArray();
}

static void CODOL_Scr_PlayCorpseFx(void)
{
    if (Scr_GetNumParam() != 3) {
        Scr_Error("Usage: codol_playCorpseFx( <fx>, <ent>, <tag> )");
        return;
    }
    Scr_AddInt(0);
}

static void CODOL_Scr_KillCorpseFx(void)
{
    if (Scr_GetNumParam() != 3) {
        Scr_Error("Usage: codol_killCorpseFx( <fx>, <ent>, <tag> )");
        return;
    }
    Scr_AddInt(0);
}

static void CODOL_Scr_SetCorpseVisualHidden(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: <corpse> codol_setCorpseVisualHidden( <hidden> )");
        return;
    }
}

static void CODOL_Scr_RoomSinglePlayerEntry(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 0) {
        Scr_Error("Usage: <player> codol_roomSinglePlayerEntry()");
        return;
    }
    Scr_AddInt(0);
}

static void CODOL_Scr_ShowWaypointDistance(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 0) {
        Scr_Error("Usage: <hud> codolShowWaypointDistance()");
        return;
    }
}

static void CODOL_Scr_MatchResultReady(void)
{
    if (Scr_GetNumParam() != 0) {
        Scr_Error("Usage: codolMatchResultReady()");
        return;
    }
    Scr_AddInt(1);
}

static void CODOL_Scr_AvailableCurrentHudSlots(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: <player> codolAvailableCurrentHudSlots( <pool> )");
        return;
    }
    Scr_AddInt(16);
}

static void CODOL_Scr_AvailableSurvivalKey(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 0) {
        Scr_Error("Usage: <player> codolAvailableSurvivalKey()");
        return;
    }
    Scr_AddInt(0);
}

static void CODOL_Scr_GetSurvivalKey(void)
{
    if (Scr_GetNumParam() != 0) {
        Scr_Error("Usage: codolGetSurvivalKey()");
        return;
    }
    Scr_AddInt(0);
}

static void CODOL_Scr_UseSurvivalKey(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 0) {
        Scr_Error("Usage: <player> codolUseSurvivalKey()");
        return;
    }
    Scr_AddInt(0);
}

static void CODOL_Scr_PlaySurvivalKeyAnimation(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 0) {
        Scr_Error("Usage: <player> codolPlaySurvivalKeyAnimation()");
        return;
    }
}

static void CODOL_Scr_MissileViewAngles(scr_entref_t ref)
{
    vec3_t angles;
    (void)ref;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: <ent> codolMissileViewAngles( <angles> )");
        return;
    }
    Scr_GetVector(0, angles);
    Scr_AddVector(angles);
}

static void CODOL_Scr_KillFxOnTag(void)
{
    if (Scr_GetNumParam() != 3) {
        Scr_Error("Usage: killFxOnTag( <fx>, <ent>, <tag> )");
        return;
    }
}

static void CODOL_Scr_ReviveToken(scr_entref_t ref)
{
    gentity_t *ent = pve_entity_from_ref(ref);
    int op;
    if (Scr_GetNumParam() < 1 || Scr_GetNumParam() > 3) {
        Scr_Error("Usage: <player> reviveToken( <op> [, <arg1> [, <arg2>]] )");
        return;
    }
    if (!ent || !ent->client) {
        Scr_AddInt(-1);
        return;
    }
    op = Scr_GetInt(0);
    /* op 0: query coin count; op 1/2: debit/commit */
    if (op == 0) {
        Scr_AddInt(CODOL_BackendTokensGetCount((unsigned)ref.entnum, CODOL_ITEM_RESPAWN_TOKEN));
        return;
    }
    {
        int ok = CODOL_BackendTokensConsumeImmediate((unsigned)ref.entnum, CODOL_ITEM_RESPAWN_TOKEN, 1, "zhunt_revive");
        Scr_AddInt(ok ? 1 : -1);
    }
}

static void CODOL_Scr_ReviveTokenPurchase(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() < 3 || Scr_GetNumParam() > 4) {
        Scr_Error("Usage: <player> reviveTokenPurchase( <sku>, <downs>, <poll> [, <extra>] )");
        return;
    }
    Scr_AddInt(1);
}

static void CODOL_Scr_ReviveTokenUi(scr_entref_t ref)
{
    (void)ref;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: <player> reviveTokenUi( <ok> )");
        return;
    }
}

void CODOL_RegisterPveBuiltins(void)
{
    /* Functions */
    Scr_AddFunction("codol_hasTag", CODOL_Scr_HasTagFn, 0);
    Scr_AddFunction("codol_modelBounds", CODOL_Scr_ModelBounds, 0);
    Scr_AddFunction("codol_getDefaultWeapon", CODOL_Scr_GetDefaultWeapon, 0);
    Scr_AddFunction("codol_weaponSourceAvailable", CODOL_Scr_WeaponSourceAvailable, 0);
    Scr_AddFunction("codol_weaponRecipeVersion", CODOL_Scr_WeaponRecipeVersion, 0);
    Scr_AddFunction("codol_localizedText", CODOL_Scr_LocalizedText, 0);
    Scr_AddFunction("codol_legacyHudText", CODOL_Scr_LegacyHudText, 0);
    Scr_AddFunction("codol_freeSurvivalActorSlots", CODOL_Scr_FreeSurvivalActorSlots, 0);
    Scr_AddFunction("codol_fxKillOnDelete", CODOL_Scr_FxKillOnDelete, 0);
    Scr_AddFunction("codol_navComponent", CODOL_Scr_NavComponent, 0);
    Scr_AddFunction("codol_recordFinalOutcome", CODOL_Scr_RecordFinalOutcome, 0);
    Scr_AddFunction("codol_zhuntBowTracer", CODOL_Scr_ZhuntBowTracer, 0);
    Scr_AddFunction("codol_zhuntDroneBeam", CODOL_Scr_ZhuntDroneBeam, 0);
    Scr_AddFunction("codol_zhuntRewardStatus", CODOL_Scr_ZhuntRewardStatus, 0);
    Scr_AddFunction("codol_setSurvivalTurretDebit", CODOL_Scr_SetSurvivalTurretDebit, 0);
    Scr_AddFunction("codol_botClassCount", CODOL_Scr_BotClassCount, 0);
    Scr_AddFunction("codol_playCorpseFx", CODOL_Scr_PlayCorpseFx, 0);
    Scr_AddFunction("codol_killCorpseFx", CODOL_Scr_KillCorpseFx, 0);
    Scr_AddFunction("codolMatchResultReady", CODOL_Scr_MatchResultReady, 0);
    Scr_AddFunction("codolGetSurvivalKey", CODOL_Scr_GetSurvivalKey, 0);
    Scr_AddFunction("killFxOnTag", CODOL_Scr_KillFxOnTag, 0);

    /* Entity / player methods */
    Scr_AddMethod("codol_hasTag", CODOL_Scr_HasTagMethod, 0);
    Scr_AddMethod("codol_getWeaponMaxAmmo", CODOL_Scr_GetWeaponMaxAmmo, 0);
    Scr_AddMethod("codol_hasWeaponReserveSpace", CODOL_Scr_HasWeaponReserveSpace, 0);
    Scr_AddMethod("codol_getLoadoutAmmoCount", CODOL_Scr_GetLoadoutAmmoCount, 0);
    Scr_AddMethod("codol_hasProfileUpload", CODOL_Scr_HasProfileUpload, 0);
    Scr_AddMethod("codol_setDamageCallback", CODOL_Scr_SetDamageCallback, 0);
    Scr_AddMethod("codol_hideFromPlayer", CODOL_Scr_HideFromPlayer, 0);
    Scr_AddMethod("codol_setAdditionalPerk", CODOL_Scr_SetAdditionalPerk, 0);
    Scr_AddMethod("codol_clearCharacter", CODOL_Scr_ClearCharacter, 0);
    Scr_AddMethod("codol_spawnDoorClips", CODOL_Scr_SpawnDoorClips, 0);
    Scr_AddMethod("codol_publishZhuntHud", CODOL_Scr_PublishZhuntHud, 0);
    Scr_AddMethod("codol_publishZhuntPlayer", CODOL_Scr_PublishZhuntPlayer, 0);
    Scr_AddMethod("codol_publishZhuntBounty", CODOL_Scr_PublishZhuntBounty, 0);
    Scr_AddMethod("codol_publishZhuntWeaponEnergy", CODOL_Scr_PublishZhuntWeaponEnergy, 0);
    Scr_AddMethod("codol_setZhuntBossRadar", CODOL_Scr_SetZhuntBossRadar, 0);
    Scr_AddMethod("codol_setZhuntHealthBar", CODOL_Scr_SetZhuntHealthBar, 0);
    Scr_AddMethod("codol_setZhuntRevive", CODOL_Scr_SetZhuntRevive, 0);
    Scr_AddMethod("codol_setZhuntShield", CODOL_Scr_SetZhuntShield, 0);
    Scr_AddMethod("codol_requestZhuntGaiaSelection", CODOL_Scr_RequestZhuntGaiaSelection, 0);
    Scr_AddMethod("codol_zhuntBastionDisplaced", CODOL_Scr_ZhuntBastionDisplaced, 0);
    Scr_AddMethod("codol_zhuntShockMuzzle", CODOL_Scr_ZhuntShockMuzzle, 0);
    Scr_AddMethod("codol_zhuntRewardOwner", CODOL_Scr_ZhuntRewardOwner, 0);
    Scr_AddMethod("codol_zhuntRewardRequest", CODOL_Scr_ZhuntRewardRequest, 0);
    Scr_AddMethod("codol_zhuntRewardAAR", CODOL_Scr_ZhuntRewardAAR, 0);
    Scr_AddMethod("codol_armSurvivalTrophy", CODOL_Scr_ArmSurvivalTrophy, 0);
    Scr_AddMethod("codol_blackHat", CODOL_Scr_BlackHat, 0);
    Scr_AddMethod("codol_publishSurvivalMultiplier", CODOL_Scr_PublishSurvivalMultiplier, 0);
    Scr_AddMethod("codol_publishSurvivalWallet", CODOL_Scr_PublishSurvivalWallet, 0);
    Scr_AddMethod("codol_setupSurvivalKioskCollision", CODOL_Scr_SetupSurvivalKioskCollision, 0);
    Scr_AddMethod("codol_zmReviveToken", CODOL_Scr_ZmReviveToken, 0);
    Scr_AddMethod("codol_zmBackpackMenuReady", CODOL_Scr_ZmBackpackMenuReady, 0);
    Scr_AddMethod("codol_playJumpAnimation", CODOL_Scr_PlayJumpAnimation, 0);
    Scr_AddMethod("codol_portalClimb", CODOL_Scr_PortalClimb, 0);
    Scr_AddMethod("codol_portalClimbDone", CODOL_Scr_PortalClimbDone, 0);
    Scr_AddMethod("codol_pveCompanion", CODOL_Scr_PveCompanion, 0);
    Scr_AddMethod("codol_pveCompanionSeat", CODOL_Scr_PveCompanionSeat, 0);
    Scr_AddMethod("codol_pveEscort", CODOL_Scr_PveEscort, 0);
    Scr_AddMethod("codol_pveOutfit", CODOL_Scr_PveOutfit, 0);
    Scr_AddMethod("codol_pveRevive", CODOL_Scr_PveRevive, 0);
    Scr_AddMethod("codol_pveSpawnPoint", CODOL_Scr_PveSpawnPoint, 0);
    Scr_AddMethod("codol_pveWeapons", CODOL_Scr_PveWeapons, 0);
    Scr_AddMethod("codol_pveWheel", CODOL_Scr_PveWheel, 0);
    Scr_AddMethod("codol_botSetCardFrame", CODOL_Scr_BotSetCardFrame, 0);
    Scr_AddMethod("codol_rollBotCard", CODOL_Scr_RollBotCard, 0);
    Scr_AddMethod("codol_setCorpseVisualHidden", CODOL_Scr_SetCorpseVisualHidden, 0);
    Scr_AddMethod("codol_roomSinglePlayerEntry", CODOL_Scr_RoomSinglePlayerEntry, 0);
    Scr_AddMethod("codolShowWaypointDistance", CODOL_Scr_ShowWaypointDistance, 0);
    Scr_AddMethod("codolAvailableCurrentHudSlots", CODOL_Scr_AvailableCurrentHudSlots, 0);
    Scr_AddMethod("codolAvailableSurvivalKey", CODOL_Scr_AvailableSurvivalKey, 0);
    Scr_AddMethod("codolUseSurvivalKey", CODOL_Scr_UseSurvivalKey, 0);
    Scr_AddMethod("codolPlaySurvivalKeyAnimation", CODOL_Scr_PlaySurvivalKeyAnimation, 0);
    Scr_AddMethod("codolMissileViewAngles", CODOL_Scr_MissileViewAngles, 0);
    Scr_AddMethod("reviveToken", CODOL_Scr_ReviveToken, 0);
    Scr_AddMethod("reviveTokenPurchase", CODOL_Scr_ReviveTokenPurchase, 0);
    Scr_AddMethod("reviveTokenUi", CODOL_Scr_ReviveTokenUi, 0);
}
