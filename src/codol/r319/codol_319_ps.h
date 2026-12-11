/* CoD Online 3.19.26.22 playerState fields the 3.19 PM_Weapon call tree (0x42B4E0) reads or writes, by 3.19 offset;
 * generated from r1-mod build/pmweapon319/ps_fields_319.tsv (QA field index, QA offset, 3.19 index and offset, the
 * engine value codol_qa_playerstate.c sends for it). docs/CODOMP319_WEAPONS.md milestone (a).
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_319_PS_H
#define CODOL_319_PS_H

#define CODOL_319_PS_WEAPSTATE 700   /* weapState[2], stride 0x1C: anim, time, delay, restrict kick, state (+16), fire latch, shot count */
#define CODOL_319_PS_WEAPSTATE_STRIDE 0x1C
#define CODOL_319_PS_WEAPON 1016     /* weapCommon.weapon */
#define CODOL_319_PS_WEAPONS 756     /* 15 held weapon ids */
#define CODOL_319_PS_WEAPON_RECORDS 816 /* 15 x 12 bytes: 5 flag bytes, +8 a 12-bit value 3.19 added */
#define CODOL_319_PS_ADS_FRAC 1028
#define CODOL_319_PS_PM_FLAGS 12

/* {3.19 offset, QA field index, engine value or "" when the QA path sends none} */
#define CODOL_319_PS_FIELDS_USED \
    {264, 1, "ps->event_sequence & 0xFFu"}, /* eventSequence */ \
    {300, 2, ""}, /*  */ \
    {704, 3, "(uint32_t)(uint16_t)(int16_t)ps->weapon_time"}, /*  */ \
    {224, 5, "ps->torso_timer & 0xFFFFu"}, /* torsoTimer */ \
    {1032, 6, "fbits(ps->aim_spread)"}, /* aimSpreadScale (C1 +0x34c) */ \
    {220, 7, "ps->legs_anim & 0x7FFu"}, /* legsAnim */ \
    {48, 8, "fbits(ps->origin[0])"}, /*  */ \
    {700, 9, "ps->weapon_anim & 0x7FFu"}, /* weapState[0].weapAnim (C1 +0x268) */ \
    {56, 10, "fbits(ps->origin[2])"}, /*  */ \
    {52, 11, "fbits(ps->origin[1])"}, /*  */ \
    {44, 12, "ps->bob_cycle & 0xFFu"}, /* bobCycle (ps+24) */ \
    {64, 13, "fbits(ps->velocity[1])"}, /*  */ \
    {60, 14, "fbits(ps->velocity[0])"}, /*  */ \
    {68, 16, "fbits(ps->velocity[2])"}, /*  */ \
    {716, 17, "ps->weaponstate & 63u"}, /* weapState[0].weaponState */ \
    {356, 18, "fangle(ps->yaw)"}, /*  */ \
    {12, 20, "ps->pm_flags"}, /* pm_flags */ \
    {268, 21, ""}, /*  */ \
    {284, 23, ""}, /*  */ \
    {292, 24, ""}, /*  */ \
    {228, 27, "ps->torso_anim & 0x7FFu"}, /* torsoAnim */ \
    {260, 28, "ps->eflags"}, /* eFlags (C1 +0xec) */ \
    {664, 30, ""}, /*  */ \
    {364, 38, "(uint32_t)(uint8_t)(int8_t)ps->view_height_target"}, /*  */ \
    {1016, 39, "ps->weapon & 0x3FFu"}, /* weapCommon.weapon */ \
    {1020, 40, ""}, /*  */ \
    {1028, 41, "fbits(ps->pos_frac)"}, /* weapCommon.fWeaponPosFrac */ \
    {708, 44, "(uint32_t)(uint16_t)(int16_t)ps->weapon_delay"}, /*  */ \
    {192, 47, "entity_ref(ps->ground_entity)"}, /* groundEntityNum */ \
    {8, 52, "(uint32_t)(uint16_t)(int16_t)ps->pm_time"}, /*  */ \
    {996, 53, "ps->offhand & 0x3FFu"}, /* offHandIndex (ps+812) */ \
    {16, 54, "ps->other_flags & 0x0FFFFFFFu"}, /*  */ \
    {76, 57, "CODOL_QA_ENTITY_NONE"}, /* throwbackGrenadeOwner */ \
    {344, 59, "ps->client_num"}, /* clientNum */ \
    {744, 62, "ps->hand1_state & 63u"}, /*  */ \
    {164, 63, "ps->gravity"}, /*  */ \
    {412, 74, ""}, /*  */ \
    {1024, 77, "ps->weap_flags & 0x2u"}, /*  */ \
    {596, 78, "CODOL_QA_ENTITY_NONE"}, /* cursorHintEntIndex */ \
    {72, 79, ""}, /*  */ \
    {376, 81, "(uint32_t)(uint8_t)(int8_t)ps->view_height_lerp_target"}, /*  */ \
    {4, 83, "ps->pm_type"}, /* pm_type */ \
    {252, 84, "ps->corpse_index & 7u"}, /* corpseIndex */ \
    {14116, 85, ""}, /*  */ \
    {724, 87, "ps->shot_count & 7u"}, /* weapState[0].weaponShotCount */ \
    {372, 92, "(uint32_t)ps->view_height_lerp_time"}, /*  */ \
    {488, 94, "fbits(ps->prone_direction)"}, /* proneDirection */ \
    {696, 99, "ps->mantle_flags & 0xFFu"}, /* mantleState.flags */ \
    {208, 102, ""}, /*  */ \
    {1048, 106, ""}, /*  */ \
    {736, 107, "(uint32_t)(uint16_t)(int16_t)ps->hand1_delay"}, /*  */ \
    {1000, 109, "ps->offhand_slot[k]"}, /*  */ \
    {1004, 110, ""}, /*  */ \
    {1008, 111, ""}, /*  */ \
    {1012, 112, ""}, /*  */ \
    {692, 113, "ps->mantle_trans_index & 15u"}, /* mantleState.transIndex */ \
    {212, 114, ""}, /*  */ \
    {80, 117, ""}, /* throwBackGrenadeTimeLeft */ \
    {84, 118, ""}, /* throwBackWeapon */ \
    {720, 121, "ps->weapon_latch & 1u"}, /* weapState[0] fire latch (C1 +0x27c) */ \
    {1412, 123, ""}, /*  */ \
    {1416, 124, ""}, /*  */ \
    {1420, 125, ""}, /*  */ \
    {124, 126, ""}, /*  */ \
    {752, 140, "ps->hand1_shot_count & 7u"}, /*  */ \
    {1396, 148, "(uint32_t)ps->melee_charge_time"}, /* meleeChargeTime (ps+1200) */ \
    {1388, 149, "fangle(ps->melee_charge_yaw)"}, /* meleeChargeYaw */ \
    {1392, 150, "ps->melee_charge_dist & 0xFFu"}, /* meleeChargeDist (ps+1196) */ \
    {1400, 151, ""}, /*  */ \
    {1404, 152, ""}, /*  */ \
    {40, 154, ""}, /*  */ \
    {1720, 158, ""}, /*  */ \
    {732, 162, "(uint32_t)(uint16_t)(int16_t)ps->hand1_time"}, /*  */ \
    {748, 163, "ps->hand1_latch & 1u"}, /*  */ \
    {668, 172, ""}, /*  */ \
    {200, 177, "fbits(ps->ladder_vec[1])"}, /* vLadderVec y (ps+180) */ \
    {604, 178, ""}, /*  */ \
    {204, 188, "fbits(ps->ladder_vec[2])"}, /* vLadderVec z (ps+184) */ \
    {712, 189, "(uint32_t)(uint16_t)(int16_t)ps->restrict_kick"}, /*  */ \
    {188, 191, "fangle(ps->delta_angles[2])"}, /*  */ \
    {532, 203, ""}, /*  */ \
    {1724, 208, ""}, /*  */ \
    {1732, 209, ""}, /*  */ \
    {172, 217, "fbits(1.0f)"}, /*  */ \
    {168, 218, ""}, /*  */ \
    {172, 219, ""}, /*  */ \
    {1036, 220, ""}, /*  */ \
    {672, 221, ""}, /*  */ \
    {676, 222, ""}, /*  */ \
    {92, 228, ""}, /*  */ \
    {96, 229, ""}, /*  */ \
    {100, 230, ""}, /*  */ \
    {14616, 232, ""}, /*  */ \

#endif
