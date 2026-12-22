/* QA 3.3.3.3 playerState field writer. See codol_qa_playerstate.h.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_qa_playerstate.h"
#include "codol_319_csmap.h"
#include "codol_319_entities.h"
#include <math.h>
#include <stdio.h>
#include <string.h>
#ifndef _WIN32
#include <strings.h>
#define _stricmp strcasecmp
#define _strnicmp strncasecmp
#endif

/* QA field codes (net field table, tests/qa_oracle/qa_netfields_aligned.json). */
enum { QA_TIME = -97, QA_FLOAT = -88, QA_ANGLE = -87, QA_S8 = -8, QA_S16 = -16, QA_FLAGS30 = -98,
       QA_DELTA_ANGLE = -100, QA_ZERO_BIT_101 = -101, QA_ZERO_BIT_57 = -57, QA_FLOAT0 = 0,
       QA_EVSEQ = -75, QA_FLAGS31_319 = -102, QA_EVENT319 = -194 /* internal */ };

/* Fields with change hint 2 are not gap-coded when below the last written index:
 * they follow the gap-coded list, always present (index, code). */
static const struct { unsigned index; int code; } hint2[] = {
    {82, QA_ZERO_BIT_101}, {89, 1}, {93, 1}, {98, 1}, {101, 1}, {104, 16}, {106, 1}, {122, QA_ZERO_BIT_57},
};

typedef struct { unsigned index; int code; uint32_t value, param; } qa_field_t;

static uint32_t fbits(float value)
{
    uint32_t word;
    memcpy(&word, &value, sizeof(word));
    return word;
}

static uint32_t fangle(float degrees)
{
    long v = lround((double)degrees * (65536.0 / 360.0));
    return (uint32_t)(v & 0xFFFF);
}

/* Gap-coded changed-field index, mode 4. */
static void gap(codol_msg_t *m, unsigned distance)
{
    unsigned run;
    if (!distance) { m->failed = 1; return; }
    if (distance == 1) { CODOL_WriteBits(m, 1, 1); return; }
    CODOL_WriteBits(m, 0, 1);
    run = distance - 1;
    while (run >= 15) { CODOL_WriteBits(m, 15, 4); run -= 15; }
    CODOL_WriteBits(m, run, 4);
}

/* Positive width n (and -8/-16): zero bit, or set bit + low (n & 7) bits + whole bytes. */
static void width_value(codol_msg_t *m, unsigned n, uint32_t value)
{
    unsigned low = n & 7u, shift;
    if (n < 32) value &= (UINT32_C(1) << n) - 1;
    if (!value) { CODOL_WriteBits(m, 0, 1); return; }
    CODOL_WriteBits(m, 1, 1);
    if (low) CODOL_WriteBits(m, value & ((1u << low) - 1), low);
    for (shift = low; shift < n; shift += 8) CODOL_WriteByte(m, (value >> shift) & 0xFFu);
}

static void field(codol_msg_t *m, int code, uint32_t value, uint32_t param)
{
    switch (code) {
    case QA_EVENT319: {                         /* 3.19: the same form, 3.19's event numbers and widths */
        unsigned bits = CODOL_319EventParamBits(value);
        if (value >= CODOL_319_EVENTS) { m->failed = 1; break; }
        CODOL_WriteBits(m, 1, 1); CODOL_WriteByte(m, (uint8_t)value);
        if (bits) {
            if (bits < 32) param &= (UINT32_C(1) << bits) - 1;
            CODOL_WriteBits(m, 1, 1); CODOL_WriteBits(m, param, bits);
        }
        break;
    }
    case QA_EVSEQ:                              /* not a 1..8 step: xor byte */
        CODOL_WriteBits(m, 0, 1); CODOL_WriteByte(m, (uint8_t)value);
        break;
    case QA_TIME:   CODOL_WriteBits(m, 1, 1); CODOL_WriteLong(m, value); break;
    case QA_FLOAT:  CODOL_WriteLong(m, value); break;
    case QA_ANGLE:  CODOL_WriteShort(m, value & 0xFFFFu); break;
    case QA_FLAGS30: CODOL_WriteBits(m, 1, 1); CODOL_WriteBits(m, value & 0x3FFFFFFFu, 30); break;
    case QA_FLAGS31_319: CODOL_WriteBits(m, 1, 1); CODOL_WriteBits(m, value & 0x7FFFFFFFu, 31); break; /* 3.19 */
    case QA_S8:     width_value(m, 8, value); break;
    case QA_S16:    width_value(m, 16, value); break;
    case QA_DELTA_ANGLE:                        /* not a small step, not a 12-bit delta: i16 */
        CODOL_WriteBits(m, 0, 1);
        CODOL_WriteBits(m, 0, 1);
        CODOL_WriteShort(m, value & 0xFFFFu);
        break;
    case QA_FLOAT0:                             /* width 0: changed, not 13-bit, full 32-bit word */
        CODOL_WriteBits(m, 1, 1);
        CODOL_WriteBits(m, 1, 1);
        CODOL_WriteLong(m, value);
        break;
    case QA_ZERO_BIT_101:
        /* 3.19's radar byte (see radar_packed): changed bit + 6 value bits. QA never sets a value. */
        if (value) { CODOL_WriteBits(m, 1, 1); CODOL_WriteBits(m, value & 0x3Fu, 6); }
        else CODOL_WriteBits(m, 0, 1);
        break;
    case QA_ZERO_BIT_57:
        if (value) m->failed = 1; else CODOL_WriteBits(m, 0, 1);
        break;
    default:
        if (code > 0 && code <= 32) width_value(m, (unsigned)code, value);
        else m->failed = 1;
        break;
    }
}

static int all_finite(const float *v, unsigned n)
{
    unsigned i;
    for (i = 0; i < n; ++i) if (!isfinite(v[i])) return 0;
    return 1;
}

/* QA entity references: 2046 = world, 2047 = none. */
static uint32_t entity_ref(int32_t value)
{
    if (value == CODOL_QA_ENTITY_WORLD || value == CODOL_QA_ENTITY_NONE) return (uint32_t)value;
    return value >= 0 && value < CODOL_QA_ENTITY_WORLD ? (uint32_t)value : CODOL_QA_ENTITY_NONE;
}

int CODOL_WriteQAPlayerStateFields(codol_msg_t *msg, const codol_qa_playerstate_t *ps)
{
    codol_msg_t w;
    /* Was f[112] with an unchecked ADD: the ADDs below alone reach ~125 entries when most fields are set (an akimbo
     * switch with the knife row, events, offhands and killstreak HUD), which wrote past the array and killed the
     * server with no crash report (2026-11-25). 256 is room for every field index the writer has; ADD refuses to
     * write past it and the frame is then not written. */
    qa_field_t f[256];
    unsigned n = 0, i, k, previous = 0, count;
    int overflow = 0;

    if (!msg || !ps || msg->failed || !msg->data) return 0;
    if (!all_finite(ps->origin, 3) || !all_finite(ps->velocity, 3) || !isfinite(ps->yaw) ||
        !isfinite(ps->pitch) || !isfinite(ps->view_height) || !isfinite(ps->move_speed_scale))
        return 0;
    if (ps->view_height_target < -128 || ps->view_height_target > 127 ||
        ps->speed > 0xFFFFu || ps->gravity > 0xFFFFu || ps->client_num > 255u || ps->pm_type > 255u ||
        ps->weapon > 0x7FFu || ps->offhand > 0x7FFu || ps->weaponstate > 63u)
        return 0;

#define ADD(i_, c_, v_) do { if (n >= sizeof(f) / sizeof(f[0])) { overflow = 1; break; } \
        f[n].index = (i_); f[n].code = (c_); f[n].value = (uint32_t)(v_); f[n].param = 0; ++n; } while (0)
    ADD(0, QA_TIME, ps->command_time);
    if (ps->event_sequence) ADD(1, QA_EVSEQ, ps->event_sequence & 0xFFu);  /* eventSequence */
    ADD(3, QA_S16, (uint32_t)(uint16_t)(int16_t)ps->weapon_time);
    if (ps->torso_timer) ADD(5, 16, ps->torso_timer & 0xFFFFu);       /* torsoTimer */
    if (isfinite(ps->aim_spread) && ps->aim_spread != 0.0f)
        ADD(6, QA_FLOAT, fbits(ps->aim_spread));         /* aimSpreadScale (C1 +0x34c) */
    if (ps->legs_anim) ADD(7, 11, ps->legs_anim & 0x7FFu);           /* legsAnim */
    ADD(8, QA_FLOAT, fbits(ps->origin[0]));
    ADD(9, 11, ps->weapon_anim & 0x7FFu);                /* weapState[0].weapAnim (C1 +0x268) */
    ADD(10, QA_FLOAT, fbits(ps->origin[2]));
    ADD(11, QA_FLOAT, fbits(ps->origin[1]));
    if (ps->bob_cycle) ADD(12, 8, ps->bob_cycle & 0xFFu);   /* bobCycle (ps+24) */
    ADD(13, QA_FLOAT, fbits(ps->velocity[1]));
    ADD(14, QA_FLOAT, fbits(ps->velocity[0]));
    if (ps->movement_dir) ADD(15, QA_S8, (uint32_t)(uint8_t)(int8_t)ps->movement_dir);
    ADD(16, QA_FLOAT, fbits(ps->velocity[2]));
    ADD(17, 6, ps->weaponstate & 63u);                   /* weapState[0].weaponState */
    ADD(18, QA_ANGLE, fangle(ps->yaw));
    ADD(19, QA_ANGLE, fangle(ps->pitch));
    ADD(20, 32, (ps->pm_flags & ~ps->pm_flags_clear) | ps->link_pm_flags);       /* pm_flags (+ controls linked) */
    if (ps->events319)
        for (k = 0; k < 4; ++k)                          /* events[4] (248..272) */
            if (ps->events[k]) { ADD(21 + k, QA_EVENT319, ps->events[k]); f[n - 1].param = ps->event_params[k]; }
    if (ps->torso_anim) ADD(27, 11, ps->torso_anim & 0x7FFu);         /* torsoAnim */
    if (ps->eflags) ADD(28, QA_FLAGS30, ps->eflags);     /* eFlags (C1 +0xec) */
    if (ps->legs_timer) ADD(31, 16, ps->legs_timer & 0xFFFFu);        /* legsTimer */
    ADD(34, QA_FLOAT, fbits(ps->view_height));
    if (ps->last_sprint_start) ADD(35, QA_TIME, (uint32_t)ps->last_sprint_start);
    if (ps->last_sprint_end) ADD(36, QA_TIME, (uint32_t)ps->last_sprint_end);
    ADD(38, QA_S8, (uint32_t)(uint8_t)(int8_t)ps->view_height_target);
    ADD(39, 10, ps->weapon & 0x7FFu);                    /* weapCommon.weapon */
    /* 40 (ps+836) is the second (left-hand) weapon of an akimbo gun, taken from the usercmd
     * (sub_423B10); the offhand goes to 53. Nothing is sent for 40: no akimbo support yet. */
    ADD(41, QA_FLOAT, fbits(ps->pos_frac));              /* weapCommon.fWeaponPosFrac */
    if (ps->sprint_max_length) ADD(43, 16, ps->sprint_max_length & 0xFFFFu);  /* sprintStartMaxLength */
    ADD(44, QA_S16, (uint32_t)(uint16_t)(int16_t)ps->weapon_delay);
    ADD(45, QA_DELTA_ANGLE, fangle(ps->delta_angles[1]));
    ADD(47, 11, entity_ref(ps->ground_entity));          /* groundEntityNum */
    /* weapState[1], the second hand of a dual-wielded gun (QA ps+648.., C1 +0x284..: the hand-0 block + 28):
     * 51 weapAnim (648, 11), 162 weaponTime (652), 107 weaponDelay (656), 190 weaponRestrictKickTime (660),
     * 62 weaponState (664, 6), 163 fire latch (668, 1), 140 weaponShotCount (672, 3); 106 is the akimbo flag
     * (ps+864, 1 bit) the client's own pmove sets on a switch (sub_423B10). Unsent, the client predicted the left
     * hand from nothing and its gun never moved. */
    if (ps->dual_wield) ADD(51, 11, ps->hand1_anim & 0x7FFu);
    ADD(52, QA_S16, (uint32_t)(uint16_t)(int16_t)ps->pm_time);
    if (ps->offhand) ADD(53, 10, ps->offhand & 0x7FFu);  /* offHandIndex (ps+812) */
    /* 54 otherFlags (ps+16, 28 bits): the real 2.6.9.7 server sends 0x1000 (POF_PLAYER) while alive and
     * 0x2000 while spectating. Absent (0) the client takes its "no player entity" path every snapshot
     * (CG frame 0x527F37: otherFlags & 0x1800 == 0) and re-runs its respawn reset, which zeroes
     * cg.weaponSelect each frame: no usercmd weapon, no viewmodel placement. */
    ADD(54, 28, (ps->other_flags | ps->link_other_flags) & 0x0FFFFFFFu);
    /* directional damage indicator (P_DamageFeedback): 55 damageYaw, 66 damageEvent, 73 damagePitch, 74 damageCount;
     * same indices and widths in QA and 3.19, kept in index order for the gap coder */
    if (ps->damage_yaw) ADD(55, 8, ps->damage_yaw & 0xFFu);
    /* 56 viewmodelIndex (ps+328, 10 bits): QA model configstring 2051+n for the first-person
     * arms. The viewmodel update (0x5593E0) loads it as the hands model the gun attaches to;
     * absent, the gun has no rig and hangs at the eye. */
    ADD(56, 10, ps->viewmodel_index & 0x3FFu);
    ADD(57, 11, CODOL_QA_ENTITY_NONE);                  /* throwbackGrenadeOwner */
    ADD(58, QA_FLOAT0, fbits(ps->move_speed_scale));     /* moveSpeedScaleMultiplier */
    ADD(59, 8, ps->client_num);                          /* clientNum */
    ADD(60, 16, ps->speed);
    ADD(61, 16, ps->viewlocked_ent1 ? ps->viewlocked_ent1 - 1u : CODOL_QA_ENTITY_NONE);   /* viewlocked_entNum */
    if (ps->dual_wield) ADD(62, 6, ps->hand1_state & 63u);
    ADD(63, 16, ps->gravity);
    if (ps->damage_event) ADD(66, 8, ps->damage_event & 0xFFu);
    /* 67 cursorHint (ps+588, 11 bits): 1..3 icons, 4 + weapon = "pick up / swap for <weapon>" (3.19 sub_45A510 reads
     * the weapon definition hint - 4); only set for 3.19 clients, with the weapon in 3.19's numbering */
    if (ps->cursor_hint) ADD(67, 11, ps->cursor_hint & 0x7FFu);
    ADD(68, 11, ps->link_weapon_ent1 ? ps->link_weapon_ent1 - 1u : CODOL_QA_ENTITY_NONE);   /* linkWeaponEnt */
    ADD(70, QA_DELTA_ANGLE, fangle(ps->delta_angles[0]));
    if (ps->viewlocked_ent1 && ps->viewlocked_type) ADD(72, 2, ps->viewlocked_type & 3u);   /* viewlocked type */
    if (ps->damage_pitch) ADD(73, 8, ps->damage_pitch & 0xFFu);
    if (ps->damage_count) ADD(74, 7, ps->damage_count & 0x7Fu);
    /* 77 weapFlags (ps+840, 22 bits). QA's offhand prepare and hold (sub_427630, sub_4277A0) set 0x2 and its
     * end (sub_427B70) clears it; the viewmodel shows the offhand while it is set. Unsent, every snapshot
     * reset the prediction to "not using the offhand" and a cooked grenade showed the gun. */
    if (ps->weap_flags & 0x2u) ADD(77, 22, ps->weap_flags & 0x2u);
    ADD(78, 11, ps->cursor_hint ? ps->cursor_hint_ent & 0x7FFu : CODOL_QA_ENTITY_NONE);   /* cursorHintEntIndex */
    ADD(80, QA_S8, (uint32_t)(uint8_t)(int8_t)(ps->cursor_hint ? ps->cursor_hint_string : -1)); /* cursorHintString */
    if (ps->view_height_lerp_target)                     /* viewHeightLerpTarget */
        ADD(81, QA_S8, (uint32_t)(uint8_t)(int8_t)ps->view_height_lerp_target);
    ADD(83, 8, ps->pm_type);                             /* pm_type */
    if (ps->corpse_index) ADD(84, 3, ps->corpse_index & 7u);   /* corpseIndex */
    ADD(87, 3, ps->shot_count & 7u);                     /* weapState[0].weaponShotCount */
    if (ps->killstreak_count) ADD(88, 8, ps->killstreak_count & 0xFFu);          /* the killstreak HUD's kill count */
    if (ps->view_clamp_base[0] != 0.0f) ADD(90, QA_FLOAT0, fbits(ps->view_clamp_base[0]));
    if (ps->view_clamp_base[1] != 0.0f) ADD(91, QA_FLOAT0, fbits(ps->view_clamp_base[1]));
    if (ps->view_height_lerp_time) ADD(92, 32, (uint32_t)ps->view_height_lerp_time);
    if (ps->prone_direction != 0.0f) ADD(94, QA_FLOAT0, fbits(ps->prone_direction));          /* proneDirection */
    if (ps->prone_torso_pitch != 0.0f) ADD(95, QA_FLOAT0, fbits(ps->prone_torso_pitch));      /* proneTorsoPitch */
    if (ps->prone_direction_pitch != 0.0f) ADD(96, QA_FLOAT0, fbits(ps->prone_direction_pitch)); /* proneDirectionPitch */
    if (ps->prone_time) ADD(97, QA_TIME, (uint32_t)ps->prone_time);              /* prone time (ps+428) */
    if (ps->mantle_flags) ADD(99, 8, ps->mantle_flags & 0xFFu);                  /* mantleState.flags */
    /* shellshock (see the header); 104 shellshockDuration is a hint-2 field, written after the list */
    if (ps->shellshock_time) ADD(103, QA_TIME, (uint32_t)ps->shellshock_time);    /* shellshockTime */
    if (ps->shellshock_index) ADD(105, 4, ps->shellshock_index & 15u);           /* shellshockIndex */
    /* 106, the akimbo flag, is a hint-2 bit: written with the others after the list (below) */
    if (ps->dual_wield) {
        ADD(107, QA_S16, (uint32_t)(uint16_t)(int16_t)ps->hand1_delay);
    }
    if (ps->mantle_timer) ADD(108, 32, (uint32_t)ps->mantle_timer);              /* mantleState.timer */
    for (k = 0; k < 3; ++k)                              /* offhand per button (ps+816..824) */
        if (ps->offhand_slot[k]) ADD(109 + k, 32, ps->offhand_slot[k]);
    if (ps->knife_row) ADD(112, 32, ps->knife_row);                              /* knife-table row (3.19 +1012) */
    if (ps->mantle_trans_index) ADD(113, 4, ps->mantle_trans_index & 15u);      /* mantleState.transIndex */
    if (ps->mantle_yaw != 0.0f) ADD(115, QA_FLOAT0, fbits(ps->mantle_yaw));     /* mantleState.yaw */
    if (ps->view_clamp_range[1] != 0.0f) ADD(119, QA_FLOAT0, fbits(ps->view_clamp_range[1]));
    if (ps->view_clamp_range[0] != 0.0f) ADD(120, QA_FLOAT0, fbits(ps->view_clamp_range[0]));
    ADD(121, 1, ps->weapon_latch & 1u);                /* weapState[0] fire latch (C1 +0x27c) */
    for (k = 0; k < 5; ++k)                              /* killstreak HUD: reward rows, then kills needed */
        if (ps->killstreak_id[k]) ADD(126 + k, 8, ps->killstreak_id[k]);
    for (k = 0; k < 5; ++k)
        if (ps->killstreak_target[k]) ADD(131 + k, 5, ps->killstreak_target[k] & 31u);
    ADD(136, 11, ps->delta_time ? entity_ref(ps->killcam_entity) : CODOL_QA_ENTITY_NONE);  /* killCamEntity */
    ADD(137, 11, ps->delta_time ? entity_ref(ps->killcam_lookat_entity) : CODOL_QA_ENTITY_NONE); /* killCamLookAtEntity */
    if (ps->dual_wield) ADD(140, 3, ps->hand1_shot_count & 7u);
    if (ps->delta_time) ADD(142, 32, (uint32_t)ps->delta_time);                     /* deltaTime: in a killcam */
    if (ps->location_selection_info) ADD(143, 8, ps->location_selection_info & 0xFFu); /* locationSelectionInfo (3.19 ps+0x27c) */
    if (ps->melee_charge_time) ADD(148, QA_TIME, (uint32_t)ps->melee_charge_time);  /* meleeChargeTime (ps+1200) */
    if (ps->melee_charge_yaw != 0.0f) ADD(149, QA_DELTA_ANGLE, fangle(ps->melee_charge_yaw)); /* meleeChargeYaw */
    if (ps->melee_charge_dist) ADD(150, 8, ps->melee_charge_dist & 0xFFu);          /* meleeChargeDist (ps+1196) */
    if (ps->link_flags) {
        float v;
        memcpy(&v, &ps->link_angle_bits[1], sizeof(v)); if (v != 0.0f && isfinite(v)) ADD(153, QA_DELTA_ANGLE, fangle(v));
        ADD(154, 3, ps->link_flags & 7u);                /* link flags (ps+20) */
        memcpy(&v, &ps->link_weapview_bits[0], sizeof(v)); if (v != 0.0f && isfinite(v)) ADD(155, QA_DELTA_ANGLE, fangle(v));
        memcpy(&v, &ps->link_weapview_bits[1], sizeof(v)); if (v != 0.0f && isfinite(v)) ADD(156, QA_DELTA_ANGLE, fangle(v));
    }
    if (ps->ladder_vec[0] != 0.0f) ADD(161, QA_FLOAT0, fbits(ps->ladder_vec[0]));   /* vLadderVec x (ps+176) */
    if (ps->dual_wield) {
        ADD(162, QA_S16, (uint32_t)(uint16_t)(int16_t)ps->hand1_time);
        ADD(163, 1, ps->hand1_latch & 1u);
    }
    if (ps->link_flags) {
        float v;
        memcpy(&v, &ps->link_angle_bits[0], sizeof(v)); if (v != 0.0f && isfinite(v)) ADD(164, QA_DELTA_ANGLE, fangle(v));
        memcpy(&v, &ps->link_angle_bits[2], sizeof(v)); if (v != 0.0f && isfinite(v)) ADD(165, QA_DELTA_ANGLE, fangle(v));
        memcpy(&v, &ps->link_weapview_bits[2], sizeof(v)); if (v != 0.0f && isfinite(v)) ADD(166, QA_DELTA_ANGLE, fangle(v));
    }
    ADD(168, 11, ps->link_camera_ent1 ? ps->link_camera_ent1 - 1u : CODOL_QA_ENTITY_NONE);   /* remoteEyesEnt */
    if (ps->link_camera_tag) ADD(169, 6, ps->link_camera_tag & 63u);                         /* its tag */
    ADD(170, 11, ps->link_controls_ent1 ? ps->link_controls_ent1 - 1u : CODOL_QA_ENTITY_NONE); /* remoteControlEnt */
    if (ps->ladder_vec[1] != 0.0f) ADD(177, QA_FLOAT0, fbits(ps->ladder_vec[1]));   /* vLadderVec y (ps+180) */
    if (ps->ladder_vec[2] != 0.0f) ADD(188, QA_FLOAT0, fbits(ps->ladder_vec[2]));   /* vLadderVec z (ps+184) */
    ADD(189, QA_S16, (uint32_t)(uint16_t)(int16_t)ps->restrict_kick);
    if (ps->dual_wield) ADD(190, QA_S16, (uint32_t)(uint16_t)(int16_t)ps->hand1_restrict);
    ADD(191, QA_DELTA_ANGLE, fangle(ps->delta_angles[2]));
    if (ps->spread_override) ADD(192, 6, ps->spread_override & 63u);              /* C1 +0x354 */
    if (ps->spread_override_state) ADD(193, 2, ps->spread_override_state & 3u);  /* C1 +0x358 */
    ADD(195, 11, CODOL_QA_ENTITY_NONE);                  /* weapCommon.weapLockedEntnum */
    /* QA-only player scale (ps+152): the client's pmove multiplies the stand/crouch/prone hull
     * (70/50/30) and view heights (60/40/11) by it. Absent, it is 0.0: a zero-height player,
     * forced crouch, "GAME_STAND_BLOCKED" every frame and no movement (sub_419270, sub_412440). */
    ADD(217, QA_FLOAT0, fbits(1.0f));
    /* 227 (ps+512, unnamed entity ref): CG_OffsetFirstPersonView tail sub_51D2A0 rotates the camera by
     * this entity's angles when it is not 2047. Absent = 0 = the local player entity, so the camera was
     * ps.viewangles composed with itself (yaw and pitch doubled: W off-axis, view flipping past 45 deg). */
    ADD(227, 11, CODOL_QA_ENTITY_NONE);
#undef ADD
    {
        /* CoD Online 3.19.26.22 (sub_671D80, field table 0xDA8520, 246 fields): fields 0..191 are QA's in the same
         * order and codes; animations (7, 9, 27, 51) are 12 bits, weapons (39, 40, 53) 11, weapFlags (77) 24,
         * corpseIndex (84) 5, 118 11, the fire latches (121, 163) 3; otherFlags (54) is type -102 (a set bit, then
         * 31 bits); past 191 fields were inserted: QA 192, 193, 195, 217, 227 are 3.19 193, 194, 196, 219, 231.
         * Events (21..24) are left out until 3.19's event numbering is known. */
        unsigned out = 0;
        /* codol_319WeaponAnims 0 leaves the weapon timing and animation state out (3 weaponTime, 9 weapAnim,
         * 17 weaponState, 44 weaponDelay, 87 shot count, 121 fire latch, 189 restrict kick and the second hand's
         * 51, 62, 107, 140, 162, 163, 190): an experiment, the 3.19 viewmodel showed mismatched animations. */
        const int send_anims = CODOL_319SendWeaponAnims();
        for (i = 0; i < n; ++i) {
            qa_field_t g = f[i];
            if (!send_anims)
                switch (g.index) {
                case 3: case 9: case 17: case 44: case 87: case 121: case 189:
                case 51: case 62: case 107: case 140: case 162: case 163: case 190:
                    continue;
                default: break;
                }
            switch (g.index) {
            case 7: case 27: g.code = 12; break;
            case 9: case 51: {
                /* weapAnim: 3.19's weapon animation list has 62 slots to QA's 56; QA slots 0..4 keep their number,
                 * 5..55 are 2 higher in 3.19 (r1-mod private convert461.c, the three animation name tables), so
                 * QA's fire / reload / raise played as other animations. Low 10 bits = slot; QA's restart toggle
                 * 0x400 stays (3.19 counts bits 10..11, sub_421B90). */
                /* the server's value: slot in the low 9 bits, restart toggle 0x200 (QA wstate log: 0x204 fire,
                 * 0x218 sprint); 3.19 reads the slot from the low 10 bits and counts restarts in bits 10..11, so a
                 * set toggle read as slot 512+ (no clip, the gun invisible) until the next animation */
                uint32_t slot = g.value & 0x1FFu, toggle = (g.value & 0x200u) ? 0x400u : 0u, qa_slot = slot;
                static uint32_t last_sent[2] = {0xFFFFFFFFu, 0xFFFFFFFFu};
                {
                    /* by clip name when 3.19's table for the held gun is known (r1-mod cx_weaptimes319 writes
                     * r1-mod_weapon_anims319.tsv): the server's 33-slot definitions number clips unlike QA's 56 and
                     * 3.19's 62, so the fixed shift below was right for some guns only (reloads cancelled) */
                    const char *w319 = CODOL_319WeaponName(ps->weapon);
                    int by_name = 0 && g.index == 9 && w319 && ps->weapon_anim_clip ? /* off: the server numbers clips QA's way, not by its 33-slot szXAnims (reload 13 read as raise) */
                                  CODOL_319AnimSlot(w319, ps->weapon_anim_clip) : -1;
                    /* The server's number is a slot of its own 33-slot (CoD4 layout) WeaponDef szXAnims, verified
                     * 2026-11-16 by its clip names on csg12sscny_mp / cheytachw_mp against 3.19's 62-slot tables:
                     * 1/2 idle, 3 fire, 4 hold, 5 last shot, 6 rechamber, 7/8 melee, 9 reload, 10 reload empty,
                     * 11/12 reload start/end, 13 raise, 14 first raise, 15 drop, 16/17 alt raise/drop, 18-21 quick
                     * and empty raise/drop, 22-24 sprint, 28-30 ADS fire / last shot / rechamber, 31/32 ADS up/down. */
                    static const uint8_t to319[33] = {1, 1, 2, 3, 4, 7, 8, 9, 10, 11, 13, 15, 16, 17, 18, 20, 21, 22,
                                                      24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 40, 41, 42, 56, 57};
                    if (by_name >= 0) slot = (uint32_t)by_name;
                    else if (slot < 33) slot = to319[slot];
                }
                /* the server publishes 0 while the gun is simply held; 3.19's slot 0 is empty (no clip, the arms
                 * in their bind pose out of view: the gun showed only while firing), so 0 goes out as idle */
                if (slot == 0) slot = 1;
                {
                    /* 3.19 counts animation restarts in two bits (+1 mod 4 per started animation, sub_421B90); the
                     * server flips one bit (0x200) per start. A 0/1 translation disagreed with the client's own count
                     * whenever it reached 2 or 3, and every disagreeing snapshot restarted the clip (every animation
                     * choppy and cut short). Each flip of the server's bit advances a per-player 2-bit count. */
                    static uint32_t last_raw[64][2], count[64][2];
                    static unsigned char seen[64][2];
                    unsigned c = ps->client_num & 63u, h = g.index == 51;
                    uint32_t raw_toggle = toggle ? 1u : 0u;
                    if (!seen[c][h]) { seen[c][h] = 1; last_raw[c][h] = raw_toggle; count[c][h] = raw_toggle; }
                    else if (last_raw[c][h] != raw_toggle) { last_raw[c][h] = raw_toggle; count[c][h] = (count[c][h] + 1) & 3u; }
                    toggle = count[c][h] << 10;
                }
                g.value = slot | toggle;
                if (CODOL_319TraceWeaponAnims() && last_sent[g.index == 51] != g.value) {
                    last_sent[g.index == 51] = g.value;
                    CODOL_319Trace("3.19 weapAnim field %u: QA slot %u -> 3.19 slot %u (toggle %u)\n",
                                   g.index, qa_slot, slot, toggle ? 1u : 0u);
                }
                g.code = 12;
                break;
            }
            case 39: case 40: case 53: case 118: g.code = 11; break;
            case 54: g.code = QA_FLAGS31_319; break;
            case 56:   /* viewmodelIndex: a 3.19 model; codol_319Arms "none" sends 0 (the client's own choice) */
                g.value = !_stricmp(CODOL_319ArmsName(), "none") ? 0u : (uint32_t)CODOL_319ArmsModel();
                break;
            case 77: g.code = 24; break;
            case 84: g.code = 5; break;
            case 121: case 163: g.code = 3; break;
            case 192: g.index = 193; break;
            case 193: g.index = 194; break;
            case 195: g.index = 196; break;
            case 217: g.index = 219; break;
            case 227: g.index = 231; break;
            default:
                if (g.index > 191) { msg->failed = 1; return 0; }
                break;
            }
            f[out++] = g;
        }
        n = out;
        {
            /* 3.19 action slots: type fields 139, 187, 100, 174, 226 (ps +1600..1616) and weapon fields 144, 204, 141,
             * 173, 225 (ps +1620..1636), from r1-mod data/server/r319_ps_fields.json. Only non-zero values are sent
             * (the message is a delta from zero); the list stays sorted by field number. */
            static const unsigned short type_field[5] = {139, 187, 100, 174, 226};
            static const unsigned short weapon_field[5] = {144, 204, 141, 173, 225};
            unsigned slot, which;
            for (slot = 0; slot < 5; ++slot) {
                for (which = 0; which < 2; ++which) {
                    unsigned index = which ? weapon_field[slot] : type_field[slot];
                    uint32_t value = which ? ps->action_slot_weapon[slot] : ps->action_slot_type[slot];
                    unsigned j;
                    if (!value || n >= sizeof(f) / sizeof(f[0])) continue;
                    for (j = 0; j < n && f[j].index < index; ++j) {}
                    if (j < n && f[j].index == index) { f[j].value = value; f[j].code = which ? 11 : 2; f[j].param = 0; continue; }
                    memmove(f + j + 1, f + j, (n - j) * sizeof(f[0]));
                    f[j].index = index; f[j].code = which ? 11 : 2; f[j].value = value; f[j].param = 0;
                    ++n;
                }
            }
        }
        /* 3.19 kill counter hologram on "C" weapons: field 192 (ps+1380 = 0x564, 17 bits). */
        if (ps->kill_counter && n < sizeof(f) / sizeof(f[0])) {
            unsigned j;
            uint32_t kc = ps->kill_counter & 0x1FFFFu;
            for (j = 0; j < n && f[j].index < 192; ++j) {}
            if (j < n && f[j].index == 192) {
                f[j].value = kc; f[j].code = 17; f[j].param = 0;
            } else {
                memmove(f + j + 1, f + j, (n - j) * sizeof(f[0]));
                f[j].index = 192; f[j].code = 17; f[j].value = kc; f[j].param = 0;
                ++n;
            }
        }
        if (ps->weap319) {
            /* Every field 3.19's weapon code maintains goes out from the 3.19 block the server's PM_Weapon runs on,
             * encoded as the client's own field table says (index, block offset, code: r1-mod
             * data/server/r319_ps_fields.json, the offsets the ported code writes from +600 on). It replaces a
             * per-field translation that drifted from the block in one field after another (2026-11-17). */
            static const struct { unsigned short index, off; short code; } own[] = {
                {3, 704, -16},
                /* 4 = ps+1384, the scope sway clock (codol_319_pmweapon_bridge.c sway_clock): the client sets its own
                 * counter to this on every snapshot taken while aiming. The client's code for it is -70, which
                 * reads like a time (-97): a flag bit, then server time minus the value in 8 bits or the whole
                 * word. Written here in the whole-word form, as every time field is. */
                {4, 1384, QA_TIME}, {6, 1032, -88}, {9, 700, 12}, {17, 716, 6}, {30, 664, -88}, {39, 1016, 11},
                {40, 1020, 11}, {41, 1028, -88}, {44, 708, -16}, {51, 728, 12}, {53, 996, 11}, {57, 76, 11}, {62, 744, 6},
                {77, 1024, 24}, {79, 72, -16}, {87, 724, 3}, {107, 736, -16}, {117, 80, -16}, {118, 84, 11}, {121, 720, 3}, {140, 752, 3}, {148, 1396, -97},
                {149, 1388, -100}, {150, 1392, 8}, {151, 1400, 14}, {152, 1404, 2}, {158, 1720, 0}, {162, 732, -16},
                {163, 748, 3}, {172, 668, 16}, {189, 712, -16}, {190, 740, -16}, {208, 1724, 2}, {209, 1732, -57}, {220, 1036, 32},
                {221, 672, 16}, {222, 676, 3}, {241, 1352, 5}, {245, 1356, 11}};
            unsigned k2, j;
            for (k2 = 0; k2 < sizeof(own) / sizeof(own[0]); ++k2) {
                uint32_t value;
                memcpy(&value, ps->weap319 + own[k2].off, 4);
                if (own[k2].index == 39u || own[k2].index == 40u) {
                    if (value >= (uint32_t)CODOL_319_COMPOSED_FIRST) {
                        extern unsigned CODOL_319ServerAltToClient(int client, unsigned server_alt);
                        int alt_client = ps->recipient_client_plus_one
                                             ? (int)(ps->recipient_client_plus_one - 1u)
                                             : (int)ps->client_num;
                        unsigned cli_alt = CODOL_319ServerAltToClient(alt_client, (unsigned)value);
                        if (cli_alt) value = (uint32_t)cli_alt;
                    } else if (own[k2].index == 39u && ps->weapon >= (uint32_t)CODOL_319_COMPOSED_FIRST) {
                        /* Never let an archived plain/0 weapon id overwrite a
                         * valid composed weapon id (plain ids render invisible),
                         * unless weap319 is actively holding a plain alt-mode
                         * weapon paired to ps->weapon (weap319.weapon2 == ps->weapon). */
                        uint32_t w2 = 0;
                        memcpy(&w2, ps->weap319 + 1020, 4);
                        if (!value || w2 != ps->weapon) value = ps->weapon;
                    }
                }
                if (own[k2].code > 0 && own[k2].code < 32) value &= (1u << own[k2].code) - 1u;
                for (j = 0; j < n && f[j].index < own[k2].index; ++j) {}
                if (j < n && f[j].index == own[k2].index) {
                    f[j].value = value; f[j].code = own[k2].code; f[j].param = 0;
                    continue;
                }
                if (!value || n >= sizeof(f) / sizeof(f[0])) continue;
                memmove(f + j + 1, f + j, (n - j) * sizeof(f[0]));
                f[j].index = own[k2].index; f[j].code = own[k2].code; f[j].value = value; f[j].param = 0;
                ++n;
            }
        }
    }
    if (overflow || !n) {
        static int reported;
        if (!reported++) fprintf(stderr, "QA playerstate: more fields than the writer holds (%u); frame not written\n", n);
        return 0;
    }
    count = f[n - 1].index + 1;

    w = *msg;
    CODOL_WriteBits(&w, 0, 1);                   /* deltaPlayerState: from zero */
    /* predicted: QA MSG_ReadDeltaPlayerstate 0x5A4230 reads the hint-3 fields (origin, velocity,
     * ...) with a zero XOR base when this is 1 and keeps them; when it is 0 it REPLACES the decoded
     * origin/velocity with the client's own saved prediction for commandTime (ring cl+0x6260), or
     * with the previous frame's values when no entry matches, so the server's placement never
     * lands. C1 sets it when the client's reported origin disagrees; always sending 1 makes every
     * frame authoritative. */
    CODOL_WriteBits(&w, ps->predicted ? 1 : 0, 1);
    CODOL_WriteBits(&w, count, 8);               /* last changed index + 1 */
    for (i = 0; i < n; ++i) {
        gap(&w, f[i].index - previous + 1);      /* previous starts at 0 = index -1 */
        previous = f[i].index + 1;
        field(&w, f[i].code, f[i].value, f[i].param);
    }
    for (k = 0; k < sizeof(hint2) / sizeof(hint2[0]); ++k)
        if (hint2[k].index < count - 1)
            field(&w, hint2[k].code,
                  hint2[k].index == 82 ? ps->radar_packed & 0x3Fu :           /* 3.19 radar byte */
                  hint2[k].index == 89 ? ps->view_height_lerp_down & 1u :     /* viewHeightLerpDown */
                  hint2[k].index == 93 ? ps->sprint_delay & 1u :              /* sprintState.sprintDelay */
                  /* 98 (ps+600) is not radarEnabled: the 3.19 client copies ps+0x258 into its use-hint state
                   * (cgame 0x45A450) and sub_45BA10 then draws a weapon pickup / swap prompt as two mirrored
                   * icons while it is set. The radar rides on field 82 above, so this bit stays 0. */
                  hint2[k].index == 98 ? 0u :
                  hint2[k].index == 101 ? ps->sprint_button_up & 1u :         /* sprintButtonUpRequired */
                  hint2[k].index == 104 ? ps->shellshock_duration & 0xFFFFu : /* shellshockDuration */
                  /* weapCommon akimbo (QA ps+864; 3.19 ps+1048, the hands' fire-button swap): from the server's
                   * 3.19 block when it runs 3.19's PM_Weapon. The engine's flag stays 0 for a gun only 3.19's akimbo
                   * part makes akimbo, so the client kept 0: right click aimed and the triggers were swapped
                   * against the server's (2026-11-18). */
                  hint2[k].index == 106 ? (ps->weap319 ? ps->weap319[1048] & 1u : ps->dual_wield & 1u) : 0u,
                  /* (end of field 106) */
                  0);
    if (w.failed) {
        msg->failed = 1;
        return 0;
    }
    *msg = w;
    return 1;
}
