/* QA 3.3.3.3 playerState field writer. See codol_qa_playerstate.h.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_qa_playerstate.h"
#include "codol_qa_entities.h"
#include <math.h>
#include <string.h>

/* QA field codes (net field table, tests/qa_oracle/qa_netfields_aligned.json). */
enum { QA_TIME = -97, QA_FLOAT = -88, QA_ANGLE = -87, QA_S8 = -8, QA_S16 = -16, QA_FLAGS30 = -98,
       QA_DELTA_ANGLE = -100, QA_ZERO_BIT_101 = -101, QA_ZERO_BIT_57 = -57, QA_FLOAT0 = 0,
       QA_EVENT = -94, QA_EVSEQ = -75 };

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
    case QA_EVENT: {                            /* MSG_ReadField_TypeAndParam 0x5A2240 */
        unsigned bits = CODOL_QAEventParamBits(value);
        if (value >= CODOL_QA_EVENTS) { m->failed = 1; break; }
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
    qa_field_t f[112];                     /* up to ~90 fields written; room for more */
    unsigned n = 0, i, k, previous = 0, count;

    if (!msg || !ps || msg->failed || !msg->data) return 0;
    if (!all_finite(ps->origin, 3) || !all_finite(ps->velocity, 3) || !isfinite(ps->yaw) ||
        !isfinite(ps->pitch) || !isfinite(ps->view_height) || !isfinite(ps->move_speed_scale))
        return 0;
    if (ps->view_height_target < -128 || ps->view_height_target > 127 ||
        ps->speed > 0xFFFFu || ps->gravity > 0xFFFFu || ps->client_num > 255u || ps->pm_type > 255u ||
        ps->weapon > 0x3FFu || ps->offhand > 0x3FFu || ps->weaponstate > 63u)
        return 0;

#define ADD(i_, c_, v_) do { f[n].index = (i_); f[n].code = (c_); f[n].value = (uint32_t)(v_); f[n].param = 0; ++n; } while (0)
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
    ADD(20, 32, ps->pm_flags);                           /* pm_flags */
    for (k = 0; k < 4; ++k)                              /* events[4] (248..272) */
        if (ps->events[k]) { ADD(21 + k, QA_EVENT, ps->events[k]); f[n - 1].param = ps->event_params[k]; }
    if (ps->torso_anim) ADD(27, 11, ps->torso_anim & 0x7FFu);         /* torsoAnim */
    if (ps->eflags) ADD(28, QA_FLAGS30, ps->eflags);     /* eFlags (C1 +0xec) */
    if (ps->legs_timer) ADD(31, 16, ps->legs_timer & 0xFFFFu);        /* legsTimer */
    ADD(34, QA_FLOAT, fbits(ps->view_height));
    if (ps->last_sprint_start) ADD(35, QA_TIME, (uint32_t)ps->last_sprint_start);
    if (ps->last_sprint_end) ADD(36, QA_TIME, (uint32_t)ps->last_sprint_end);
    ADD(38, QA_S8, (uint32_t)(uint8_t)(int8_t)ps->view_height_target);
    ADD(39, 10, ps->weapon & 0x3FFu);                    /* weapCommon.weapon */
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
    if (ps->offhand) ADD(53, 10, ps->offhand & 0x3FFu);  /* offHandIndex (ps+812) */
    /* 54 otherFlags (ps+16, 28 bits): the real 2.6.9.7 server sends 0x1000 (POF_PLAYER) while alive and
     * 0x2000 while spectating. Absent (0) the client takes its "no player entity" path every snapshot
     * (CG frame 0x527F37: otherFlags & 0x1800 == 0) and re-runs its respawn reset, which zeroes
     * cg.weaponSelect each frame: no usercmd weapon, no viewmodel placement. */
    ADD(54, 28, ps->other_flags & 0x0FFFFFFFu);
    /* 56 viewmodelIndex (ps+328, 10 bits): QA model configstring 2051+n for the first-person
     * arms. The viewmodel update (0x5593E0) loads it as the hands model the gun attaches to;
     * absent, the gun has no rig and hangs at the eye. */
    ADD(56, 10, ps->viewmodel_index & 0x3FFu);
    ADD(57, 11, CODOL_QA_ENTITY_NONE);                  /* throwbackGrenadeOwner */
    ADD(58, QA_FLOAT0, fbits(ps->move_speed_scale));     /* moveSpeedScaleMultiplier */
    ADD(59, 8, ps->client_num);                          /* clientNum */
    ADD(60, 16, ps->speed);
    ADD(61, 16, CODOL_QA_ENTITY_NONE);                   /* viewlocked_entNum */
    if (ps->dual_wield) ADD(62, 6, ps->hand1_state & 63u);
    ADD(63, 16, ps->gravity);
    ADD(68, 11, CODOL_QA_ENTITY_NONE);                   /* linkWeaponEnt */
    ADD(70, QA_DELTA_ANGLE, fangle(ps->delta_angles[0]));
    /* 77 weapFlags (ps+840, 22 bits). QA's offhand prepare and hold (sub_427630, sub_4277A0) set 0x2 and its
     * end (sub_427B70) clears it; the viewmodel shows the offhand while it is set. Unsent, every snapshot
     * reset the prediction to "not using the offhand" and a cooked grenade showed the gun. */
    if (ps->weap_flags & 0x2u) ADD(77, 22, ps->weap_flags & 0x2u);
    ADD(78, 11, CODOL_QA_ENTITY_NONE);                   /* cursorHintEntIndex */
    if (ps->view_height_lerp_target)                     /* viewHeightLerpTarget */
        ADD(81, QA_S8, (uint32_t)(uint8_t)(int8_t)ps->view_height_lerp_target);
    ADD(83, 8, ps->pm_type);                             /* pm_type */
    if (ps->corpse_index) ADD(84, 3, ps->corpse_index & 7u);   /* corpseIndex */
    ADD(87, 3, ps->shot_count & 7u);                     /* weapState[0].weaponShotCount */
    if (ps->view_clamp_base[0] != 0.0f) ADD(90, QA_FLOAT0, fbits(ps->view_clamp_base[0]));
    if (ps->view_clamp_base[1] != 0.0f) ADD(91, QA_FLOAT0, fbits(ps->view_clamp_base[1]));
    if (ps->view_height_lerp_time) ADD(92, 32, (uint32_t)ps->view_height_lerp_time);
    if (ps->prone_direction != 0.0f) ADD(94, QA_FLOAT0, fbits(ps->prone_direction));          /* proneDirection */
    if (ps->prone_torso_pitch != 0.0f) ADD(95, QA_FLOAT0, fbits(ps->prone_torso_pitch));      /* proneTorsoPitch */
    if (ps->prone_direction_pitch != 0.0f) ADD(96, QA_FLOAT0, fbits(ps->prone_direction_pitch)); /* proneDirectionPitch */
    if (ps->mantle_flags) ADD(99, 8, ps->mantle_flags & 0xFFu);                  /* mantleState.flags */
    /* 106, the akimbo flag, is a hint-2 bit: written with the others after the list (below) */
    if (ps->dual_wield) {
        ADD(107, QA_S16, (uint32_t)(uint16_t)(int16_t)ps->hand1_delay);
    }
    if (ps->mantle_timer) ADD(108, 32, (uint32_t)ps->mantle_timer);              /* mantleState.timer */
    for (k = 0; k < 3; ++k)                              /* offhand per button (ps+816..824) */
        if (ps->offhand_slot[k]) ADD(109 + k, 32, ps->offhand_slot[k]);
    if (ps->mantle_trans_index) ADD(113, 4, ps->mantle_trans_index & 15u);      /* mantleState.transIndex */
    if (ps->mantle_yaw != 0.0f) ADD(115, QA_FLOAT0, fbits(ps->mantle_yaw));     /* mantleState.yaw */
    if (ps->view_clamp_range[1] != 0.0f) ADD(119, QA_FLOAT0, fbits(ps->view_clamp_range[1]));
    if (ps->view_clamp_range[0] != 0.0f) ADD(120, QA_FLOAT0, fbits(ps->view_clamp_range[0]));
    ADD(121, 1, ps->weapon_latch & 1u);                  /* weapState[0] fire latch (C1 +0x27c) */
    ADD(136, 11, ps->delta_time ? entity_ref(ps->killcam_entity) : CODOL_QA_ENTITY_NONE);  /* killCamEntity */
    ADD(137, 11, CODOL_QA_ENTITY_NONE);                  /* killCamLookAtEntity */
    if (ps->dual_wield) ADD(140, 3, ps->hand1_shot_count & 7u);
    if (ps->delta_time) ADD(142, 32, (uint32_t)ps->delta_time);                     /* deltaTime: in a killcam */
    if (ps->ladder_vec[0] != 0.0f) ADD(161, QA_FLOAT0, fbits(ps->ladder_vec[0]));   /* vLadderVec x (ps+176) */
    if (ps->dual_wield) {
        ADD(162, QA_S16, (uint32_t)(uint16_t)(int16_t)ps->hand1_time);
        ADD(163, 1, ps->hand1_latch & 1u);
    }
    ADD(168, 11, CODOL_QA_ENTITY_NONE);                  /* remoteEyesEnt */
    ADD(170, 11, CODOL_QA_ENTITY_NONE);                  /* remoteControlEnt */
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
                  hint2[k].index == 89 ? ps->view_height_lerp_down & 1u :     /* viewHeightLerpDown */
                  hint2[k].index == 93 ? ps->sprint_delay & 1u :              /* sprintState.sprintDelay */
                  hint2[k].index == 101 ? ps->sprint_button_up & 1u :         /* sprintButtonUpRequired */
                  hint2[k].index == 106 ? ps->dual_wield & 1u : 0u,           /* weapCommon akimbo (ps+864) */
                  0);
    if (w.failed) {
        msg->failed = 1;
        return 0;
    }
    *msg = w;
    return 1;
}
