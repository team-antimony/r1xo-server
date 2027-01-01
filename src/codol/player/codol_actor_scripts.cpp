/* Original T5 aitype and species script loading/entry lifecycle.
 * Staged native implementation; no runtime script compilation or fake spawn.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
/* The retained headers declare C functions without linkage guards. */
extern "C" {
#include "codol_actor_scripts.h"
#include "codol_actor_lifecycle.h"
#include "codol_sv_state.h"
#include "codol_sentient.h"
#include "entity.h"
#include "cscr_stringlist.h"
#include "scr_vm.h"
#include "cm_public.h"
#include "qcommon.h"
#include <string.h>
#include <stdio.h>
}
#include "codol_dog_states.h"

/* --- the species table ---------------------------------------------------
 * See the long column note in codol_actor_scripts.h for where each constant
 * was measured. Adding a species is a row plus its scripts; nothing in the
 * actor path may test a species name again. */
static const codol_actor_species_t species_table[] = {
{
    /* name        */ "dog",
    /* animtree    */ "dog",
    /* treeSelector*/ 1,
    /* animlistMask*/ 0x02u,
    /* talkBit     */ 0x01u,
    /* category    */ "mp",
    /* classname   */ "actor_enemy_dog_mp",
    /* animscript  */ "maps/mp/animscripts/dog",
    /* perfectInfo */ 0,
    CODOL_DogStateIndex, CODOL_DogStateName, CODOL_DogStateApply
},
{
    /* The zm humanoid zombie.
     *
     * MEASURED 2026-09-20, C1.exe 0x40840b..0x40847a: the client's five actor
     * composition trees are, in bit order 0x01,0x02,0x04,0x08,0x10,
     *     generic_human, dog, generic_human, generic_human, zombie_dog
     * so serverinfo-2482 bit 0x08 -- the bit whose animlist is
     * animlists/common_zombie -- registers "generic_human" at tree selector 3.
     * That single bit does both halves of this species' binding:
     *   - it loads common_zombie.animlist (common_gametype_zm, 7,874 bytes),
     *     whose "=generic_human" group holds 220 anims including the whole
     *     ai_zombie_* set, which is what CODOL_RegisterServerAnimListReferences
     *     resolves into the server's generic_human tree;
     *   - it registers the client composition tree this actor is composed
     *     against.
     * animtrees/generic_human.atr ships in common_mp (mounted for every asset
     * category); 389 of its 5,345 lines name ai_zombie_* nodes.
     *
     * Selector 4 / bit 0x10 is "zombie_dog", the hellhound, and needs no
     * animlist of its own (its 60 clips are in common_zombie.animlist too).
     * A future hellhound species row would take selector 4 -- and would also
     * need codol_animlistMask's 0..15 range widened, since 0x10 is outside it.
     *
     * stateApply is NULL: T5 animates humanoid AI from GSC through
     * #using_animtree %anim references, not from a native clip-state table
     * like bg_dog_animations_mp.cpp, and that scripted-animation surface
     * (setanim/setanimknob/animscripted builtins) does not exist here yet. */
    /* name        */ "zombie",
    /* animtree    */ "generic_human",
    /* treeSelector*/ 3,
    /* animlistMask*/ 0x08u,
    /* talkBit     */ 0x02u,
    /* category    */ "zm",
    /* classname   */ "actor_enemy_zombie_zm",
    /* animscript  */ "maps/mp/animscripts/zombie",
    /* perfectInfo */ 1,
    NULL, NULL, NULL
},
{
    /* CoDOL ZM mechanical hound / dog special (actor_zombie_dog). The aitype
     * sets self.type = "zombie_dog" and composes the Build164 zombie_dog tree;
     * the legacy zm_dog_* scripts drive its GSC animation. Selector 4 is the
     * C1 "zombie_dog" composition tree (serverinfo-2482 bit 0x10). */
    /* name        */ "zombie_dog",
    /* animtree    */ "zombie_dog",
    /* treeSelector*/ 4,
    /* animlistMask*/ 0x10u,
    /* talkBit     */ 0x01u,
    /* category    */ "zm",
    /* classname   */ "actor_zombie_dog",
    /* animscript  */ "maps/mp/animscripts/zm_dog",
    /* perfectInfo */ 1,
    NULL, NULL, NULL
},
{
    /* CoDOL ZM roarer / heavy melee (actor_zombie_juggernaut_melee). The
     * aitype sets self.type = "zombie_juggernaut_melee"; the legacy
     * zm_juggernaut_* scripts use the generic_human tree at selector 3. */
    /* name        */ "zombie_juggernaut_melee",
    /* animtree    */ "generic_human",
    /* treeSelector*/ 3,
    /* animlistMask*/ 0x08u,
    /* talkBit     */ 0x02u,
    /* category    */ "zm",
    /* classname   */ "actor_zombie_juggernaut_melee",
    /* animscript  */ "maps/mp/animscripts/zm_juggernaut",
    /* perfectInfo */ 1,
    NULL, NULL, NULL
},
{
    /* CoDOL ZM legacy armed juggernaut spawner (actor_zombie_juggernaut). */
    /* name        */ "zombie_juggernaut",
    /* animtree    */ "generic_human",
    /* treeSelector*/ 3,
    /* animlistMask*/ 0x08u,
    /* talkBit     */ 0x02u,
    /* category    */ "zm",
    /* classname   */ "actor_zombie_juggernaut",
    /* animscript  */ "maps/mp/animscripts/zm_juggernaut",
    /* perfectInfo */ 1,
    NULL, NULL, NULL
},
{
    /* The coop (Spec Ops) human soldier.
     *
     * MEASURED 2026-10-07 (docs/CAMPAIGN_MODE.md, carried into this port):
     * every enemy a coop addon authors is an IW4 SP
     * actor_enemy_<faction>_<role>_so spawner, and common_gametype_coop --
     * mounted for every coop match and for no mp or zm match -- carries
     * animlists/common_human, the animlist C1 loads for serverinfo-2482 bit
     * 0x01 and binds to generic_human at composition tree selector 0
     * (C1.exe 0x40840b..0x40847a). common_gametype_survival ships the same
     * animlist for survival sessions. Its xanims are nodes of the
     * generic_human tree that common_mp ships.
     *
     * The classname is this server's own template: the map's authored spawners
     * are many classnames whose per-class aitype scripts may not exist, so the
     * survival layer spawns through this template and the authored classname's
     * own aitype where one does (authored_families below). The category column
     * keeps its scripts out of every non-coop match.
     *
     * stateApply is NULL for the same reason as the zombie row: humanoid AI
     * animation is GSC %anim, and that surface is not registered yet. */
    /* name        */ "soldier",
    /* animtree    */ "generic_human",
    /* treeSelector*/ 0,
    /* animlistMask*/ 0x01u,
    /* talkBit     */ 0x04u,
    /* category    */ "coop",
    /* classname   */ "actor_enemy_coop_soldier",
    /* animscript  */ "animscripts/coop_soldier",
    /* perfectInfo */ 0,
    NULL, NULL, NULL
},
{
    /* The coop (Spec Ops) dog: Survival's dog_reg / dog_splode and the
     * actor_enemy_dog_so / actor_enemy_wolf_so spawners the coop addons author.
     *
     * It is the mp dog's binding moved to the coop category: selector 1 /
     * serverinfo-2482 bit 0x02 is "dog" on C1, and bit 0x02 loads
     * animlists/common_dog, which common_gametype_coop ships; animtrees/dog.atr
     * is common_mp's. The native T5 dog state machine is the mp dog's; the
     * animscripts are animscripts/coop_dog_*, the category-clean dog set.
     *
     * Its name is "dog", the same as the mp row's: the aitype's self.type =
     * "dog", setTalkToSpecies("dog") and the native dog checks all name the
     * species, and the category-aware lookups below answer the row of the
     * mounted category. */
    /* name        */ "dog",
    /* animtree    */ "dog",
    /* treeSelector*/ 1,
    /* animlistMask*/ 0x02u,
    /* talkBit     */ 0x01u,
    /* category    */ "coop",
    /* classname   */ "actor_enemy_dog_so",
    /* animscript  */ "animscripts/coop_dog",
    /* perfectInfo */ 1,
    CODOL_DogStateIndex, CODOL_DogStateName, CODOL_DogStateApply
},
{
    /* Zombie Arena Kaiju Boss (za_island / za_coliseum). */
    /* name        */ "zombie_kaiju_boss",
    /* animtree    */ "generic_human",
    /* treeSelector*/ 3,
    /* animlistMask*/ 0x08u,
    /* talkBit     */ 0x02u,
    /* category    */ "zarena",
    /* classname   */ "actor_zombie_kaiju_boss",
    /* animscript  */ "maps/mp/animscripts/zombie_kaiju_boss",
    /* perfectInfo */ 1,
    NULL, NULL, NULL
},
{
    /* Zombie Hunter (zhunt) humanoid zombie species. */
    /* name        */ "zhunt_zombie",
    /* animtree    */ "generic_human",
    /* treeSelector*/ 3,
    /* animlistMask*/ 0x08u,
    /* talkBit     */ 0x02u,
    /* category    */ "zhunt",
    /* classname   */ "actor_zombie_civ_urban_male",
    /* animscript  */ "maps/mp/animscripts/zhunt_zombie",
    /* perfectInfo */ 1,
    NULL, NULL, NULL
},
{
    /* Zombie Hunter (zhunt) hound/dog species. */
    /* name        */ "zhunt_dog",
    /* animtree    */ "zombie_dog",
    /* treeSelector*/ 4,
    /* animlistMask*/ 0x10u,
    /* talkBit     */ 0x01u,
    /* category    */ "zhunt",
    /* classname   */ "actor_zombie_dog_arena",
    /* animscript  */ "maps/mp/animscripts/zhunt_dog",
    /* perfectInfo */ 1,
    NULL, NULL, NULL
},
{
    /* Zombie Hunter (zhunt) miniboss species. */
    /* name        */ "zhunt_miniboss",
    /* animtree    */ "generic_human",
    /* treeSelector*/ 3,
    /* animlistMask*/ 0x08u,
    /* talkBit     */ 0x02u,
    /* category    */ "zhunt",
    /* classname   */ "actor_zombie_miniboss",
    /* animscript  */ "maps/mp/animscripts/zhunt_miniboss",
    /* perfectInfo */ 1,
    NULL, NULL, NULL
},
{
    /* Zombie Hunter (zhunt) final boss (Titan) species. */
    /* name        */ "zhunt_finalboss",
    /* animtree    */ "generic_human",
    /* treeSelector*/ 3,
    /* animlistMask*/ 0x08u,
    /* talkBit     */ 0x02u,
    /* category    */ "zhunt",
    /* classname   */ "actor_zombie_finalboss",
    /* animscript  */ "maps/mp/animscripts/zhunt_finalboss",
    /* perfectInfo */ 1,
    NULL, NULL, NULL
},
{
    /* Tower Defence (td) humanoid zombie species. */
    /* name        */ "td_zombie",
    /* animtree    */ "generic_human",
    /* treeSelector*/ 3,
    /* animlistMask*/ 0x08u,
    /* talkBit     */ 0x02u,
    /* category    */ "td",
    /* classname   */ "actor_zombie_td",
    /* animscript  */ "maps/mp/animscripts/td_zombie",
    /* perfectInfo */ 1,
    NULL, NULL, NULL
}
};
#define SPECIES_COUNT ((unsigned)(sizeof(species_table)/sizeof(species_table[0])))

unsigned CODOL_ActorSpeciesCount(void) { return SPECIES_COUNT; }
const codol_actor_species_t *CODOL_ActorSpecies(unsigned index)
{
    return index < SPECIES_COUNT ? &species_table[index] : NULL;
}
/* Two rows may share a name across categories (the mp and coop "dog"): the
 * row of the mounted asset category wins, else the first row of that name. */
/* Zombie Arena ships its own zombie aitype and zombie_* animscripts in the zarena
 * script root, bound to the same generic_human composition tree as the zm
 * zombie, so the zarena category serves the zm zombie row. Its dog and soldier
 * rows stay out: those scripts are not in the zarena root. */
static bool CategoryServes(const char *category, const char *rowCategory)
{
    if (!category || !rowCategory) return false;
    if (!strcmp(category, rowCategory)) return true;
    return !strcmp(category, "zarena") && !strcmp(rowCategory, "zm");
}
static bool SpeciesServes(const codol_actor_species_t *row, const char *category)
{
    if (!row || !CategoryServes(category, row->category)) return false;
    if (!strcmp(row->name, "zombie_kaiju_boss")) {
        const char *map = CODOL_ServerMapName();
        return !map || !Q_stricmp(map, "za_island");
    }
    return true;
}
const codol_actor_species_t *CODOL_ActorSpeciesByName(const char *name)
{
    if (!name) return NULL;
    const char *zone = CODOL_ServerZoneType();
    const codol_actor_species_t *first = NULL;
    for (unsigned i = 0; i < SPECIES_COUNT; ++i) {
        if (strcmp(name, species_table[i].name)) continue;
        if (SpeciesServes(&species_table[i], zone)) return &species_table[i];
        if (!first) first = &species_table[i];
    }
    return first;
}
const codol_actor_species_t *CODOL_ActorSpeciesByClassname(const char *classname)
{
    if (!classname) return NULL;
    const char *zone = CODOL_ServerZoneType();
    const codol_actor_species_t *first = NULL;
    for (unsigned i = 0; i < SPECIES_COUNT; ++i) {
        if (strcmp(classname, species_table[i].classname)) continue;
        if (SpeciesServes(&species_table[i], zone)) return &species_table[i];
        if (!first) first = &species_table[i];
    }
    return first;
}
unsigned CODOL_ActorSpeciesAnimListMask(const char *category)
{
    unsigned mask = 0;
    for (unsigned i = 0; i < SPECIES_COUNT; ++i)
        if (!category || CategoryServes(category, species_table[i].category))
            mask |= species_table[i].animlistMask;
    return mask;
}

/* IW4 SP binds every authored spawner classname actor_<name> to its own
 * aitype\<name>.gsc: main() sets the actor's fields, precache() precaches the
 * models, spawner() runs on the spawner. The coop addons author IW4 SP
 * classnames (actor_enemy_so_regular, actor_enemy_hazmat_ar_so, ...), so in a
 * coop match an actor_ classname whose aitype exists is a soldier of that
 * classname: the species row decides the animtree and the animscripts, the
 * aitype file decides the actor. A classname with no aitype stays an inert
 * spawner. */
static const struct { const char *category; const char *species; } authored_families[] = {
    { "coop", "soldier" },
    { "zhunt", "zhunt_zombie" },
    { "td", "td_zombie" }
};
#define AUTHORED_FAMILY_COUNT ((unsigned)(sizeof(authored_families)/sizeof(authored_families[0])))

/* Classname prefixes that belong to a species other than the category's
 * default. The shipped survival set authors dog and wolf variants
 * (actor_enemy_dog_so_martyrdom, actor_enemy_wolf_so*) whose aitypes call
 * _survival::setupActor with dog_reg/dog_splode/wolf_reg/wolf_splode; they are
 * dogs, not soldiers. Checked before authored_families. */
static const struct { const char *category; const char *prefix; const char *species; } authored_prefixes[] = {
    { "coop", "actor_enemy_dog_so", "dog" },
    { "coop", "actor_enemy_wolf_so", "dog" },
    { "zhunt", "actor_zombie_dog", "zhunt_dog" },
    { "zhunt", "actor_zombie_miniboss", "zhunt_miniboss" },
    { "zhunt", "actor_zombie_finalboss", "zhunt_finalboss" }
};
#define AUTHORED_PREFIX_COUNT ((unsigned)(sizeof(authored_prefixes)/sizeof(authored_prefixes[0])))

/* The species an authored actor_ classname of the mounted category belongs to,
 * or NULL. Says nothing about whether its aitype script exists. */
static const codol_actor_species_t *AuthoredSpecies(const char *classname)
{
    if (!classname || Q_stricmpn(classname, "actor_", 6) || !classname[6]) return NULL;
    const char *zone = CODOL_ServerZoneType();
    if (!zone) return NULL;
    for (unsigned i = 0; i < AUTHORED_PREFIX_COUNT; ++i) {
        size_t length = strlen(authored_prefixes[i].prefix);
        if (!strcmp(zone, authored_prefixes[i].category) &&
            !Q_stricmpn(classname, authored_prefixes[i].prefix, length))
            return CODOL_ActorSpeciesByName(authored_prefixes[i].species);
    }
    for (unsigned i = 0; i < AUTHORED_FAMILY_COUNT; ++i)
        if (!strcmp(zone, authored_families[i].category))
            return CODOL_ActorSpeciesByName(authored_families[i].species);
    return NULL;
}

struct actor_script_type {
    char classname[64];
    int main, precache, spawner;
    unsigned species;
    bool loaded, precached;
};
/* A coop map authors up to a dozen distinct classnames besides the species
 * templates; survival addons author more (22 in coop_survival_*). */
#define ACTOR_TYPE_SLOTS 64
static actor_script_type types[ACTOR_TYPE_SLOTS];
/* One animscript set per species, loaded at most once per map. */
static codol_actor_script_table_t speciesScripts[SPECIES_COUNT];
static bool speciesLoaded[SPECIES_COUNT];

static int LoadMain(const char *file)
{
    if (!Scr_LoadScript(file)) return 0;
    return Scr_GetFunctionHandle(file, "main");
}

void CODOL_ActorScriptsReset(void)
{
    memset(types, 0, sizeof(types));
    memset(speciesScripts, 0, sizeof(speciesScripts));
    memset(speciesLoaded, 0, sizeof(speciesLoaded));
}

/* Loads <animscript>_init .. <animscript>_jump for one species. All nine or
 * none: a half-bound set would leave CODOL_ActorSwitchScript with a zero
 * handle for exactly the transition that needs it. */
static int LoadSpeciesScripts(unsigned index)
{
    if (index >= SPECIES_COUNT) return 0;
    if (speciesLoaded[index]) return 1;
    static const char *const suffix[] = {
        "_init", "_stop", "_move", "_combat", "_death",
        "_pain", "_flashed", "_turn", "_jump"
    };
    static const char *const fnname[] = {
        "init", "stop", "move", "combat", "death",
        "pain", "flashed", "turn", "jump"
    };
    const char *prefix = species_table[index].animscript;
    size_t prefixLength = strlen(prefix);
    codol_actor_script_table_t pending = {};
    int *slot[] = {
        &pending.init, &pending.stop, &pending.move, &pending.combat,
        &pending.death, &pending.pain, &pending.flashed, &pending.turn,
        &pending.jump
    };
    const bool prefer_consolidated =
        !strcmp(species_table[index].category, "zhunt") ||
        !strcmp(species_table[index].category, "td");
    bool loaded_ok = false;
    if (prefer_consolidated && Scr_LoadScript(prefix)) {
        loaded_ok = true;
        for (unsigned i = 0; i < 9; ++i) {
            *slot[i] = Scr_GetFunctionHandle(prefix, fnname[i]);
            if (!*slot[i]) { loaded_ok = false; break; }
        }
    }
    if (!loaded_ok) {
        bool split_ok = true;
        for (unsigned i = 0; i < 9; ++i) {
            char file[96];
            if (prefixLength + strlen(suffix[i]) >= sizeof(file)) return 0;
            memcpy(file, prefix, prefixLength);
            strcpy(file + prefixLength, suffix[i]);
            *slot[i] = LoadMain(file);
            if (!*slot[i]) { split_ok = false; break; }
        }
        if (!split_ok) {
            /* Fallback for consolidated single-file animscripts
             * that export init/stop/move/combat/death/pain/flashed/turn/jump directly. */
            if (!Scr_LoadScript(prefix)) return 0;
            for (unsigned i = 0; i < 9; ++i) {
                *slot[i] = Scr_GetFunctionHandle(prefix, fnname[i]);
                if (!*slot[i]) return 0;
            }
        }
    }
    speciesScripts[index] = pending;
    speciesLoaded[index] = true;
    return 1;
}

/* A species row's own template classname, or an authored classname of the
 * mounted category (AuthoredSpecies). Returns 1 loaded, 0 a real failure, and
 * -1 when an authored classname has no aitype script (not an error: its
 * spawners stay inert, as every actor_ entity did before). */
static int LoadType(const char *classname)
{
    if (!classname || strncmp(classname, "actor_", 6) || !classname[6] ||
        strlen(classname) >= sizeof(types[0].classname)) return 0;
    /* aitype is a file identifier, not a free-form script path. */
    for (const char *c = classname + 6; *c; ++c)
        if (!((*c >= 'a' && *c <= 'z') || (*c >= 'A' && *c <= 'Z') ||
              (*c >= '0' && *c <= '9') || *c == '_')) return 0;
    /* Only a classname this build has a species for: an unknown actor_* must
     * not be given some other species' animscripts. */
    const codol_actor_species_t *row = CODOL_ActorSpeciesByClassname(classname);
    bool authored = false;
    if (!row) { row = AuthoredSpecies(classname); authored = true; }
    if (!row) return 0;
    unsigned index = (unsigned)(row - species_table);
    actor_script_type *slot = NULL;
    for (unsigned i = 0; i < ACTOR_TYPE_SLOTS; ++i) {
        if (types[i].loaded && !Q_stricmp(types[i].classname, classname)) return 1;
        if (!slot && !types[i].loaded) slot = &types[i];
    }
    if (!slot) {
        Com_PrintWarning(CON_CHANNEL_SERVER,
            "CoDOL actor: no free aitype slot for '%s' (%d in use)\n",
            classname, ACTOR_TYPE_SLOTS);
        return 0;
    }
    if (!LoadSpeciesScripts(index)) return 0;
    char file[80];
    snprintf(file, sizeof(file), "aitype/%s", classname + 6);
    Q_strlwr(file);
    actor_script_type pending = {};
    pending.main = LoadMain(file);
    if (!pending.main) return authored ? -1 : 0;
    pending.precache = Scr_GetFunctionHandle(file, "precache");
    pending.spawner = Scr_GetFunctionHandle(file, "spawner");
    if (!pending.precache || !pending.spawner) return 0;
    strcpy(pending.classname, classname);
    pending.species = index;
    pending.loaded = true;
    *slot = pending;
    return 1;
}

int CODOL_ActorScriptsLoadType(const char *classname)
{
    return LoadType(classname) != 0;
}

/* The retained tree declares COM_Parse but never defines it; the live parser
 * is Com_Parse, which returns a parseInfo_t whose token is what we want. */
static const char *actor_parse(char **cursor)
{
    const char *c = *cursor;
    parseInfo_t *info = Com_Parse(&c);
    *cursor = (char *)c;
    return info ? info->token : "";
}

/* Copies the server animtree registry's names out of the compiler objects
 * before Scr_EndLoadAnimTrees recycles them; see the long note above
 * CODOL_ServerAnimTreeName in codol_model_animation.c.  This is the last
 * script-loading step of GScr_LoadScripts, so every #using_animtree in the
 * compiled set has already registered its slot by the time the wrapper below
 * takes the snapshot. */
extern "C" void CODOL_SnapshotServerAnimTreeNames(void);

static void ActorScriptsLoadMapTypes(void)
{
    // Read a private cursor; never advance the spawn parser's global cursor.
    char *cursor = CM_EntityString();
    static char missing[32][64];
    unsigned missingCount = 0;
    if (!cursor) return;
    while (cursor) {
        const char *token = actor_parse(&cursor);
        if (!token[0]) break;
        if (strcmp(token, "{")) {
            Com_Error(ERR_DROP, "actor preload: malformed map entity block");
            return;
        }
        char classname[64] = "";
        while (cursor) {
            token = actor_parse(&cursor);
            if (!strcmp(token, "}")) break;
            if (!token[0]) { Com_Error(ERR_DROP, "actor preload: truncated entity"); return; }
            bool isClassname = !strcmp(token, "classname");
            token = actor_parse(&cursor);
            if (!cursor) { Com_Error(ERR_DROP, "actor preload: missing entity value"); return; }
            if (isClassname) Q_strncpyz(classname, token, sizeof(classname));
        }
        // A map that authors a spawner for a species of the mounted category
        // must get that species' own aitype and animscripts. Spawners belonging
        // to another category (e.g. coop_survival actor_enemy_dog_so entities
        // embedded in mp_nuked when running in mp) are skipped so their
        // category-only scripts are never pulled into the wrong mode.
        const char *zone = CODOL_ServerZoneType();
        const codol_actor_species_t *species = CODOL_ActorSpeciesByClassname(classname);
        if (species && SpeciesServes(species, zone) &&
            LoadType(classname) != 1) {
            Com_Error(ERR_DROP, "actor preload: incomplete aitype or animscripts for '%s'",
                      classname);
            return;
        }
        // An authored classname (AuthoredSpecies): its aitype is loaded here
        // and precached the IW4 way, so spawnactor on it runs
        // aitype/<name>::main(). One with no aitype script is reported once
        // and left inert; one whose aitype exists but does not load is fatal.
        if (classname[0] && !species &&
            AuthoredSpecies(classname)) {
            int status = LoadType(classname);
            if (status == 0) {
                Com_Error(ERR_DROP, "actor preload: incomplete aitype or animscripts for '%s'",
                          classname);
                return;
            }
            if (status < 0) {
                bool seen = false;
                for (unsigned i = 0; i < missingCount; ++i)
                    if (!Q_stricmp(missing[i], classname)) { seen = true; break; }
                if (!seen && missingCount < 32) {
                    Q_strncpyz(missing[missingCount++], classname, sizeof(missing[0]));
                    Com_Printf(CON_CHANNEL_SERVER,
                        "CoDOL actor: authored '%s' has no aitype script; its spawners stay inert\n",
                        classname);
                }
            }
        }
    }
    /* Species preload. A species' aitype is loaded on every map of its asset
     * category, because the feature that spawns it (the dogs killstreak, the
     * zm zombie spawner) builds its own spawner through spawnactorspawner and
     * no CoDOL map authors one in its entity string (T5's maps did). A map
     * that does author one is still the fatal case above, because there the
     * missing scripts would leave a dead entity.
     *
     * THE CATEGORY COLUMN IS LOAD-BEARING. Before it existed, the multiplayer
     * dog aitype was preloaded in every category: aitype/enemy_dog_mp and the
     * nine maps/mp/animscripts/dog_* modules resolve out of the SHARED root
     * (the zm and coop category roots ship no dog scripts), and their
     * transitive file::function references reach maps/mp/gametypes/_spawnlogic,
     * whose maps\mp\gametypes\_callbacksetup::AbortLevel() does not exist in a
     * category _callbacksetup -- a fatal compile error at Game Initialization.
     * MEASURED 2026-09-20 on zm_prototype_sh: archives and configstrings
     * mounted correctly as zm, then "unknown function ... _spawnlogic.gsc line
     * 49" and "Server fatal crashed"
     * (bin/home/main/qconsole.zm-crash-20260920.log).
     *
     * The gate is the asset category, not the map name, because that is what
     * decides the script set (a coop match runs an mp_* level zone). */
    const char *zone = CODOL_ServerZoneType();
    if (!zone) return;
    for (unsigned i = 0; i < SPECIES_COUNT; ++i) {
        const codol_actor_species_t *row = &species_table[i];
        if (!SpeciesServes(row, zone)) {
            Com_DPrintf(CON_CHANNEL_SERVER,
                "CoDOL actor: '%s' category, skipping the '%s' species preload (category '%s')\n",
                zone, row->name, row->category);
            continue;
        }
        if (!speciesLoaded[i] && !CODOL_ActorScriptsLoadType(row->classname))
            Com_PrintWarning(CON_CHANNEL_SERVER,
                "CoDOL actor: aitype/%s or the %s_* animscripts did not load; "
                "the '%s' species is unavailable on this map\n",
                row->classname + 6, row->animscript, row->name);
    }
}

void CODOL_ActorScriptsLoadMapTypes(void)
{
    ActorScriptsLoadMapTypes();
    /* Unconditional, and after every return path above: the snapshot is not
     * species-specific, and the window in which the compiler's tree-name
     * objects are readable closes for good at BG_LoadAnim's
     * Scr_EndLoadAnimTrees. */
    CODOL_SnapshotServerAnimTreeNames();
}

static actor_script_type *FindType(gentity_s *entity)
{
    if (!entity || !entity->r.inuse || !entity->classname) return NULL;
    const char *name = SL_ConvertToString(entity->classname);
    for (unsigned i = 0; i < ACTOR_TYPE_SLOTS; ++i)
        if (types[i].loaded && !strcmp(types[i].classname, name)) return &types[i];
    return NULL;
}

/* Map entities whose classname starts "actor_" are dispatched into C1's actor
 * spawner by the retail parser; the retained G_SpawnEntitiesFromString leaves
 * unknown classnames as ET_GENERAL, so a survival session zone's authored
 * templates never become spawners and spawnactor() has nothing to duplicate.
 * Convert them here: after the entities exist and every aitype is precached,
 * still before any level/gametype script runs (G_InitGame order). C1 SP_actor
 * treats spawnflag 1 as the spawner arm; other actor_ entities stay generic. */
static void ConvertMapActorSpawners(void)
{
    for (unsigned number = 0; number < ENTITYNUM_WORLD; ++number) {
        gentity_s *entity = &g_entities[number];
        if (!entity->r.inuse || !entity->classname) continue;
        if (entity->s.eType == ET_ACTOR_SPAWNER) continue;
        if (!(entity->spawnflags & 1u)) continue;
        const char *name = SL_ConvertToString(entity->classname);
        if (!name || Q_stricmpn(name, "actor_", 6)) continue;
        if (!CODOL_Sentient_SpawnActorEntity(entity, name))
            Com_PrintWarning(CON_CHANNEL_SERVER,
                "CoDOL actor: map spawner '%s' (ent %d) was not converted\n",
                name, number);
    }
}

int CODOL_ActorScriptsPrecache(void)
{
    for (unsigned i = 0; i < ACTOR_TYPE_SLOTS; ++i) {
        actor_script_type *type = &types[i];
        if (!type->loaded || type->precached) continue;
        /* Called in level initialization while assets can be precached, before
         * any aitype main/spawner executes, as T5 FinishSpawningAll requires. */
        type->precached = true;
        short thread = Scr_ExecThread(type->precache, 0);
        Scr_FreeThread(thread);
    }
    ConvertMapActorSpawners();
    return 1;
}

/* True when this spawner's aitype scripts are loaded and precached, i.e. when
 * spawnactor on it can actually produce an initialized actor. */
int CODOL_ActorScriptsSpawnerReady(gentity_s *entity)
{
    actor_script_type *type = FindType(entity);
    return type && type->precached && speciesLoaded[type->species] &&
        entity->s.eType == ET_ACTOR_SPAWNER;
}

int CODOL_ActorScriptsSpawner(gentity_s *entity)
{
    actor_script_type *type = FindType(entity);
    if (!type || !type->precached || entity->s.eType != ET_ACTOR_SPAWNER) return 0;
    unsigned generation = (unsigned)entity->useCount;
    short thread = Scr_ExecEntThread(entity, type->spawner, 0);
    Scr_FreeThread(thread);
    return entity->r.inuse && (unsigned)entity->useCount == generation &&
        entity->s.eType == ET_ACTOR_SPAWNER;
}

/* Each stage names itself: a spawnactor that yields `undefined` must say why
 * in the log instead of leaving the calling script to dereference it. */
#define STAGE_WARN(...) Com_PrintWarning(CON_CHANNEL_SERVER, "CoDOL actor: actor init: " __VA_ARGS__)
int CODOL_ActorScriptsInitialize(gentity_s *entity)
{
    actor_script_type *type = FindType(entity);
    const char *cls = entity && entity->classname ? SL_ConvertToString(entity->classname) : "?";
    if (!type) { STAGE_WARN("no loaded aitype for classname '%s'\n", cls); return 0; }
    if (!type->precached) { STAGE_WARN("aitype '%s' was never precached (level init order)\n", cls); return 0; }
    const codol_actor_species_t *row = &species_table[type->species];
    if (!speciesLoaded[type->species]) { STAGE_WARN("%s_* animscripts are not loaded\n", row->animscript); return 0; }
    if (!CODOL_ActorForEntity(entity)) { STAGE_WARN("ent %d has no actor record\n", entity->s.number); return 0; }
    if (!CODOL_ActorRunTypeMain(entity, type->main)) {
        STAGE_WARN("aitype/%s::main() failed or deleted the actor\n", cls + 6); return 0;
    }
    if (!CODOL_ActorPrepareAnimation(entity)) return 0; /* names its own cause */
    if (!CODOL_ActorInitScripts(entity, &speciesScripts[type->species])) {
        STAGE_WARN("%s_init::main() failed, or the actor's type/species was not set to \"%s\" by aitype main\n",
                   row->animscript, row->name); return 0;
    }
    if (!CODOL_ActorFinishInitialization(entity, row->treeSelector)) {
        STAGE_WARN("server DObj for ent %d does not own the '%s' animtree\n",
                   entity->s.number, row->animtree); return 0;
    }
    return 1;
}
