/* CoDOL DMZ script entity methods. The 3.19 client draws its safe-zone disc
 * from EV_COMPASS_DISC_COLOR / EV_COMPASS_DISC_RADIUS / EV_COMPASS_DISC_DELETE
 * on an entity whose wire field +132 names the entity whose origin is the
 * circle centre. The anchors are model-less script models kept in every
 * snapshot through svFlags bit 8 (the same broadcast bit PlaySound uses).
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "scr_vm_functions.h"
#include "server.h"
#include "g_public.h"
#include "g_shared.h"
#include "bg_public.h"
#include "cvar.h"
#include "codol_assets.h"
#include "codol_events.h"
#include "codol_configstrings.h"
#include "codol_sv_state.h"
#include "codol_weapon_bits.h"
#include "codol_qa_loadout.h"
#include "v461_attach.h"
#include "codol_script_dmz.h"
#include <math.h>
#include <stdio.h>
#include <string.h>

extern void __cdecl G_AddEvent(gentity_t *ent, int event, int eventParm);
extern int CODOL_319PrecomposeGun(const char *gun, const char *akimbo_part);
extern int CODOL_319PrecomposeGunEx(const char *gun, const char *const *attach_names,
                                    unsigned nattach, unsigned camo,
                                    const char *akimbo_part);

static int16_t dmz_client_armor[MAX_CLIENTS];
static uint16_t dmz_gate12_global[8];
static uint8_t dmz_gate12_global_mask;
static uint16_t dmz_gate12_bag[MAX_CLIENTS][4];
static uint8_t dmz_gate12_bag_mask[MAX_CLIENTS];
static int dmz_peak_players;

static gentity_t *dmz_entity(scr_entref_t ref)
{
    if(ref.classnum || ref.entnum<0 || ref.entnum>=MAX_GENTITIES) {
        Scr_ObjectError("Not an entity");
        return NULL;
    }
    return &g_entities[ref.entnum];
}

void CODOL_Scr_DmzSetBroadcast(scr_entref_t ref)
{
    gentity_t *ent=dmz_entity(ref);
    if(!ent) return;
    /* SV_AddEntitiesVisibleFromPoint and the cached (killcam) collector send
     * any entity with svFlags & 0x18 to every client; bit 8 is the bit the
     * retained PlaySound temp-entity producer uses. Clearing NOCLIENT is
     * required because it is tested before the broadcast bit. */
    ent->r.svFlags=(byte)((ent->r.svFlags|0x08)&~SVF_NOCLIENT);
    if(!ent->r.linked) SV_LinkEntity(ent);
}

static void dmz_publish_compass_target(gentity_t *ent)
{
    /* The event consumer reads the anchor's own entity number from wire
     * field +132 as the disc centre. sv_snapshot.c copies this field onto the
     * wire state when any of the three DMZ compass events is queued. */
    ent->s.otherEntityNum=ent->s.number;
}

void CODOL_Scr_DmzSetCompassDisc(scr_entref_t ref)
{
    gentity_t *ent=dmz_entity(ref);
    int type,units;
    float radius;
    if(!ent) return;
    if(Scr_GetNumParam()!=2) {
        Scr_Error("Usage: codol_dmzsetcompassdisc( <type>, <radius> )");
        return;
    }
    type=Scr_GetInt(0);
    radius=Scr_GetFloat(1);
    if(type<0) type=0;
    if(type>15) type=15;
    if(!isfinite(radius) || radius<=0.0f) units=0;
    else {
        double q=(double)radius/16.0;
        units=(int)(q+0.5);
        if(units<0) units=0;
        if(units>4095) units=4095;
    }
    dmz_publish_compass_target(ent);
    G_AddEvent(ent,CODOL_EV_COMPASS_DISC_COLOR,type);
    G_AddEvent(ent,CODOL_EV_COMPASS_DISC_RADIUS,units);
}

void CODOL_Scr_DmzClearCompassDisc(scr_entref_t ref)
{
    gentity_t *ent=dmz_entity(ref);
    if(!ent) return;
    dmz_publish_compass_target(ent);
    G_AddEvent(ent,CODOL_EV_COMPASS_DISC_DELETE,0);
}

void CODOL_Scr_DmzSetSunLight(void)
{
    unsigned argc = Scr_GetNumParam();
    char value[160];
    int len = 0;
    codol_configstrings_t *bank = CODOL_ServerConfigstrings();
    const char *old;
    int i;

    if (argc == 0) {
        value[0] = '\0';
    } else if (argc == 3) {
        float r = Scr_GetFloat(0), g = Scr_GetFloat(1), b = Scr_GetFloat(2);
        if (!isfinite(r) || !isfinite(g) || !isfinite(b)) {
            Scr_Error("codol_dmzsetsunlight RGB must be finite");
            return;
        }
        len = snprintf(value, sizeof(value), "%g %g %g", (double)r, (double)g, (double)b);
    } else if (argc == 7) {
        float r0 = Scr_GetFloat(0), g0 = Scr_GetFloat(1), b0 = Scr_GetFloat(2);
        float r1 = Scr_GetFloat(3), g1 = Scr_GetFloat(4), b1 = Scr_GetFloat(5);
        float sec = Scr_GetFloat(6);
        int dur_ms, start_ms, end_ms;
        if (!isfinite(r0) || !isfinite(g0) || !isfinite(b0) ||
            !isfinite(r1) || !isfinite(g1) || !isfinite(b1) ||
            !isfinite(sec) || sec < 0.0f) {
            Scr_Error("codol_dmzsetsunlight arguments must be finite with duration >= 0");
            return;
        }
        dur_ms = (int)((double)sec * 1000.0 + 0.5);
        start_ms = level.time;
        end_ms = start_ms + dur_ms;
        len = snprintf(value, sizeof(value), "%g %g %g %g %g %g %d %d",
                       (double)r0, (double)g0, (double)b0,
                       (double)r1, (double)g1, (double)b1,
                       start_ms, end_ms);
    } else {
        Scr_Error("Usage: codol_dmzsetsunlight([r, g, b[, r1, g1, b1, durationSec]])");
        return;
    }

    if (len < 0 || (size_t)len >= sizeof(value)) {
        Scr_Error("codol_dmzsetsunlight payload too long");
        return;
    }
    if (!bank) return;
    old = CODOL_GetConfigstring(bank, CODOL_CS_SUN_LIGHT);
    if (old && !strcmp(old, value)) return;
    if (!CODOL_SetConfigstring(bank, CODOL_CS_SUN_LIGHT, value)) {
        Scr_Error("Could not store sun light configstring");
        return;
    }
    if (!sv_maxclients) return;
    for (i = 0; i < sv_maxclients->integer; ++i) {
        if (svs.clients[i].state >= CS_PRIMED && svs.clients[i].gamestateSent)
            SV_SendServerCommandNoLoss(&svs.clients[i], "d %u %s", CODOL_CS_SUN_LIGHT, value);
    }
}

void CODOL_Scr_DmzSetGasTint(scr_entref_t ref)
{
    unsigned argc = Scr_GetNumParam();
    int active, dur_ms = 3000;
    char cmd[32];

    if (ref.classnum || ref.entnum >= MAX_CLIENTS ||
        (int)ref.entnum >= level.maxclients || !g_entities[ref.entnum].client) {
        Scr_ObjectError("codol_dmzsetgastint requires a player entity");
        return;
    }
    if (argc < 1 || argc > 2) {
        Scr_Error("Usage: <player> codol_dmzsetgastint( <active>[, <durationMs>] )");
        return;
    }
    active = Scr_GetInt(0) ? 1 : 0;
    if (argc == 2) {
        dur_ms = Scr_GetInt(1);
        if (dur_ms < 0) dur_ms = 0;
    }
    snprintf(cmd, sizeof(cmd), "T %d %d", active, dur_ms);
    SV_GameSendServerCommand((int)ref.entnum, 1, cmd);
}

void CODOL_Scr_DmzRefreshLoadouts(scr_entref_t ref)
{
    if (ref.classnum || ref.entnum >= MAX_CLIENTS ||
        (int)ref.entnum >= level.maxclients || !g_entities[ref.entnum].client) {
        Scr_ObjectError("codol_dmzrefreshloadouts requires a player entity");
        return;
    }
    SV_GameSendServerCommand((int)ref.entnum, 1, "9 refresh_loadouts ");
}

void CODOL_Scr_DmzPrecomposeWeapon(void)
{
    const char *name;
    int slot;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: codol_dmzprecomposeweapon( <weaponName> )");
        return;
    }
    name = Scr_GetString(0);
    if (!name || !name[0]) {
        Scr_AddInt(0);
        return;
    }
    slot = CODOL_319PrecomposeGun(name, NULL);
    Scr_AddInt(slot > 0 ? slot : 0);
}

void CODOL_DmzSetArmor(int client, int amount)
{
    if (client < 0 || client >= MAX_CLIENTS) return;
    if (amount < 0) amount = 0;
    if (amount > 200) amount = 200;
    dmz_client_armor[client] = (int16_t)amount;
}

int CODOL_DmzGetArmor(int client)
{
    if (client < 0 || client >= MAX_CLIENTS) return 0;
    return (int)dmz_client_armor[client];
}

void CODOL_DmzResetClient(int client)
{
    if (client >= 0 && client < MAX_CLIENTS) {
        dmz_client_armor[client] = 0;
        memset(dmz_gate12_bag[client], 0, sizeof(dmz_gate12_bag[client]));
        dmz_gate12_bag_mask[client] = 0;
        CODOL_QASetPlayerAttachments((unsigned)client, 0, NULL, NULL, 0, 0);
        CODOL_QASetPlayerAttachments((unsigned)client, 1, NULL, NULL, 0, 0);
    }
}

static const char *dmz_resolve_weapon_part(const char *weapon, const char *token)
{
    static const struct {
        const char *tok;
        const char *p1;
        const char *p2;
    } map[] = {
        { "silencer",   "muz_slnc",     NULL },
        { "flashhider", "muz_fh",       "muz_comp" },
        { "eotech",     "eot_",         NULL },
        { "rmr",        "red_rmr",      "red_reflex" },
        { "acog",       "aco_",         NULL },
        { "thermal",    "the_",         NULL },
        { "xmags",      "mag_extclip",  NULL },
        { "fastmags",   "mag_fast",     NULL }
    };
    const char *p1 = NULL, *p2 = NULL, *fallback = NULL;
    unsigned i, n, total;
    size_t l1 = 0, l2 = 0;
    if (!weapon || !weapon[0] || !token || !token[0]) return NULL;
    for (i = 0; i < sizeof(map) / sizeof(map[0]); ++i) {
        if (!Q_stricmp(token, map[i].tok)) {
            p1 = map[i].p1;
            p2 = map[i].p2;
            break;
        }
    }
    if (!p1) return NULL;
    if (!(V461_AttachIsLoaded() || V461_AttachBuild())) return NULL;
    l1 = strlen(p1);
    l2 = p2 ? strlen(p2) : 0;
    total = V461_AttachWeaponPartRowCount();
    for (n = 0; n < total; ++n) {
        const char *w = NULL, *item = NULL, *tag = NULL;
        if (!V461_AttachWeaponPartRowAt(n, &w, &item, &tag)) continue;
        if (!w || !item || Q_stricmp(w, weapon)) continue;
        if (!Q_stricmpn(item, p1, (int)l1)) return item;
        if (!fallback && p2 && !Q_stricmpn(item, p2, (int)l2)) fallback = item;
    }
    return fallback;
}

void CODOL_Scr_DmzSetWeaponAttach(scr_entref_t ref)
{
    int slot;
    const char *weapon, *tok_str;
    char buf[256];
    const char *parts[CODOL_LOADOUT_ATTACHMENTS];
    unsigned nparts = 0;
    char *p;

    if (ref.classnum || ref.entnum >= MAX_CLIENTS ||
        (int)ref.entnum >= level.maxclients || !g_entities[ref.entnum].client) {
        Scr_ObjectError("codol_dmzsetweaponattach requires a player entity");
        return;
    }
    if (Scr_GetNumParam() != 3) {
        Scr_Error("Usage: <player> codol_dmzsetweaponattach( <slot 0|1>, <weapon>, <tokens> )");
        return;
    }
    slot = Scr_GetInt(0);
    weapon = Scr_GetString(1);
    tok_str = Scr_GetString(2);
    if (slot < 0 || slot > 1) {
        Scr_Error("codol_dmzsetweaponattach: slot must be 0 or 1");
        return;
    }
    if (!weapon || !weapon[0] || !tok_str || !tok_str[0]) {
        CODOL_QASetPlayerAttachments((unsigned)ref.entnum, (unsigned)slot,
                                     weapon && weapon[0] ? weapon : NULL, NULL, 0, 0);
        Scr_AddInt(0);
        return;
    }
    Q_strncpyz(buf, tok_str, sizeof(buf));
    p = buf;
    while (*p && nparts < CODOL_LOADOUT_ATTACHMENTS) {
        char *start;
        const char *part;
        while (*p == ' ' || *p == '\t' || *p == ',') ++p;
        if (!*p) break;
        start = p;
        while (*p && *p != ' ' && *p != '\t' && *p != ',') ++p;
        if (*p) *p++ = '\0';
        part = dmz_resolve_weapon_part(weapon, start);
        if (part) {
            unsigned k, dup = 0;
            for (k = 0; k < nparts; ++k) {
                if (!Q_stricmp(parts[k], part)) { dup = 1; break; }
            }
            if (!dup) parts[nparts++] = part;
        }
    }
    if (nparts > 0) {
        CODOL_319PrecomposeGunEx(weapon, parts, nparts, 0, NULL);
        CODOL_QASetPlayerAttachments((unsigned)ref.entnum, (unsigned)slot,
                                     weapon, parts, nparts, 0);
    } else {
        CODOL_QASetPlayerAttachments((unsigned)ref.entnum, (unsigned)slot,
                                     weapon, NULL, 0, 0);
    }
    Scr_AddInt((int)nparts);
}

void CODOL_DmzResetAll(void)
{
    memset(dmz_client_armor, 0, sizeof(dmz_client_armor));
    memset(dmz_gate12_global, 0, sizeof(dmz_gate12_global));
    dmz_gate12_global_mask = 0;
    memset(dmz_gate12_bag, 0, sizeof(dmz_gate12_bag));
    memset(dmz_gate12_bag_mask, 0, sizeof(dmz_gate12_bag_mask));
    dmz_peak_players = 0;
}

void CODOL_Scr_DmzSetMatchStat(void)
{
    int slot, val;
    if (Scr_GetNumParam() != 2) {
        Scr_Error("Usage: codol_dmzsetmatchstat( <slot 0..7>, <value> )");
        return;
    }
    slot = Scr_GetInt(0);
    val = Scr_GetInt(1);
    if (slot < 0 || slot >= 8) {
        Scr_Error("codol_dmzsetmatchstat: slot must be 0..7");
        return;
    }
    if (val < 0) val = 0;
    if (val > 0x1FFE) val = 0x1FFE;
    dmz_gate12_global[slot] = (uint16_t)val;
    dmz_gate12_global_mask |= (uint8_t)(1u << slot);
}

void CODOL_Scr_DmzSetBagSlot(scr_entref_t ref)
{
    int slot, val, idx;
    if (ref.classnum || ref.entnum >= MAX_CLIENTS ||
        (int)ref.entnum >= level.maxclients || !g_entities[ref.entnum].client) {
        Scr_ObjectError("codol_dmzsetbagslot requires a player entity");
        return;
    }
    if (Scr_GetNumParam() != 2) {
        Scr_Error("Usage: <player> codol_dmzsetbagslot( <slot 11..14>, <value> )");
        return;
    }
    slot = Scr_GetInt(0);
    val = Scr_GetInt(1);
    if (slot < 11 || slot > 14) {
        Scr_Error("codol_dmzsetbagslot: slot must be 11..14");
        return;
    }
    idx = slot - 11;
    if (val <= 0) {
        dmz_gate12_bag[ref.entnum][idx] = 0x1FFFu;
    } else {
        if (val > 0x1FFE) val = 0x1FFE;
        dmz_gate12_bag[ref.entnum][idx] = (uint16_t)val;
    }
    dmz_gate12_bag_mask[ref.entnum] |= (uint8_t)(1u << idx);
}

static int dmz_is_active_gametype(void)
{
    const cvar_t *gt = Cvar_FindVar("g_gametype");
    if (!gt || !gt->string) return 0;
    return !Q_stricmp(gt->string, "dmz") || !Q_stricmp(gt->string, "tdmz");
}

static int dmz_ammo_bucket_from_cat(const char *cat)
{
    if (!cat || !cat[0]) return -1;
    if (!Q_stricmp(cat, "pistol") || !Q_stricmp(cat, "smg")) return 0;
    if (!Q_stricmp(cat, "shotgun")) return 1;
    if (!Q_stricmp(cat, "rifle") || !Q_stricmp(cat, "lmg")) return 2;
    if (!Q_stricmp(cat, "sniper")) return 3;
    return -1;
}

static int dmz_lookup_loot_weapon(const codol_engine_table_t *table, const char *weapon,
                                  int *out_bucket)
{
    int r, cols, fallback_row = 0, fallback_bucket = -1;
    size_t wlen;
    const char *cur_cat = "";
    if (!table || !table->values || table->columnCount < 2 || table->rowCount <= 1 ||
        !weapon || !weapon[0])
        return 0;
    cols = table->columnCount;
    wlen = strlen(weapon);
    for (r = 1; r < table->rowCount; ++r) {
        const char *c0 = table->values[r * cols];
        const char *c1 = table->values[r * cols + 1];
        const char *c5 = cols > 5 ? table->values[r * cols + 5] : NULL;
        int bucket;
        if (c1 && c1[0]) cur_cat = c1;
        bucket = dmz_ammo_bucket_from_cat(cur_cat);
        /* Retail s_mp_coPerkStatsTable_csv_6EC3D0 compares the weapon base name
         * against column 5 of mp/dmzLoot.csv first; fall back to column 0
         * (base or base|attach...) for rows whose column 5 is blank. */
        if (c5 && c5[0] && !Q_stricmp(c5, weapon)) {
            if (out_bucket) *out_bucket = bucket;
            return r;
        }
        if (!fallback_row && c0 && c0[0] && !Q_stricmpn(c0, weapon, (int)wlen) &&
            (c0[wlen] == '\0' || c0[wlen] == '|')) {
            fallback_row = r;
            fallback_bucket = bucket;
        }
    }
    if (fallback_row && out_bucket) *out_bucket = fallback_bucket;
    return fallback_row;
}

static int dmz_ammo_bucket_fallback(const struct WeaponDef *def)
{
    if (!def) return -1;
    switch (def->weapClass) {
    case WEAPCLASS_PISTOL:
    case WEAPCLASS_SMG:
        return 0;
    case WEAPCLASS_SPREAD:
        return 1;
    case WEAPCLASS_RIFLE:
    case WEAPCLASS_MG:
        return 2;
    default:
        return -1;
    }
}

void CODOL_DmzFillPlayerStats(int client, const struct playerState_s *ps,
                              int32_t stats[17], unsigned *stats_mask)
{
    const codol_engine_table_t *table = NULL;
    unsigned char seen_ammo[128];
    int ammo_pool[4] = {0, 0, 0, 0};
    int slot1 = 0, slot2 = 0;
    int num_weapons, w;

    if (!ps || !stats || !stats_mask || client < 0 || client >= MAX_CLIENTS) return;
    if (!dmz_is_active_gametype()) return;

    CODOL_LoadEngineStringTable("mp/dmzLoot.csv", &table);
    memset(seen_ammo, 0, sizeof(seen_ammo));
    num_weapons = BG_GetNumWeapons();

    for (w = 1; w < num_weapons; ++w) {
        const struct WeaponDef *def;
        int bucket = -1, row;
        if (!CODOL_WeaponBitsOwned(ps, (unsigned)w)) continue;
        def = BG_GetWeaponDef(w);
        if (!def || !def->szInternalName || !def->szInternalName[0]) continue;
        if (def->inventoryType != WEAPINVENTORY_PRIMARY) continue;

        row = dmz_lookup_loot_weapon(table, def->szInternalName, &bucket);
        if (bucket < 0) bucket = dmz_ammo_bucket_fallback(def);
        if (bucket >= 0 && bucket < 4 && def->iAmmoIndex >= 0 &&
            def->iAmmoIndex < 128 && !seen_ammo[def->iAmmoIndex]) {
            int reserve = ps->ammo[def->iAmmoIndex];
            seen_ammo[def->iAmmoIndex] = 1;
            if (reserve > 0) ammo_pool[bucket] += reserve;
        }
        if (row > 0) {
            if (!slot1) slot1 = row;
            else if (!slot2 && row != slot1) slot2 = row;
        }
    }

    stats[4] = dmz_client_armor[client];
    stats[9] = ammo_pool[0] > 32767 ? 32767 : ammo_pool[0];
    stats[10] = ammo_pool[1] > 32767 ? 32767 : ammo_pool[1];
    stats[11] = ammo_pool[2] > 32767 ? 32767 : ammo_pool[2];
    stats[12] = ammo_pool[3] > 32767 ? 32767 : ammo_pool[3];
    stats[15] = slot1;
    stats[16] = slot2;
    *stats_mask |= (1u << 4) | (1u << 9) | (1u << 10) | (1u << 11) |
                   (1u << 12) | (1u << 15) | (1u << 16);
}

void CODOL_DmzFillGate12(int client, uint16_t out[16], uint16_t *mask)
{
    int i, limit, alive = 0, connected_playing = 0;
    uint16_t m = 0;
    if (!out || !mask) return;
    *mask = 0;
    if (!dmz_is_active_gametype()) return;

    memset(out, 0, 16u * sizeof(out[0]));
    /* Live player counts: feed slot 1 (SF_UI_NUM_PLAYERS / In Play numerator)
     * and slot 2 (total / In Play denominator) automatically every frame. */
    if (level.clients && sv_maxclients) {
        limit = sv_maxclients->integer;
        if (limit > level.maxclients) limit = level.maxclients;
        if (limit > MAX_CLIENTS) limit = MAX_CLIENTS;
        for (i = 0; i < limit; ++i) {
            const gclient_t *cl = &level.clients[i];
            if (cl->sess.connected != CON_CONNECTED) continue;
            if (cl->sess.sessionState == SESS_STATE_PLAYING) {
                ++connected_playing;
                if (g_entities[i].health > 0 && cl->ps.stats[0] > 0 &&
                    cl->ps.pm_type < 7)
                    ++alive;
            }
        }
    }
    if (connected_playing > dmz_peak_players) dmz_peak_players = connected_playing;
    if (alive > dmz_peak_players) dmz_peak_players = alive;

    for (i = 0; i < 8; ++i) {
        if (dmz_gate12_global_mask & (1u << i)) {
            out[i] = dmz_gate12_global[i];
            m |= (uint16_t)(1u << i);
        }
    }
    /* Always publish live alive/total player counts on slots 1 & 2, and
     * default shots (0) & loot (3) to 0 if not yet written so the Jumbotron
     * binds immediately. */
    out[1] = (uint16_t)(alive > 0x1FFE ? 0x1FFE : alive);
    out[2] = (uint16_t)(dmz_peak_players > 0x1FFE ? 0x1FFE : dmz_peak_players);
    m |= (uint16_t)((1u << 0) | (1u << 1) | (1u << 2) | (1u << 3));

    if (client >= 0 && client < MAX_CLIENTS) {
        uint8_t bmask = dmz_gate12_bag_mask[client];
        for (i = 0; i < 4; ++i) {
            if (bmask & (1u << i)) {
                out[11 + i] = dmz_gate12_bag[client][i];
                m |= (uint16_t)(1u << (11 + i));
            }
        }
    }
    *mask = m;
}
