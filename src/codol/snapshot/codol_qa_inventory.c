/* QA 3.3.3.3 inventory for the snapshot tail. See codol_qa_inventory.h.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include <ctype.h>
#include "codol_qa_inventory.h"
#include "codol_319_csmap.h"
#include "v461_attach.h"
#include "v461_weapon.h"
#include "codol_qa_csmap.h"
#include "codol_qa_gamestate.h"
#include "codol_qa_loadout.h"
#include "server.h"
#include "codol_engine_state.h"
#include "codol_weapon_registry.h"
#include "codol_weapon_native.h"
#include "codol_qa_weapon_native.h"
#include "codol_weapon_bits.h"
#include "codol_weapon_state.h"
#include "codol_weapon_compose.h"
#include "codol_usercmd.h"
#include "codol_319_pmweapon.h"
#include "xassets/weapondef.h"
#include "q_shared.h"
#include "qcommon_io.h"
#include "cvar.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static codol_weapon_registry_t *registry;

/* codol_qaWeaponKeysPath: the client's own pool indices per weapon id (index, name, ammoIdx,
 * clipIdx, sharedIdx, ammoName, clipName), dumped from a running QA client
 * (tools\dump_client_weapon_keys.py). When present it replaces the replayed registry's keys. */
#define QA_KEY_TABLE 1024
static int16_t key_ammo[QA_KEY_TABLE], key_clip[QA_KEY_TABLE];
static int key_table_state;   /* 0 untried, 1 loaded, -1 absent */

static void load_key_table(void)
{
    const cvar_t *path = Cvar_FindVar("codol_qaWeaponKeysPath");
    FILE *f;
    char line[512];
    unsigned n = 0;
    key_table_state = -1;
    for (n = 0; n < QA_KEY_TABLE; ++n) { key_ammo[n] = -1; key_clip[n] = -1; }
    n = 0;
    if (!path || !path->string[0] || !(f = fopen(path->string, "rb"))) return;
    while (fgets(line, sizeof(line), f)) {
        char *p = line;
        long index = strtol(p, &p, 10), ammo, clip;
        if (*p != '	' || index < 0 || index >= QA_KEY_TABLE) continue;
        p = strchr(p + 1, '	');                 /* skip the name */
        if (!p) continue;
        ammo = strtol(p + 1, &p, 10);
        if (*p != '	') continue;
        clip = strtol(p + 1, &p, 10);
        key_ammo[index] = (int16_t)(ammo < -1 || ammo > 1023 ? -1 : ammo);
        key_clip[index] = (int16_t)(clip < -1 || clip > 1022 ? -1 : clip);
        ++n;
    }
    fclose(f);
    key_table_state = n ? 1 : -1;
    Com_Printf(CON_CHANNEL_SERVER, "QA inventory: %u weapon key rows from %s%c", n, path->string, 10);
}

static int qa_weapon_keys(unsigned qa, int *ammo_key, int *clip_key)
{
    if (!key_table_state) load_key_table();
    if (key_table_state == 1 && qa < QA_KEY_TABLE && (key_ammo[qa] >= 0 || key_clip[qa] >= 0)) {
        *ammo_key = key_ammo[qa];
        *clip_key = key_clip[qa];
        return 1;
    }
    return CODOL_GetWeaponKeys(registry, qa, ammo_key, clip_key);
}


static unsigned registered, mounted;
/* A failed build is not retried every snapshot: replaying 288 mounted assets per frame
 * stalled the server (500 ms frames) until the client timed out. */
static int build_failed;

/* The client registers the net-const weapons in slot order and hands out ammo/clip type
 * indices by first appearance, so the keys depend on every earlier weapon. A weapon this
 * server has no asset for still takes its place; its own name stands in for the ammo and
 * clip names (a new type each), which matches the client whenever that weapon's ammo is
 * not shared with an earlier one. */
static int build_registry(void)
{
    unsigned id;
    if (registry) return 1;
    if (build_failed) return 0;
    registry = CODOL_CreateWeaponRegistry();
    if (!registry) { build_failed = 1; return 0; }
    registered = mounted = 0;
    /* slot 0 is the implicit "none" weapon on both ends; the registry insists on it */
    if (!CODOL_RegisterMountedWeaponKeys(registry, 0, "none") &&
        !CODOL_RegisterWeaponKeys(registry, 0, "none", "", "", 0, 0, -1)) {
        Com_PrintWarning(CON_CHANNEL_SERVER, "QA inventory: cannot register weapon 0 none\n");
        CODOL_DestroyWeaponRegistry(registry);
        registry = NULL;
        build_failed = 1;
        return 0;
    }
    for (id = 1; ; ++id) {
        const char *name = CODOL_QAWeaponName(id);
        if (!name) break;
        if (CODOL_RegisterMountedWeaponKeys(registry, id, name)) ++mounted;
        else if (!CODOL_RegisterWeaponKeys(registry, id, name, name, name, 0, 0, -1)) {
            Com_PrintWarning(CON_CHANNEL_SERVER, "QA inventory: cannot register weapon %u %s\n", id, name);
            CODOL_DestroyWeaponRegistry(registry);
            registry = NULL;
            build_failed = 1;
            return 0;
        }
        ++registered;
    }
    Com_Printf(CON_CHANNEL_SERVER, "QA inventory: %u net-const weapons replayed, %u with mounted assets\n",
               registered, mounted);
    return registered > 0;
}

/* C1 builds an attachment-equipped weapon as a composed definition named
 * "*<tag> <baseWireIndex> <flag> [<item> <variant>]..." (BG_BuildCustomWeaponDef 0x421590).
 * QA names weapons by their base net-const and carries attachments elsewhere, so a composed
 * weapon is published as its base weapon's QA id. */
/* C1 guns the QA client has no definition of, published as the QA gun that stands in for them
 * (same model family; the client predicts with the stand-in's timings, which the server copies).
 * Without one the gun was skipped: its holder had empty hands and no inventory slot on QA.
 * Built-in pairs, overridden or extended by codol_qaWeaponAliasPath ("c1name<TAB>qaname"). */
#define QA_ALIAS_MAX 64
static struct { char c1[48], qa[48]; } qa_alias[QA_ALIAS_MAX];
static unsigned qa_alias_count;
static int qa_alias_state;

static void qa_alias_add(const char *c1, const char *qa)
{
    unsigned i;
    for (i = 0; i < qa_alias_count && Q_stricmp(qa_alias[i].c1, c1); ++i) {}
    if (i == qa_alias_count) { if (qa_alias_count >= QA_ALIAS_MAX) return; ++qa_alias_count; }
    Q_strncpyz(qa_alias[i].c1, c1, sizeof(qa_alias[i].c1));
    Q_strncpyz(qa_alias[i].qa, qa, sizeof(qa_alias[i].qa));
}

static void load_qa_alias(void)
{
    const cvar_t *path = Cvar_FindVar("codol_qaWeaponAliasPath");
    FILE *f;
    char line[256];
    qa_alias_state = 1;
    qa_alias_add("fal_mp", "ff58_mp");                 /* QA's FAL is the FA7.62-L (fal parts) */
    qa_alias_add("deserteaglegold_mp", "degold_mp");
    qa_alias_add("coltanaconda_mp", "magnumncm_mp");
    qa_alias_add("barrett_mp", "as50_mp");
    if (!path || !path->string[0] || !(f = fopen(path->string, "rb"))) return;
    while (fgets(line, sizeof(line), f)) {
        char *tab, *end;
        if (line[0] == '#') continue;
        tab = strchr(line, '\t');
        if (!tab) continue;
        *tab++ = 0;
        end = strpbrk(tab, "\t\r\n");
        if (end) *end = 0;
        if (line[0] && tab[0]) qa_alias_add(line, tab);
    }
    fclose(f);
}

static int qa_id_for_plain_name(const char *name)
{
    unsigned i;
    int id = CODOL_QAWeaponIdForName(name);
    if (id > 0) return id;
    if (!qa_alias_state) load_qa_alias();
    for (i = 0; i < qa_alias_count; ++i)
        if (!Q_stricmp(qa_alias[i].c1, name)) {
            int alias = CODOL_QAWeaponIdForName(qa_alias[i].qa);
            return alias > 0 ? alias : id;
        }
    return id;
}

static int qa_id_for_def_name(const char *name)
{
    codol_composed_weapon_t record;
    const char *base = NULL;
    if (!name || !name[0]) return -1;
    if (name[0] != '*') return qa_id_for_plain_name(name);
    if (CODOL_ParseComposedWeaponName(name, &record) != 1) return -1;
    if (CODOL_ComposedWeaponBaseName(record.base, &base) != 1 || !base) return -1;
    return qa_id_for_plain_name(base);
}

int CODOL_QAWeaponFromEngine(unsigned engine)
{
    const struct WeaponDef *def;
    if (!engine) return 0;
    if ((int)engine >= BG_GetNumWeapons()) return -1;
    def = BG_GetWeaponDef((int)engine);
    if (!def || !def->szInternalName) return -1;
    return qa_id_for_def_name(def->szInternalName);
}

static int CODOL_QAWeaponToEngine(unsigned qa_id)
{
    const char *name;
    int i, count;
    if (!qa_id) return 0;
    qa_id = CODOL_QAPlainWeapon(qa_id);    /* a composed id names its base weapon */
    name = CODOL_QAWeaponName(qa_id);
    if (!name) return -1;
    count = BG_GetNumWeapons();
    for (i = 1; i < count; ++i) {
        const struct WeaponDef *def = BG_GetWeaponDef(i);
        if (def && def->szInternalName && !Q_stricmp(def->szInternalName, name)) return i;
    }
    /* a stand-in QA gun maps back to the C1 gun it replaces */
    {
        unsigned a;
        if (!qa_alias_state) load_qa_alias();
        for (a = 0; a < qa_alias_count; ++a) {
            if (Q_stricmp(qa_alias[a].qa, name)) continue;
            for (i = 1; i < count; ++i) {
                const struct WeaponDef *def = BG_GetWeaponDef(i);
                if (def && def->szInternalName && !Q_stricmp(def->szInternalName, qa_alias[a].c1)) return i;
            }
        }
    }
    return -1;
}

/* A hand-held gun (rifle, MG, SMG, shotgun, pistol, launcher) in the primary inventory: the
 * weapons whose QA viewmodel comes from a composed assembly. Grenades, items, turrets and
 * killstreak tools keep their plain id. */
int CODOL_QAWeaponIsGun(unsigned qa_id)
{
    int engine = CODOL_QAWeaponToEngine(qa_id);
    const struct WeaponDef *def;
    if (engine <= 0 || engine >= BG_GetNumWeapons()) return 0;
    def = BG_GetWeaponDef(engine);
    if (!def || def->inventoryType != WEAPINVENTORY_PRIMARY) return 0;
    switch (def->weapClass) {
    case WEAPCLASS_RIFLE: case WEAPCLASS_MG: case WEAPCLASS_SMG: case WEAPCLASS_SPREAD:
    case WEAPCLASS_PISTOL: case WEAPCLASS_ROCKETLAUNCHER: return 1;
    default: return 0;
    }
}

/* A published variant is usable once every human client that already received an earlier
 * gamestate has acknowledged the reliable command that announced it and processed a
 * subsequent snapshot: a weapon id the client has not registered faults its weapon model
 * builder (0x44547E / 0x4287EB read a null weapon def). Clients that have not received a
 * gamestate yet will receive the composed configstring directly in SV_SendClientGameState
 * and need no delay. */
#define QA_PUBLISHED_MAX 256
static struct {
    int id;
    int ready;
    int acked_at;
    int seq[MAX_CLIENTS];
    int snap_after_ack[MAX_CLIENTS];
} published[QA_PUBLISHED_MAX];
static unsigned published_count;

static void CODOL_QAMarkAnnounced(int id)
{
    unsigned c, p, pending = 0;
    int seq[MAX_CLIENTS];
    for (c = 0; c < MAX_CLIENTS; ++c) {
        const client_t *cl = &svs.clients[c];
        if (c < (unsigned)sv_maxclients->integer &&
            cl->state >= CS_PRIMED && cl->gamestateSent &&
            cl->netchan.remoteAddress.type != NA_BOT) {
            seq[c] = cl->reliableSequence;
            ++pending;
        } else {
            seq[c] = -1;
        }
    }
    /* No human client has an earlier gamestate: every future gamestate carries this slot,
     * so it is usable immediately with no mid-match race. */
    if (!pending) return;
    for (p = 0; p < published_count && published[p].id != id; ++p) {}
    if (p == published_count) {
        if (published_count >= QA_PUBLISHED_MAX) return;
        ++published_count;
    }
    published[p].id = id;
    published[p].ready = 0;
    published[p].acked_at = 0;
    for (c = 0; c < MAX_CLIENTS; ++c) {
        published[p].seq[c] = seq[c];
        published[p].snap_after_ack[c] = -1;
    }
}

void CODOL_QAClientSentGamestate(int client)
{
    unsigned p;
    if (client < 0 || client >= MAX_CLIENTS) return;
    /* A freshly sent gamestate carries every currently registered composed configstring,
     * so this client no longer waits on an earlier reliable 'd' command. */
    for (p = 0; p < published_count; ++p) {
        published[p].seq[client] = -1;
        published[p].snap_after_ack[client] = -1;
    }
}

/* Drop the announcement marks of composed 3.19 weapons (keys 300000 + slot): the numbering they were made under is gone. */
static void forget_composed_announcements(void)
{
    unsigned p, keep = 0;
    for (p = 0; p < published_count; ++p) {
        if (published[p].id >= 300000 && published[p].id < 400000) continue;
        if (keep != p) published[keep] = published[p];
        ++keep;
    }
    published_count = keep;
}

static void drop_announcement(unsigned p)
{
    published[p] = published[published_count - 1];
    --published_count;
}

static int advance_announcement(unsigned p)
{
    unsigned c, active_waiters = 0;
    if (published[p].ready == 1) {
        drop_announcement(p);
        return 1;
    }
    if (published[p].ready == 2) {
        int elapsed = svs.time - published[p].acked_at;
        int all_snapped = 1;
        if (elapsed >= 1000 || svs.time < published[p].acked_at) {
            drop_announcement(p);
            return 1;
        }
        for (c = 0; c < MAX_CLIENTS && c < (unsigned)sv_maxclients->integer; ++c) {
            const client_t *cl = &svs.clients[c];
            if (published[p].seq[c] < 0 || published[p].snap_after_ack[c] < 0) continue;
            if (cl->state < CS_ACTIVE || cl->netchan.remoteAddress.type == NA_BOT) continue;
            if (cl->reliableSequence < published[p].seq[c]) continue;
            /* Client has acknowledged a snapshot sent after it acked the reliable 'd',
             * proving its cgame executed the configstring command. */
            if (cl->deltaMessage < published[p].snap_after_ack[c]) {
                all_snapped = 0;
                break;
            }
        }
        if (all_snapped && elapsed >= 100) {
            drop_announcement(p);
            return 1;
        }
        return 0;
    }
    for (c = 0; c < MAX_CLIENTS && c < (unsigned)sv_maxclients->integer; ++c) {
        const client_t *cl = &svs.clients[c];
        if (published[p].seq[c] < 0) continue;
        if (cl->state < CS_CONNECTED || cl->netchan.remoteAddress.type == NA_BOT) continue;
        /* a sequence below the announcement's is a reconnected slot: its gamestate has it */
        if (cl->reliableSequence < published[p].seq[c]) continue;
        if (cl->reliableAcknowledge < published[p].seq[c]) return 0;
        if (cl->state >= CS_ACTIVE) ++active_waiters;
    }
    /* Every client that needed the reliable command either disconnected or received a fresh
     * gamestate since: usable immediately without waiting on a post-ack snapshot. */
    if (!active_waiters) {
        drop_announcement(p);
        return 1;
    }
    published[p].ready = 2;
    published[p].acked_at = svs.time;
    for (c = 0; c < MAX_CLIENTS && c < (unsigned)sv_maxclients->integer; ++c) {
        const client_t *cl = &svs.clients[c];
        if (published[p].seq[c] >= 0 && cl->state >= CS_ACTIVE &&
            cl->netchan.remoteAddress.type != NA_BOT &&
            cl->reliableSequence >= published[p].seq[c]) {
            published[p].snap_after_ack[c] = cl->netchan.outgoingSequence;
        } else {
            published[p].snap_after_ack[c] = -1;
        }
    }
    return 0;
}

void CODOL_QATickAnnouncements(void)
{
    unsigned p = published_count;
    while (p > 0) {
        --p;
        (void)advance_announcement(p);
    }
}

static int CODOL_QAAnnouncedUsable(int id)
{
    unsigned p;
    for (p = 0; p < published_count && published[p].id != id; ++p) {}
    if (p >= published_count) return 1;     /* in every gamestate since: not announced mid-match */
    return advance_announcement(p);
}

/* The client's weapon part tables (codol_qaWeaponPartsPath, see CODOL_QAWeaponHeldId): one row
 * per item and weapon, with the tag the piece attaches to. */
/* 16384: a file with every 3.19 gun's rows has 7,403; at 4096 the rows past it were dropped without a word and
 * those weapons (mp5k_mp and its skins among them) were composed with no default pieces, a bare body (2026-11-15) */
#define QA_PART_ROWS 16384
static struct { char weapon[32], item[40], tag[24]; } qa_part_rows[QA_PART_ROWS];
static unsigned qa_part_count;
static int qa_parts_state;          /* 0 untried, 1 loaded, -1 absent */

static void load_qa_parts(void)
{
    const cvar_t *path = Cvar_FindVar("codol_qaWeaponPartsPath");
    FILE *f;
    char line[512];
    qa_parts_state = -1;
    if (!path || !path->string[0] || !(f = fopen(path->string, "rb"))) {
        Com_PrintWarning(CON_CHANNEL_SERVER, "QA weapon parts: no codol_qaWeaponPartsPath; composed guns "
                         "get no default pieces\n");
        return;
    }
    while (fgets(line, sizeof(line), f) && qa_part_count < QA_PART_ROWS) {
        char *w = line, *it, *tg, *end;
        if (line[0] == '#' || line[0] == '\n' || line[0] == '\r') continue;
        it = strchr(w, '\t');
        if (!it) continue;
        *it++ = 0;
        tg = strchr(it, '\t');
        if (!tg) continue;
        *tg++ = 0;
        end = strpbrk(tg, "\t\r\n");
        if (end) *end = 0;
        if (!w[0] || !it[0] || !tg[0]) continue;
        Q_strncpyz(qa_part_rows[qa_part_count].weapon, w, sizeof(qa_part_rows[0].weapon));
        Q_strncpyz(qa_part_rows[qa_part_count].item, it, sizeof(qa_part_rows[0].item));
        Q_strncpyz(qa_part_rows[qa_part_count].tag, tg, sizeof(qa_part_rows[0].tag));
        ++qa_part_count;
    }
    if (qa_part_count >= QA_PART_ROWS && fgets(line, sizeof(line), f))
        Com_PrintWarning(CON_CHANNEL_SERVER, "QA weapon parts: %s has more than %u rows; the rest are not read and "
                         "their weapons get no default pieces\n", path->string, (unsigned)QA_PART_ROWS);
    fclose(f);
    qa_parts_state = 1;
    Com_Printf(CON_CHANNEL_SERVER, "QA weapon parts: %u row(s) loaded\n", qa_part_count);
}

/* the tag item `item` attaches to on weapon `weapon`; NULL when the client has no such row */
static const char *qa_part_tag(const char *weapon, const char *item)
{
    unsigned r;
    if (!qa_parts_state) load_qa_parts();
    for (r = 0; r < qa_part_count; ++r)
        if (!Q_stricmp(qa_part_rows[r].weapon, weapon) && !Q_stricmp(qa_part_rows[r].item, item))
            return qa_part_rows[r].tag;
    return NULL;
}

/* The client's camo table (codol_qaWeaponCamosPath, mp/coweapitems/cam.csv): camo item -> camo index, the
 * composed name's third field. A camo is not a part: sent as one ("cam_operam1014") the client had no row
 * for it, and a skin weapon's look (tommygunevent_mp: cam_valentinetommygunevent = 72) never showed. */
#define QA_CAMO_ROWS 2048
static struct { char item[48]; unsigned char index; } qa_camo_rows[QA_CAMO_ROWS];
static unsigned qa_camo_count;
static int qa_camos_state;          /* 0 untried, 1 loaded, -1 absent */

static void load_qa_camos(void)
{
    const cvar_t *path = Cvar_FindVar("codol_qaWeaponCamosPath");
    FILE *f;
    char line[256];
    qa_camos_state = -1;
    if (!path || !path->string[0] || !(f = fopen(path->string, "rb"))) {
        Com_PrintWarning(CON_CHANNEL_SERVER, "QA weapon camos: no codol_qaWeaponCamosPath; camos are not applied\n");
        return;
    }
    while (fgets(line, sizeof(line), f) && qa_camo_count < QA_CAMO_ROWS) {
        char item[64], weapon[64];
        int index;
        if (line[0] == '#' || sscanf(line, "%63s %63s %d", item, weapon, &index) != 3 || index <= 0 || index > 255)
            continue;
        Q_strncpyz(qa_camo_rows[qa_camo_count].item, item, sizeof(qa_camo_rows[0].item));
        qa_camo_rows[qa_camo_count].index = (unsigned char)index;
        ++qa_camo_count;
    }
    fclose(f);
    qa_camos_state = 1;
    Com_Printf(CON_CHANNEL_SERVER, "QA weapon camos: %u row(s) loaded\n", qa_camo_count);
}

unsigned CODOL_QACamoIndex(const char *item)
{
    unsigned r;
    if (!item || Q_strncmp(item, "cam_", 4)) return 0;
#ifdef CODOL_SERVER
    if (V461_AttachIsLoaded() || V461_AttachBuild()) {
        unsigned c = V461_AttachCamoIndex(item);
        if (c) return c;
    }
#endif
    if (!qa_camos_state) load_qa_camos();
    for (r = 0; r < qa_camo_count; ++r)
        if (!Q_stricmp(qa_camo_rows[r].item, item)) return qa_camo_rows[r].index;
    return 0;
}

/* Each weapon's default items (codol_qaWeaponDefaultsPath, mp/coweapitemswea.csv): only the camo is read. QA
 * classes store no camo; a skin weapon carries its own (tommygunevent_mp: cam_valentinetommygunevent), which the
 * client's loadout preview applies and the composed name must name too. */
#define QA_DEFAULT_CAMOS 256
static struct { char weapon[48]; unsigned char camo; } qa_default_camo[QA_DEFAULT_CAMOS];
static unsigned qa_default_camo_count;
static int qa_defaults_state;       /* 0 untried, 1 loaded, -1 absent */

static unsigned qa_weapon_default_camo(const char *weapon)
{
    unsigned k;
    if (!qa_defaults_state) {
        const cvar_t *path = Cvar_FindVar("codol_qaWeaponDefaultsPath");
        FILE *f;
        char line[256];
        qa_defaults_state = -1;
        if (path && path->string[0] && (f = fopen(path->string, "rb"))) {
            while (fgets(line, sizeof(line), f) && qa_default_camo_count < QA_DEFAULT_CAMOS) {
                char w[64], cat[16], item[64];
                unsigned c;
                if (line[0] == '#' || sscanf(line, "%63s %15s %63s", w, cat, item) != 3 || strcmp(cat, "cam")) continue;
                if (!(c = CODOL_QACamoIndex(item))) continue;
                Q_strncpyz(qa_default_camo[qa_default_camo_count].weapon, w, sizeof(qa_default_camo[0].weapon));
                qa_default_camo[qa_default_camo_count++].camo = (unsigned char)c;
            }
            fclose(f);
            qa_defaults_state = 1;
            Com_Printf(CON_CHANNEL_SERVER, "QA weapon defaults: %u default camo(s)\n", qa_default_camo_count);
        } else {
            Com_PrintWarning(CON_CHANNEL_SERVER, "QA weapon defaults: no codol_qaWeaponDefaultsPath; skin weapons "
                             "show without their camo\n");
        }
    }
    for (k = 0; weapon && k < qa_default_camo_count; ++k)
        if (!Q_stricmp(qa_default_camo[k].weapon, weapon)) return qa_default_camo[k].camo;
    return 0;
}

/* The camo a QA class put on a plain QA weapon it gives (CODOL_Scr_GetLoadoutWeapon), by weapon name. One per
 * weapon: two players giving the same QA weapon with different camos share the last one set. */
#define QA_WEAPON_CAMOS 64
static struct { char weapon[48]; unsigned char camo; } qa_weapon_camo[QA_WEAPON_CAMOS];
static unsigned qa_weapon_camo_count;

void CODOL_QASetWeaponCamo(const char *weapon, unsigned camo)
{
    unsigned k;
    if (!weapon || !*weapon || camo > 255) return;
    for (k = 0; k < qa_weapon_camo_count && Q_stricmp(qa_weapon_camo[k].weapon, weapon); ++k) {}
    if (k == qa_weapon_camo_count) {
        if (!camo || qa_weapon_camo_count >= QA_WEAPON_CAMOS) return;
        Q_strncpyz(qa_weapon_camo[k].weapon, weapon, sizeof(qa_weapon_camo[0].weapon));
        ++qa_weapon_camo_count;
    }
    qa_weapon_camo[k].camo = (unsigned char)camo;
}

static unsigned qa_weapon_camo_for(const char *weapon)
{
    unsigned k;
    for (k = 0; weapon && k < qa_weapon_camo_count; ++k)
        if (!Q_stricmp(qa_weapon_camo[k].weapon, weapon)) return qa_weapon_camo[k].camo;
    return 0;
}

/* whether the client's part table has rows for this QA gun (it assembles it from parts) */
static int qa_has_part_rows(const char *weapon)
{
    unsigned r;
    if (!qa_parts_state) load_qa_parts();
    for (r = 0; r < qa_part_count; ++r)
        if (!Q_stricmp(qa_part_rows[r].weapon, weapon)) return 1;
    return 0;
}

/* Alternate weapons of composed guns: the client registers a composed alt of its own in the slot after the
 * gun's variant (CODOL_QAComposedVariant), and that is what it holds after the alt switch. */
#define QA_ALT_MAX 64
static struct { const void *alt_def; int alt_id, gun_id; } qa_alt[QA_ALT_MAX];
static unsigned qa_alt_count;

static void qa_alt_record(const char *alt_name, int alt_id, int gun_id)
{
    int i, count = BG_GetNumWeapons();
    unsigned k;
    for (i = 1; i < count; ++i) {
        const struct WeaponDef *d = BG_GetWeaponDef(i);
        if (!d || !d->szInternalName || Q_stricmp(d->szInternalName, alt_name)) continue;
        for (k = 0; k < qa_alt_count && qa_alt[k].alt_def != d; ++k) {}
        if (k == qa_alt_count) { if (qa_alt_count >= QA_ALT_MAX) return; ++qa_alt_count; }
        qa_alt[k].alt_def = d; qa_alt[k].alt_id = alt_id; qa_alt[k].gun_id = gun_id;
        return;
    }
}

/* The QA id the client should hold for engine weapon `engine`: the composed gun with the
 * attachment parts of the server's own composed definition ("*<tag> <base> <flag> <item>
 * <variant>..."), as a composed variant. A gun sent without them is only its body model
 * (killcam and third person showed a bare receiver). Part = item name + QA base name without
 * "_mp" ("red_rmr" + "acr" = red_rmracr, 3048). A new variant is published to every client
 * with its configstring and the weapon count, and used once they all have it; until then, and
 * as the fallback, the per-base composed id. */
/* Per player: the held id of a gun this client dual-wields through a QA akimbo part carries that part
 * (codol_qa_loadout.h); every other gun is the shared id below. */
static int qa_held_id(unsigned engine, const char *extra_part, const char *skin);
int CODOL_QAWeaponHeldIdFor(int client, unsigned engine)
{
    const char *part = engine ? CODOL_QAPlayerAkimboPart(client, engine) : NULL;
    /* a QA skin the server has no definition of: this player's gun is composed on the skin (codol_qa_loadout.h) */
    const char *skin = engine ? CODOL_QAPlayerSkin(client, engine) : NULL;
    return qa_held_id(engine, part, skin);
}

int CODOL_QAWeaponHeldId(unsigned engine)
{
    return qa_held_id(engine, NULL, NULL);
}

static int qa_held_id(unsigned engine, const char *extra_part, const char *skin)
{
    static char alt_pending[256];
    static int alt_pending_id;
    /* keyed by the definition too: engine indices are reassigned by a map change */
    static int cache[4096], cache_composed[4096];
    static const void *cached[4096];
    static unsigned char cache_camo[4096];
    /* the few per-player variants (an extra part) */
#define QA_EXTRA_CACHE 64
    static struct { const void *def; unsigned engine; char part[48], skin[48]; unsigned char camo; int id, composed; }
        extra_cache[QA_EXTRA_CACHE];
    static unsigned extra_cache_next;
    const struct WeaponDef *def;
    codol_composed_weapon_t parsed;
    unsigned short parts[CODOL_COMPOSED_ATTACHMENTS];
    unsigned nparts = 0, k, camo;
    int qa, composed, id, created = 0, extra_index = 0, skin_index = 0;
    char base[64], *mp;
    const char *qa_name;
    if (!engine) return 0;
    def = (int)engine < BG_GetNumWeapons() ? BG_GetWeaponDef((int)engine) : NULL;
    if (extra_part && (!*extra_part || (extra_index = CODOL_QAPartIndex(extra_part)) <= 0)) extra_part = NULL;
    if (skin && !*skin) skin = NULL;
    (void)skin_index;
    /* an alt whose gun variant is not usable yet stays plain: composing it here published a variant of its own */
    for (k = 0; def && k < qa_alt_count; ++k)
        if (qa_alt[k].alt_def == def)
            return CODOL_QAAnnouncedUsable(qa_alt[k].gun_id) ? qa_alt[k].alt_id : CODOL_QAWeaponFromEngine(engine);
    /* a plain QA weapon's camo comes from the class that gave it (CODOL_QASetWeaponCamo); a C1 composed one's
     * from its cam_ attachment, below */
    camo = def && def->szInternalName ? qa_weapon_camo_for(def->szInternalName) : 0;
    if (!extra_part && !skin && engine < 4096 && def && cached[engine] == def && cache_camo[engine] == camo)
        return CODOL_QAAnnouncedUsable(cache[engine]) ? cache[engine] : cache_composed[engine];
    if (extra_part || skin)
        for (k = 0; k < QA_EXTRA_CACHE; ++k)
            if (extra_cache[k].def == def && def && extra_cache[k].engine == engine && extra_cache[k].camo == camo &&
                !Q_stricmp(extra_cache[k].part, extra_part ? extra_part : "") &&
                !Q_stricmp(extra_cache[k].skin, skin ? skin : ""))
                return CODOL_QAAnnouncedUsable(extra_cache[k].id) ? extra_cache[k].id : extra_cache[k].composed;
    qa = CODOL_QAWeaponFromEngine(engine);
    if (qa <= 0) return qa;
    composed = CODOL_QAComposedWeapon((unsigned)qa);
    id = composed;
    qa_name = CODOL_QAWeaponName((unsigned)qa);
    /* A skin only some clients define (r1-mod's private 3.19 module) travels as one more part of the BASE gun:
     * a part id whose name is the skin's, which that client puts in its part table and builds the gun on the
     * skin from; every other client skips a part id it does not have and sees the base gun. A weapon slot of the
     * skin's own (its plain name) was a name only that client could register: the next gamestate dropped every
     * other client with "181 <skin> <index> <slot>" (2026-11-12). The akimbo part then is the base gun's own
     * (cqc_akimbo<base>), which every client has, when the skin's is one only that client knows. */
    if (skin) {
        skin_index = CODOL_QAPartIndex(skin);
        if (skin_index <= 0) skin = NULL;
    }
    if (skin && extra_part && qa_name) {
        char base_part[64], *mp_end;
        int base_index;
        Com_sprintf(base_part, sizeof(base_part), "cqc_akimbo%s", qa_name);
        mp_end = strstr(base_part, "_mp");
        if (mp_end && !mp_end[3]) *mp_end = 0;
        if ((base_index = CODOL_QAPartIndex(base_part)) > 0) extra_index = base_index;
    }
    /* a skin weapon's own camo when nothing else names one (a C1 cam_ attachment below still replaces it) */
    if (!camo && qa_name) camo = qa_weapon_default_camo(qa_name);
    /* the player's akimbo part: no model and no tag, it sets the composed definition's akimbo byte */
    if (extra_part) parts[nparts++] = (unsigned short)extra_index;
    if (skin) parts[nparts++] = (unsigned short)skin_index;
    /* Guns outside the per-base composed set (those with an alternate weapon, csg12ss_mp ...) are composed
     * too when the client has parts for them: their plain definition is only tag_origin (bare hands). */
    if ((composed != qa || (qa_name && qa_has_part_rows(qa_name)) || camo || extra_part || skin) && def &&
        def->szInternalName && qa_name) {
        /* The client assembles a composed gun from the parts named in "** base 0 0 <parts>" and
         * nothing else, and each gun has its own default pieces (mp/coweapitems/<cat>.csv, one row
         * per item and weapon with its model and tag; r1-mod data\qa_weapon_parts.tsv): the
         * FAL's handguard and barrel are rai_default, which the ACR does not have; the SPAS-12 has
         * no muzzle piece. A part the server names takes its tag when the client has a row for it
         * on this gun; then every default piece whose tag is still free is added. */
        const char *tags_used[CODOL_COMPOSED_ATTACHMENTS + 8];
        unsigned ntags = 0, r;
        if (CODOL_ParseComposedWeaponName(def->szInternalName, &parsed) != 1) parsed.count = 0;
        Q_strncpyz(base, qa_name, sizeof(base));
        mp = strstr(base, "_mp");
        if (mp && !mp[3]) *mp = 0;
        if (!qa_parts_state) load_qa_parts();
        for (k = 0; k < parsed.count && k < CODOL_COMPOSED_ATTACHMENTS; ++k) {
            const char *item = NULL, *tag = NULL;
            char part[128];
            int index;
            if (CODOL_ComposedAttachmentItemName(parsed.items[k], &item) != 1 || !item || !item[0]) continue;
            /* underbarrel shotgun / grenade launcher parts give the gun an alternate weapon,
             * which the client registers in an extra weapon slot (sub_42C270 -> sub_42DFF0):
             * every later id would then be off by one ("181 %s %d %d" drop). */
            if (!Q_strncmp(item, "sho_", 4) || !Q_strncmp(item, "gre_", 4)) continue;
            Com_sprintf(part, sizeof(part), "%s%s", item, base);
            /* a camo is the composed name's camo index, not a part */
            if (!Q_strncmp(item, "cam_", 4)) {
                unsigned c = CODOL_QACamoIndex(part);
                if (c) camo = c;
                else Com_DPrintf(CON_CHANNEL_SERVER, "QA weapon %s: the client has no camo %s\n", def->szInternalName, part);
                continue;
            }
            index = CODOL_QAPartIndex(part);
            if (index > 0) tag = qa_part_tag(qa_name, part);
            if (!tag) {
                /* a default piece the server names itself (iro_default, bip_default, ...) */
                int bare = CODOL_QAPartIndex(item);
                const char *bare_tag = bare > 0 ? qa_part_tag(qa_name, item) : NULL;
                if (bare_tag) { index = bare; tag = bare_tag; }
            }
            if (index > 0 && (tag || qa_parts_state != 1) && nparts < CODOL_COMPOSED_ATTACHMENTS) {
                parts[nparts++] = (unsigned short)index;
                if (tag && ntags < sizeof(tags_used) / sizeof(tags_used[0])) tags_used[ntags++] = tag;
            } else {
                Com_DPrintf(CON_CHANNEL_SERVER, "QA weapon %s: the client has no part %s for %s\n",
                            def->szInternalName, part, qa_name);
            }
        }
        /* this gun's default pieces on tags no named part took */
        for (r = 0; r < qa_part_count && nparts < CODOL_COMPOSED_ATTACHMENTS; ++r) {
            const char *item = qa_part_rows[r].item;
            size_t n = strlen(item);
            unsigned t;
            int index;
            if (Q_stricmp(qa_part_rows[r].weapon, qa_name)) continue;
            if (!((n > 8 && !strcmp(item + n - 8, "_default")) || !strcmp(item, "sco_none"))) continue;
            for (t = 0; t < ntags && Q_stricmp(tags_used[t], qa_part_rows[r].tag); ++t) {}
            if (t < ntags) continue;
            index = CODOL_QAPartIndex(item);
            if (index <= 0) continue;
            parts[nparts++] = (unsigned short)index;
            if (ntags < sizeof(tags_used) / sizeof(tags_used[0])) tags_used[ntags++] = qa_part_rows[r].tag;
        }
        {
            int alt_plain = def->szAltWeaponName && def->szAltWeaponName[0] ?
                qa_id_for_plain_name(def->szAltWeaponName) : 0, alt_id = 0;
            if (nparts || camo) id = CODOL_QAComposedVariant((unsigned)qa, parts, nparts,
                                                     alt_plain > 0 ? (unsigned)alt_plain : 0u, camo, &created, &alt_id);
            if (alt_id > 0) {
                qa_alt_record(def->szAltWeaponName, alt_id, id);
                /* the alt's slot right after the gun's, under the client's own name for it */
                if (created) {
                    char alt_cmd[256], alt_count[64];
                    if (CODOL_QAComposedVariantCommands((unsigned)alt_id, alt_cmd + 1, sizeof(alt_cmd) - 1,
                                                        alt_count + 1, sizeof(alt_count) - 1)) {
                        alt_pending[0] = 2;
                        Q_strncpyz(alt_pending + 1, alt_cmd + 1, sizeof(alt_pending) - 1);
                        alt_pending_id = alt_id;
                    }
                }
            }
        }
        if (created) {
            char slot_cmd[256], count_cmd[64];
            if (CODOL_QAComposedVariantCommands((unsigned)id, slot_cmd + 1, sizeof(slot_cmd) - 1,
                                                count_cmd + 1, sizeof(count_cmd) - 1)) {
                slot_cmd[0] = count_cmd[0] = 2;     /* QA numbering already: see SV_AddServerCommand */
                SV_GameSendServerCommand(-1, 1, slot_cmd);
                if (alt_pending_id) {
                    /* no name is sent for the alt's slot: the client fills it itself (variant_name) */
                    CODOL_QAMarkAnnounced(alt_pending_id);
                    Com_Printf(CON_CHANNEL_SERVER, "QA weapon variant %d (alt of %d): left to the client's own name\n",
                               alt_pending_id, id);
                    alt_pending_id = 0;
                }
                SV_GameSendServerCommand(-1, 1, count_cmd);
                CODOL_QAMarkAnnounced(id);
                Com_Printf(CON_CHANNEL_SERVER, "QA weapon variant %d for %s: %s (%u of %u parts)\n",
                           id, def->szInternalName, slot_cmd + 1, nparts, parsed.count);
            } else {
                id = composed;
            }
        }
    }
    if ((extra_part || skin) && def) {
        k = extra_cache_next++ % QA_EXTRA_CACHE;
        Q_strncpyz(extra_cache[k].skin, skin ? skin : "", sizeof(extra_cache[0].skin));
        extra_cache[k].def = def; extra_cache[k].engine = engine; extra_cache[k].id = id;
        extra_cache[k].composed = composed;
        extra_cache[k].camo = (unsigned char)(def->szInternalName ? qa_weapon_camo_for(def->szInternalName) : 0);
        Q_strncpyz(extra_cache[k].part, extra_part ? extra_part : "", sizeof(extra_cache[0].part));
    } else if (engine < 4096 && def) {
        cache[engine] = id; cache_composed[engine] = composed; cached[engine] = def;
        cache_camo[engine] = (unsigned char)(def->szInternalName ? qa_weapon_camo_for(def->szInternalName) : 0);
    }
    return CODOL_QAAnnouncedUsable(id) ? id : composed;
}

/* Per-client alias table mapping the server's reserved composed alt-fire slot (parent + 1)
 * to the weapon index the 3.19 client actually allocated for that alt-fire. */
#define ALT_WIRE_MAX 32
static struct { unsigned server_alt, client_alt; } alt_wire319[MAX_CLIENTS][ALT_WIRE_MAX];
static unsigned alt_wire319_gen;
static void alt_wire319_sync_gen(void)
{
    unsigned gen = CODOL_319ComposedGeneration();
    if (alt_wire319_gen != gen) {
        alt_wire319_gen = gen;
        memset(alt_wire319, 0, sizeof(alt_wire319));
    }
}
void CODOL_319RecordClientAltWire(int client, unsigned server_alt, unsigned client_alt)
{
    unsigned i, free_i = ALT_WIRE_MAX;
    if (client < 0 || client >= MAX_CLIENTS || !server_alt || !client_alt) return;
    alt_wire319_sync_gen();
    for (i = 0; i < ALT_WIRE_MAX; ++i) {
        if (alt_wire319[client][i].server_alt == server_alt) {
            alt_wire319[client][i].client_alt = client_alt;
            return;
        }
        if (!alt_wire319[client][i].server_alt && free_i == ALT_WIRE_MAX) free_i = i;
    }
    if (free_i < ALT_WIRE_MAX) {
        alt_wire319[client][free_i].server_alt = server_alt;
        alt_wire319[client][free_i].client_alt = client_alt;
    }
}
unsigned CODOL_319ClientAltToServer(int client, unsigned client_alt)
{
    unsigned i;
    if (client < 0 || client >= MAX_CLIENTS || !client_alt) return 0;
    alt_wire319_sync_gen();
    for (i = 0; i < ALT_WIRE_MAX; ++i)
        if (alt_wire319[client][i].client_alt == client_alt)
            return alt_wire319[client][i].server_alt;
    return 0;
}
unsigned CODOL_319ServerAltToClient(int client, unsigned server_alt)
{
    unsigned i;
    if (client < 0 || client >= MAX_CLIENTS || !server_alt) return 0;
    alt_wire319_sync_gen();
    for (i = 0; i < ALT_WIRE_MAX; ++i)
        if (alt_wire319[client][i].server_alt == server_alt)
            return alt_wire319[client][i].client_alt;
    return 0;
}
int CODOL_319IsClientAltWireReserved(unsigned slot)
{
    int c;
    unsigned i;
    if (!slot) return 0;
    alt_wire319_sync_gen();
    for (c = 0; c < MAX_CLIENTS; ++c)
        for (i = 0; i < ALT_WIRE_MAX; ++i)
            if (alt_wire319[c][i].client_alt == slot)
                return 1;
    return 0;
}

/* CoD Online 3.19.26.22 clients name weapons by 3.19's own numbers (configstring 5960 + n, codol_319_csmap.h):
 * resolve directly to the engine weapon index (owned first, else any mounted definition); 0 when none. */
int CODOL_319WeaponToEngineOwned(const playerState_t *ps, unsigned id319)
{
    const char *name;
    unsigned weapon;
    if (!id319) return 0;
    if (ps) {
        unsigned srv_alt = CODOL_319ClientAltToServer(ps->clientNum, id319);
        if (srv_alt) id319 = srv_alt;
    }
    name = CODOL_319WeaponName(id319);
    if (ps && id319 >= CODOL_319_COMPOSED_FIRST)
        for (weapon = 1; weapon < CODOL_WEAPON_SLOTS && (int)weapon < BG_GetNumWeapons(); ++weapon) {
            int slot;
            if (!CODOL_WeaponBitsOwned(ps, weapon)) continue;
            slot = CODOL_319WeaponForClient(ps->clientNum, weapon);
            if (slot == (int)id319) return (int)weapon;
            if (slot >= (int)CODOL_319_COMPOSED_FIRST && slot + 1 == (int)id319) {
                const char *next = CODOL_319ComposedText((unsigned)(slot + 1 - (int)CODOL_319_COMPOSED_FIRST));
                if (next && !next[0]) {
                    const struct WeaponDef *def = BG_GetWeaponDef((int)weapon);
                    return (def && def->altWeaponIndex) ? (int)def->altWeaponIndex : (int)weapon;
                }
            }
        }
    if (!name) return 0;
    if (ps)
        for (weapon = 1; weapon < CODOL_WEAPON_SLOTS && (int)weapon < BG_GetNumWeapons(); ++weapon) {
            const struct WeaponDef *def;
            if (!CODOL_WeaponBitsOwned(ps, weapon) || !(def = BG_GetWeaponDef((int)weapon))) continue;
            if (def->szInternalName && !Q_stricmp(def->szInternalName, name)) return (int)weapon;
        }
    for (weapon = 1; (int)weapon < BG_GetNumWeapons(); ++weapon) {
        const struct WeaponDef *def = BG_GetWeaponDef((int)weapon);
        if (def && def->szInternalName && !Q_stricmp(def->szInternalName, name)) return (int)weapon;
    }
    return 0;
}

/* The 3.19 weapon number a player's held engine weapon goes out as. A gun the server composes from parts (its held
 * QA id names a "*<tag> <base> <b> <c> <part> ..." string) is published to 3.19 clients as the same composition
 * with 3.19's numbers: the base is the 3.19 gun of the engine weapon's name, parts are matched by name
 * (CODOL_QAPartNameOf -> CODOL_319PartIndex), in a free 3.19 weapon slot (CODOL_319ComposedSlot). 3.19's plain
 * definitions of such guns carry only a placeholder model (cheytac_mp, cheytachw_mp, csg12_mp share one): sent
 * plain, the hands held nothing. */
/* A 3.19 gun's declared default parts from 3.19's own mp/coWeapItemsWEA.csv (r1-mod cx_tables319 dump,
 * <dir of codol_319TypesPath>r1-mod_tables319\mp_coWeapItemsWEA.csv): from column 10, (group, item, flag) triples,
 * an item counts when its flag is "y". Returns how many were written, -1 when the table or the gun's row is missing
 * (not a composable gun). */
static int defaults319(const char *gun, char items[][48], int max)
{
    static char *text;
    static int tried;
    const char *row, *end;
    size_t glen;
    int n = 0, col = 0;
    if (!gun || !*gun) return -1;
#ifdef CODOL_SERVER
    if (V461_AttachIsLoaded() || V461_AttachBuild())
        return V461_AttachWeaponDefaults(gun, items, max);
#endif
    if (!tried) {
        const cvar_t *types = Cvar_FindVar("codol_319TypesPath");
        char path[300];
        const char *slash;
        FILE *f;
        long size;
        tried = 1;
        if (!types || !types->string[0]) return -1;
        slash = strrchr(types->string, 0x5C);   /* backslash */
        if (!slash) slash = strrchr(types->string, '/');
        if (!slash) return -1;
        Com_sprintf(path, sizeof(path), "%.*sr1-mod_tables319/mp_coWeapItemsWEA.csv", (int)(slash - types->string + 1), types->string);
        if (!(f = fopen(path, "rb"))) return -1;
        fseek(f, 0, SEEK_END); size = ftell(f); fseek(f, 0, SEEK_SET);
        if (size > 0 && (text = malloc((size_t)size + 2)) != NULL) {
            text[0] = '\n';
            text[fread(text + 1, 1, (size_t)size, f) + 1] = 0;
        }
        fclose(f);
    }
    if (!text) return -1;
    glen = strlen(gun);
    for (row = text; (row = strstr(row, gun)) != NULL; row += glen)
        if (row[-1] == '\n' && row[glen] == ',') break;
    if (!row) return -1;
    end = strpbrk(row, "\r\n");
    if (!end) end = row + strlen(row);
    {
        const char *cell[64];
        size_t cl[64];
        const char *c = row;
        while (c < end && col < 64) {
            const char *comma = memchr(c, ',', (size_t)(end - c));
            if (!comma) comma = end;
            cell[col] = c; cl[col] = (size_t)(comma - c); ++col;
            c = comma + 1;
        }
        {
            int k, limit = col < 55 ? col : 55;
            for (k = 10; k + 2 < limit && n < max; k += 3) {
                int is_cam = (cl[k] == 3 && !Q_stricmpn(cell[k], "cam", 3));
                if (cl[k + 1] && cl[k + 1] < 48 && !is_cam) {
                    memcpy(items[n], cell[k + 1], cl[k + 1]);
                    items[n][cl[k + 1]] = 0;
                    ++n;
                }
            }
        }
    }
    return n;
}

/* A 3.19 gun's default composition, "*a <id> 0 0 <default part>...", named to the clients on first use; with
 * akimbo319 the akimbo part's number is added (plain gun + akimbo: one composition per text). Returns the composed
 * slot, 0 when the gun has none (no row in coWeapItemsWEA, or the table is full).
 *
 * The 3.19 client numbers composed weapons itself (from 1224, in registration order, a composed gun's alternate
 * fire taking the index after it) and checks every weapon configstring against its own index: "*a 270 0 0
 * <defaults>" announced in 1229 landed at the client's 1230 (error 181, live 2026-11-17) until
 * CODOL_319ComposedSlot reserved those alternate-fire indices.
 *
 * A gun held plain goes out wearing its declared default parts (the groups its coweapitemswea record flags "y"),
 * the way a 3.19 loadout gun always does: 3.19's builder sub_431810 reads "*<tag> <base> <flag> <int> <part
 * slot>..." with every token after the fourth a part. Plain, cheytachw_mp (CheyTac wings) had no model at all
 * (live 2026-11-17). A gun with a row but no default part (model1887_mp, launchers, bows, knives: 132 rows) still
 * goes out composed, as "*a <id> 0 0": 3.19's builder (sub_431810 -> sub_430F40) puts the base body from the
 * marketplace item in first, whatever the parts. Plain, the record's own gun / world model is one shared
 * placeholder (+16/+24 identical on every gun), so a plain M1887 had no viewmodel and no world gun (spectating,
 * 2026-11-18). */
static int default_slot319[4096];          /* per 3.19 gun: 0 unknown, -1 none, else the composed slot */
static unsigned default_generation319;
static int compose_default319(int plain, int akimbo319)
{
    char defs[16][48], text[160];
    const char *gun;
    size_t len;
    unsigned parts = 0;
    int count, k, slot, created = 0;
    if (plain <= 0 || plain >= 4096) return 0;
    /* the cached slots are absolute numbers: once the composed table starts over (a map whose level weapons move
     * the first slot) they name other guns, so forget them and their announcements */
    if (default_generation319 != CODOL_319ComposedGeneration()) {
        default_generation319 = CODOL_319ComposedGeneration();
        memset(default_slot319, 0, sizeof(default_slot319));
        forget_composed_announcements();
    }
    if (akimbo319 <= 0 && default_slot319[plain]) return default_slot319[plain] > 0 ? default_slot319[plain] : 0;
    gun = CODOL_319WeaponName((unsigned)plain);
    count = defaults319(gun, defs, 16);
    if (count < 0 && akimbo319 <= 0) {
        default_slot319[plain] = -1;
        return 0;
    }
    len = (size_t)Com_sprintf(text, sizeof(text), "*a %d 0 0", plain);
    for (k = 0; k < count; ++k) {
        int p319 = CODOL_319PartIndex(defs[k]);
        char piece[16];
        if (p319 <= 0 || p319 == akimbo319) continue;
        Com_sprintf(piece, sizeof(piece), " %d", p319);
        if (len + strlen(piece) + 1 >= sizeof(text)) break;
        strcpy(text + len, piece); len += strlen(piece);
        ++parts;
    }
    if (akimbo319 > 0 && len + 8 < sizeof(text)) {
        len += (size_t)Com_sprintf(text + len, sizeof(text) - len, " %d", akimbo319);
        ++parts;
    }
    slot = CODOL_319ComposedSlot(text, &created);
    if (slot > 0 && created) {
        unsigned total = (unsigned)CODOL_319_COMPOSED_FIRST + CODOL_319ComposedCount();
        if (total > 1700u) total = 1700u;
        SV_GameSendServerCommand(-1, 1, va("\x03" "d %d %s", 5960 + slot, text));
        SV_GameSendServerCommand(-1, 1, va("\x03" "d 12246 %u", total));
        CODOL_QAMarkAnnounced(300000 + slot);
        Com_Printf(CON_CHANNEL_SERVER, "3.19 composed weapon %d (%s %s, %u part(s)): %s\n", slot, gun ? gun : "?",
                   akimbo319 > 0 ? "akimbo" : "defaults", parts, text);
    }
    if (akimbo319 <= 0) default_slot319[plain] = slot > 0 ? slot : -1;
    return slot > 0 ? slot : 0;
}

/* Name a gun's composition to the clients ahead of its first use (a joining player's class guns, when the profile
 * upload completes: CODOL_319PrecomposeClientClasses). Composed only when first held, a gun went out under its plain
 * number, which has no model, until every client had acknowledged the "d" and a second more
 * (CODOL_QAAnnouncedUsable): each newly held gun was invisible in the hands for its first second or longer
 * (2026-11-28). Named early, it is in the joiner's gamestate and long usable at the first spawn. gun: the 3.19
 * weapon's name; akimbo_part: the class's cqc_akimbo<gun> part or NULL. Returns the composed slot, 0 for none. */
#ifdef CODOL_SERVER
/* Compose a 3.19 weapon natively with equipped 3.19 attachment item names, camo and optional akimbo:
 * "** <plain> <camo> 0 <equipped parts...> <non-colliding defaults...> [akimbo]". The third number is the parent
 * assembly the client writes for an alternate fire it composes itself (see variant_name, codol_qa_csmap.c): a camo
 * sent there was not applied, so a class's camo showed in the lobby and not in the match.
 * Visual parts claim their bone tag via V461_AttachPartTag so matching default parts (e.g. iro_default
 * when an optic or alternate iron sight is equipped) are suppressed; stat-only parts with no bone tag
 * are still included via CODOL_319PartIndex so both the client and pm319_defs apply their overrides. */
static int compose_native319(int plain, const char *const *attach_names, unsigned nattach,
                             unsigned camo, int akimbo319)
{
    const char *gun_name;
    char defs[16][48], text[160];
    const char *tags_used[CODOL_COMPOSED_ATTACHMENTS + 16];
    int part_slots[CODOL_COMPOSED_ATTACHMENTS + 16];
    unsigned ntags = 0, nslots = 0, k, s, parts = 0;
    int dcount, d, slot, created = 0;
    size_t len;
    if (plain <= 0 || plain >= 4096) return 0;
    if (default_generation319 != CODOL_319ComposedGeneration()) {
        default_generation319 = CODOL_319ComposedGeneration();
        memset(default_slot319, 0, sizeof(default_slot319));
        forget_composed_announcements();
    }
    if (!(V461_AttachIsLoaded() || V461_AttachBuild())) return 0;
    gun_name = CODOL_319WeaponName((unsigned)plain);
    if (!gun_name || !gun_name[0]) return 0;
    if (!camo) camo = V461_AttachWeaponDefaultCamo(gun_name);
    for (k = 0; k < nattach && attach_names; ++k) {
        const char *item = attach_names[k];
        const char *tag;
        int p319;
        if (!item || !item[0]) continue;
        if (!Q_strncmp(item, "cam_", 4)) {
            unsigned c = V461_AttachCamoIndex(item);
            if (c) camo = c;
            continue;
        }
        p319 = CODOL_319PartIndex(item);
        if (p319 <= 0) continue;
        for (s = 0; s < nslots && part_slots[s] != p319; ++s) {}
        if (s < nslots) continue;
        if (nslots < CODOL_COMPOSED_ATTACHMENTS + 16)
            part_slots[nslots++] = p319;
        tag = V461_AttachPartTag(gun_name, item);
        if (tag && tag[0] && ntags < CODOL_COMPOSED_ATTACHMENTS + 16)
            tags_used[ntags++] = tag;
    }
    dcount = V461_AttachWeaponDefaults(gun_name, defs, 16);
    for (d = 0; d < dcount; ++d) {
        const char *dtag = V461_AttachPartTag(gun_name, defs[d]);
        unsigned t;
        int p319;
        if (dtag && dtag[0]) {
            for (t = 0; t < ntags && Q_stricmp(tags_used[t], dtag); ++t) {}
            if (t < ntags) continue;
        }
        p319 = CODOL_319PartIndex(defs[d]);
        if (p319 <= 0) continue;
        for (s = 0; s < nslots && part_slots[s] != p319; ++s) {}
        if (s < nslots) continue;
        if (nslots < CODOL_COMPOSED_ATTACHMENTS + 16) {
            /* Do not add default parts' tags into tags_used[]: only equipped
             * attachments should suppress defaults on the same bone tag. Weapons
             * like ak47air_mp (rai_default + for_default on tag_foregrip) and
             * scarss_mp (iro_default + sco_default on tag_ironsight) ship with
             * multiple co-located default parts that must all be preserved. */
            part_slots[nslots++] = p319;
        }
    }
    if (akimbo319 > 0 && nslots < CODOL_COMPOSED_ATTACHMENTS + 16) {
        for (s = 0; s < nslots && part_slots[s] != akimbo319; ++s) {}
        if (s == nslots) part_slots[nslots++] = akimbo319;
    }
    len = (size_t)Com_sprintf(text, sizeof(text), "** %d %u 0", plain, camo);   /* camo, then the parent assembly */
    for (k = 0; k < nslots; ++k) {
        char piece[16];
        Com_sprintf(piece, sizeof(piece), " %d", part_slots[k]);
        if (len + strlen(piece) + 1 >= sizeof(text)) break;
        strcpy(text + len, piece);
        len += strlen(piece);
        ++parts;
    }
    slot = CODOL_319ComposedSlot(text, &created);
    if (slot > 0 && created) {
        unsigned total = (unsigned)CODOL_319_COMPOSED_FIRST + CODOL_319ComposedCount();
        if (total > 1700u) total = 1700u;
        SV_GameSendServerCommand(-1, 1, va("\x03" "d %d %s", 5960 + slot, text));
        SV_GameSendServerCommand(-1, 1, va("\x03" "d 12246 %u", total));
        CODOL_QAMarkAnnounced(300000 + slot);
        Com_Printf(CON_CHANNEL_SERVER, "3.19 composed weapon %d (%s, %u part(s), camo %u): %s\n",
                   slot, gun_name, parts, camo, text);
    }
    return slot > 0 ? slot : 0;
}
#endif

int CODOL_319PrecomposeGunEx(const char *gun, const char *const *attach_names, unsigned nattach,
                             unsigned camo, const char *akimbo_part)
{
    int plain, akimbo319 = 0;
    if (!gun || !gun[0]) return 0;
    plain = CODOL_319WeaponId(gun);
    if (plain <= 0) return 0;
    if (akimbo_part && akimbo_part[0]) {
        BG_WeaponDefEnsureLoaded();
        /* as CODOL_319WeaponForClient numbers it: the client's own slot of the part that sets +3820, else the hash */
        akimbo319 = CODOL_319AttachSlotSetting((unsigned)plain, 3820u);
        if (akimbo319 <= 0) akimbo319 = CODOL_319PartIndex(akimbo_part);
    }
#ifdef CODOL_SERVER
    if (nattach > 0 || camo > 0) {
        int slot = compose_native319(plain, attach_names, nattach, camo, akimbo319 > 0 ? akimbo319 : 0);
        if (slot > 0) return slot;
    }
#else
    (void)attach_names; (void)nattach; (void)camo;
#endif
    return compose_default319(plain, akimbo319 > 0 ? akimbo319 : 0);
}

int CODOL_319PrecomposeGun(const char *gun, const char *akimbo_part)
{
    return CODOL_319PrecomposeGunEx(gun, NULL, 0, 0, akimbo_part);
}

int CODOL_319WeaponForWorldGun(int owner, unsigned engine)
{
    int plain, slot;
    if (owner >= 0 && owner < MAX_CLIENTS) {
        int w = CODOL_319WeaponForClient(owner, engine);
        if (w > 0 && w <= 0x7FF) return w;
    }
    plain = CODOL_319WeaponFromEngine(engine);
    if (plain <= 0) return 0;
    slot = compose_default319(plain, 0);
    if (slot > 0 && slot <= 0x7FF && CODOL_QAAnnouncedUsable(300000 + slot))
        return slot;
    return plain;
}
int CODOL_319WeaponForClient(int client, unsigned engine)
{
    BG_WeaponDefEnsureLoaded();   /* the definitions before the first snapshot names a gun (else: plain id, empty hands) */
    int plain = CODOL_319WeaponFromEngine(engine), held, created = 0, slot;
    const struct WeaponDef *edef = engine && (int)engine < BG_GetNumWeapons() ? BG_GetWeaponDef((int)engine) : NULL;
    const char *name;
    char copy[200], text[160], *tok;
    size_t len;
    unsigned field = 0, parts = 0;
    int akimbo319 = 0;
    if (plain <= 0 || client < 0) return plain;
    /* An alternate-fire weapon (e.g. altfirecsg12ssstar_mp) belongs to its parent gun's composed
     * pair: the 3.19 client registers the composed alt in the reserved slot directly after the
     * composed parent (sub_42EF60 -> sub_431490) and copies the parent's clipIndex when raw[3866]
     * is set. Returning the plain alt id (144) instead of the composed alt slot (1234) split the
     * alt onto the plain gun's clipIndex (311), which was empty and forced a full reload on alt-fire. */
    if (edef && edef->inventoryType == WEAPINVENTORY_ALTMODE) {
        const playerState_t *cps = (client >= 0 && client < MAX_CLIENTS && svs.clients[client].state >= CS_ACTIVE)
                                   ? SV_GameClientNum(client) : NULL;
        unsigned p, parent = 0, fallback = 0;
        int count = BG_GetNumWeapons();
        for (p = 1; (int)p < count; ++p) {
            const struct WeaponDef *pd = BG_GetWeaponDef((int)p);
            if (p == engine || !pd || pd->altWeaponIndex != engine ||
                pd->inventoryType == WEAPINVENTORY_ALTMODE)
                continue;
            if (cps && CODOL_WeaponBitsOwned(cps, p)) { parent = p; break; }
            if (!fallback) fallback = p;
        }
        if (!parent && cps && edef->szInternalName && edef->szInternalName[0]) {
            /* Underbarrel alt-fire (e.g. gl_m4_mp, shotgun_m4_mp): base gun's engine WeaponDef has
             * altWeaponIndex == 0, so match against any owned weapon whose composed alt name matches. */
            for (p = 1; (int)p < count; ++p) {
                const struct WeaponDef *pd = BG_GetWeaponDef((int)p);
                int ps319;
                const char *ctext, *alt_nm;
                if (p == engine || !pd || pd->inventoryType == WEAPINVENTORY_ALTMODE)
                    continue;
                if (!CODOL_WeaponBitsOwned(cps, p)) continue;
                ps319 = CODOL_319WeaponForClient(client, p);
                if (ps319 < (int)CODOL_319_COMPOSED_FIRST) continue;
                ctext = CODOL_319ComposedText((unsigned)(ps319 - (int)CODOL_319_COMPOSED_FIRST));
                alt_nm = CODOL_319ComposedAltName(ctext);
                if (alt_nm && !Q_stricmp(alt_nm, edef->szInternalName)) {
                    const char *next = CODOL_319ComposedText((unsigned)(ps319 + 1 - (int)CODOL_319_COMPOSED_FIRST));
                    if (next && !next[0]) return ps319 + 1;
                }
            }
        }
        if (!parent) parent = fallback;
        if (parent) {
            int parent_slot = CODOL_319WeaponForClient(client, parent);
            if (parent_slot >= (int)CODOL_319_COMPOSED_FIRST) {
                const char *next = CODOL_319ComposedText((unsigned)(parent_slot + 1 - (int)CODOL_319_COMPOSED_FIRST));
                if (next && !next[0]) return parent_slot + 1;
            }
        }
        return plain;
    }
    {
        /* The class's akimbo part (cqc_akimbo<gun>) goes into the 3.19 name by 3.19's own part number: the QA path
         * adds it only when QA's part table has it, and QA has no cqc_akimbomagnumgold, so an akimbo .44 Magnum gold
         * went out single (2026-11-18). Its override sets the record's akimbo byte (+3820). */
        const char *akimbo = CODOL_QAPlayerAkimboPart(client, engine);
        if (akimbo && akimbo[0]) {
            /* the client's own slot of the part that makes this gun akimbo (+3820), else the name's hash */
            akimbo319 = CODOL_319AttachSlotSetting((unsigned)plain, 3820u);
            if (akimbo319 <= 0) akimbo319 = CODOL_319PartIndex(akimbo);
        }
    }
#ifdef CODOL_SERVER
    /* Native v461 composition from 3.19's own mp/coWeapItems* StringTables (zero QA .tsv dependency). */
    if (edef && edef->szInternalName && (V461_AttachIsLoaded() || V461_AttachBuild())) {
        codol_composed_weapon_t parsed;
        if (edef->szInternalName[0] != '*' || CODOL_ParseComposedWeaponName(edef->szInternalName, &parsed) != 1) {
            static unsigned native_comp_gen, native_att_gen;
            static struct {
                unsigned engine;
                int akimbo;
                int slot;
            } native_cache[MAX_CLIENTS][32];
            static unsigned char native_cache_next[MAX_CLIENTS];
            unsigned cgen = CODOL_319ComposedGeneration();
            unsigned agen = CODOL_QAAttachGeneration();
            int ak = akimbo319 > 0 ? akimbo319 : 0;
            unsigned ci;
            if (native_comp_gen != cgen || native_att_gen != agen) {
                native_comp_gen = cgen;
                native_att_gen = agen;
                memset(native_cache, 0, sizeof(native_cache));
                memset(native_cache_next, 0, sizeof(native_cache_next));
            }
            if (client >= 0 && client < MAX_CLIENTS) {
                for (ci = 0; ci < 32u; ++ci) {
                    if (native_cache[client][ci].engine == engine &&
                        native_cache[client][ci].akimbo == ak) {
                        slot = native_cache[client][ci].slot;
                        if (slot <= 0) return plain;
                        return CODOL_QAAnnouncedUsable(300000 + slot) ? slot : plain;
                    }
                }
            }
            {
                const char *attach_names[CODOL_LOADOUT_ATTACHMENTS];
                unsigned nattach = 0, camo = 0;
                if (CODOL_QAPlayerAttachments(client, engine, attach_names, CODOL_LOADOUT_ATTACHMENTS,
                                              &nattach, &camo)) {
                    slot = compose_native319(plain, attach_names, nattach, camo, ak);
                } else {
                    slot = compose_default319(plain, ak);
                }
            }
            if (client >= 0 && client < MAX_CLIENTS) {
                unsigned dst = native_cache_next[client] & 31u;
                for (ci = 0; ci < 32u; ++ci) {
                    if (native_cache[client][ci].engine == 0u) { dst = ci; break; }
                }
                native_cache_next[client] = (unsigned char)((dst + 1u) & 31u);
                native_cache[client][dst].engine = engine;
                native_cache[client][dst].akimbo = ak;
                native_cache[client][dst].slot = slot > 0 ? slot : -1;
            }
            if (slot <= 0) return plain;
            return CODOL_QAAnnouncedUsable(300000 + slot) ? slot : plain;
        }
        {
            static unsigned v461_comp_gen;
            static struct {
                int plain;
                int akimbo319;
                int slot;
                char name[128];
            } v461_comp_cache[2048];
            unsigned gen = CODOL_319ComposedGeneration();
            const char *gun_name;
            char base_stem[64], defs[16][48];
            const char *tags_used[CODOL_COMPOSED_ATTACHMENTS + 16];
            int part_slots[CODOL_COMPOSED_ATTACHMENTS + 16];
            unsigned ntags = 0, nslots = 0, k;
            int dcount, d;
            unsigned camo;
            char *mp_sfx;

            if (v461_comp_gen != gen) {
                v461_comp_gen = gen;
                memset(v461_comp_cache, 0, sizeof(v461_comp_cache));
            }
            if (engine < 2048 && v461_comp_cache[engine].plain == plain &&
                v461_comp_cache[engine].akimbo319 == akimbo319 &&
                !strcmp(v461_comp_cache[engine].name, edef->szInternalName)) {
                slot = v461_comp_cache[engine].slot;
                if (slot <= 0) return plain;
                return CODOL_QAAnnouncedUsable(300000 + slot) ? slot : plain;
            }

            gun_name = CODOL_319WeaponName((unsigned)plain);
            camo = qa_weapon_camo_for(edef->szInternalName);
            if (!gun_name || !gun_name[0]) return plain;
            Q_strncpyz(base_stem, gun_name, sizeof(base_stem));
            mp_sfx = strstr(base_stem, "_mp");
            if (mp_sfx && !mp_sfx[3]) *mp_sfx = 0;
            if (!camo) camo = V461_AttachWeaponDefaultCamo(gun_name);

            for (k = 0; k < parsed.count && k < CODOL_COMPOSED_ATTACHMENTS; ++k) {
                const char *item = NULL, *tag = NULL, *chosen = NULL;
                char part_nm[128];
                if (CODOL_ComposedAttachmentItemName(parsed.items[k], &item) != 1 || !item || !item[0])
                    continue;
                if (!Q_strncmp(item, "sho_", 4) || !Q_strncmp(item, "gre_", 4))
                    continue;
                Com_sprintf(part_nm, sizeof(part_nm), "%s%s", item, base_stem);
                if (!Q_strncmp(item, "cam_", 4)) {
                    unsigned c = V461_AttachCamoIndex(part_nm);
                    if (!c) c = V461_AttachCamoIndex(item);
                    if (c) camo = c;
                    continue;
                }
                tag = V461_AttachPartTag(gun_name, part_nm);
                if (tag) chosen = part_nm;
                else {
                    tag = V461_AttachPartTag(gun_name, item);
                    if (tag) chosen = item;
                }
                if (chosen) {
                    int p319 = CODOL_319PartIndex(chosen);
                    if (p319 > 0 && nslots < CODOL_COMPOSED_ATTACHMENTS + 16) {
                        part_slots[nslots++] = p319;
                        if (tag && ntags < CODOL_COMPOSED_ATTACHMENTS + 16)
                            tags_used[ntags++] = tag;
                    }
                }
            }
            dcount = V461_AttachWeaponDefaults(gun_name, defs, 16);
            for (d = 0; d < dcount; ++d) {
                const char *dtag = V461_AttachPartTag(gun_name, defs[d]);
                unsigned t;
                int p319;
                if (dtag) {
                    for (t = 0; t < ntags && Q_stricmp(tags_used[t], dtag); ++t) {}
                    if (t < ntags) continue;
                }
                p319 = CODOL_319PartIndex(defs[d]);
                if (p319 > 0 && nslots < CODOL_COMPOSED_ATTACHMENTS + 16) {
                    part_slots[nslots++] = p319;
                    if (dtag && ntags < CODOL_COMPOSED_ATTACHMENTS + 16)
                        tags_used[ntags++] = dtag;
                }
            }
            if (akimbo319 > 0 && nslots < CODOL_COMPOSED_ATTACHMENTS + 16) {
                unsigned s;
                for (s = 0; s < nslots && part_slots[s] != akimbo319; ++s) {}
                if (s == nslots) part_slots[nslots++] = akimbo319;
            }
            len = (size_t)Com_sprintf(text, sizeof(text), "** %d %u 0", plain, camo);   /* camo, then the parent assembly */
            for (k = 0; k < nslots; ++k) {
                char piece[16];
                Com_sprintf(piece, sizeof(piece), " %d", part_slots[k]);
                if (len + strlen(piece) + 1 >= sizeof(text)) break;
                strcpy(text + len, piece);
                len += strlen(piece);
                ++parts;
            }
            slot = CODOL_319ComposedSlot(text, &created);
            if (engine < 2048) {
                v461_comp_cache[engine].plain = plain;
                v461_comp_cache[engine].akimbo319 = akimbo319;
                v461_comp_cache[engine].slot = slot > 0 ? slot : -1;
                Q_strncpyz(v461_comp_cache[engine].name, edef->szInternalName,
                           sizeof(v461_comp_cache[engine].name));
            }
            if (slot <= 0) return plain;
            if (created) {
                unsigned total = (unsigned)CODOL_319_COMPOSED_FIRST + CODOL_319ComposedCount();
                if (total > 1700u) total = 1700u;
                SV_GameSendServerCommand(-1, 1, va("\x03" "d %d %s", 5960 + slot, text));
                SV_GameSendServerCommand(-1, 1, va("\x03" "d 12246 %u", total));
                CODOL_QAMarkAnnounced(300000 + slot);
                Com_Printf(CON_CHANNEL_SERVER, "3.19 composed weapon %d (%s, %u part(s)): %s\n",
                           slot, edef->szInternalName, parts, text);
            }
            return CODOL_QAAnnouncedUsable(300000 + slot) ? slot : plain;
        }
    }
#endif
    held = CODOL_QAWeaponHeldIdFor(client, engine);
    name = held > 0 ? CODOL_QAWeaponName((unsigned)held) : NULL;
    if (akimbo319 > 0 && (!name || name[0] != '*')) {
        /* plain gun + akimbo: its default parts and the akimbo part, one composition per text */
        slot = compose_default319(plain, akimbo319);
        if (slot <= 0) return plain;
        return CODOL_QAAnnouncedUsable(300000 + slot) ? slot : plain;
    }
    if (!name || name[0] != '*') {
        /* a gun held plain goes out wearing its declared default parts (compose_default319) */
        slot = compose_default319(plain, 0);
        if (slot <= 0) return plain;
        return CODOL_QAAnnouncedUsable(300000 + slot) ? slot : plain;
    }
    Q_strncpyz(copy, name, sizeof(copy));
    text[0] = 0; len = 0;
    for (tok = strtok(copy, " "); tok; tok = strtok(NULL, " "), ++field) {
        char piece[48];
        if (field == 0) Com_sprintf(piece, sizeof(piece), "%s", tok);
        else if (field == 1) Com_sprintf(piece, sizeof(piece), " %d", plain);
        else if (field <= 3) Com_sprintf(piece, sizeof(piece), " %s", tok);
        else {
            int p319 = CODOL_319PartIndex(CODOL_QAPartNameOf((unsigned)atoi(tok)));
            if (p319 <= 0) continue;
            Com_sprintf(piece, sizeof(piece), " %d", p319);
            ++parts;
        }
        if (len + strlen(piece) + 1 >= sizeof(text)) break;
        strcpy(text + len, piece); len += strlen(piece);
    }
    if (field < 4) return plain;
    if (akimbo319 > 0) {
        /* the akimbo part when the QA name could not carry it (no QA part of that name) */
        char want[16], *hit;
        size_t wl = (size_t)Com_sprintf(want, sizeof(want), " %d", akimbo319);
        hit = strstr(text, want);
        while (hit && hit[wl] && hit[wl] != ' ') hit = strstr(hit + 1, want);
        if (!hit && len + wl + 1 < sizeof(text)) { strcpy(text + len, want); len += wl; ++parts; }
    }
    slot = CODOL_319ComposedSlot(text, &created);
    if (slot <= 0) return plain;
    if (created) {
        unsigned total = (unsigned)CODOL_319_COMPOSED_FIRST + CODOL_319ComposedCount();
        if (total > 1700u) total = 1700u;
        SV_GameSendServerCommand(-1, 1, va("\x03" "d %d %s", 5960 + slot, text));
        SV_GameSendServerCommand(-1, 1, va("\x03" "d 12246 %u", total));
        CODOL_QAMarkAnnounced(300000 + slot);
        Com_Printf(CON_CHANNEL_SERVER, "3.19 composed weapon %d (%s, %u part(s)): %s\n", slot, name, parts, text);
    }
    /* Only once every client has acknowledged the "d" that names it: a 3.19 client handed a weapon id its cgame
     * had not registered yet drew the HUD weapon name from a null weapon info and crashed (0x458190, class 3,
     * 2026-11-16). Until then the plain gun stands in. */
    if (!CODOL_QAAnnouncedUsable(300000 + slot)) return plain;
    return slot;
}

/* The 3.19 number of an engine weapon (by its internal name), 0 when 3.19 has no weapon of that name. */
int CODOL_319WeaponFromEngine(unsigned engine)
{
    const struct WeaponDef *def = engine && (int)engine < BG_GetNumWeapons() ? BG_GetWeaponDef((int)engine) : NULL;
    codol_composed_weapon_t composed;
    const char *base = NULL;
    if (!def || !def->szInternalName) return 0;
    /* an engine-composed gun ("*a <base> <flag> <item> <variant> ...", bots' and scripts' loadouts) has no 3.19
     * name of its own: its base gun's (it went out as 0, and the bots held nothing, 2026-11-16) */
    if (CODOL_ParseComposedWeaponName(def->szInternalName, &composed) == 1 &&
        CODOL_ComposedWeaponBaseName(composed.base, &base) == 1 && base)
        return CODOL_319WeaponId(base);
    {
        int id = CODOL_319WeaponId(def->szInternalName);
        if (id > 0) return id;
    }
    /* A gun's alternate fire (the engine's altWeaponIndex of another weapon) has no 3.19 name of its own: 3.19 calls
     * it "altfire" + the gun's name (309 csg12sscny_mp -> 142 altfirecsg12sscny_mp). Sent as 0, 3.19's PM_Weapon
     * looped on a switch to weapon 0 (the Liberty's alt fire, key 3, live 2026-11-17). Cached per engine weapon. */
    {
        /* results, misses included, until the number of registered weapons changes (a miss may not last while
         * the level loads); scanning every weapon each frame cost the server noticeably (live 2026-11-17) */
        static int alt_cache[2048], cache_stamp;
        unsigned p;
        int result = -1;
        if (cache_stamp != BG_GetNumWeapons()) { memset(alt_cache, 0, sizeof(alt_cache)); cache_stamp = BG_GetNumWeapons(); }
        if (engine < 2048 && alt_cache[engine]) return alt_cache[engine] > 0 ? alt_cache[engine] : 0;
        for (p = 1; (int)p < BG_GetNumWeapons() && result < 0; ++p) {
            const struct WeaponDef *pd = BG_GetWeaponDef((int)p);
            int gun;
            const char *gun_name;
            char alt[96];
            if (p == engine || !pd || pd->altWeaponIndex != engine) continue;
            if ((gun = CODOL_319WeaponFromEngine(p)) <= 0 || !(gun_name = CODOL_319WeaponName((unsigned)gun))) continue;
            {
                const unsigned char *gdef = BG_WeaponDef(gun);
                if (gdef) {
                    int32_t ginv = 0, galt = 0;
                    memcpy(&ginv, gdef + 1428, 4);
                    memcpy(&galt, gdef + 3720, 4);
                    if (ginv != 3 && galt > 0 && galt != gun) { result = galt; continue; }
                }
            }
            Com_sprintf(alt, sizeof(alt), "altfire%s", gun_name);
            if ((gun = CODOL_319WeaponId(alt)) > 0) result = gun;
        }
        if (engine < 2048) alt_cache[engine] = result;
        return result > 0 ? result : 0;
    }
}

int CODOL_QABuildPlayerArrays(const playerState_t *ps, codol_player_array_updates_t *out)
{
    codol_player_array_updates_t u;
    unsigned weapon, slot = 0, i, clips = 0, reserves = 0;
    if (!ps || !out || !build_registry()) return 0;
    /* The client's selection (cg.weaponSelect, set by QA 'a' at 0x562260) does not follow a held id
     * that changes under the same gun: a gun given before its variant was usable went out under the
     * fallback id, and the selection stayed there after the variant arrived. The alt switch links
     * alt -> previous selection (sub_5621F0), so the alt's composed id had no parent and drew bare
     * hands. Reselect the gun under its new id once it changes. */
    if ((unsigned)ps->clientNum < MAX_CLIENTS) {
        static int last_engine[MAX_CLIENTS], last_held[MAX_CLIENTS];
        int n = ps->clientNum, held = ps->weapon ? CODOL_QAWeaponHeldIdFor(n, (unsigned)ps->weapon) : 0;
        if (held > 0 && ps->weapon == last_engine[n] && last_held[n] > 0 && held != last_held[n]) {
            char select[32];
            Com_sprintf(select, sizeof(select), "%ca %d", 2, held);
            SV_GameSendServerCommand(n, 1, select);
        }
        last_engine[n] = ps->weapon;
        last_held[n] = held;
    }
    memset(&u, 0, sizeof(u));
    if (!CODOL_OverlayEngineHealth(&u, ps)) return 0;
    /* every slot is sent: omission would mean inheritance, and removals must clear */
    u.weapons_mask = u.weapon_index_mask = 0x7fff;
    u.clip_mask = u.reserve_mask = 0x7fff;
    for (i = 0; i < 16; ++i) { u.clip_index[i] = -1; u.clip_presence[i] = 3; }
    for (weapon = 1; weapon < CODOL_WEAPON_SLOTS; ++weapon) {
        const struct WeaponDef *def;
        int qa, ammo_key, clip_key;
        if (!CODOL_WeaponBitsOwned(ps, weapon)) continue;
        if (slot == 15) return 0;
        qa = 0;   /* the 3.19 branch below has no use for it */
        def = (int)weapon < BG_GetNumWeapons() ? BG_GetWeaponDef((int)weapon) : NULL;
        {
            int akey319, ckey319;
            /* 3.19.26.22: the weapon, its clip and its reserve under 3.19's number of the same name
             * (codol_319_csmap.h); a weapon 3.19 lacks is left out. Do not publish WEAPINVENTORY_ALTMODE
             * (e.g. altfirecsg12sslava_mp) as a standalone inventory slot in ps->weapons[]; the server's
             * reserved parent+1 slot is empty on the 3.19 client, so listing it made weapnext cycle onto
             * a phantom slot before the actual gun (Freedom/csg12sslava_mp). */
            if (def && def->inventoryType == WEAPINVENTORY_ALTMODE) continue;
            int id = def ? CODOL_319WeaponForClient(ps->clientNum, weapon) : 0;
            const unsigned char *wdef319 = NULL;
            if (id <= 0) continue;
            BG_WeaponDefEnsure(id);
            wdef319 = BG_WeaponDef(id);
            u.weapon_index[slot] = (uint16_t)id;
            u.weapon_flags[slot] = ((wdef319 && wdef319[3820]) || CODOL_WeaponIsDualWieldFor(ps, weapon)) ? 2 : 0;
            {
                const codol_ps_ext_t *ext = CODOL_PlayerStateExtConst(ps);
                if (ext && weapon < CODOL_PS_EXT_WEAPON_BITS &&
                    (ext->weaponold[weapon >> 5] & (UINT32_C(1) << (weapon & 31))))
                    u.weapon_flags[slot] |= 1;
            }
            if (CODOL_WeaponBitsRechamberTest(ps, weapon) ||
                (weapon == (unsigned)ps->weapon && ps->weaponstate == CODOL_WEAPONSTATE_RECHAMBERING))
                u.weapon_flags[slot] |= 8;
            ++slot;
            {
                /* Key clips and reserves by the 3.19 WeaponDef's own +0x7EC (ammoIndex) and
                 * +0x7F4 (clipIndex), matching pm319 filter_arrays / def_keys and the 3.19
                 * client (sub_42EC80 / sub_42EE90 / sub_42EF60). Previously CODOL_319WeaponKeys
                 * returned 0 for composed ids (>= 1224), leaving reserve_type on the composed id
                 * (e.g. 1232) instead of the base ammoIndex (399), so filter_arrays stripped
                 * every secondary's reserve until first swap completed. */
                int ak = id, ck = id;
                if (wdef319) {
                    int32_t d_ak = 0, d_ck = 0;
                    memcpy(&d_ak, wdef319 + 0x7EC, 4);
                    memcpy(&d_ck, wdef319 + 0x7F4, 4);
                    ak = d_ak > 0 ? d_ak : id;
                    ck = d_ck;
                } else {
                    int base319 = CODOL_319WeaponFromEngine(weapon);
                    if (base319 <= 0) base319 = id;
                    if (CODOL_319WeaponKeys((unsigned)base319, &ak, &ck)) {
                        if (ak <= 0) ak = base319;
                        if (ck <= 0 || ck == base319) ck = id;
                    } else {
                        ak = base319;
                        ck = id;
                    }
                }
                akey319 = ak; ckey319 = ck;
            }
            if (akey319 > 0 && def->iAmmoIndex >= 0 && def->iAmmoIndex < 128 && reserves < 16) {
                for (i = 0; i < reserves; ++i) if (u.reserve_type[i] == (uint16_t)akey319) break;
                if (i < reserves) goto clip319;
                u.reserve_type[reserves] = (uint16_t)akey319;
                u.reserve_ammo[reserves] = (uint16_t)(ps->ammo[def->iAmmoIndex] < 0 ? 0 :
                    ps->ammo[def->iAmmoIndex] > 4095 ? 4095 : ps->ammo[def->iAmmoIndex]);
                ++reserves;
            }
clip319:
            if (ckey319 > 0 && def->iClipIndex >= 0 && def->iClipIndex < 128 && clips < 16) {
                int count = ps->ammoclip[def->iClipIndex];
                for (i = 0; i < clips; ++i) if (u.clip_index[i] == (int16_t)ckey319) break;
                if (i < clips) continue;
                u.clip_index[clips] = (int16_t)ckey319;
                u.clip_presence[clips] = 3;
                u.clip_ammo[clips][0] = (uint16_t)(count < 0 ? 0 : count > 511 ? 511 : count);
                u.clip_ammo[clips][1] = 0;
                ++clips;
            }
            continue;
        }
        if (qa <= 0 || !def) {
            Com_DPrintf(CON_CHANNEL_SERVER, "QA inventory: held weapon %u (%s) has no QA id; skipped\n",
                        weapon, def && def->szInternalName ? def->szInternalName : "?");
            continue;
        }
        /* the id the client holds (composed when published); keys stay on the plain id */
        u.weapon_index[slot] = (uint16_t)CODOL_QAWeaponHeldIdFor(ps->clientNum, weapon);
        /* The five record bits QA's reader (0x5A4230) writes to ps+736+5*slot: 1 used before,
         * 2 dual wield, 4 fast mag, 8 rechamber pending hand 0, 16 hand 1. QA's pmove enters the
         * rechamber state only from ready and only while byte 3 is set (sub_422E80), and rebuilds
         * the predicted state from the snapshot every frame: without bit 8 the client fired again
         * instead of pumping, and the server's rechamber restarted the pump each snapshot. */
        u.weapon_flags[slot] = CODOL_WeaponIsDualWieldFor(ps, weapon) ? 2 : 0;
        /* bit 1: raised before (ps ext weaponold). QA plays the first-raise animation (anim 12,
         * def+3404: 1200 ms ACR, 569 ms USP) for a gun without it (sub_423B10); unsent, every
         * switch after the first predicted that while the server ran the normal or quick raise. */
        {
            const codol_ps_ext_t *ext = CODOL_PlayerStateExtConst(ps);
            if (ext && weapon < CODOL_PS_EXT_WEAPON_BITS &&
                (ext->weaponold[weapon >> 5] & (UINT32_C(1) << (weapon & 31))))
                u.weapon_flags[slot] |= 1;
        }
        if (weapon < CODOL_PS_EXT_WEAPON_BITS &&
            (CODOL_PlayerStateHandRead(ps)->fast_mag[weapon >> 5] & (UINT32_C(1) << (weapon & 31))))
            u.weapon_flags[slot] |= 4;
        /* QA clears its pump-pending byte when the rechamber ENDS (sub_422E80: state 7 with both
         * timers at 0); this server clears it when the rechamber starts (codol_weapon_reload.c).
         * With the bit already 0 mid-pump, each snapshot made the client re-predict "ready, no
         * pump pending" and fire again (38 predicted vs 8 server shots, 16:30 recording). */
        if (CODOL_WeaponBitsRechamberTest(ps, weapon) ||
            (weapon == (unsigned)ps->weapon && ps->weaponstate == CODOL_WEAPONSTATE_RECHAMBERING))
            u.weapon_flags[slot] |= 8;
        if (weapon < CODOL_PS_EXT_WEAPON_BITS &&
            (CODOL_PlayerStateHandRead(ps)->second_rechamber[weapon >> 5] & (UINT32_C(1) << (weapon & 31))))
            u.weapon_flags[slot] |= 16;
        ++slot;
        if (!qa_weapon_keys((unsigned)qa, &ammo_key, &clip_key)) continue;
        /* A composed weapon keeps its base's ammo pool (QA sub_42BFA0 copies the base +1720) but
         * owns its clip: sub_42C1B0 sets clip index = its own weapon index unless the clip is
         * shared by name. An own-index clip key therefore moves to the composed id. */
        {
            int held = CODOL_QAWeaponHeldIdFor(ps->clientNum, weapon);
            if (clip_key == qa && held != qa) clip_key = held;
        }
        if (ammo_key >= 0 && def->iAmmoIndex >= 0 && def->iAmmoIndex < 128) {
            for (i = 0; i < reserves; ++i) if (u.reserve_type[i] == (uint16_t)ammo_key) break;
            if (i == reserves && reserves < 16) {
                u.reserve_type[reserves] = (uint16_t)ammo_key;
                u.reserve_ammo[reserves] = (uint16_t)(ps->ammo[def->iAmmoIndex] < 0 ? 0 :
                    ps->ammo[def->iAmmoIndex] > 2047 ? 2047 : ps->ammo[def->iAmmoIndex]);
                ++reserves;
            }
        }
        if (clip_key >= 0 && def->iClipIndex >= 0 && def->iClipIndex < 128) {
            for (i = 0; i < clips; ++i) if (u.clip_index[i] == (int16_t)clip_key) break;
            if (i == clips && clips < 16) {
                int count = ps->ammoclip[def->iClipIndex];
                u.clip_index[clips] = (int16_t)clip_key;
                u.clip_presence[clips] = 3;
                u.clip_ammo[clips][0] = (uint16_t)(count < 0 ? 0 : count > 511 ? 511 : count);
                u.clip_ammo[clips][1] = 0;
                /* A dual-wielded gun's second magazine (QA reads ammoClip[hand]): sent as 0, the client saw
                 * the left gun empty and predicted a reload after every left-hand shot. */
                if (CODOL_WeaponIsDualWieldFor(ps, weapon)) {
                    int left = 0;
                    if (CODOL_WeaponStateClipAmmoByIndex(ps, def->iClipIndex, 1, &left))
                        u.clip_ammo[clips][1] = (uint16_t)(left < 0 ? 0 : left > 511 ? 511 : left);
                }
                ++clips;
            }
        }
    }
    *out = u;
    return 1;
}

/* QA weapon timings. The server runs its weapon state machine (codol_weapon_state.c) on the C1
 * definitions' durations, while the QA client predicts with, and cuts its animations to, its own:
 * a USP raise is 250 ms on the server and 569 ms (first raise) in QA, so the client's raise was cut
 * short; a SPAS-12 fires in 469/467 ms here and 192/550 in QA. codol_qaWeaponTimesPath holds the QA
 * values (header "id name <WeaponDef field>...", from r1-mod tools\data\dumptimes.py; QA WeaponDef
 * offsets); each gun the server loads takes the row of its QA
 * base weapon. Columns are matched by field name, so the dump can grow. */
enum {
    QT_FIRE, QT_FIRE_DELAY, QT_RECHAMBER, QT_BOLT, QT_DROP, QT_RAISE, QT_ALT_DROP, QT_QUICK_DROP,
    QT_QUICK_RAISE, QT_FIRST_RAISE, QT_EMPTY_RAISE, QT_EMPTY_DROP, QT_RELOAD, QT_RELOAD_EMPTY,
    QT_RELOAD_ADD, QT_RELOAD_START, QT_RELOAD_START_ADD, QT_RELOAD_END, QT_MELEE_DELAY,
    QT_MELEE_CHARGE_DELAY, QT_MELEE, QT_MELEE_CHARGE, QT_FIRE_TYPE, QT_SIDEARM, QT_COUNT
};
static const char *const qt_names[QT_COUNT] = {
    "iFireTime", "iFireDelay", "iRechamberTime", "iRechamberBoltTime", "iDropTime", "iRaiseTime",
    "iAltDropTime", "quickDropTime", "quickRaiseTime", "iFirstRaiseTime", "iEmptyRaiseTime",
    "iEmptyDropTime", "iReloadTime", "iReloadEmptyTime", "iReloadAddTime", "iReloadStartTime",
    "iReloadStartAddTime", "iReloadEndTime", "iMeleeDelay", "meleeChargeDelay", "iMeleeTime",
    "meleeChargeTime", "fireType", "sidearmClass"
};
/* QA's quick-drop rule (sub_4236A0): switching TO a gun whose def+1152 is 5 always drops quick.
 * That covers the machine pistols (G18, M93, PP2000, TMP) as well as the pistols; the server's
 * retained rule asks weapClass == PISTOL, so a switch to a G18 dropped normally on the server while
 * the client predicted the quick drop and restarted the drop animation when the snapshot came.
 * Per engine weapon: 1 quick, 0 not, -1 no QA row (the server's own rule stands). */
static signed char qa_quick_target[4096];
static const void *qa_quick_target_def[4096];
#define QA_TIME_ROWS 2048   /* 3.19 clients: 1,135 rows (r1-mod cx_weaptimes319) */
#define QA_TIME_COLUMNS 48
static struct { char name[48]; int v[QT_COUNT]; } qa_times[QA_TIME_ROWS];
static unsigned qa_time_count;
/* row by name: an index over the rows (fixed once loaded), case-insensitive, so CODOL_QAApplyWeaponTimes no
 * longer compares every row for every weapon */
#define QA_TIME_INDEX 4096
static short qa_time_index[QA_TIME_INDEX];   /* row + 1, 0 = empty */
static unsigned qa_time_hash(const char *name)
{
    unsigned h = 2166136261u;
    for (; *name; ++name) h = (h ^ (unsigned char)tolower((unsigned char)*name)) * 16777619u;
    return h;
}
static unsigned qa_time_row(const char *name)
{
    unsigned k, h = qa_time_hash(name);
    for (k = 0; k < QA_TIME_INDEX; ++k) {
        int row = qa_time_index[(h + k) & (QA_TIME_INDEX - 1)] - 1;
        if (row < 0) break;
        if (!Q_stricmp(qa_times[row].name, name)) return (unsigned)row;
    }
    return qa_time_count;
}
static int qa_times_state;          /* 0 untried, 1 loaded, -1 absent */
static const void *qa_times_patched[4096];

static void load_qa_times(void)
{
    const cvar_t *path = Cvar_FindVar("codol_qaWeaponTimesPath");
    FILE *f;
    char line[1024];
    int column_field[QA_TIME_COLUMNS];
    unsigned c, columns = 0;
    qa_times_state = -1;
    for (c = 0; c < QA_TIME_COLUMNS; ++c) column_field[c] = -1;
    if (!path || !path->string[0] || !(f = fopen(path->string, "rb"))) return;
    while (fgets(line, sizeof(line), f) && qa_time_count < QA_TIME_ROWS) {
        char *p = line, *name, *tok;
        unsigned k;
        if (!strncmp(line, "id\t", 3)) {             /* header: field name per column */
            for (columns = 0, tok = strtok(line, "\t\r\n"); tok && columns < QA_TIME_COLUMNS;
                 tok = strtok(NULL, "\t\r\n"), ++columns)
                for (k = 0; k < QT_COUNT; ++k)
                    if (!strcmp(tok, qt_names[k])) column_field[columns] = (int)k;
            continue;
        }
        if (line[0] < '0' || line[0] > '9' || !columns) continue;
        strtol(p, &p, 10);
        if (*p != '\t') continue;
        name = ++p;
        p = strchr(name, '\t');
        if (!p) continue;
        *p++ = 0;
        Q_strncpyz(qa_times[qa_time_count].name, name, sizeof(qa_times[0].name));
        for (k = 0; k < QT_COUNT; ++k) qa_times[qa_time_count].v[k] = -1;
        for (c = 2; c < columns; ++c) {
            int value = (int)strtol(p, &p, 10);
            if (column_field[c] >= 0) qa_times[qa_time_count].v[column_field[c]] = value;
        }
        {
            unsigned k, h = qa_time_hash(qa_times[qa_time_count].name);
            for (k = 0; k < QA_TIME_INDEX; ++k) {
                short *e = &qa_time_index[(h + k) & (QA_TIME_INDEX - 1)];
                if (!*e) { *e = (short)(qa_time_count + 1); break; }
                if (!Q_stricmp(qa_times[*e - 1].name, qa_times[qa_time_count].name)) break; /* first row wins */
            }
        }
        ++qa_time_count;
    }
    fclose(f);
    qa_times_state = 1;
    Com_Printf(CON_CHANNEL_SERVER, "QA weapon times: %u weapon(s) loaded\n", qa_time_count);
}

/* PM_BeginWeaponChange (_bg_weapons.asm): is a change to engine weapon `weapon` a quick drop?
 * QA clients predict QA's rule, so while the QA path is on, a gun with a QA row answers by QA's
 * sidearm class; anything else keeps the retained weapClass == PISTOL test. */
int CODOL_WeaponQuickDropTarget(int weapon)
{
    const struct WeaponDef *def;
    if (weapon <= 0 || weapon >= BG_GetNumWeapons()) return 0;
    def = BG_GetWeaponDef(weapon);
    if (!def) return 0;
    if (weapon < 4096 && qa_quick_target_def[weapon] == def && CODOL_QAGamestateProbeEnabled())
        return qa_quick_target[weapon] > 0;
    return def->weapClass == WEAPCLASS_PISTOL;
}

void CODOL_QAApplyWeaponTimes(void)
{
    static int last_count = -1;
    int count = BG_GetNumWeapons(), i, patched = 0;
    if (!qa_times_state) load_qa_times();
#ifdef CODOL_SERVER
    if (qa_times_state != 1) {
        /* Zero-TSV mode: apply 3.19 zone WeaponDef scalars directly via CODOL_319WeaponRecord (v461_weapon). */
        if (!(V461_WeaponIsLoaded() || V461_WeaponBuild()))
            return;
        if (last_count == count)
            return;
        last_count = count;
        for (i = 1; i < count && i < 4096; ++i) {
            struct WeaponDef *def = BG_GetWeaponDef(i);
            const uint8_t *rec;
            if (!def || !def->szInternalName || def->inventoryType != WEAPINVENTORY_PRIMARY)
                continue;
            switch (def->weapClass) {
            case WEAPCLASS_RIFLE: case WEAPCLASS_MG: case WEAPCLASS_SMG: case WEAPCLASS_SPREAD:
            case WEAPCLASS_PISTOL: case WEAPCLASS_ROCKETLAUNCHER: break;
            default: continue;
            }
            if (qa_times_patched[i] == def)
                continue;
            rec = CODOL_319WeaponRecord(def->szInternalName);
            if (rec) {
                codol_qa_weapon_extras_t ext;
                weapFireType_t keep = def->fireType;
                uint32_t raw = (uint32_t)rec[0x48c] | ((uint32_t)rec[0x48d] << 8) |
                               ((uint32_t)rec[0x48e] << 16) | ((uint32_t)rec[0x48f] << 24);
                if (CODOL_ApplyQANativeWeaponScalars(rec, CODOL_QA_WEAPON_SIZE, def, &ext)) {
                    def->fireType = raw <= 1 ? (weapFireType_t)raw : raw == 2 ? (weapFireType_t)3 : keep;
                    qa_times_patched[i] = def;
                    ++patched;
                }
            }
        }
        if (patched)
            Com_Printf(CON_CHANNEL_SERVER, "3.19 native weapon scalars applied to %d engine gun(s)\n", patched);
        return;
    }
#else
    if (qa_times_state != 1) return;
#endif
    last_count = count;
    for (i = 1; i < count && i < 4096; ++i) {
        struct WeaponDef *def = BG_GetWeaponDef(i);
        const char *name;
        unsigned r;
        if (!def) continue;
        /* a hand-held gun by this definition's own class: CODOL_QAWeaponIsGun resolves the QA id
         * back to a plain server definition, which a loadout gun that exists only as a composed
         * "*a ..." weapon (the player's SPAS-12) does not have, so those were never patched */
        if (def->inventoryType != WEAPINVENTORY_PRIMARY) continue;
        switch (def->weapClass) {
        case WEAPCLASS_RIFLE: case WEAPCLASS_MG: case WEAPCLASS_SMG: case WEAPCLASS_SPREAD:
        case WEAPCLASS_PISTOL: case WEAPCLASS_ROCKETLAUNCHER: break;
        default: continue;
        }
        {
            /* 3.19.26.22 clients predict their own definition of the same name: codol_qaWeaponTimesPath then
             * names r1-mod's cx_weaptimes319 dump (QA's columns, rows by 3.19 weapon name), and a definition
             * takes the row of its own name. The 3.19 guns' definitions carry the 3.19 name (stand-in clones). */
            name = def->szInternalName;
            r = name ? qa_time_row(name) : qa_time_count;
        }
        if (!name || r == qa_time_count) {
            if (qa_times_patched[i] != def)
                Com_DPrintf(CON_CHANNEL_SERVER, "QA weapon times: no row for %s (%d, QA %s)\n",
                            def->szInternalName ? def->szInternalName : "?", i, name ? name : "?");
            qa_times_patched[i] = def;
            continue;
        }
        if (qa_times[r].v[QT_SIDEARM] >= 0) {
            qa_quick_target[i] = qa_times[r].v[QT_SIDEARM] == 5 ? 1 : 0;
            qa_quick_target_def[i] = def;
        }
        /* the native definition is rebuilt from the C1 source after registration (the first pass
         * patched 40 guns and the SPAS-12 still fired in 469 ms), so a gun is re-patched whenever
         * its fire time is back on the C1 value; the pointer alone is no guard */
        if (qa_times_patched[i] == def && qa_times[r].v[QT_FIRE] > 0 && def->iFireTime == qa_times[r].v[QT_FIRE])
            continue;
        qa_times_patched[i] = def;
        {
            /* the 3.19 definition of the same name in QA's layout (r1-mod cx_weapdefs319): reload type, clip and
             * ammo, damage, recoil, spread and timings from the gun the client predicts (a stand-in's shell reload
             * against 3.19's magazine reload cancelled every reload). Pointers stay the server's own. */
            const uint8_t *rec = CODOL_319WeaponRecord(name);
            if (rec) {
                codol_qa_weapon_extras_t ext;
                weapFireType_t keep = def->fireType;
                uint32_t raw = (uint32_t)rec[0x48c] | (uint32_t)rec[0x48d] << 8 | (uint32_t)rec[0x48e] << 16 |
                               (uint32_t)rec[0x48f] << 24;
                if (CODOL_ApplyQANativeWeaponScalars(rec, CODOL_QA_WEAPON_SIZE, def, &ext)) {
                    def->fireType = raw <= 1 ? (weapFireType_t)raw : raw == 2 ? (weapFireType_t)3 : keep;
                    Com_DPrintf(CON_CHANNEL_SERVER, "3.19 weapon definition: %s (%d) clip %d reload %s, fire %d\n",
                                name, i, def->iClipSize, def->bSegmentedReload ? "segmented" : "magazine",
                                def->iFireTime);
                } else {
                    Com_Printf(CON_CHANNEL_SERVER, "3.19 weapon definition: %s rejected at QA +0x%x\n", name,
                               CODOL_QANativeWeaponFailureOffset());
                }
            }
        }
        {
            const int *v = qa_times[r].v;
            /* a duration of zero means QA has no such animation, and the server keeps its own;
             * a zero delay (fire, bolt, reload transfer, melee) is meaningful and copied; a
             * column the dump lacks (-1) changes nothing */
#define QA_DURATION(field, k) do { if (v[k] > 0) def->field = v[k]; } while (0)
#define QA_DELAY(field, k) do { if (v[k] >= 0) def->field = v[k]; } while (0)
            QA_DURATION(iFireTime, QT_FIRE);
            QA_DELAY(iFireDelay, QT_FIRE_DELAY);
            QA_DURATION(iRechamberTime, QT_RECHAMBER);
            QA_DELAY(iRechamberBoltTime, QT_BOLT);
            QA_DURATION(iDropTime, QT_DROP);
            QA_DURATION(iRaiseTime, QT_RAISE);
            QA_DURATION(iAltDropTime, QT_ALT_DROP);
            QA_DURATION(quickDropTime, QT_QUICK_DROP);
            QA_DURATION(quickRaiseTime, QT_QUICK_RAISE);
            QA_DURATION(iFirstRaiseTime, QT_FIRST_RAISE);
            QA_DURATION(iEmptyRaiseTime, QT_EMPTY_RAISE);
            QA_DURATION(iEmptyDropTime, QT_EMPTY_DROP);
            QA_DURATION(iReloadTime, QT_RELOAD);
            QA_DURATION(iReloadEmptyTime, QT_RELOAD_EMPTY);
            QA_DELAY(iReloadAddTime, QT_RELOAD_ADD);
            QA_DURATION(iReloadStartTime, QT_RELOAD_START);
            QA_DELAY(iReloadStartAddTime, QT_RELOAD_START_ADD);
            QA_DURATION(iReloadEndTime, QT_RELOAD_END);
            QA_DELAY(iMeleeDelay, QT_MELEE_DELAY);
            QA_DELAY(meleeChargeDelay, QT_MELEE_CHARGE_DELAY);
            QA_DURATION(iMeleeTime, QT_MELEE);
            QA_DURATION(meleeChargeTime, QT_MELEE_CHARGE);
            /* QA def+1164 uses C1's numbering (0 full auto, 1 single, 2..4 burst, 5 double
             * barrel, 6 spin-up; sub_424830). The client predicts its own trigger rules, so a
             * gun the two games class differently fired or held on one side only. */
            {
                /* 3.19 numbers fire types its own way: famas/m16/m93 (3-round burst, the server's 3) are 2 there;
                 * 0 full auto and 1 single agree. Its 3, 4, 5 and 8 (15 guns) are not mapped yet: the server keeps
                 * its own type for them. */
                int type = v[QT_FIRE_TYPE];
                type = type == 0 || type == 1 ? type : type == 2 ? 3 : -1;
                if (type >= 0 && type <= 6 && (int)def->fireType != type) {
                    Com_Printf(CON_CHANNEL_SERVER, "QA weapon times: %s fire type %d -> %d (client %s)\n",
                               def->szInternalName ? def->szInternalName : "?", (int)def->fireType, type, name);
                    def->fireType = (weapFireType_t)type;
                }
            }
#undef QA_DURATION
#undef QA_DELAY
        }
        Com_DPrintf(CON_CHANNEL_SERVER, "QA weapon times: %s (%d) <- %s: fire %d rechamber %d raise %d drop %d\n",
                    def->szInternalName ? def->szInternalName : "?", i, name, def->iFireTime,
                    def->iRechamberTime, def->iRaiseTime, def->iDropTime);
        ++patched;
    }
    if (patched)
        Com_Printf(CON_CHANNEL_SERVER, "QA weapon times: %d gun definition(s) now use the client's timings\n", patched);
}
