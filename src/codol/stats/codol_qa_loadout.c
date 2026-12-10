/* QA 3.3.3.3 clients' own classes as C1 loadout records. See codol_qa_loadout.h.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_qa_loadout.h"
#include "codol_qa_gamestate.h"
#include "v461_tables.h"
#include "codol_stats.h"
#include "codol_assets.h"
#include "q_shared.h"
#include "qcommon.h"
#include "qcommon_io.h"
#include "cvar.h"
#include "bg_public.h"
#include "xassets/weapondef.h"
#include "codol_weapon_state.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define QA_CLIENTS 32
#define QA_CLASSES 60
#define QA_PACKS 5
#define QA_CHARACTERS 12
#define QA_PD_SIZE (CODOL_STATS_SIZE - 4) /* the upload's 4-byte prefix comes first */
#define QA_ATTACH 6
#define QA_PERKS 6
#define QA_STREAKS 4
#define QA_WILDCARDS 3
#define C1_MARKETPLACE "mp/coMarketplaceItems.csv"

unsigned CODOL_QACamoIndex(const char *item);   /* codol_qa_inventory.c */

typedef struct { int off, size; } qa_leaf_t;
typedef struct {
    qa_leaf_t deathstreak, lethal, melee, special, tactical, base[2];
    qa_leaf_t attach[2][QA_ATTACH], perks[QA_PERKS], streaks[QA_STREAKS];
} qa_class_layout_t;

static qa_class_layout_t layout[QA_CLASSES];
/* Pick 10 (QA / 3.19): the wildcards (item id + 1) and the two double-ammo bits; optional in the layout file.
 * size -1 = one bit, off its bit offset; size 0 = not described */
typedef struct { qa_leaf_t wildcards[QA_WILDCARDS], lethal_double, tactical_double, sword; } qa_pick10_layout_t;
static qa_pick10_layout_t pick10[QA_CLASSES];
static qa_leaf_t current_character;
static char layout_path[MAX_OSPATH];
static int layout_ok;

/* weapon: a "wea" row; equipment: an "equ" row (group "let"/"tac"); part: a "cat" row (group = one of the
 * eleven character part categories); perk: a "per" row. qa_mounted: 0 unknown, 1 yes, -1 no */
typedef struct { int id; char *name; int weapon, equipment, part, streak, perk, qa_mounted; char group[4]; } qa_item_t;
static qa_item_t *qa_items;
static int qa_item_count;
static char items_path[MAX_OSPATH];

static struct {
    uint8_t *raw;     /* copy of the upload the cache was built from */
    size_t raw_size;
    uint8_t pd[QA_PD_SIZE];
    int valid;
} cache[QA_CLIENTS];

static qa_leaf_t *layout_leaf(const char *field, int klass, int index)
{
    qa_class_layout_t *c;
    if (klass < 0 || klass >= QA_CLASSES || index < 0) return NULL;
    c = &layout[klass];
    if (!strcmp(field, "deathstreak")) return index ? NULL : &c->deathstreak;
    if (!strcmp(field, "lethal")) return index ? NULL : &c->lethal;
    if (!strcmp(field, "meleeWpn")) return index ? NULL : &c->melee;
    if (!strcmp(field, "special")) return index ? NULL : &c->special;
    if (!strcmp(field, "tactical")) return index ? NULL : &c->tactical;
    if (!strcmp(field, "primaryBase")) return index ? NULL : &c->base[0];
    if (!strcmp(field, "secondaryBase")) return index ? NULL : &c->base[1];
    if (!strcmp(field, "primaryAttach")) return index < QA_ATTACH ? &c->attach[0][index] : NULL;
    if (!strcmp(field, "secondaryAttach")) return index < QA_ATTACH ? &c->attach[1][index] : NULL;
    if (!strcmp(field, "perks")) return index < QA_PERKS ? &c->perks[index] : NULL;
    if (!strcmp(field, "killstreaks")) return index < QA_STREAKS ? &c->streaks[index] : NULL;
    return NULL;
}

/* codol_qaClassLayoutPath: field<TAB>class<TAB>index<TAB>byte offset<TAB>size; every leaf of every class
 * must be present with an in-range 1/2/4-byte slot, or the layout is rejected. */
static int load_layout(void)
{
    static int loaded_native;
    const cvar_t *cv;
    FILE *f;
    char line[256];
    int k, n = 0, bad = 0;
    if (loaded_native)
        return layout_ok;
    if (V461_TablesIsLoaded() || V461_TablesBuild()) {
        unsigned lcnt = V461_TablesClassLeafCount(), li;
        if (lcnt > 0u) {
            layout_ok = 0;
            memset(layout, 0, sizeof(layout));
            memset(pick10, 0, sizeof(pick10));
            memset(&current_character, 0, sizeof(current_character));
            for (li = 0; li < lcnt; ++li) {
                const v461_class_leaf_t *lf = V461_TablesClassLeafAt(li);
                qa_leaf_t *leaf;
                if (!lf || !lf->field) continue;
                if (lf->klass >= 0 && lf->klass < QA_CLASSES && !strcmp(lf->field, "swordWpn")) {
                    if (lf->size == 4 && lf->offset >= 0 && lf->offset + 4 <= QA_PD_SIZE) {
                        pick10[lf->klass].sword.off = lf->offset;
                        pick10[lf->klass].sword.size = 4;
                    }
                    continue;
                }
                if (lf->klass >= 0 && lf->klass < QA_CLASSES &&
                    (!strcmp(lf->field, "wildcards") || !strcmp(lf->field, "lethalDoubleAmmo") ||
                     !strcmp(lf->field, "tacticalDoubleAmmo"))) {
                    qa_leaf_t *p = !strcmp(lf->field, "wildcards")
                        ? (lf->index >= 0 && lf->index < QA_WILDCARDS ? &pick10[lf->klass].wildcards[lf->index] : NULL)
                        : lf->field[0] == 'l' ? &pick10[lf->klass].lethal_double : &pick10[lf->klass].tactical_double;
                    if (!p) continue;
                    if (lf->field[0] != 'w' && lf->size == 1 && lf->bit >= 0 && lf->bit < 8 &&
                        lf->offset >= 0 && lf->offset < QA_PD_SIZE) {
                        p->off = lf->offset * 8 + lf->bit;
                        p->size = -1;
                    } else if (lf->field[0] == 'w' && lf->size == 4 && lf->offset >= 0 && lf->offset + 4 <= QA_PD_SIZE) {
                        p->off = lf->offset;
                        p->size = 4;
                    }
                    continue;
                }
                if (lf->offset < 0 || (lf->size != 1 && lf->size != 2 && lf->size != 4) ||
                    lf->offset + lf->size > QA_PD_SIZE) {
                    ++bad;
                    continue;
                }
                if (lf->klass == -1 && !strcmp(lf->field, "currentCharacterIndex"))
                    leaf = &current_character;
                else
                    leaf = layout_leaf(lf->field, lf->klass, lf->index);
                if (!leaf) continue;
                leaf->off = lf->offset;
                leaf->size = lf->size;
                ++n;
            }
            for (k = 0; k < QA_CLASSES && !bad; ++k) {
                const qa_leaf_t *leaf = (const qa_leaf_t *)&layout[k];
                size_t i, count = sizeof(layout[k]) / sizeof(qa_leaf_t);
                for (i = 0; i < count; ++i)
                    if (!leaf[i].size) ++bad;
            }
            if (!current_character.size) ++bad;
            layout_ok = !bad;
            loaded_native = 1;
            Com_Printf(CON_CHANNEL_SERVER, "3.19 loadout: native mp/playerdata.def class layout (%d leaves%s)\n",
                       n, layout_ok ? "" : ", INCOMPLETE");
            return layout_ok;
        }
    }
    cv = Cvar_FindVar("codol_qaClassLayoutPath");
    if (!cv || !cv->string[0]) return 0;
    if (!strcmp(cv->string, layout_path)) return layout_ok;
    Q_strncpyz(layout_path, cv->string, sizeof(layout_path));
    layout_ok = 0;
    memset(layout, 0, sizeof(layout));
    memset(pick10, 0, sizeof(pick10));
    memset(&current_character, 0, sizeof(current_character));
    if (!(f = fopen(layout_path, "rb"))) {
        Com_PrintWarning(CON_CHANNEL_SERVER, "QA loadout: cannot open codol_qaClassLayoutPath %s\n", layout_path);
        return 0;
    }
    while (fgets(line, sizeof(line), f)) {
        char field[64];
        int klass, index, off, size, bit = -1;
        qa_leaf_t *leaf;
        if (line[0] == '#' || sscanf(line, "%63s %d %d %d %d %d", field, &klass, &index, &off, &size, &bit) < 5)
            continue;
        if (klass >= 0 && klass < QA_CLASSES && !strcmp(field, "swordWpn")) {
            /* 3.19's class melee weapon (item id + 1), optional like the Pick 10 leaves */
            if (size == 4 && off >= 0 && off + 4 <= QA_PD_SIZE) { pick10[klass].sword.off = off; pick10[klass].sword.size = 4; }
            continue;
        }
        if (klass >= 0 && klass < QA_CLASSES && (!strcmp(field, "wildcards") || !strcmp(field, "lethalDoubleAmmo") ||
                                                 !strcmp(field, "tacticalDoubleAmmo"))) {
            qa_leaf_t *p = !strcmp(field, "wildcards") ? (index >= 0 && index < QA_WILDCARDS ?
                                                          &pick10[klass].wildcards[index] : NULL)
                           : field[0] == 'l' ? &pick10[klass].lethal_double : &pick10[klass].tactical_double;
            if (!p) continue;
            /* a bool: byte offset, size 1, bit 0-7 in a sixth column; kept as one bit offset with size -1 */
            if (field[0] != 'w' && size == 1 && bit >= 0 && bit < 8 && off >= 0 && off < QA_PD_SIZE) {
                p->off = off * 8 + bit;
                p->size = -1;
            } else if (field[0] == 'w' && size == 4 && off >= 0 && off + 4 <= QA_PD_SIZE) { p->off = off; p->size = 4; }
            continue;
        }
        if (off < 0 || (size != 1 && size != 2 && size != 4) || off + size > QA_PD_SIZE) { ++bad; continue; }
        if (klass == -1 && !strcmp(field, "currentCharacterIndex")) leaf = &current_character;
        else leaf = layout_leaf(field, klass, index);
        if (!leaf) continue;
        leaf->off = off;
        leaf->size = size;
        ++n;
    }
    fclose(f);
    /* every leaf the reader uses must be described */
    for (k = 0; k < QA_CLASSES && !bad; ++k) {
        const qa_leaf_t *leaf = (const qa_leaf_t *)&layout[k];
        size_t i, count = sizeof(layout[k]) / sizeof(qa_leaf_t);
        for (i = 0; i < count; ++i)
            if (!leaf[i].size) ++bad;
    }
    if (!current_character.size) ++bad;
    layout_ok = !bad;
    Com_Printf(CON_CHANNEL_SERVER, "QA loadout: class layout %s: %d leaves%s\n", layout_path, n,
               layout_ok ? "" : ", INCOMPLETE (QA classes not used)");
    return layout_ok;
}

static int item_cmp(const void *a, const void *b)
{
    int x = ((const qa_item_t *)a)->id, y = ((const qa_item_t *)b)->id;
    return x < y ? -1 : x > y;
}

/* codol_qaMarketplacePath: the QA client's mp/coMarketplaceItems.csv (id,name,type,...). */
static int load_items(void)
{
    static int loaded_native;
    const cvar_t *cv;
    FILE *f;
    char line[1024];
    int cap = 0, i;
    if (loaded_native)
        return qa_item_count > 0;
    if (V461_TablesIsLoaded() || V461_TablesBuild()) {
        unsigned mcnt = V461_TablesMarketItemCount(), mi;
        if (mcnt > 0u) {
            qa_items = calloc(mcnt, sizeof(*qa_items));
            if (qa_items) {
                qa_item_count = 0;
                for (mi = 0; mi < mcnt; ++mi) {
                    int id = 0;
                    const char *nm = NULL;
                    uint8_t cat = 0xFFu;
                    char grp[8];
                    if (!V461_TablesMarketItemAt(mi, &id, &nm, &cat, grp) || id <= 0 || !nm || !nm[0])
                        continue;
                    qa_items[qa_item_count].id = id;
                    qa_items[qa_item_count].weapon = (cat == 0u);
                    qa_items[qa_item_count].equipment = (cat == 5u);
                    qa_items[qa_item_count].part = (cat == 3u);
                    qa_items[qa_item_count].perk = (cat == 4u);
                    qa_items[qa_item_count].streak = (cat == 6u);
                    Q_strncpyz(qa_items[qa_item_count].group, grp, sizeof(qa_items[0].group));
                    qa_items[qa_item_count].qa_mounted = 0;
                    qa_items[qa_item_count].name = strdup(nm);
                    if (qa_items[qa_item_count].name)
                        ++qa_item_count;
                }
                qsort(qa_items, (size_t)qa_item_count, sizeof(*qa_items), item_cmp);
                loaded_native = 1;
                Com_Printf(CON_CHANNEL_SERVER, "3.19 loadout: %d native marketplace items loaded\n", qa_item_count);
                return qa_item_count > 0;
            }
        }
    }
    cv = Cvar_FindVar("codol_qaMarketplacePath");
    if (!cv || !cv->string[0]) return 0;
    if (!strcmp(cv->string, items_path)) return qa_item_count > 0;
    Q_strncpyz(items_path, cv->string, sizeof(items_path));
    for (i = 0; i < qa_item_count; ++i) free(qa_items[i].name);
    free(qa_items);
    qa_items = NULL;
    qa_item_count = 0;
    if (!(f = fopen(items_path, "rb"))) {
        Com_PrintWarning(CON_CHANNEL_SERVER, "QA loadout: cannot open codol_qaMarketplacePath %s\n", items_path);
        return 0;
    }
    while (fgets(line, sizeof(line), f)) {
        char *name, *type, *group, *end;
        long id = strtol(line, &end, 10);
        if (end == line || *end != ',' || id <= 0) continue;
        name = end + 1;
        type = strchr(name, ',');
        if (!type || type == name) continue;
        *type++ = 0;
        if (qa_item_count == cap) {
            qa_item_t *grown;
            cap = cap ? cap * 2 : 4096;
            grown = realloc(qa_items, (size_t)cap * sizeof(*qa_items));
            if (!grown) break;
            qa_items = grown;
        }
        qa_items[qa_item_count].id = (int)id;
        qa_items[qa_item_count].weapon = !strncmp(type, "wea", 3);
        qa_items[qa_item_count].equipment = !strncmp(type, "equ", 3);
        qa_items[qa_item_count].part = !strncmp(type, "cat", 3);
        qa_items[qa_item_count].perk = !strncmp(type, "per", 3);
        qa_items[qa_item_count].streak = !strncmp(type, "kis", 3);
        qa_items[qa_item_count].group[0] = 0;
        group = strchr(type, ',');
        if (group) {
            size_t n = strcspn(++group, ",\r\n");
            if (n >= sizeof(qa_items[0].group)) n = sizeof(qa_items[0].group) - 1;
            memcpy(qa_items[qa_item_count].group, group, n);
            qa_items[qa_item_count].group[n] = 0;
        }
        qa_items[qa_item_count].qa_mounted = 0;
        qa_items[qa_item_count].name = strdup(name);
        if (qa_items[qa_item_count].name) ++qa_item_count;
    }
    fclose(f);
    qsort(qa_items, (size_t)qa_item_count, sizeof(*qa_items), item_cmp);
    Com_Printf(CON_CHANNEL_SERVER, "QA loadout: %d QA marketplace items from %s\n", qa_item_count, items_path);
    return qa_item_count > 0;
}

static const qa_item_t *qa_item(int id)
{
    qa_item_t key;
    key.id = id;
    return qa_items ? bsearch(&key, qa_items, (size_t)qa_item_count, sizeof(*qa_items), item_cmp) : NULL;
}

/* C1 id for a marketplace name; C1's lookups take the last matching row. 0 = none. */
static int c1_id(const char *name)
{
    const codol_engine_table_t *market = NULL;
    int r, found = 0;
    if (CODOL_LoadEngineStringTable(C1_MARKETPLACE, &market) != 1 || !market || market->columnCount < 2 ||
        (market->rowCount && !market->values))
        return 0;
    for (r = 0; r < market->rowCount; ++r) {
        const char *const *cells = market->values + (size_t)r * market->columnCount;
        if (cells[0] && cells[1] && !strcmp(cells[1], name)) found = atoi(cells[0]);
    }
    return found > 0 ? found : 0;
}

static int qa_mounted_weapon(qa_item_t *item);

/* codol_qaStandInPath: "qaname<TAB>c1name", the C1 gun played for a QA weapon with no C1 row; its C1 id, or
 * CODOL_QA_ITEM_BASE + the stand-in's QA id when only a mounted QA zone defines it; 0 = none */
static int standin_id(const char *name)
{
    const cvar_t *path = Cvar_FindVar("codol_qaStandInPath");
    FILE *f;
    char line[256];
    int id = 0;
    if (!path || !path->string[0] || !(f = fopen(path->string, "rb"))) return 0;
    while (!id && fgets(line, sizeof(line), f)) {
        char *tab = strchr(line, '\t'), *end;
        if (!tab || line[0] == '#') continue;
        *tab++ = 0;
        if ((end = strpbrk(tab, "\t\r\n")) != NULL) *end = 0;
        if (!Q_stricmp(line, name)) {
            int i;
            id = c1_id(tab);
            /* a stand-in C1 lacks (katana_mp, crossbow_mp): its QA definition, when a mounted QA zone has one */
            for (i = 0; !id && i < qa_item_count; ++i)
                if (qa_items[i].weapon && qa_items[i].name && !Q_stricmp(qa_items[i].name, tab) &&
                    qa_mounted_weapon(&qa_items[i]))
                    id = CODOL_QA_ITEM_BASE + qa_items[i].id;
            if (!id) break;
        }
    }
    fclose(f);
    return id;
}

static int warned(const char *name)
{
    static char seen[64][48];
    static int count;
    int i;
    for (i = 0; i < count; ++i)
        if (!strcmp(seen[i], name)) return 1;
    if (count < 64) Q_strncpyz(seen[count++], name, sizeof(seen[0]));
    return 0;
}

/* Whether a mounted QA/3.19 zone or engine table defines this weapon (checked once per item). */
static int qa_mounted_weapon(qa_item_t *item)
{
    extern int BG_FindWeaponIndexForName(const char *name);
    static codol_qa_mounted_weapon_t probe;
    if (!item->qa_mounted) {
        if (BG_FindWeaponIndexForName(item->name) > 0 || CODOL_LoadMountedQAWeapon(item->name, &probe) == 1)
            item->qa_mounted = 1;
        else
            item->qa_mounted = -1;
    }
    return item->qa_mounted > 0;
}

/* Resolve a 3.19 perk's slot group ("pk1"/"pk2"/"pk3"/"des") from mp/coPerkStatsTable.csv
 * when the binary marketplace entry has no group string. */
static const char *qa_perk_group(const char *name)
{
    const codol_engine_table_t *t = NULL;
    int r;
    if (!name || !name[0]) return NULL;
    if (CODOL_LoadEngineStringTable("mp/coPerkStatsTable.csv", &t) != 1 || !t || !t->values || t->columnCount < 6)
        return NULL;
    for (r = 0; r < t->rowCount; ++r) {
        const char *const *cells = t->values + (size_t)r * t->columnCount;
        if (!cells[1] || Q_stricmp(cells[1], name)) continue;
        if (!cells[5]) return NULL;
        if (!Q_stricmp(cells[5], "perk1")) return "pk1";
        if (!Q_stricmp(cells[5], "perk2")) return "pk2";
        if (!Q_stricmp(cells[5], "perk3")) return "pk3";
        if (!Q_stricmp(cells[5], "deathstreak")) return "des";
        return NULL;
    }
    return NULL;
}

const char *CODOL_QALoadoutItemName(int item)
{
    const qa_item_t *entry;
    if (item < CODOL_QA_ITEM_BASE || !load_items() || !(entry = qa_item(item - CODOL_QA_ITEM_BASE)) ||
        (!entry->weapon && !entry->equipment && !entry->streak && !entry->perk))
        return NULL;
    return entry->name;
}

int CODOL_QALoadoutItemType(int item, const char **type, const char **group)
{
    const qa_item_t *entry;
    const char *grp;
    if (item < CODOL_QA_ITEM_BASE || !load_items() || !(entry = qa_item(item - CODOL_QA_ITEM_BASE)) ||
        (!entry->weapon && !entry->equipment && !entry->streak && !entry->perk))
        return 0;
    grp = entry->group[0] ? entry->group : (entry->perk ? qa_perk_group(entry->name) : NULL);
    if (type) *type = entry->streak ? "kis" : entry->equipment ? "equ" :
                      entry->perk ? (grp && !strcmp(grp, "des") ? "des" : "per") : "wea";
    if (group) *group = grp;
    return 1;
}

/* QA marketplace id -> C1 id, or CODOL_QA_ITEM_BASE + QA id for a mounted QA-only weapon; -1 for empty or unknown. */
static int translate(int qa)
{
    const qa_item_t *item;
    char base[64];
    int id;
    size_t len;
    if (qa <= 0) return -1;
    if (!(item = qa_item(qa))) {
        Com_sprintf(base, sizeof(base), "#%d", qa);
        if (!warned(base)) Com_PrintWarning(CON_CHANNEL_SERVER, "QA loadout: item %d is not in the QA table\n", qa);
        return -1;
    }
    if ((id = c1_id(item->name))) return id;
    /* A weapon or equipment only QA/3.19 ships (csg12ss_mp, holiday grenades, or specialty_* equipment like
     * tactical insertion / blast shield), defined by a mounted zone: give it by its own name. */
    if ((item->weapon || item->equipment) &&
        (qa_mounted_weapon((qa_item_t *)item) || (item->equipment && !Q_strncmp(item->name, "specialty_", 10)))) {
        if (!warned(item->name))
            Com_Printf(CON_CHANNEL_SERVER, "QA loadout: %s has no C1 row; giving the QA definition\n", item->name);
        return CODOL_QA_ITEM_BASE + qa;
    }
    /* A 3.19 perk kept by its own name on 3.19-only servers (no C1 marketplace table). */
    if (item->perk) {
        return CODOL_QA_ITEM_BASE + qa;
    }
    /* A killstreak reward only 3.19 ships (missile_drone, juggernaut): kept by its own name, the way a QA-only weapon is;
     * the scripts look it up in the killstreak table by that name. */
    if (item->streak) {
        if (!warned(item->name))
            Com_Printf(CON_CHANNEL_SERVER, "QA loadout: killstreak %s has no C1 row; kept by its own name\n", item->name);
        return CODOL_QA_ITEM_BASE + qa;
    }
    /* A gun the QA client defines from 3.19 (honeybadger_mp): the C1 gun codol_qaStandInPath names for it. */
    if (item->weapon && (id = standin_id(item->name))) {
        if (!warned(item->name))
            Com_Printf(CON_CHANNEL_SERVER, "QA loadout: %s has no C1 row; played as its stand-in\n", item->name);
        return id;
    }
    /* A QA-only variant of a C1 gun (tar21se_mp, ak47t2_mp, ...): the longest C1 base its name starts with. */
    len = strlen(item->name);
    if (item->weapon && len > 3 && len < sizeof(base) && !strcmp(item->name + len - 3, "_mp")) {
        size_t stem;
        for (stem = len - 4; stem >= 2; --stem) {
            memcpy(base, item->name, stem);
            strcpy(base + stem, "_mp");
            if ((id = c1_id(base))) {
                if (!warned(item->name))
                    Com_Printf(CON_CHANNEL_SERVER, "QA loadout: %s has no C1 row; using %s\n", item->name, base);
                return id;
            }
        }
    }
    if (!warned(item->name))
        Com_PrintWarning(CON_CHANNEL_SERVER, "QA loadout: %s (QA %d) has no C1 row; slot left empty\n",
                         item->name, qa);
    return -1;
}

static int read_leaf(const uint8_t *pd, qa_leaf_t leaf)
{
    const uint8_t *p = pd + (leaf.size < 0 ? leaf.off / 8 : leaf.off);
    if (leaf.size == 0) return 0;
    if (leaf.size < 0) return (p[0] >> (leaf.off & 7)) & 1;
    if (leaf.size == 1) return p[0];
    if (leaf.size == 2) return (int)(int16_t)(uint16_t)(p[0] | p[1] << 8);
    return (int)((uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24);
}

/* the client's decoded playerdata, rebuilt when a new upload arrives */
static const uint8_t *client_playerdata(unsigned client)
{
    const uint8_t *raw;
    uint8_t *decoded = NULL;
    size_t size = 0, length = 0;
    if (client >= QA_CLIENTS || !(raw = CODOL_ClientStatsQaRaw(client, &size)) || !size) return NULL;
    if (cache[client].valid && cache[client].raw_size == size && !memcmp(cache[client].raw, raw, size))
        return cache[client].pd;
    cache[client].valid = 0;
    free(cache[client].raw);
    cache[client].raw = NULL;
    if (!CODOL_Inflate(raw, size, &decoded, &length, CODOL_STATS_SIZE, 0) || length != CODOL_STATS_SIZE) {
        free(decoded);
        Com_PrintWarning(CON_CHANNEL_SERVER, "QA loadout: client %u upload does not inflate to %u bytes\n", client,
                         CODOL_STATS_SIZE);
        return NULL;
    }
    memcpy(cache[client].pd, decoded + 4, QA_PD_SIZE);
    free(decoded);
    if (!(cache[client].raw = malloc(size))) return NULL;
    memcpy(cache[client].raw, raw, size);
    cache[client].raw_size = size;
    cache[client].valid = 1;
    return cache[client].pd;
}

int CODOL_QAProfileLoadout(unsigned client, unsigned class_index, codol_profile_loadout_t *out)
{
    const qa_class_layout_t *c;
    const uint8_t *pd;
    codol_profile_loadout_t next;
    int character, klass;
    unsigned w, i;
    static int reported[QA_CLIENTS];
    if (!out || class_index >= QA_PACKS || !(pd = client_playerdata(client))) return 0;
    if (!load_layout() || !load_items()) return 0;
    character = read_leaf(pd, current_character);
    if (character < 0 || character >= QA_CHARACTERS) return 0;
    klass = QA_PACKS * character + (int)class_index;
    c = &layout[klass];
    memset(&next, 0, sizeof(next));
    for (w = 0; w < CODOL_LOADOUT_WEAPONS; ++w) {
        int raw = read_leaf(pd, c->base[w]);
        const qa_item_t *base_item = raw > 0 ? qa_item(raw) : NULL;
        next.base[w] = translate(raw);
        /* a skin with no C1 row and no mounted QA definition, played as the C1 gun its name starts with */
        if (base_item && base_item->weapon && next.base[w] > 0 && next.base[w] < CODOL_QA_ITEM_BASE &&
            !c1_id(base_item->name))
            next.qa_skin[w] = raw;
        /* a 3.19 gun whose stand-in is another QA definition (bow_mp on crossbow_mp): shown as itself too */
        if (base_item && base_item->weapon && next.base[w] >= CODOL_QA_ITEM_BASE &&
            next.base[w] != CODOL_QA_ITEM_BASE + raw)
            next.qa_skin[w] = raw;
        for (i = 0; i < CODOL_LOADOUT_ATTACHMENTS; ++i) {
            int id = i < QA_ATTACH ? read_leaf(pd, c->attach[w][i]) : 0;
            const qa_item_t *item = id > 0 ? qa_item(id) : NULL;
            /* the akimbo part has no C1 row: kept aside, not translated (see CODOL_QASetPlayerAkimbo) */
            if (item && !Q_strncmp(item->name, "cqc_akimbo", 10)) {
                next.qa_akimbo[w] = id;
                next.attachments[w][i] = -1;
                continue;
            }
            /* a camo item among the attachment slots is handled below as qa_camo */
            if (item && !Q_strncmp(item->name, "cam_", 4)) {
                next.attachments[w][i] = -1;
                continue;
            }
            /* Keep raw 3.19 marketplace attachment ids so 3.19 weapons compose natively with them. */
            if (item && item->name && item->name[0]) {
                next.qa_attach[w][i] = id;
            }
            next.attachments[w][i] = (i < QA_ATTACH && next.base[w] < CODOL_QA_ITEM_BASE) ? translate(id) : -1;
        }
        /* a camo item among the attachment slots is the weapon's camo index, not an attachment */
        for (i = 0; i < QA_ATTACH && !next.qa_camo[w]; ++i) {
            int id = read_leaf(pd, c->attach[w][i]);
            const qa_item_t *item = id > 0 && load_items() ? qa_item(id) : NULL;
            if (item) next.qa_camo[w] = (int)CODOL_QACamoIndex(item->name);
        }
    }
    /* stored value = item id + 1, 0 = empty, as in C1 */
    next.deathstreak = translate(read_leaf(pd, c->deathstreak) - 1);
    next.lethal = translate(read_leaf(pd, c->lethal) - 1);
    next.tactical = translate(read_leaf(pd, c->tactical) - 1);
    next.special = translate(read_leaf(pd, c->special) - 1);
    next.melee = translate(read_leaf(pd, c->melee) - 1);
    /* A 3.19 combat knife (mel_tarantula, knifesnake_mp) has no C1 row and no weapon definition: it is only a row of
     * mp/coKnifeStatsTable.csv. Kept by its own name like a QA-only item, so codol_setMeleeKnife can find the row. */
    if (next.melee < 0 && read_leaf(pd, c->melee) > 1 && qa_item(read_leaf(pd, c->melee) - 1))
        next.melee = CODOL_QA_ITEM_BASE + read_leaf(pd, c->melee) - 1;
    if (client < QA_CLIENTS && reported[client] != klass + 1) {
        /* the combat knife (meleeWpn, item id + 1): codol_setMeleeKnife turns it into a knife-table row */
        const qa_item_t *item = qa_item(read_leaf(pd, c->melee) - 1);
        Com_Printf(CON_CHANNEL_SERVER, "QA loadout: client %u knife stored %d = %s -> server id %d\n", client,
                   read_leaf(pd, c->melee), item ? item->name : "-", next.melee);
    }
    for (i = 0; i < CODOL_LOADOUT_PERKS; ++i)
        next.perks[i] = i < QA_PERKS ? translate(read_leaf(pd, c->perks[i]) - 1) : -1;
    {
        /* Pick 10 wildcards (3.19 / QA): perks[0..2] are the red / green / blue perk, perks[3..5] a second perk
         * that Perk Greed of its colour allows; Danger Close a second lethal, Tactician a second tactical. Each
         * extra counts only with its wildcard equipped: the menu leaves a double-ammo bit set when the card is
         * taken off (2026-11-18 upload: tacticalDoubleAmmo on with no Tactician). */
        const qa_pick10_layout_t *p = &pick10[klass];
        int greed[3] = {0, 0, 0}, danger = 0, tactician = 0;
        for (i = 0; i < QA_WILDCARDS; ++i) {
            const qa_item_t *item = p->wildcards[i].size ? qa_item(read_leaf(pd, p->wildcards[i]) - 1) : NULL;
            if (!item) continue;
            if (!strcmp(item->name, "wild_perk1_greed")) greed[0] = 1;
            else if (!strcmp(item->name, "wild_perk2_greed")) greed[1] = 1;
            else if (!strcmp(item->name, "wild_perk3_greed")) greed[2] = 1;
            else if (!strcmp(item->name, "wild_danger_close")) danger = 1;
            else if (!strcmp(item->name, "wild_tactician")) tactician = 1;
        }
        for (i = 3; i < QA_PERKS && i < CODOL_LOADOUT_PERKS; ++i) {
            const qa_item_t *item = qa_item(read_leaf(pd, c->perks[i]) - 1);
            const char *grp = item ? (item->group[0] ? item->group : qa_perk_group(item->name)) : NULL;
            int colour = grp && grp[0] == 'p' && grp[1] == 'k' ? grp[2] - '1' : -1;
            if (colour < 0 || colour > 2 || !greed[colour]) next.perks[i] = -1;
        }
        next.lethal_double = danger && read_leaf(pd, p->lethal_double);
        next.tactical_double = tactician && read_leaf(pd, p->tactical_double);
        next.sword = p->sword.size && read_leaf(pd, p->sword) > 1 ? translate(read_leaf(pd, p->sword) - 1) : 0;
        if (client < QA_CLIENTS && reported[client] != klass + 1 && p->sword.size) {
            const qa_item_t *item = qa_item(read_leaf(pd, p->sword) - 1);
            Com_Printf(CON_CHANNEL_SERVER, "QA loadout: client %u melee weapon stored %d = %s -> server id %d\n", client,
                       read_leaf(pd, p->sword), item ? item->name : "-", next.sword);
        }
        if (client < QA_CLIENTS && reported[client] != klass + 1)
            Com_Printf(CON_CHANNEL_SERVER, "QA loadout: client %u pick 10: greed %d%d%d, extra perks %d %d %d, "
                       "second lethal %d, second tactical %d\n", client, greed[0], greed[1], greed[2], next.perks[3],
                       next.perks[4], next.perks[5], next.lethal_double, next.tactical_double);
    }
    for (i = 0; i < CODOL_LOADOUT_KILLSTREAKS; ++i)
        next.killstreaks[i] = i < QA_STREAKS ? translate(read_leaf(pd, c->streaks[i]) - 1) : -1;
    {
        /* 3.19's class editor keeps the three killstreaks in the class record of the class number itself
         * (weaponClasses[0..4]), not in the operator's record (weaponClasses[5 * operator + n]) that the weapons are
         * read from: a 2026-11-20 profile has classes 0..2 = uav, predator_missile, helicopter and the operator 11
         * records all zero, so every slot read as none. The operator's record is tried first and kept when it names any.
         * (The slots line up with QA's layout; the profile file's own offsets are 4 higher, its 4-byte prefix.) */
        int any = 0;
        for (i = 0; i < CODOL_LOADOUT_KILLSTREAKS; ++i) if (next.killstreaks[i] > 0) any = 1;
        if (!any) {
            const qa_class_layout_t *k = &layout[class_index];
            for (i = 0; i < CODOL_LOADOUT_KILLSTREAKS; ++i)
                next.killstreaks[i] = i < QA_STREAKS ? translate(read_leaf(pd, k->streaks[i]) - 1) : -1;
        }
    }
    if (client < QA_CLIENTS && reported[client] != klass + 1) {
        reported[client] = klass + 1;
        Com_Printf(CON_CHANNEL_SERVER, "QA loadout: client %u uses its own class (operator %d, pack %u = "
                   "weaponClasses[%d]): primary C1 %d, secondary C1 %d\n", client, character, class_index + 1, klass,
                   next.base[0], next.base[1]);
        /* the class's raw QA items, so an attachment, reticle or camo slot can be told apart */
        for (w = 0; w < 2; ++w) {
            char line[512];
            size_t len = 0;
            for (i = 0; i < QA_ATTACH; ++i) {
                int id = read_leaf(pd, c->attach[w][i]);
                const qa_item_t *item = id > 0 ? qa_item(id) : NULL;
                int n = Com_sprintf(line + len, sizeof(line) - len, " [%u] %d %s", i, id, item ? item->name : "-");
                if (n > 0) len += (size_t)n;
            }
            Com_Printf(CON_CHANNEL_SERVER, "QA loadout: client %u %s attach:%s\n", client, w ? "secondary" : "primary",
                       line);
        }
        {
            /* equipment as stored (item id + 1) and what it became, to find where a 3.19 lethal / tactical goes
             * wrong (the claymore of a 3.19 class came out as a throwing knife, 2026-11-17) */
            static const char *const label[3] = {"lethal", "tactical", "special"};
            const int raw[3] = {read_leaf(pd, c->lethal), read_leaf(pd, c->tactical), read_leaf(pd, c->special)};
            const int got[3] = {next.lethal, next.tactical, next.special};
            unsigned k;
            for (k = 0; k < 3; ++k) {
                const qa_item_t *item = raw[k] > 1 ? qa_item(raw[k] - 1) : NULL;
                Com_Printf(CON_CHANNEL_SERVER, "QA loadout: client %u %s stored %d = item %d %s -> server id %d%s\n",
                           client, label[k], raw[k], raw[k] - 1, item ? item->name : "-", got[k],
                           got[k] >= CODOL_QA_ITEM_BASE ? " (QA definition)" : "");
            }
        }
    }
    *out = next;
    return 1;
}

const char *CODOL_QAItemName(int qa_id)
{
    const qa_item_t *item = qa_id > 0 && load_items() ? qa_item(qa_id) : NULL;
    return item ? item->name : NULL;
}

int CODOL_319PrecomposeGun(const char *gun, const char *akimbo_part);   /* codol_qa_inventory.c */
int CODOL_319PrecomposeGunEx(const char *gun, const char *const *attach_names, unsigned nattach,
                             unsigned camo, const char *akimbo_part);   /* codol_qa_inventory.c */
unsigned CODOL_319ComposedCount(void);                                  /* codol_319_csmap.c */

/* The guns of a 3.19 player's classes (the current operator's five packs, primary and secondary), named to the
 * clients as soon as the profile upload is complete, which is before the gamestate goes out. A gun composed only at
 * the spawn that first holds it went out under its plain number, which has no model, for a second or more
 * (CODOL_319PrecomposeGun). The names are the ones codol_getLoadoutWeapon gives: the QA definition's own name, or
 * the C1 gun the item translates to; a class gun this misses is composed at its first spawn, as before.
 * codol_319PrecomposeClasses 0 turns it off. The composed table (400) lives across maps, so the last quarter is
 * left to guns that are actually held. */
#define PRECOMPOSE_ROOM 300u
void CODOL_319PrecomposeClientClasses(unsigned client)
{
    const cvar_t *flag = Cvar_FindVar("codol_319PrecomposeClasses");
    const uint8_t *pd;
    int character;
    unsigned pack, w, i, guns = 0, before;
    if (flag && flag->string && flag->string[0] && !flag->integer) return;
    if (!(pd = client_playerdata(client)) || !load_layout() || !load_items()) return;
    character = read_leaf(pd, current_character);
    if (character < 0 || character >= QA_CHARACTERS) return;
    before = CODOL_319ComposedCount();
    for (pack = 0; pack < QA_PACKS; ++pack) {
        int klass = QA_PACKS * character + (int)pack;
        const qa_class_layout_t *c = &layout[klass];
        const qa_pick10_layout_t *p = &pick10[klass];
        for (w = 0; w < 2 && w < CODOL_LOADOUT_WEAPONS; ++w) {
            int raw = read_leaf(pd, c->base[w]), id;
            const char *name = NULL, *akimbo = NULL;
            const char *attach_names[QA_ATTACH];
            unsigned nattach = 0, camo = 0;
            if (raw <= 0 || (id = translate(raw)) <= 0) continue;
            if (CODOL_LoadoutItemName(id, &name, NULL, NULL) != 1 || !name || !name[0]) continue;
            for (i = 0; i < QA_ATTACH; ++i) {
                int part = read_leaf(pd, c->attach[w][i]);
                const qa_item_t *item = part > 0 ? qa_item(part) : NULL;
                if (!item || !item->name || !item->name[0]) continue;
                if (!Q_strncmp(item->name, "cqc_akimbo", 10)) {
                    if (!akimbo) akimbo = item->name;
                } else if (!Q_strncmp(item->name, "cam_", 4)) {
                    if (!camo) camo = CODOL_QACamoIndex(item->name);
                } else if (nattach < QA_ATTACH) {
                    attach_names[nattach++] = item->name;
                }
            }
            if (CODOL_319ComposedCount() >= PRECOMPOSE_ROOM) {
                Com_Printf(CON_CHANNEL_SERVER, "3.19 precompose: client %u stopped, %u composed weapons already\n",
                           client, CODOL_319ComposedCount());
                return;
            }
            if (CODOL_319PrecomposeGunEx(name, attach_names, nattach, camo, akimbo) > 0) ++guns;
        }
        /* Precompose the class's 3.19 melee weapon (swordWpn) too so it does not spawn
         * under a model-less plain id while waiting for mid-match reliable ack. */
        if (p->sword.size) {
            int sraw = read_leaf(pd, p->sword), sid;
            const char *sname = NULL;
            if (sraw > 1 && (sid = translate(sraw - 1)) > 0 &&
                CODOL_LoadoutItemName(sid, &sname, NULL, NULL) == 1 && sname && sname[0]) {
                if (CODOL_319ComposedCount() >= PRECOMPOSE_ROOM) {
                    Com_Printf(CON_CHANNEL_SERVER, "3.19 precompose: client %u stopped, %u composed weapons already\n",
                               client, CODOL_319ComposedCount());
                    return;
                }
                if (CODOL_319PrecomposeGun(sname, NULL) > 0) ++guns;
            }
        }
    }
    Com_Printf(CON_CHANNEL_SERVER, "3.19 precompose: client %u, %u class gun(s) named ahead of the first spawn "
               "(%u new slot(s))\n", client, guns, CODOL_319ComposedCount() - before);
}

/* ---- QA akimbo, per player (codol_qa_loadout.h) ---- */
#define QA_AKIMBO_CLIENTS 64
static struct {
    char weapon[2][256];  /* the name the loadout gave, as the definition's szInternalName */
    char part[2][48];     /* cqc_akimbo<gun> */
} qa_akimbo[QA_AKIMBO_CLIENTS];

static int qa_player_dual_wield(int client, unsigned weapon)
{
    return CODOL_QAPlayerAkimboPart(client, weapon) != NULL;
}

void CODOL_QASetPlayerAkimbo(unsigned client, unsigned slot, const char *weapon, const char *part)
{
    static int resolver_set;
    int changed;
    if (!resolver_set) {
        CODOL_SetPlayerDualWieldResolver(qa_player_dual_wield);
        resolver_set = 1;
    }
    if (client >= QA_AKIMBO_CLIENTS || slot > 1) return;
    if (!weapon || !*weapon || !part || !*part) {
        qa_akimbo[client].weapon[slot][0] = qa_akimbo[client].part[slot][0] = 0;
        return;
    }
    changed = Q_stricmp(qa_akimbo[client].weapon[slot], weapon) || Q_stricmp(qa_akimbo[client].part[slot], part);
    Q_strncpyz(qa_akimbo[client].weapon[slot], weapon, sizeof(qa_akimbo[0].weapon[0]));
    Q_strncpyz(qa_akimbo[client].part[slot], part, sizeof(qa_akimbo[0].part[0]));
    if (changed)
        Com_Printf(CON_CHANNEL_SERVER, "QA akimbo: client %u %s %s with %s\n", client, slot ? "secondary" : "primary",
                   weapon, part);
}

const char *CODOL_QAPlayerAkimboPart(int client, unsigned engine)
{
    const struct WeaponDef *def;
    unsigned s;
    if (client < 0 || client >= QA_AKIMBO_CLIENTS || !engine || (int)engine >= BG_GetNumWeapons()) return NULL;
    if (!qa_akimbo[client].weapon[0][0] && !qa_akimbo[client].weapon[1][0]) return NULL;
    def = BG_GetWeaponDef((int)engine);
    if (!def || !def->szInternalName) return NULL;
    for (s = 0; s < 2; ++s)
        if (qa_akimbo[client].weapon[s][0] && !Q_stricmp(qa_akimbo[client].weapon[s], def->szInternalName))
            return qa_akimbo[client].part[s];
    return NULL;
}

/* ---- 3.19 per-player weapon attachments & camo (codol_qa_loadout.h) ---- */
static unsigned qa_attach_gen = 1u;
static struct {
    char weapon[2][256];
    char parts[2][QA_ATTACH][64];
    unsigned count[2];
    unsigned camo[2];
} qa_attach_state[QA_AKIMBO_CLIENTS];

unsigned CODOL_QAAttachGeneration(void) { return qa_attach_gen; }

void CODOL_QASetPlayerAttachments(unsigned client, unsigned slot, const char *weapon,
                                  const char *const *parts, unsigned count, unsigned camo)
{
    unsigned i, n = 0;
    if (client >= QA_AKIMBO_CLIENTS || slot > 1) return;
    ++qa_attach_gen;
    if (!weapon || !*weapon || (!count && !camo)) {
        qa_attach_state[client].weapon[slot][0] = 0;
        qa_attach_state[client].count[slot] = 0;
        qa_attach_state[client].camo[slot] = 0;
        return;
    }
    Q_strncpyz(qa_attach_state[client].weapon[slot], weapon, sizeof(qa_attach_state[0].weapon[0]));
    qa_attach_state[client].camo[slot] = camo;
    if (parts) {
        for (i = 0; i < count && n < QA_ATTACH; ++i) {
            if (!parts[i] || !parts[i][0]) continue;
            Q_strncpyz(qa_attach_state[client].parts[slot][n], parts[i],
                       sizeof(qa_attach_state[0].parts[0][0]));
            ++n;
        }
    }
    qa_attach_state[client].count[slot] = n;
}

int CODOL_QAPlayerAttachments(int client, unsigned engine, const char **out_parts,
                              unsigned max_parts, unsigned *out_count, unsigned *out_camo)
{
    const struct WeaponDef *def;
    unsigned s, i, n;
    if (out_count) *out_count = 0;
    if (out_camo) *out_camo = 0;
    if (client < 0 || client >= QA_AKIMBO_CLIENTS || !engine || (int)engine >= BG_GetNumWeapons()) return 0;
    if (!qa_attach_state[client].weapon[0][0] && !qa_attach_state[client].weapon[1][0]) return 0;
    def = BG_GetWeaponDef((int)engine);
    if (!def || !def->szInternalName) return 0;
    for (s = 0; s < 2; ++s) {
        if (!qa_attach_state[client].weapon[s][0] ||
            Q_stricmp(qa_attach_state[client].weapon[s], def->szInternalName))
            continue;
        n = qa_attach_state[client].count[s];
        if (out_parts) {
            if (n > max_parts) n = max_parts;
            for (i = 0; i < n; ++i) out_parts[i] = qa_attach_state[client].parts[s][i];
        }
        if (out_count) *out_count = n;
        if (out_camo) *out_camo = qa_attach_state[client].camo[s];
        return (n > 0 || qa_attach_state[client].camo[s] > 0) ? 1 : 0;
    }
    return 0;
}

/* ---- QA skins the server has no definition of, per player (codol_qa_loadout.h) ---- */
static struct {
    char weapon[2][256];  /* the definition the loadout gave (its C1 base, composed), as szInternalName */
    char skin[2][48];     /* the QA weapon the client shows */
} qa_skin[QA_AKIMBO_CLIENTS];

void CODOL_QASetPlayerSkin(unsigned client, unsigned slot, const char *weapon, const char *skin)
{
    if (client >= QA_AKIMBO_CLIENTS || slot > 1) return;
    if (!weapon || !*weapon || !skin || !*skin) {
        qa_skin[client].weapon[slot][0] = qa_skin[client].skin[slot][0] = 0;
        return;
    }
    if (Q_stricmp(qa_skin[client].weapon[slot], weapon) || Q_stricmp(qa_skin[client].skin[slot], skin))
        Com_Printf(CON_CHANNEL_SERVER, "QA skin: client %u %s %s shown as %s\n", client, slot ? "secondary" : "primary",
                   weapon, skin);
    Q_strncpyz(qa_skin[client].weapon[slot], weapon, sizeof(qa_skin[0].weapon[0]));
    Q_strncpyz(qa_skin[client].skin[slot], skin, sizeof(qa_skin[0].skin[0]));
}

const char *CODOL_QAPlayerSkin(int client, unsigned engine)
{
    const struct WeaponDef *def;
    unsigned s;
    if (client < 0 || client >= QA_AKIMBO_CLIENTS || !engine || (int)engine >= BG_GetNumWeapons()) return NULL;
    if (!qa_skin[client].weapon[0][0] && !qa_skin[client].weapon[1][0]) return NULL;
    def = BG_GetWeaponDef((int)engine);
    if (!def || !def->szInternalName) return NULL;
    for (s = 0; s < 2; ++s)
        if (qa_skin[client].weapon[s][0] && !Q_stricmp(qa_skin[client].weapon[s], def->szInternalName))
            return qa_skin[client].skin[s];
    return NULL;
}

/* ---- operators ----
 * QA keeps the operator of each of its 12 character slots in characterClasses[n].slots[0], a "cha_"
 * marketplace item (4 bytes at 3858 + 24 n; the array ends where currentCharacterIndex, 4146, starts).
 * Its parts are not in playerdata: the client fills them from the character's cloud-stored loadout
 * (0x2E16E50 + 76 n, sub_688BE0), so they come from codol_qaOperatorsPath instead (r1-mod
 * tools/data/gen_qa_operators.py: operator<TAB>gender m/f<TAB>skin<TAB>eleven part names or "-").
 * The client draws a player from eleven part keys in the order of QA off_CE410C (fpa boo fja han hea ves heg
 * elp knp eye bar). A part's key is its 1-based position among the marketplace's "cat" rows of its category:
 * sub_40CD60 walks the table in row order and numbers each category's parts. Each part is one of the
 * mp/coCharItems/<cat>.csv variants, tagged gender, faction and skin, and the client (0x40C980 -> 0x40C800)
 * draws only a variant whose tags cover the player's gender, faction and skin, so a skin no variant of a part
 * has hides that part: hea_chung exists only in "yel", and a "wht" player has no head. */
#define QA_CHARACTER_SLOTS  3858
#define QA_CHARACTER_STRIDE 24
static const char *const part_categories[11] = {"fpa", "boo", "fja", "han", "hea", "ves", "heg", "elp",
                                                 "knp", "eye", "bar"};
/* QA off_CE4880: the client field 19 skin index */
static const char *const skins[4] = {"wht", "yel", "blk", "cau"};

/* the key of part `name` in category c, 0 when the marketplace has no such part */
static uint16_t part_key(int c, const char *name)
{
    unsigned ordinal = 0;
    int i;
    for (i = 0; i < qa_item_count; ++i) {
        if (!qa_items[i].part || Q_stricmp(qa_items[i].group, part_categories[c])) continue;
        ++ordinal;
        if (!Q_stricmp(qa_items[i].name, name)) return (uint16_t)ordinal;
    }
    return 0;
}

int CODOL_QAOperatorAppearance(const char *operator_name, codol_qa_client_t *out)
{
    const cvar_t *cv = Cvar_FindVar("codol_qaOperatorsPath");
    char line[1024];
    FILE *f;
    int found = 0;
    if (!operator_name || !out || !cv || !cv->string[0] || !load_items()) return 0;
    if (!(f = fopen(cv->string, "rb"))) {
        Com_PrintWarning(CON_CHANNEL_SERVER, "QA loadout: cannot open codol_qaOperatorsPath %s\n", cv->string);
        return 0;
    }
    while (!found && fgets(line, sizeof(line), f)) {
        uint16_t keys[11] = {0};
        codol_qa_client_t look;
        char *field[14], *p = line;
        int n = 0, c, skin = 0;
        if (line[0] == '#') continue;
        while (n < 14 && (field[n] = strtok(n ? NULL : p, "\t\r\n"))) ++n;
        if (n != 14 || Q_stricmp(field[0], operator_name)) continue;
        while (skin < 4 && Q_stricmp(field[2], skins[skin])) ++skin;
        if (skin == 4) {
            Com_PrintWarning(CON_CHANNEL_SERVER, "QA loadout: operator %s: skin %s is not wht, yel, blk or cau\n",
                             operator_name, field[2]);
            skin = 0;
        }
        for (c = 0; c < 11; ++c)
            if (strcmp(field[3 + c], "-") && !(keys[c] = part_key(c, field[3 + c])))
                Com_PrintWarning(CON_CHANNEL_SERVER, "QA loadout: operator %s: no %s part %s\n", operator_name,
                                 part_categories[c], field[3 + c]);
        memset(&look, 0, sizeof(look));
        if (!CODOL_QAPackAppearance(keys, look.look)) break;
        memcpy(out->look, look.look, sizeof(out->look));
        out->appearance = 1;
        out->char_type = 1;
        out->gender = field[1][0] == 'f';
        out->skin = (uint8_t)skin;
        found = 1;
    }
    fclose(f);
    return found;
}

const char *CODOL_QAClientOperator(unsigned client)
{
    const uint8_t *pd;
    const qa_item_t *item;
    int character, id;
    if (!(pd = client_playerdata(client)) || !load_layout() || !load_items()) return NULL;
    character = read_leaf(pd, current_character);
    if (character < 0 || character >= QA_CHARACTERS) return NULL;
    id = read_leaf(pd, (qa_leaf_t){QA_CHARACTER_SLOTS + QA_CHARACTER_STRIDE * character, 4});
    item = id > 0 ? qa_item(id) : NULL;
    return item && !Q_stricmpn(item->name, "cha_", 4) ? item->name : NULL;
}

/* The selected character's nine slots (characterClasses[n].slots: 0 = the cha_ operator, 1..8 = worn customization
 * items, marketplace ids, 0 = empty): slots 0..5 at 3858 + 24n, 6..8 at 8509 + 12n (playerdata schema; checked on
 * uploads 2026-11-18: [545, 2137 ves_teddvbearCASH, 1927 fja_goose, 27202 heg_..., 19107 han_...]). 1 = read. */
int CODOL_QAClientCharacterSlots(unsigned client, int slots[9])
{
    const uint8_t *pd;
    int character, i;
    if (!slots || !(pd = client_playerdata(client)) || !load_layout()) return 0;
    character = read_leaf(pd, current_character);
    if (character < 0 || character >= QA_CHARACTERS) return 0;
    for (i = 0; i < 9; ++i) {
        int off = i < 6 ? QA_CHARACTER_SLOTS + QA_CHARACTER_STRIDE * character + 4 * i
                        : 8509 + 12 * character + 4 * (i - 6);
        slots[i] = read_leaf(pd, (qa_leaf_t){off, 4});
        if (slots[i] < 0 || slots[i] > 0xFFFF) slots[i] = 0;
    }
    return slots[0] > 0;
}

const char *CODOL_QAOperatorName(unsigned index)
{
    unsigned seen = 0;
    int i;
    if (!load_items()) return NULL;
    for (i = 0; i < qa_item_count; ++i)
        if (!Q_stricmpn(qa_items[i].name, "cha_", 4) && seen++ == index) return qa_items[i].name;
    return NULL;
}
