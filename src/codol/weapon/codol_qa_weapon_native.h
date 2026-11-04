/* QA 3.3.3.3 weapon asset (0xE28 bytes) -> engine WeaponDef scalars, by field meaning.
 * Every offset comes from docs/qa_weapon_server_fields.tsv, which records the evidence for each one (QA client
 * reader, value runs across shared weapons, or identity). Nothing is re-laid into the 1.1.1.13 struct.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_QA_WEAPON_NATIVE_H
#define CODOL_QA_WEAPON_NATIVE_H
#include "codol_weapon_native.h"
#include "codol_qa_damage_curve.h"
#pragma pack(push, 8)
#ifdef __cplusplus
extern "C" {
#endif
#define CODOL_QA_WEAPON_SIZE 0xE28u
/* QA data with no retained WeaponDef field, kept beside the definition. */
#define CODOL_QA_WEAPTYPE_MELEE 5u   /* QA type/class/inventory name tables, qa3333 0xCE3F78 */
#define CODOL_QA_WEAPCLASS_MELEE 12u
#define CODOL_QA_INVENTORY_MELEE 6u
typedef struct {
    unsigned qa_type, qa_class, qa_inventory; /* as shipped; melee has no native equivalent */
    codol_qa_damage_curve_t damage_curve;  /* +0xBB4/+0xBCC; the engine's two-point fields hold its endpoints */
    int ammo_in_magazines;                 /* +0xDAC: max/start ammo count magazines of iClipSize (sub_429D20) */
    int max_magazines, start_magazines;    /* +0x6C4/+0x6AC as shipped, before the magazine multiply */
    float shield_damage_multiplier;        /* location slot 19 (+0xC3C) */
    float zoom_fov[3];                     /* +0xAC4 */
    codol_weapon_bounce_t bounce;          /* +0x940/+0x9BC tables, rolling byte +0xD8A */
    codol_weapon_timing_extensions_t timings;
    uint8_t inherits_perks, lock_warning_gate, dual_mag, ads_reload, dual_wield, detonate_trigger,
        hold_pin, requires_ground, offhand_cancel, thermal_scope, hpbt, gps, id_lock;
} codol_qa_weapon_extras_t;
/* Fill the scalar part of out (timings, ammo, damage, melee, fuse, projectile, fire mode, lock, recoil, ADS,
 * movement, spread, type/class, turret) and extras from a QA weapon asset. Pointer fields (names, models,
 * animations, effects, sounds, graphs) are left to the QA mounted-weapon loaders. Values are validated like the
 * 1.1.1.13 builder (non-negative counts and times, finite floats, 0/1 flags, enums in range). 1 on success;
 * 0 leaves out and extras unchanged. CODOL_QANativeWeaponFailureOffset names the first rejected QA offset. */
int CODOL_ApplyQANativeWeaponScalars(const uint8_t *qa, size_t size, struct WeaponDef *out,
    codol_qa_weapon_extras_t *extras);
unsigned CODOL_QANativeWeaponFailureOffset(void);
/* A mounted QA weapon expressed through the engine-side views the 1.1.1.13 path already consumes (sound bindings,
 * graphs, registration strings, hide tags, muzzle/brass effects). Each slot is placed by role, not by position:
 *  - models: QA has no hand model, so QA slot i is 1.1.1.13 slot i+1 (view gun 0, world gun 2, clip 4, view knife
 *    6, world knife 7 -- names read from the running QA client's loaded definitions);
 *  - animations: QA's first 56-name set through qa_animation_slots (QA anim dispatcher sub_557390 plus loaded
 *    names); sets 2/3 (akimbo right/left, used when ps+864 == 1, sub_42F0B0) stay in qa_animation_names;
 *  - muzzle flash view/world = QA +0x498[0..1]; brass = +0x580[0..3]; ammo names +0x6B4/+0x6BC/+0x6CC;
 *  - tail entries take the 1.1.1.13 offset of the same-role slot as their key (the two stream tables agree in
 *    kind, count and order for every one of them).
 * QA-only slots (attachment flash lists +0x3B8/+0x418, extra materials +0x69C, second tracer +0xC50, physics
 * preset +0x8B4, strings +0xE08/+0xE18) are not carried. */
typedef struct {
    codol_mounted_weapon_t source;           /* the QA asset and its four leading strings */
    codol_weapon_model_t models[11];         /* 1.1.1.13 roles; [0] (hands) stays empty */
    codol_weapon_animations_t animations;    /* 1.1.1.13 slot layout */
    const char *qa_animation_names[168];
    codol_weapon_effects_t effects;
    codol_weapon_visuals_t visuals;
    codol_weapon_sounds_t sounds;
    codol_weapon_ammo_names_t ammo;
    codol_weapon_tail_t tail;
    codol_weapon_hide_tags_t hide_tags;
} codol_qa_weapon_views_t;
/* 1.1.1.13 animation slot for a QA first-set slot, -1 when the role has no 1.1.1.13 slot. */
int CODOL_QAAnimationSlot(unsigned qa_slot);
/* 1 on success; 0 when a required slot is missing or malformed (out unchanged). */
int CODOL_QAWeaponViews(const codol_qa_mounted_weapon_t *, codol_qa_weapon_views_t *out);
/* Build the engine core from a mounted QA weapon: scalars from CODOL_ApplyQANativeWeaponScalars, pointer roles
 * from the views, the damage curve kept in the core. models are resolved engine XModels in the views' roles. Same
 * ownership and atomicity rules as CODOL_BuildNativeWeaponCore. */
int CODOL_BuildNativeQAWeaponCore(const codol_qa_weapon_views_t *, const XModel *const models[11],
    const codol_weapon_hide_tag_handles_t *, codol_native_weapon_core_t *out);
#ifdef __cplusplus
}
#endif
#pragma pack(pop)
#endif
