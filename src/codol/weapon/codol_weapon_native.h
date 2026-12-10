#ifndef CODOL_WEAPON_NATIVE_H
#define CODOL_WEAPON_NATIVE_H
#include "codol_assets.h"
#include "xassets/weapondef.h"
#include "codol_weapon_registry.h"
#include "codol_sound_native.h"
#include "codol_missile_stickiness.h"
#include "codol_bomb.h"
#include "codol_qa_damage_curve.h"
#pragma pack(push, 8)
#ifdef __cplusplus
extern "C" {
#endif
typedef struct {
    int rechamber_variant; /* Source +0x5b0, selected when ps+0x35c == 1. */
    int reload_variant; /* Source +0x5cc, alternate reload branch. */
    int reload_empty_variant; /* Source +0x5d8. */
    int reload_add_variant; /* Source +0x5e0. */
    int reload_empty_add; /* Source +0x5e4; IW3 has only one reload-add field. */
    int reload_empty_add_variant; /* Source +0x5e8. */
    int dive_in; /* Source +0x630; CoDOL dive state 0x1f. */
    int dive_out; /* Source +0x638; CoDOL dive state 0x21. */
    /* Fire type 6 spin-up: C1 0x418414 charges ps+0x5c0 by msec/+0xb3c while
     * the trigger is held and 0x418420 decays it by -msec/+0xb40, clamped to
     * 0..1; the fire gate 0x41b2f6 only opens at 1.0. The retained WeaponDef
     * has neither duration, so they stay in this extension record. */
    int spin_up; /* Source +0xb3c, milliseconds. */
    int spin_down; /* Source +0xb40, milliseconds. */
} codol_weapon_timing_extensions_t;
typedef struct {
    float (*points[4])[2]; /* Active graphs 0/1, then original graphs 0/1. */
} codol_native_weapon_graphs_t;
/* Copies serialized graph pairs into owned, aligned native arrays. Graph names
 * borrow archive lifetime. owner must be zero/prior, and out must stop using
 * its arrays before owner is freed. Failure preserves both outputs. */
int CODOL_BindNativeWeaponGraphs(const codol_weapon_tail_t *,struct WeaponDef *,codol_native_weapon_graphs_t *);
void CODOL_FreeNativeWeaponGraphs(codol_native_weapon_graphs_t *);
/* Assigns registration keys, defaulting empty ammo/clip names to internalName.
 * Empty shared-cap names disable sharing. Borrowed names; indices untouched. */
int CODOL_ApplyNativeWeaponAmmoNames(const codol_weapon_ammo_names_t *,const char *internalName,struct WeaponDef *);
/* C1 surface IDs are retained by the collision material loader. These arrays
 * have 31 entries, unlike the retained WeaponDef's 29-entry arrays. */
#define CODOL_WEAPON_BOUNCE_SURFACES 31
typedef struct {
    float parallel[CODOL_WEAPON_BOUNCE_SURFACES];
    float perpendicular[CODOL_WEAPON_BOUNCE_SURFACES];
    unsigned char rolling; /* C1 +bdb, checked with dvar1194. */
} codol_weapon_bounce_t;
/* Returns parallel/perpendicular in out[0]/out[1], without changing out on
 * missing definition or invalid surface. Never indexes the IW3 arrays. */
int CODOL_GetNativeWeaponBounce(const struct WeaponDef *,unsigned surface,float out[2]);
int CODOL_GetNativeWeaponRolling(const struct WeaponDef *,int *enabled);
int __cdecl CODOL_BulletCurveDamage(const struct WeaponDef *definition,const float *origStart,const float *hitPos);
/* Main-thread shooter context around ClientThink_real so Bullet_Process / Bullet_Fire
 * evaluate the shooter's composed 3.19 weapon damage curve (+0x0D10/+0x0D28) and FMJ
 * penetration tier (+0x0E6C) instead of only the unattached base WeaponDef. */
void CODOL_BulletBeginShooter(int clientNum, unsigned engineWeapon);
void CODOL_BulletEndShooter(void);
typedef struct {
    const char *pickup;         /* Sound slot 0, source +0x364. */
    const char *pickup_player;  /* Sound slot 1, source +0x368. */
    const char *proj_explosion; /* Tail sound record at source +0x7c0. */
} codol_native_weapon_sounds_t;
/* Applies 28 verified shared animation-name roles from a resolved source view.
 * Unverified native slots remain unchanged. The caller must retain the complete
 * source view (all 144 slots) for CoDOL variants; names borrow archive lifetime.
 * This does not load XAnimParts or translate network animation IDs. */
int CODOL_ApplyNativeWeaponAnimationNames(const codol_weapon_animations_t *,struct WeaponDef *);
typedef struct {
    struct WeaponDef definition;
    unsigned source_weapon_class; /* C1 +0x344, before retained class mapping. */
    codol_bomb_weapon_t bomb; /* C1 source types and explicit-velocity launch data. */
    codol_weapon_timing_extensions_t timings;
    codol_missile_stickiness_t missile_stickiness;
    codol_weapon_bounce_t bounce;
    float shield_damage_multiplier;
    unsigned char inherits_perks; /* C1 +0xbc2; script query 0x541a80. */
    unsigned char lock_warning_gate; /* C1 +0xbbd; firing checks at 0x41b9f3. */
    unsigned char dual_wield; /* C1 +0xbd5; read at 0x419d51 to set ps+0x35c. */
    unsigned char riot_shield; /* C1 +0x340 == 3; PM 0x41979a sets weapFlags 0x1000 while raising it. */
    unsigned char ads_reload; /* C1 +0xbca; permits ADS through reload states. */
    unsigned char dual_mag; /* C1 +0xbc7; alternating quick reload magazine. */
    /* Two grenade-type behaviours the retained WeaponDef cannot express:
     * +0xbe0 makes the weapon fire on the second trigger alone (C1 0x41b207,
     * the remote-detonated equipment), and +0xbe4 makes it pin its weapon
     * time whatever the trigger quota says (0x41ae09, the plant weapons). */
    unsigned char detonate_trigger, hold_pin;
    /* +0xbe5 requires the player to be standing on something before the weapon
     * may be raised or fired: C1 tests it against ps+0xa8 -- groundEntityNum,
     * which the movement code writes with the 0x7ff sentinel throughout and
     * BG_PlayerStateToEntityState publishes at 0x40d15b -- in
     * PM_Weapon_CheckForOffHand at 0x41cbcd and again in the fire request at
     * 0x41b2aa. */
    unsigned char requires_ground;
    /* +0xbec lets the cancel button 0x400000 end an offhand before it is
     * thrown: C1 0x41c638 in the hold and 0x41ceb2 in init/prepare. */
    unsigned char offhand_cancel;
    /* +0x560: the weapon never spends a round. C1 0x41e3cf skips the magazine
     * decrement and 0x41b94d the ammo test for it, and its clip registration
     * 0x41f3f0 gives it no clip pool entry (def+0x570 = -1). Of the shipped
     * definitions only minigun_zm (the zombies Death Machine) sets it. */
    unsigned char unlimited_ammo;
    unsigned char silenced; /* C1 muzzle tag selector 548f1d: source +bda. */
    /* Definition bytes C1 exposes to script: a builtin loads the registered
     * definition and pushes the byte. +0xbf3/+0xbf4/+0xbf5 have no other
     * reader in C1's .text; +0xbe6 is also read by cgame (0x477433,
     * 0x483a4f), which the server does not run. */
    unsigned char thermal_scope, hpbt, gps, id_lock;
    /* +0x944..+0x94c: the scope's zoom FOV per variable-zoom level. C1
     * PM_UpdateVariableZoom 0x418480 steps ps+0x5c4 through the levels whose
     * FOV is non-zero (0x4184e2) and the view reads the chosen one at 0x4716ea;
     * a weapon with only +0x944 set has one level and no variable zoom. */
    float zoom_fov[3];
    const char *partner_weapon_name; /* Source +b88; separate from the +b78 alternate. */
    const char *script_mods; /* Source +a24, returned by C1 GetWeaponScriptMods. Not IW3 szScript. */
    const XModel *source_models[11]; /* All leading references, including unbound roles. */
    const char *source_strings[4]; /* Retain leading names with original source order. */
    codol_native_weapon_graphs_t graphs;
    codol_weapon_animations_t animations;
    const struct XAnimParts *animation_parts[144]; /* Borrowed archive-owned native payloads. */
    codol_weapon_hide_tag_handles_t hide_tags;
    /* QA/3.19 definitions (codol_qa_weapon_native.c): the six-point damage curve the bullet path evaluates;
     * definition.damage/minDamage/fMax/fMinDamageRange hold its endpoints. */
    int qa_source;
    codol_qa_damage_curve_t qa_damage_curve;
    const char *qa_animation_names[168]; /* QA's 3 x 56 name slots as shipped, mapped or not */
    /* QA +0xd30: the weapon a stuck bolt becomes (crossbow_mp -> explosive_crossbow_bolt_mp); NULL for none */
    const char *qa_bolt_weapon;
} codol_native_weapon_core_t;
/* Exact definition identity, including archive generations retained by live
 * native users. Returned tags borrow that definition's lifetime. */
int CODOL_GetNativeWeaponHideTags(const struct WeaponDef *,const codol_weapon_hide_tag_handles_t **);
int CODOL_GetNativeWeaponSilenced(const struct WeaponDef *,int *);
/* Source +a24 of this exact definition: script-mod string. Never null on
 * success; empty when the weapon carries none. 0 not a CoDOL core. */
int CODOL_GetNativeWeaponScriptMods(const struct WeaponDef *,const char **);
/* One of the script-only definition bytes of this exact definition.
 * 0 when the definition is not a CoDOL core. */
typedef enum {
    CODOL_WEAPON_SCRIPT_FLAG_THERMAL_SCOPE, /* +0xbe6 */
    CODOL_WEAPON_SCRIPT_FLAG_HPBT,          /* +0xbf3 */
    CODOL_WEAPON_SCRIPT_FLAG_GPS,           /* +0xbf4 */
    CODOL_WEAPON_SCRIPT_FLAG_ID_LOCK        /* +0xbf5 */
} codol_weapon_script_flag_t;
int CODOL_GetNativeWeaponScriptFlag(const struct WeaponDef *,codol_weapon_script_flag_t,int *);
void CODOL_FreeNativeWeaponCore(codol_native_weapon_core_t *);
/* Resolve mounted 3.19/QA weapon views and engine model/tag/animation providers, then build the core.
 * 1 ready, 0 absent weapon, -1 invalid/unresolved dependency. Atomic output. */
int CODOL_LoadEngineWeaponCore(const char *,codol_native_weapon_core_t *);
/* Source line in codol_weapon_loader.c where the last core build failed; 0 if none. */
int CODOL_EngineWeaponCoreFailureLine(void);
/* codol_weapon_native.c: first failing line of the last core build, 0 if none. */
int CODOL_NativeWeaponCoreFailureLine(void);
void CODOL_ResetNativeWeaponCoreFailure(void);
/* Stock registry replay from resolved mounted 3.19/QA weapon names and flags. */
int CODOL_RegisterMountedWeaponKeys(codol_weapon_registry_t *,unsigned,const char *);
/* Dependency tail of a mounted 3.19/QA weapon through its role-keyed views
 * (codol_qa_weapon_native.h). 1 ready, 0 absent, -1 invalid. */
int CODOL_LoadWeaponTail(const char *,codol_weapon_tail_t *);
/* Archive-owned startup definition. The callback composes engine dependencies;
 * only defaultweapon_mp is accepted. Failed construction is not cached. */
int CODOL_LoadMountedDefaultWeapon(const char *,
    int (*build)(const char *,codol_native_weapon_core_t *),const struct WeaponDef **);
/* Archive-owned stock definitions through the native core builder. Cache by
 * winning asset identity, preserve old pointers across mounted overrides, and
 * do not cache failures. Core completeness restrictions still apply. */
int CODOL_LoadMountedNativeWeapon(const char *,
    int (*build)(const char *,codol_native_weapon_core_t *),const struct WeaponDef **);
/* Query metadata by the exact registered definition, including retained archive
 * generations. Unknown pointers fail without changing the output. */
int CODOL_GetNativeWeaponInheritsPerks(const struct WeaponDef *,int *);
/* The QA weapon a stuck bolt of this definition becomes (core qa_bolt_weapon); NULL for none. */
const char *CODOL_GetNativeWeaponBoltWeapon(const struct WeaponDef *);
int CODOL_GetNativeWeaponLockWarningGate(const struct WeaponDef *,int *);
/* Resolver for CODOL_SetWeaponDualWieldResolver in codol_weapon_state.h. */
int CODOL_GetNativeWeaponDualWield(const struct WeaponDef *,int *);
/* C1 weapType word +0x340 == 3 (riot shield); feeds CODOL_WEAP_RIOTSHIELD_NEXT. */
int CODOL_GetNativeWeaponRiotShield(const struct WeaponDef *,int *);
/* C1 +0xbca, consumed by the native ADS-fraction producer. */
int CODOL_GetNativeWeaponAdsReload(const struct WeaponDef *,int *);
int CODOL_GetNativeWeaponReloadData(const struct WeaponDef *,int *dual_mag,
    codol_weapon_timing_extensions_t *);
/* One of the 144 retained source animation-name slots (3 banks of 48, source
 * +0x7c + 4*slot). NULL or "" means the client registers that slot as idle. */
int CODOL_GetNativeWeaponAnimationName(const struct WeaponDef *,unsigned slot,const char **);
/* codol_weapon_timing_extensions_t.rechamber_variant, which C1 selects
 * instead of iRechamberTime while the akimbo flag is set (0x4190ba).
 * Resolver for CODOL_SetWeaponRechamberDualWieldResolver. */
int CODOL_GetNativeWeaponRechamberDualWield(const struct WeaponDef *,int *);
/* Spin-up charge and decay durations, for CODOL_SetWeaponSpinUpResolver. */
int CODOL_GetNativeWeaponSpinUp(const struct WeaponDef *,int *up_ms,int *down_ms);
/* The two grenade-type booleans, for the resolvers in codol_weapon_state.h. */
int CODOL_GetNativeWeaponDetonateTrigger(const struct WeaponDef *,int *);
int CODOL_GetNativeWeaponClass(const struct WeaponDef *,unsigned *);
/* A QA definition of QA's melee class (12: katana, ring sword, knives): the engine has no melee weapon. */
int CODOL_IsQAMeleeWeapon(const struct WeaponDef *);
int CODOL_GetNativeWeaponHoldPin(const struct WeaponDef *,int *);
int CODOL_GetNativeWeaponOffhandCancel(const struct WeaponDef *,int *);
int CODOL_GetNativeWeaponUnlimitedAmmo(const struct WeaponDef *,int *);
/* The three variable-zoom FOVs (source +0x944..+0x94c) of a registered definition. */
int CODOL_GetNativeWeaponZoomFov(const struct WeaponDef *,float out[3]);
/* WeaponDef +0xbe5, for CODOL_SetWeaponRequiresGroundResolver. */
int CODOL_GetNativeWeaponRequiresGround(const struct WeaponDef *,int *);
#ifdef __cplusplus
}
#endif
#pragma pack(pop)
#endif
