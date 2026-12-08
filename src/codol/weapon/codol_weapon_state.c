/* CoDOL per-hand weapon state: representation, offhand/loadout state,
 * resolvers, and the queries gameplay/snapshot code reads.
 * The retired IW3/C1 PM_Weapon fallback (bg_weaponDispatch 1) and second-hand
 * simulator have been removed; 3.19's PM_Weapon is the sole dispatcher. */
#include "codol_weapon_bits.h"
#include "codol_weapon_state.h"
#include "bg_public.h"
#include "bg.h"
#include "cvar.h"
#include "codol_playerstate_ext.h"
#include "codol_entitystate_ext.h"
#include "codol_weapon_flags.h"
#include "codol_weapon_native.h"
#include "codol_weapon_reload.h"
#include "codol_variable_zoom.h"
#include "codol_abilities.h"
#include "codol_engine_state.h"
#include "codol_bot.h"
#include "xassets/weapondef.h"
#include "qcommon_io.h"
#include <string.h>
#include <math.h>
#include <limits.h>

/* The retained PM_AddEvent is BG_AddPredictableEventToPlayerstate(event, 0, ps)
 * (src/asmsource/_bg_pmove.asm:3895). bg.h and bg_local.h declare that symbol
 * with different third-parameter spellings; bg.h's gclient_t is the struct whose
 * documented first element is that playerState (src/player.h:409), so this
 * wrapper keeps the enum from bg.h without pulling in the second declaration. */
static void add_player_event(playerState_t *ps, BGEvent event)
{
    BG_AddPredictableEventToPlayerstate(event, 0, (gclient_t *)ps);
}

#define CODOL_SHOT_RECORDS 4

static codol_weapon_state_t codol_weapon_states[MAX_CLIENTS];
/* CoDOL publishes dual wield in its serialized WeaponDef; see the header. */
static codol_weapon_dual_wield_resolver_t codol_dual_wield_resolver;
static codol_weapon_flag_resolver_t codol_detonate_resolver;
static const struct WeaponDef *codol_dual_wield_defs[CODOL_WEAPON_STATE_WEAPONS];
static unsigned char codol_dual_wield_flags[CODOL_WEAPON_STATE_WEAPONS];
static unsigned char codol_dual_wield_known[CODOL_WEAPON_STATE_WEAPONS];

/* Retained weapon animation identifiers used by scripted weapon selection and
 * setSpawnWeapon raise. */
#define ANIM_RAISE 11
#define ANIM_FIRST_RAISE 12
#define ANIM_DROP_ALT 17
#define ANIM_RAISE_ALT 18
#define ANIM_RAISE_QUICK 20
#define ANIM_RAISE_EMPTY 22
#define ANIM_RESTART_BIT 0x200u

static int owns_weapon(const playerState_t *ps,unsigned weapon);
static codol_weapon_state_t *state_of(const playerState_t *ps);
static codol_weapon_state_t *ensure_state_of(const playerState_t *ps);
static int clip_of(const struct WeaponDef *def);

static int is_switching_state(int state)
{
    return state >= CODOL_WEAPONSTATE_RAISING && state <= CODOL_WEAPONSTATE_DROPPING_QUICK;
}
static int is_reload_state(int state)
{
    return state >= CODOL_WEAPONSTATE_RELOADING && state <= CODOL_WEAPONSTATE_RELOAD_END;
}
static int resolve_weapon_flag(codol_weapon_flag_resolver_t resolver,
                               const struct WeaponDef *def)
{
    int value = 0;
    return def && resolver && resolver(def, &value) && value != 0;
}
static int clamp_int(int value, int lo, int hi)
{
    return value < lo ? lo : value > hi ? hi : value;
}

static struct WeaponDef *weapon_def(unsigned weapon)
{
    int count;
    if(!weapon || weapon >= CODOL_WEAPON_STATE_WEAPONS) return NULL;
    count = BG_GetNumWeapons();
    if(count <= 0 || weapon >= (unsigned)count) return NULL;
    return BG_GetWeaponDef((int)weapon);
}

/* Optional per-weapon timing metadata that is absent must never be fatal.
 *
 * This whole function only ever computes a timing MULTIPLIER. Its inputs are
 * optional by construction: BG_GetWeaponDef's reload-perk field is optional in
 * IW4 (absent means the perk simply does not apply), and the ability modifier
 * table is a tuning table. Three paths here used to Com_Error(ERR_DROP) on
 * those inputs, so a weapon with no metadata killed the whole match instead of
 * running at its unmodified speed. That is exactly what happened when the
 * AC-130 was first reached: `giveweapon: name ac130_40mm_mp` was immediately
 * followed by `ERROR: CoDOL weapon reload perk metadata unavailable` and a
 * server shutdown. Killstreak-held weapons (the three AC-130 guns, the chopper
 * gunner minigun, the sentry and predator weapons) are exactly the weapons
 * that carry no reload metadata, because they do not reload.
 *
 * Each distinct cause is now reported once per weapon and the unmodified msec
 * is returned. Warning once per weapon, not once globally, keeps a second
 * weapon's missing metadata visible; reporting per call would flood, since
 * this runs every weapon frame. */
static unsigned char codol_weapon_timing_reported[CODOL_WEAPON_STATE_WEAPONS];
#define CODOL_TIMING_REPORT_INHERITS 1u
#define CODOL_TIMING_REPORT_ABILITY  2u
#define CODOL_TIMING_REPORT_RANGE    4u
static void report_weapon_timing_once(unsigned weapon,unsigned cause,
                                      const char *what,unsigned ability)
{
    if(weapon>=CODOL_WEAPON_STATE_WEAPONS) return;
    if(codol_weapon_timing_reported[weapon]&cause) return;
    codol_weapon_timing_reported[weapon]|=(unsigned char)cause;
    Com_PrintWarning(CON_CHANNEL_SERVER,
        "CoDOL weapon %u: %s (ability %u); using unmodified timing\n",
        weapon,what,ability);
}
void CODOL_ResetWeaponTimingReports(void)
{
    memset(codol_weapon_timing_reported,0,sizeof(codol_weapon_timing_reported));
}

/* C1 41ab80 scales the phase/delay clock, not the recoil restriction clock.
 * Ability IDs use the actual per-player values written by GSC. C1's
 * 402f20/403070 both resolve column2 by ID in coAbilityModifiersTable. */
static int weapon_frame_msec(const playerState_t *ps, unsigned phase,
                             const struct WeaponDef *def, int msec)
{
    const codol_ps_ext_t *ext=CODOL_PlayerStateExtConst(ps);
    const codol_engine_table_t *table;
    unsigned ability=0, weapon=ps?(unsigned)ps->weapon:0;
    float modifier, product;
    double rounded_input;
    int inherits;
    if(!ext || !ext->abilities_known) return msec;
    if(phase>=7 && phase<=11 && (ext->abilities.masks[0]&0x40000000u)) {
        if(!CODOL_GetNativeWeaponInheritsPerks(def,&inherits)) {
            /* No reload-perk metadata: the perk does not apply to this weapon.
             * IW4 treats the field as optional and defaults it off; a weapon
             * that never reloads legitimately has none. */
            report_weapon_timing_once(weapon,CODOL_TIMING_REPORT_INHERITS,
                "no reload perk metadata",1);
            inherits=0;
        }
        if(inherits) ability=1;
    }
    if(!ability && phase>=1 && phase<=4 && (ext->abilities.masks[0]&0x200u))
        ability=22;
    if(!ability && (phase==5 || phase==6) && (ext->abilities.masks[0]&0x100u))
        ability=23;
    if(!ability) return msec;
    if(CODOL_LoadEngineStringTable("mp/coAbilityModifiersTable.csv",&table)!=1 ||
       CODOL_GetActiveAbilityValue(&ext->abilities,table,ability,&modifier)!=1) {
        /* An absent tuning row means no modifier, which is the same result as
         * a modifier of 1.0. It is not a reason to end the match. */
        report_weapon_timing_once(weapon,CODOL_TIMING_REPORT_ABILITY,
            "ability modifier unavailable",ability);
        return msec;
    }
    /* 41abe8/41ac49/41acab round the multiplication to float, then add
     * double 2^-30 (c84590) before FISTP under the current rounding mode. */
    product=(float)msec*modifier;
    rounded_input=(double)product+0x1p-30;
    if(!isfinite(rounded_input) || rounded_input>INT_MAX || rounded_input<INT_MIN) {
        /* A nonfinite or out-of-range product means the table value is bad.
         * Fall back to the unmodified duration rather than publishing a
         * garbage timing or dropping the server. */
        report_weapon_timing_once(weapon,CODOL_TIMING_REPORT_RANGE,
            "ability modifier out of range",ability);
        return msec;
    }
    return (int)lrint(rounded_input);
}

int CODOL_WeaponFrameMsec(const playerState_t *ps,int msec)
{
    return weapon_frame_msec(ps,(unsigned)ps->weaponstate,weapon_def(ps->weapon),msec);
}

void CODOL_SetWeaponDualWieldResolver(codol_weapon_dual_wield_resolver_t resolver)
{
    codol_dual_wield_resolver = resolver;
    memset(codol_dual_wield_known, 0, sizeof(codol_dual_wield_known));
}
void CODOL_SetWeaponDualWield(unsigned weapon, int dual_wield)
{
    if(weapon >= CODOL_WEAPON_STATE_WEAPONS) return;
    codol_dual_wield_defs[weapon] = weapon_def(weapon);
    codol_dual_wield_flags[weapon] = dual_wield ? 1 : 0;
    codol_dual_wield_known[weapon] = 1;
}
int CODOL_WeaponIsDualWield(unsigned weapon)
{
    const struct WeaponDef *def = weapon_def(weapon);
    int flag = 0;
    if(!def) return 0;
    if(codol_dual_wield_known[weapon] && codol_dual_wield_defs[weapon] == def)
        return codol_dual_wield_flags[weapon];
    if(codol_dual_wield_resolver && !codol_dual_wield_resolver(def, &flag)) flag = 0;
    codol_dual_wield_defs[weapon] = def;
    codol_dual_wield_flags[weapon] = flag ? 1 : 0;
    codol_dual_wield_known[weapon] = 1;
    return codol_dual_wield_flags[weapon];
}

/* Per-player dual wield on top of the definition's own flag: a QA class's akimbo part dual-wields a gun whose
 * definition is single (codol_qa_loadout.h, CODOL_QAPlayerAkimboPart). */
static codol_player_dual_wield_resolver_t codol_player_dual_wield_resolver;
void CODOL_SetPlayerDualWieldResolver(codol_player_dual_wield_resolver_t resolver)
{
    codol_player_dual_wield_resolver = resolver;
}
int CODOL_WeaponIsDualWieldFor(const playerState_t *ps, unsigned weapon)
{
    if(CODOL_WeaponIsDualWield(weapon)) return 1;
    return ps && weapon && weapon_def(weapon) && codol_player_dual_wield_resolver &&
           codol_player_dual_wield_resolver(ps->clientNum, weapon) ? 1 : 0;
}

void CODOL_SetWeaponRechamberDualWieldResolver(codol_weapon_rechamber_resolver_t resolver)
{
    (void)resolver;
}
void CODOL_SetWeaponSpinUpResolver(codol_weapon_spinup_resolver_t resolver)
{
    (void)resolver;
}
void CODOL_SetWeaponDetonateTriggerResolver(codol_weapon_flag_resolver_t resolver)
{
    codol_detonate_resolver = resolver;
}
void CODOL_SetWeaponHoldPinResolver(codol_weapon_flag_resolver_t resolver)
{
    (void)resolver;
}
void CODOL_SetWeaponRequiresGroundResolver(codol_weapon_flag_resolver_t resolver)
{
    (void)resolver;
}

static int weapon_detonates(const struct WeaponDef *def)
{
    return resolve_weapon_flag(codol_detonate_resolver, def);
}

/* C1 BG_PlayerCanAds 0x418140..0x418154: akimbo off a turret never aims down
 * sights. */
int CODOL_WeaponStateBlocksAds(const playerState_t *ps)
{
    return ps && CODOL_WeaponStateIsDualWielding(ps) &&
           !(ps->eFlags & (int)PLAYER_EFLAG_TURRET_MASK);
}

/* ---- going prone (QA 3.3.3.3 only) -------------------------------------
 *
 * QA's stance code stamps ps+0x1ac with the command time whenever its prone
 * request is taken (0x419683, every command the request runs), and its hand
 * gate 0x425250 then refuses the shot while
 *   weaponstate not a dive phase (QA 31..33),
 *   ps->commandTime - ps+0x1ac < 500,
 *   viewHeightCurrent > 11 and viewHeightLerpDown != 0,
 * i.e. for half a second while the view is still going down into prone. */
static int prone_time[MAX_CLIENTS];
void CODOL_WeaponStateNoteProne(const playerState_t *ps, int time)
{
    if(ps && (unsigned)ps->clientNum < MAX_CLIENTS) prone_time[ps->clientNum] = time;
}
int CODOL_WeaponStateProneTime(const playerState_t *ps)
{
    return ps && (unsigned)ps->clientNum < MAX_CLIENTS ? prone_time[ps->clientNum] : 0;
}
int CODOL_WeaponStateProneWithholds(const playerState_t *ps)
{
    int since;
    if(!ps || (unsigned)ps->clientNum >= MAX_CLIENTS) return 0;
    if(ps->weaponstate >= 28 && ps->weaponstate <= 30) return 0;   /* dive (QA 31..33) */
    since = ps->commandTime - prone_time[ps->clientNum];
    return since < 500 && ps->viewHeightCurrent > 11.0f && ps->viewHeightLerpDown != 0;
}

/* Conventional lethal/tactical/equipment grouping for setoffhandequipment.
 * This is loadout policy, not a C1 restriction on explicitly assigned slots.
 * The primary-class setter below deliberately assigns any requested class to
 * primary slot0; the client honors that explicit assignment. */
static int offhand_slot_of_class(int offhand_class)
{
    switch(offhand_class) {
    case 1: case 4: return 0;
    case 2: case 3: return 1;
    case 5: return 2;
    default: return -1;
    }
}
static int offhand_slot_of_weapon(unsigned weapon)
{
    const struct WeaponDef *def = weapon_def(weapon);
    return def ? offhand_slot_of_class((int)def->offhandClass) : -1;
}
int CODOL_WeaponStateOffhandSlotForWeapon(unsigned weapon)
{
    return offhand_slot_of_weapon(weapon);
}
unsigned CODOL_WeaponStateWeaponForName(const char *name)
{
    unsigned weapon;
    int count;
    /* The retained BG_GetWeaponIndexForName is an assembly global that takes an
     * error callback and has no C declaration; this is the same lookup over the
     * same table, bounded by the same weapon_def() range check the rest of this
     * file uses, and it reports "not found" instead of raising. */
    if(!name || !*name || (count = BG_GetNumWeapons()) <= 0) return 0;
    if(count > CODOL_WEAPON_STATE_WEAPONS) count = CODOL_WEAPON_STATE_WEAPONS;
    for(weapon = 1; weapon < (unsigned)count; ++weapon) {
        const struct WeaponDef *def = weapon_def(weapon);
        if(def && def->szInternalName && !strcmp(def->szInternalName, name)) return weapon;
    }
    return 0;
}
int CODOL_WeaponStateSetOffhandSlots(playerState_t *ps, const unsigned weapon[3])
{
    codol_ps_offhand_t *slots;
    codol_weapon_state_t *state;
    unsigned i;
    if(!ps || !weapon) return 0;
    /* Check the whole set first: alpha0022's set_class replaces all three
     * together, and a set that is rejected must leave the previous selection
     * exactly as it was rather than applying the entries that happened to
     * come before the bad one. */
    for(i = 0; i < CODOL_OFFHAND_SLOTS; ++i) {
        if(!weapon[i]) continue;
        if(weapon[i] >= CODOL_WEAPON_STATE_WEAPONS) return 0;
        /* C1 40c82a/40c83c/40c84f accepts an exact selection in any
         * slot. Only automatic fallback uses conventional class grouping. */
        if(offhand_slot_of_weapon(weapon[i]) < 0) return 0;
    }
    if(!(slots = CODOL_PlayerStateOffhandMutable(ps))) return 0;
    /* Whole-loadout assignment replaces both automatic class selections.
     * Getters still describe the explicitly assigned classes. */
    state=state_of(ps);
    if(state) {
        state->offhand_primary_known=state->offhand_secondary_known=0;
        state->offhand_primary_class=weapon[0]?(unsigned char)weapon_def(weapon[0])->offhandClass:0;
        state->offhand_secondary_class=weapon[1]?(unsigned char)weapon_def(weapon[1])->offhandClass:0;
    }
    slots->known = 1;
    for(i = 0; i < CODOL_OFFHAND_SLOTS; ++i) slots->weapon[i] = (uint16_t)weapon[i];
    return 1;
}
void CODOL_WeaponStateOffhandReleased(playerState_t *ps,unsigned weapon)
{
    codol_ps_offhand_t *slots;
    unsigned slot;
    if(!ps || !weapon || !(slots=CODOL_PlayerStateOffhandMutable(ps))) return;
    slots->known=1;
    for(slot=0;slot<CODOL_OFFHAND_SLOTS;++slot)
        if(slots->weapon[slot]==weapon) slots->weapon[slot]=0;
}
int CODOL_WeaponStateOffhandSlot(const playerState_t *ps, unsigned slot, unsigned *weapon)
{
    const codol_ps_offhand_t *slots;
    if(!ps || !weapon || slot >= CODOL_OFFHAND_SLOTS) return 0;
    slots = CODOL_PlayerStateOffhandRead(ps);
    if(!slots->known) return 0;
    *weapon = slots->weapon[slot];
    return 1;
}

/* ---- Persistent offhand classes ----------------------------------
 * IW4 5d94d0 records the class; CoDOL needs a concrete slot selection as
 * well. C1 40c82a/40c83c/40c84f accept a weapon already in ANY slot before
 * their class-based empty-slot fallback. C1 41cb41..41cba8 raises the weapon
 * in the pressed slot directly, without a class-to-button check. Therefore
 * all five nonzero classes can be published in primary slot0 or secondary
 * slot1; class0 disables the requested slot. Each preference is independent.
 */
/* Prefer the first owned weapon the C1 selector can use. Keep an owned
 * fallback when all magazines are empty so later ammo grants need no new
 * script call. These slots are server-authored; C1 does no inventory scan.
 * Ground restrictions are checked when the input is executed, not used to
 * change equipment every time the player leaves the ground. */
static unsigned owned_weapon_of_class(const playerState_t *ps,unsigned class_index)
{
    unsigned weapon,fallback=0;
    int count=BG_GetNumWeapons();
    if(!class_index || count<=0) return 0;
    if(count>CODOL_WEAPON_STATE_WEAPONS) count=CODOL_WEAPON_STATE_WEAPONS;
    for(weapon=1;weapon<(unsigned)count;++weapon) {
        const struct WeaponDef *def;
        if(!owns_weapon(ps,weapon) || !(def=weapon_def(weapon)) ||
           (unsigned)def->offhandClass!=class_index) continue;
        if(!fallback) fallback=weapon;
        if(def->iClipIndex>=0 && def->iClipIndex<128 &&
           (ps->ammoclip[def->iClipIndex]!=0 || weapon_detonates(def))) return weapon;
    }
    return fallback;
}
void CODOL_WeaponStateRefreshOffhands(playerState_t *ps)
{
    const codol_weapon_state_t *state=state_of(ps);
    codol_ps_offhand_t *slots;
    unsigned slot;
    if(!state || !state->initialized) return;
    if(!(slots=CODOL_PlayerStateOffhandMutable(ps))) return;
    /* A take may also remove an alternate chain. Clear actual assignments
     * whose ownership vanished, not just the original API argument. */
    if(slots->known)
        for(slot=0;slot<CODOL_OFFHAND_SLOTS;++slot)
            if(slots->weapon[slot] && !owns_weapon(ps,slots->weapon[slot])) slots->weapon[slot]=0;
    if(state->offhand_primary_known) {
        slots->known=1;
        slots->weapon[0]=(uint16_t)owned_weapon_of_class(ps,state->offhand_primary_class);
    }
    if(state->offhand_secondary_known) {
        slots->known=1;
        slots->weapon[1]=(uint16_t)owned_weapon_of_class(ps,state->offhand_secondary_class);
    }
}
static int set_offhand_class(playerState_t *ps, unsigned class_index, int secondary)
{
    codol_weapon_state_t *state = ensure_state_of(ps);
    if(!state || class_index >= CODOL_OFFHAND_PRIMARY_CLASS_COUNT) return 0;
    if(!CODOL_PlayerStateOffhandMutable(ps)) return 0;
    if(secondary) {
        state->offhand_secondary_class = (unsigned char)class_index;
        state->offhand_secondary_known = 1;
    } else {
        state->offhand_primary_class = (unsigned char)class_index;
        state->offhand_primary_known = 1;
    }
    CODOL_WeaponStateRefreshOffhands(ps);
    return 1;
}
static int get_offhand_class(const playerState_t *ps, unsigned *class_index, int secondary)
{
    const codol_weapon_state_t *state = state_of(ps);
    if(!state || !state->initialized || !class_index) return 0;
    *class_index = secondary ? state->offhand_secondary_class : state->offhand_primary_class;
    return 1;
}
int CODOL_WeaponStateSetOffhandPrimaryClass(playerState_t *ps,unsigned class_index)
{
    return set_offhand_class(ps, class_index, 0);
}
int CODOL_WeaponStateOffhandPrimaryClass(const playerState_t *ps,unsigned *class_index)
{
    return get_offhand_class(ps, class_index, 0);
}
int CODOL_WeaponStateSetOffhandSecondaryClass(playerState_t *ps,unsigned class_index)
{
    return set_offhand_class(ps, class_index, 1);
}
int CODOL_WeaponStateOffhandSecondaryClass(const playerState_t *ps,unsigned *class_index)
{
    return get_offhand_class(ps, class_index, 1);
}
void CODOL_WeaponStateOffhandGranted(playerState_t *ps,unsigned weapon)
{
    if(ps && weapon && owns_weapon(ps,weapon)) CODOL_WeaponStateRefreshOffhands(ps);
}

/* Retained BG_LoadPlayerAnimTypes (_bg_weapons_load_obj.asm) fills these from
 * mp/playeranimtypes.txt; WeaponDef.playerAnimType indexes them. */
extern const char *g_playerAnimTypeNames[];
extern int g_playerAnimTypeNamesCount;

/* C1 BG_PlayerStateToEntityState 0x40d104..0x40d13d, entityState +0x60:
 *   weaponstate ps+0x278 in 16..20 (offhand init, prepare, hold, fire and
 *   offhand detonation - not 21, the end) and the offhand ps+0x328's
 *   definition +0x33c (player animation type) equal to the index of "hold"
 *   (0x41ea5b looks the name up and keeps it at 0x150c694)
 *   -> the offhand, else 0.
 * "hold" is the placed equipment: claymore, C4, bouncing betty, scrambler. */
static unsigned held_offhand_weapon(const playerState_t *ps)
{
    const struct WeaponDef *def;
    unsigned state;
    int i, hold = -1;
    if(ps->offHandIndex <= 0 || (unsigned)ps->offHandIndex >= CODOL_WEAPON_SLOTS ||
       !CODOL_TranslateEngineWeaponState((unsigned)ps->weaponstate, &state) ||
       state < 16 || state > 20) return 0;
    for(i = 0; i < g_playerAnimTypeNamesCount && i < 64; ++i)
        if(g_playerAnimTypeNames[i] && !Q_stricmp(g_playerAnimTypeNames[i], "hold")) { hold = i; break; }
    def = weapon_def((unsigned)ps->offHandIndex);
    return hold >= 0 && def && def->playerAnimType == hold ? (unsigned)ps->offHandIndex : 0;
}

void CODOL_WeaponStateCaptureEntityWeapon(const playerState_t *ps, struct entityState_s *es)
{
    unsigned primary = 0;
    int resolved;
    if(!ps || !es) return;
    /* An unresolvable pair is recorded as unresolved rather than left alone:
     * the consumer then reports the entity as uncaptured instead of publishing
     * either a guess or the pair some earlier frame captured for it. */
    resolved = CODOL_WeaponStatePrimaryWeapon(ps, &primary);
    CODOL_EntityStatePrimaryWeaponCaptured(es, primary, resolved);
    CODOL_EntityStateHeldOffhandCaptured(es, held_offhand_weapon(ps));
}

static int owns_weapon(const playerState_t *ps, unsigned weapon)
{
    return weapon < CODOL_WEAPON_STATE_WEAPONS && CODOL_WeaponBitsOwned(ps, weapon);
}
/* Has the ownership bitset moved since the clip records were last keyed? */
static int owned_changed(const codol_weapon_state_t *state, const playerState_t *ps)
{
    unsigned i;
    for(i = 0; i < CODOL_WEAPON_BIT_WORDS; ++i)
        if(state->owned[i] != CODOL_WeaponBitsOwnedWord(ps, i)) return 1;
    return 0;
}
static int clip_of(const struct WeaponDef *def)
{
    if(!def || def->iClipIndex < 0 || def->iClipIndex >= 128) return -1;
    return def->iClipIndex;
}
static codol_weapon_state_t *state_of(const playerState_t *ps)
{
    if(!ps || ps->clientNum < 0 || ps->clientNum >= MAX_CLIENTS) return NULL;
    return codol_weapon_states + ps->clientNum;
}
static codol_weapon_state_t *ensure_state_of(const playerState_t *ps)
{
    codol_weapon_state_t *state = state_of(ps);
    if(state && !state->initialized)
        CODOL_ResetClientWeaponState((unsigned)ps->clientNum);
    return state;
}
static unsigned second_rechamber(const codol_weapon_state_t *state,unsigned weapon)
{
    return weapon<CODOL_WEAPON_STATE_WEAPONS &&
        !!(state->second_rechamber[weapon>>5]&(1u<<(weapon&31)));
}
static void clear_records(codol_weapon_state_t *state)
{
    unsigned i;
    for(i = 0; i < CODOL_WEAPON_CLIP_SLOTS; ++i) {
        state->clips[i].clip_index = -1;
        state->clips[i].ammo[0] = state->clips[i].ammo[1] = 0;
    }
}
static codol_weapon_clip_t *record_for(codol_weapon_state_t *state, int clip_index)
{
    unsigned i;
    if(clip_index < 0) return NULL;
    for(i = 0; i < CODOL_WEAPON_CLIP_SLOTS; ++i)
        if(state->clips[i].clip_index == clip_index) return state->clips + i;
    return NULL;
}

void CODOL_ResetClientWeaponState(unsigned client)
{
    codol_weapon_state_t *state;
    if(client >= MAX_CLIENTS) return;
    state = codol_weapon_states + client;
    memset(state, 0, sizeof(*state));
    clear_records(state);
    state->initialized = 1;
    /* Reset only the live extension; captured snapshot/history hands belong
     * to their original frame and must survive a later respawn. The offhand
     * selection is the same kind of live state and the same kind of history:
     * a spawn clears what this client has selected, and every captured or
     * archived copy keeps the selection it was taken with. */
    CODOL_PlayerStateExtClearClientHand(client);
    CODOL_PlayerStateExtClearClientOffhand(client);
    /* C1 keeps the variable-zoom level in the playerState the spawn zeroes. */
    CODOL_VariableZoomResetClient(client);
}

int CODOL_WeaponStateRecoilRestrictTime(const playerState_t *ps)
{
    codol_weapon_state_t *state;
    unsigned hand;
    if(!ps) return 0;
    if(!(state = state_of(ps))) return ps->weaponRestrictKickTime;
    if(!state->shot_count) return ps->weaponRestrictKickTime;
    hand = state->shot_hands[state->shot_head];
    state->shot_head = (state->shot_head + 1) % CODOL_SHOT_RECORDS;
    state->shot_count -= 1;
    if(hand >= CODOL_WEAPON_HANDS || !hand) return ps->weaponRestrictKickTime;
    return state->hand[hand].restrict_time;
}

int CODOL_WeaponStateSecondBarrelArmed(const playerState_t *ps)
{
    return ps ? (int)CODOL_PlayerStateHandRead(ps)->second_barrel : 0;
}

int CODOL_WeaponStateShotRecord(const playerState_t *ps, unsigned slot,
                                unsigned *hand, unsigned *last_shot)
{
    const codol_ps_hand_t *carried;
    if(!ps || !hand || !last_shot || slot >= 4) return 0;
    carried = CODOL_PlayerStateHandRead(ps);
    if(!(carried->shot_known & (1u << slot))) return 0;
    *hand = (carried->shot_hand >> slot) & 1u;
    *last_shot = (carried->shot_last >> slot) & 1u;
    return 1;
}

int CODOL_WeaponStateSpinUpCharge(const playerState_t *ps, float *charge)
{
    if(!ps || !charge) return 0;
    *charge = (float)CODOL_PlayerStateHandRead(ps)->charge / 1000.0f;
    return 1;
}

void CODOL_ResetWeaponStates(void)
{
    unsigned client;
    for(client = 0; client < MAX_CLIENTS; ++client) CODOL_ResetClientWeaponState(client);
    /* A new zone re-registers definitions; drop the resolved dual-wield cache
     * rather than trusting pointers from the archive generation being left. */
    memset(codol_dual_wield_known, 0, sizeof(codol_dual_wield_known));
    /* The timing warnings are keyed by weapon index and a new zone renumbers
     * weapons, so a stale flag would silence a genuinely new gap. */
    CODOL_ResetWeaponTimingReports();
}
const codol_weapon_state_t *CODOL_ClientWeaponState(unsigned client)
{
    return client < MAX_CLIENTS ? codol_weapon_states + client : NULL;
}

/* ------------------------------------------------------------------ */
/* Inventory-keyed clip records                                        */
/* ------------------------------------------------------------------ */

/* Rebuild the fifteen clip records from the current inventory, in ascending
 * native weapon order so the slots agree with CODOL_BuildEngineAmmoBindings.
 * Existing magazines are carried over by key; a clip that has just entered the
 * inventory starts with both hands holding the engine's single magazine, which
 * is how a dual-wield weapon arrives from a spawn loadout or a pickup. Only
 * runs when ownership actually changed, so ordinary frames stay cheap. */
static void rekey_records(codol_weapon_state_t *state, const playerState_t *ps)
{
    codol_weapon_clip_t records[CODOL_WEAPON_CLIP_SLOTS];
    unsigned weapon, count = 0, i, j;
    for(i = 0; i < CODOL_WEAPON_CLIP_SLOTS; ++i) {
        records[i].clip_index = -1;
        records[i].ammo[0] = records[i].ammo[1] = 0;
    }
    for(weapon = 1; weapon < CODOL_WEAPON_STATE_WEAPONS && count < CODOL_WEAPON_CLIP_SLOTS; ++weapon) {
        const struct WeaponDef *def;
        int clip;
        if(!owns_weapon(ps, weapon) || !(def = weapon_def(weapon))) continue;
        if((clip = clip_of(def)) < 0) continue;
        for(i = 0; i < count; ++i) if(records[i].clip_index == clip) break;
        if(i < count) continue;
        records[count].clip_index = clip;
        records[count].ammo[0] = ps->ammoclip[clip];
        records[count].ammo[1] = CODOL_WeaponIsDualWieldFor(ps, weapon) ? ps->ammoclip[clip] : 0;
        /* A weapon just given (not owned before this rekey) arrives with both magazines full, as its first
         * magazine does: carrying the left one over from an earlier owner of the clip (the last life, or a
         * single-hand gun on the same clip) left an akimbo gun's left hand empty after a respawn. */
        if(!(state->owned[weapon >> 5] & (UINT32_C(1) << (weapon & 31)))) { ++count; continue; }
        for(j = 0; j < CODOL_WEAPON_CLIP_SLOTS; ++j) {
            if(state->clips[j].clip_index != clip) continue;
            records[count].ammo[1] = state->clips[j].ammo[1];
            break;
        }
        ++count;
    }
    memcpy(state->clips, records, sizeof(state->clips));
    for(i=0;i<CODOL_WEAPON_BIT_WORDS;++i) {
        state->owned[i]=CODOL_WeaponBitsOwnedWord(ps,i);
        state->second_rechamber[i]&=state->owned[i];
    }
}

/* ------------------------------------------------------------------ */
/* Weapon selection and the cached primary                             */
/* ------------------------------------------------------------------ */

/* Resolve the primary owning an alternate-mode weapon from the player's own
 * inventory. IW4 and C1 never do this: their PM_BeginWeaponChange is handed the
 * primary by the caller and refuses the switch without one (IW4 0x576468 and C1
 * 0x419cfb both error and clear the weapon). This search runs only at the
 * transition, when a directly scripted switch supplied no context, and its
 * result is then cached, so a later inventory change cannot alter the answer.
 * WeaponDef.altWeaponIndex is a forward link only; alternate definitions
 * registered for composed CoDOL weapons carry no back link (alpha0022
 * alt_weapons.py: partner defs ship with both alternate name fields empty). */
static unsigned owned_primary_for_alternate(const playerState_t *ps, unsigned alternate)
{
    unsigned weapon;
    for(weapon = 1; weapon < CODOL_WEAPON_STATE_WEAPONS; ++weapon) {
        const struct WeaponDef *def;
        if(!owns_weapon(ps, weapon) || !(def = weapon_def(weapon))) continue;
        if(def->inventoryType == WEAPINVENTORY_ALTMODE) continue;
        if(def->altWeaponIndex == alternate) return weapon;
    }
    return 0;
}

static void start_second_raise(codol_weapon_state_t *state, const playerState_t *ps,
                               const struct WeaponDef *def)
{
    codol_weapon_hand_t *hand = state->hand + 1;
    const codol_weapon_clip_t *record;
    unsigned animation;
    int time;
    int state_id = CODOL_WEAPONSTATE_RAISING;
    (void)ps;
    if(!def) return;
    record = record_for(state, clip_of(def));
    /* PM_Weapon's raise selection (PM_Weapon_2180/1150/1140/2090/1130): first,
     * alternate, quick, empty or ordinary raise, each with its own duration and
     * animation, and state 2 rather than 1 for the alternate one
     * (PM_Weapon_2270). This hand makes the choice from its own magazine and
     * from the put-away it just finished. */
    if(((unsigned)hand->animation & 0x1fu) == ANIM_DROP_ALT) {
        animation = ANIM_RAISE_ALT; time = def->iAltRaiseTime;
        state_id = CODOL_WEAPONSTATE_RAISING_ALT;
    } else if(!hand->state && !hand->time) {
        /* An idle hand (the gun before was one-handed) raises the way the first hand does. QA's raise
         * (qa3333 sub_423B10) picks one animation and time - first raise while the weapon record says it was
         * never raised, else quick raise after a quick drop, else the ordinary raise - and writes them into
         * every hand's state. Giving this hand the first raise every time made the left gun play its
         * first-raise flourish on each swap (akimbo M93R) or stutter against the client's prediction (akimbo
         * Desert Eagle), reported 2026-11-12. */
        /* The first hand's raise is often not chosen yet here (C1's PM_Weapon picks it later in the same frame),
         * so this is provisional: CODOL_WeaponStateUpdate copies hand 0's raise once it is known. */
        unsigned first = (unsigned)ps->weapAnim & 0x1fu;
        if(first == ANIM_FIRST_RAISE) { animation = ANIM_FIRST_RAISE; time = def->iFirstRaiseTime; }
        else if(first == ANIM_RAISE_QUICK) { animation = ANIM_RAISE_QUICK; time = def->quickRaiseTime; }
        else { animation = ANIM_RAISE; time = def->iRaiseTime; }
        state->second_raise_sync = 1;
    } else if(hand->state == CODOL_WEAPONSTATE_DROPPING_QUICK) {
        animation = ANIM_RAISE_QUICK; time = def->quickRaiseTime;
    } else if(record && !record->ammo[1]) {
        animation = ANIM_RAISE_EMPTY; time = def->iEmptyRaiseTime;
    } else {
        animation = ANIM_RAISE; time = def->iRaiseTime;
    }
    if(time <= 0) time = def->iRaiseTime > 0 ? def->iRaiseTime : 1;
    hand->state = state_id;
    hand->time = time;
    hand->delay = 0;
    hand->shot_pending = 0;
    hand->rechamber = second_rechamber(state,hand->weapon);
    hand->shot_count = 0;
    hand->animation = (int)(animation | ((~(unsigned)hand->animation) & ANIM_RESTART_BIT));
}

static void select_weapon(codol_weapon_state_t *state, playerState_t *ps,
                          unsigned previous, unsigned next)
{
    struct WeaponDef *def = weapon_def(next), *owner;
    unsigned primary = 0;
    int riot_shield = 0;
    state->hand[0].weapon = next;
    CODOL_WeaponReloadSelected(ps,next);
    /* C1 PM_BeginWeaponChange 0x41979a/0x4197a6: weapFlags bit 0x1000 follows
     * whether the incoming weapon's def+0x340 is 3 (riot shield). It reaches
     * the wire as C1 bit 0x1000 and clientState 0x01c riotShieldNext. */
    if(def && CODOL_GetNativeWeaponRiotShield(def,&riot_shield) && riot_shield)
        ps->weapFlags |= CODOL_WEAP_RIOTSHIELD_NEXT;
    else
        ps->weapFlags &= ~CODOL_WEAP_RIOTSHIELD_NEXT;
    if(!def) {
        /* Weapon 0 is the empty hand; both hands and the cache go with it. */
        state->primary_weapon = 0;
        state->dual_wield = 0;
        memset(state->hand + 1, 0, sizeof(state->hand[1]));
        return;
    }
    if(def->inventoryType != WEAPINVENTORY_ALTMODE) {
        /* alpha0022 weapon_spawn.py asserts ps+0x33c == ps+0x340 for an
         * ordinary weapon; C1's own pmove leaves the partner word at zero
         * because the reader only consults it for inventory type 3. Publish
         * the current weapon so both conventions read back identically. */
        primary = next;
    } else if((owner = weapon_def(previous)) != NULL && owner->altWeaponIndex == next) {
        primary = previous; /* The weapon we are switching away from owns it. */
    } else if((owner = weapon_def(state->primary_weapon)) != NULL &&
              owner->altWeaponIndex == next) {
        primary = state->primary_weapon; /* Already in the alternate pair. */
    } else {
        primary = owned_primary_for_alternate(ps, next);
        if(!primary)
            Com_PrintWarning(CON_CHANNEL_SERVER,
                "weapon state: alternate weapon '%s' selected with no primary in inventory\n",
                def->szInternalName ? def->szInternalName : "");
    }
    state->primary_weapon = primary;
    state->second_barrel = 0;
    state->dual_wield = CODOL_WeaponIsDualWieldFor(ps, next) ? 1u : 0u;
    /* C1 sets ps+0x35c from the weapon being selected and PM_StartWeaponAnim
     * clears the second hand outright when it is not dual wield (0x4180ec). */
    if(!state->dual_wield) { memset(state->hand + 1, 0, sizeof(state->hand[1])); return; }
    if(state->hand[1].state == CODOL_WEAPONSTATE_DROPPING ||
       state->hand[1].state == CODOL_WEAPONSTATE_DROPPING_QUICK)
        return; /* Still putting the previous weapon away on its own clock. */
    state->hand[1].weapon = next;
    start_second_raise(state, ps, def);
}

/* A scripted assignment replaces the weapon outside pmove. Resolve the pair
 * against the weapon this state still holds, which is the one being left, and
 * do it now rather than letting the next pmove frame infer it from a value two
 * assignments old. */
void CODOL_WeaponStateScriptedWeapon(playerState_t *ps, unsigned next)
{
    codol_weapon_state_t *state = ensure_state_of(ps);
    if(!state) return;
    if(next == state->hand[0].weapon) return;
    select_weapon(state, ps, state->hand[0].weapon, next);
}

/* codol_iw4SpawnRaise 1: setSpawnWeapon raises the weapon the way IW4 does
 * (first raise animation and duration, EV_FIRST_RAISE_WEAPON) instead of C1's
 * ready-at-once hand-over. Players only: bots also swap guns with it mid-life
 * (_codol_bots.gsc) and a first raise would hold their fire for up to two
 * seconds. The weapon is already marked used, so later switches raise normally. */
void __cdecl CODOL_WeaponStateSpawnRaise(playerState_t *ps, unsigned weapon)
{
    static cvar_t *enabled;
    const struct WeaponDef *def;
    int time;
    if(!enabled)
        enabled = Cvar_RegisterBool("codol_iw4SpawnRaise", qfalse, 0,
            "1 = setSpawnWeapon plays the IW4 first raise; 0 = the weapon is ready at once (C1)");
    if(!enabled->boolean || !ps || ps->pm_type >= 8 || ps->weapon != (int)weapon) return;
    if(CODOL_ClientIsBotClient((unsigned)ps->clientNum)) return;
    if(!(def = weapon_def(weapon))) return;
    time = def->iFirstRaiseTime > 0 ? def->iFirstRaiseTime : def->iRaiseTime;
    if(time <= 0) return;
    ps->weaponstate = CODOL_WEAPONSTATE_RAISING;
    ps->weaponTime = time;
    ps->weaponDelay = 0;
    ps->weapAnim = (int)(ANIM_FIRST_RAISE | ((~(unsigned)ps->weapAnim) & ANIM_RESTART_BIT));
    add_player_event(ps, (BGEvent)EV_FIRST_RAISE_WEAPON);
}

void CODOL_WeaponStateTakeWeapon(playerState_t *ps, unsigned weapon)
{
    codol_weapon_state_t *state = state_of(ps);
    CODOL_WeaponReloadRemoved(ps,weapon);
    if(!state || !weapon) return;
    if(!state->initialized) { CODOL_ResetClientWeaponState((unsigned)ps->clientNum); return; }
    if(weapon<CODOL_WEAPON_STATE_WEAPONS) {
        codol_ps_hand_t *carried=CODOL_PlayerStateHandMutable(ps);
        state->second_rechamber[weapon>>5]&=~(1u<<(weapon&31));
        if(carried) carried->second_rechamber[weapon>>5]&=~(1u<<(weapon&31));
    }
    /* IW4 and C1 both refuse an alternate mode with no primary; once the
     * primary is gone the cache cannot answer for it either. */
    if(state->primary_weapon == weapon && state->hand[0].weapon != weapon)
        state->primary_weapon = 0;
    if(state->hand[1].weapon == weapon) {
        memset(state->hand + 1, 0, sizeof(state->hand[1]));
        state->dual_wield = 0;
    }
    /* Clear actual assignments, including a primary slot holding a class
     * normally used by the tactical/equipment loadout slot. The shared take
     * epilogue reconciles the remaining inventory after ownership changes. */
    CODOL_WeaponStateOffhandReleased(ps, weapon);
}

/* PM_ResetWeaponState clears the engine machine and restarts the viewmodel
 * animation. C1 does the same for both hands at 0x419d77/0x419d7d and then lets
 * PM_StartWeaponAnim clear the second hand outright when the weapon is not dual
 * wield (0x4180ec). Loadout, cache and magazines are untouched. */
void CODOL_WeaponStateResetHands(playerState_t *ps)
{
    codol_weapon_state_t *state = state_of(ps);
    unsigned hand;
    if(!state) return;
    for(hand = 0; hand < CODOL_WEAPON_HANDS; ++hand) {
        state->hand[hand].state = CODOL_WEAPONSTATE_READY;
        state->hand[hand].time = 0;
        state->hand[hand].delay = 0;
        state->hand[hand].shot_pending = 0;
        state->hand[hand].shot_count = 0;
        state->hand[hand].trigger_held = 0;
    }
    if(!state->dual_wield) memset(state->hand + 1, 0, sizeof(state->hand[1]));
    /* C1's own weapon-state reset at 0x41a0c0 clears exactly one of the three
     * per-button offhand restrictions -- bit 0x10000, the equipment button --
     * in the same instruction stream that zeroes both hand weaponstates
     * (ps+0x278 and ps+0x294). The other two are not touched there and are not
     * touched here. */
    ps->weapFlags &= ~(int)CODOL_WEAP_OFFHAND_EQUIPMENT_DISABLED;
}

/* Publish hand state into the playerState extension (used by SetLeftClip). */
static void publish_hand(codol_weapon_state_t *state, playerState_t *ps)
{
    codol_ps_hand_t *out = CODOL_PlayerStateHandMutable(ps);
    const codol_weapon_hand_t *hand = state->hand + 1;
    unsigned i, charge;
    if(!out) return;
    out->dual_wield = state->dual_wield ? 1 : 0;
    memcpy(out->second_rechamber,state->second_rechamber,sizeof(out->second_rechamber));
    for(i=0;i<CODOL_WEAPON_BIT_WORDS;++i)out->fast_mag[i]&=CODOL_WeaponBitsOwnedWord(ps,i);
    out->second_barrel = state->second_barrel ? 1 : 0;
    out->fresh_pull = hand->fresh_pull ? 1 : 0;
    out->state = (unsigned char)(hand->state & 0x3f);
    out->shot_count = (unsigned char)(hand->shot_count & 7u);
    out->weapon = (uint16_t)(hand->weapon < CODOL_WEAPON_SLOTS ? hand->weapon : 0);
    out->primary_weapon = (uint16_t)(state->primary_weapon < CODOL_WEAPON_SLOTS ? state->primary_weapon : 0);
    out->animation = (uint16_t)((unsigned)hand->animation & 0x7ffu);
    out->time = (int16_t)clamp_int(hand->time, -32768, 32767);
    out->delay = (int16_t)clamp_int(hand->delay, -32768, 32767);
    out->restrict_time = (int16_t)clamp_int(hand->restrict_time, 0, 32767);
    charge = (unsigned)(state->spinup_charge * 1000.0f + 0.5f);
    out->charge = (uint16_t)(charge > 1000 ? 1000 : charge);
    out->shot_hand = out->shot_last = out->shot_known = 0;
    for(i = 0; i < 4; ++i) {
        if(!state->ring_known[i]) continue;
        out->shot_known |= (unsigned char)(1u << i);
        if(state->ring_hand[i]) out->shot_hand |= (unsigned char)(1u << i);
        if(state->ring_lastshot[i]) out->shot_last |= (unsigned char)(1u << i);
    }
    for(i = 0; i < CODOL_WEAPON_CLIP_SLOTS && i < CODOL_PS_HAND_CLIPS; ++i) {
        out->clip_index[i] = (int16_t)state->clips[i].clip_index;
        out->magazine[i] = (int16_t)clamp_int(state->clips[i].ammo[1], 0, 511);
    }
}

/* ------------------------------------------------------------------ */
/* Queries                                                             */
/* ------------------------------------------------------------------ */

int CODOL_WeaponStateHand(const playerState_t *ps, unsigned hand, codol_weapon_hand_t *out)
{
    const codol_ps_hand_t *carried;
    if(!ps || !out || hand >= CODOL_WEAPON_HANDS) return 0;
    carried = CODOL_PlayerStateHandRead(ps);
    memset(out, 0, sizeof(*out));
    if(hand) {
        out->weapon = carried->weapon;
        out->state = carried->state;
        out->animation = carried->animation;
        out->time = carried->time;
        out->delay = carried->delay;
        out->restrict_time = carried->restrict_time;
        out->shot_count = carried->shot_count;
        out->fresh_pull = carried->fresh_pull;
        if(carried->weapon<CODOL_WEAPON_STATE_WEAPONS)
            out->rechamber=!!(carried->second_rechamber[carried->weapon>>5]&
                (1u<<(carried->weapon&31)));
        return 1;
    }
    /* Hand 0 is the engine's own machine; read it live so a query made before
     * this frame's producer runs still reports the retained truth. */
    if(hand == 0) {
        out->weapon = ps->weapon;
        out->state = ps->weaponstate;
        out->animation = ps->weapAnim;
        out->time = ps->weaponTime;
        out->delay = ps->weaponDelay;
        out->restrict_time = ps->weaponRestrictKickTime;
        out->shot_count = ps->weaponShotCount;
        out->fresh_pull = ((unsigned)ps->weapFlags >> 8) & 1u;
        if(ps->weapon < CODOL_WEAPON_STATE_WEAPONS)
            out->rechamber = CODOL_WeaponBitsRechamberTest(ps, ps->weapon);
    }
    return 1;
}

int CODOL_WeaponStatePrimaryWeapon(const playerState_t *ps, unsigned *primary)
{
    const struct WeaponDef *def;
    unsigned carried;
    if(!ps || !primary) return 0;
    if(!ps->weapon) { *primary = 0; return 1; }
    if(!(def = weapon_def(ps->weapon))) return 0;
    if(def->inventoryType != WEAPINVENTORY_ALTMODE) { *primary = ps->weapon; return 1; }
    carried = CODOL_PlayerStateHandRead(ps)->primary_weapon;
    if(!carried || !weapon_def(carried)) return 0;
    *primary = carried;
    return 1;
}

int CODOL_WeaponStateClipAmmoByIndex(const playerState_t *ps, int clip_index, unsigned hand, int *ammo)
{
    const codol_ps_hand_t *carried;
    unsigned i;
    if(!ps || !ammo || hand >= CODOL_WEAPON_HANDS) return 0;
    *ammo = 0;
    if(clip_index < 0 || clip_index >= 128) return 1;
    /* The retained first-hand magazine is directly indexed by the definition's
     * clip key. It is already valid after giveweapon/setweaponammoclip, before
     * the next movement frame rebuilds the secondary-hand record list. */
    if(hand == 0) { *ammo = ps->ammoclip[clip_index]; return 1; }
    carried = CODOL_PlayerStateHandRead(ps);
    for(i = 0; i < CODOL_PS_HAND_CLIPS; ++i) {
        if(carried->clip_index[i] != clip_index) continue;
          /* Only the second hand uses the record bundle carried with ps. */
          *ammo = carried->magazine[i];
        return 1;
    }
    return 1;
}

int CODOL_WeaponStateClipAmmo(const playerState_t *ps, unsigned weapon, unsigned hand, int *ammo)
{
    const struct WeaponDef *def;
    if(!ps || !ammo || hand >= CODOL_WEAPON_HANDS) return 0;
    if(!(def = weapon_def(weapon))) { *ammo = 0; return 1; }
    return CODOL_WeaponStateClipAmmoByIndex(ps, clip_of(def), hand, ammo);
}

int CODOL_WeaponStateSetLeftClip(playerState_t *ps,unsigned weapon,int ammo)
{
    codol_weapon_state_t *state = ensure_state_of(ps);
    const struct WeaponDef *def=weapon_def(weapon);
    codol_weapon_clip_t *record;
    if(!state || !def || ammo<0 || !CODOL_WeaponIsDualWieldFor(ps, weapon))return 0;
    if(owned_changed(state,ps))rekey_records(state,ps);
    record=record_for(state,clip_of(def));
    if(!record)return 0;
    record->ammo[1]=ammo>def->iClipSize?def->iClipSize:ammo;
    publish_hand(state,ps);
    return 1;
}

int CODOL_WeaponStateIsSwitching(const playerState_t *ps)
{
    const codol_ps_hand_t *carried;
    if(!ps) return 0;
    if(is_switching_state(ps->weaponstate)) return 1;
    carried = CODOL_PlayerStateHandRead(ps);
    return carried->weapon && is_switching_state(carried->state);
}

int CODOL_WeaponStateIsReloading(const playerState_t *ps)
{
    if(!ps) return 0;
    /* IW4 5d9ec1..5d9efd tests both hand states, without a session or
     * current-weapon gate. Its reload family8..12 maps to native7..11:
     * reload, reload-again, segmented start/interruption, and reload-end. */
    return is_reload_state(ps->weaponstate) ||
           is_reload_state(CODOL_PlayerStateHandRead(ps)->state);
}

int CODOL_WeaponStateIsDualWielding(const playerState_t *ps)
{
    /* IW4 5d9e41 compares the stored playerState dual-wield field to exactly1.
     * Selection publishes our equivalent into the hand extension; use that
     * captured value rather than querying today's weapon asset or live slot. */
    return ps && CODOL_PlayerStateHandRead(ps)->dual_wield == 1;
}
