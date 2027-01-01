/* Direct native CoD Online 3.19.26.22 playerState field writer (table 0xDA8520, 246 fields).
 * Emits 3.19 field indices, bit widths, and codecs in a single strictly ascending pass with
 * zero QA remapping and zero memmove splicing. See codol_qa_playerstate.h.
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

/* Retail 3.19.26.22 playerState netfield codes (tests/oracle_319/netfields_319.json). */
enum {
    PS319_TIME        = -97,  /* also used for field 4 (-70 sway clock) in whole-word form */
    PS319_FLOAT       = -88,
    PS319_ANGLE       = -87,
    PS319_S8          = -8,
    PS319_S16         = -16,
    PS319_FLAGS30     = -98,
    PS319_DELTA_ANGLE = -100,
    PS319_RADAR_101   = -101,
    PS319_ZERO_BIT_57 = -57,
    PS319_FLOAT0      = 0,
    PS319_EVSEQ       = -75,
    PS319_FLAGS31     = -102,
    PS319_EVENT       = -194  /* internal: 3.19 event (-94) with CODOL_319EventParamBits */
};

/* Hint-2 fields (table 0xDA8520): not gap-coded when below the last written index;
 * they follow the gap-coded list in index order, always present. */
static const struct { unsigned index; int code; } hint2_319[] = {
    {82, PS319_RADAR_101}, {89, 1}, {93, 1}, {98, 1}, {101, 1}, {104, 16}, {106, 1}, {122, PS319_ZERO_BIT_57},
};

typedef struct { unsigned index; int code; uint32_t value, param; } ps319_field_t;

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

static uint32_t ps319_u32(const unsigned char *b, unsigned off)
{
    uint32_t v;
    memcpy(&v, b + off, sizeof(v));
    return v;
}

static float ps319_f32(const unsigned char *b, unsigned off)
{
    float v;
    memcpy(&v, b + off, sizeof(v));
    return v;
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
    case PS319_EVENT: {
        unsigned bits = CODOL_319EventParamBits(value);
        if (value >= CODOL_319_EVENTS) { m->failed = 1; break; }
        CODOL_WriteBits(m, 1, 1); CODOL_WriteByte(m, (uint8_t)value);
        if (bits) {
            if (bits < 32) param &= (UINT32_C(1) << bits) - 1;
            CODOL_WriteBits(m, 1, 1); CODOL_WriteBits(m, param, bits);
        }
        break;
    }
    case PS319_EVSEQ:                           /* not a 1..8 step: xor byte */
        CODOL_WriteBits(m, 0, 1); CODOL_WriteByte(m, (uint8_t)value);
        break;
    case PS319_TIME:   CODOL_WriteBits(m, 1, 1); CODOL_WriteLong(m, value); break;
    case PS319_FLOAT:  CODOL_WriteLong(m, value); break;
    case PS319_ANGLE:  CODOL_WriteShort(m, value & 0xFFFFu); break;
    case PS319_FLAGS30: CODOL_WriteBits(m, 1, 1); CODOL_WriteBits(m, value & 0x3FFFFFFFu, 30); break;
    case PS319_FLAGS31: CODOL_WriteBits(m, 1, 1); CODOL_WriteBits(m, value & 0x7FFFFFFFu, 31); break;
    case PS319_S8:     width_value(m, 8, value); break;
    case PS319_S16:    width_value(m, 16, value); break;
    case PS319_DELTA_ANGLE:                     /* not a small step, not a 12-bit delta: i16 */
        CODOL_WriteBits(m, 0, 1);
        CODOL_WriteBits(m, 0, 1);
        CODOL_WriteShort(m, value & 0xFFFFu);
        break;
    case PS319_FLOAT0:                          /* width 0: changed, not 13-bit, full 32-bit word */
        CODOL_WriteBits(m, 1, 1);
        CODOL_WriteBits(m, 1, 1);
        CODOL_WriteLong(m, value);
        break;
    case PS319_RADAR_101:
        /* 3.19 radar byte (ps+608): changed bit + 6 value bits. */
        if (value) { CODOL_WriteBits(m, 1, 1); CODOL_WriteBits(m, value & 0x3Fu, 6); }
        else CODOL_WriteBits(m, 0, 1);
        break;
    case PS319_ZERO_BIT_57:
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

/* 3.19 entity references: 2046 = world, 2047 = none. */
static uint32_t entity_ref(int32_t value)
{
    if (value == CODOL_QA_ENTITY_WORLD || value == CODOL_QA_ENTITY_NONE) return (uint32_t)value;
    return value >= 0 && value < CODOL_QA_ENTITY_WORLD ? (uint32_t)value : CODOL_QA_ENTITY_NONE;
}

/* Resolve 3.19 weapon fields 39 (active weapon) and 40 (weapon2 / alt) from weap319,
 * mapping server composed alt-fire slots per recipient and protecting composed IDs. */
static uint32_t resolve_weap319_id(const codol_qa_playerstate_t *ps, unsigned index, uint32_t value)
{
    if (value >= (uint32_t)CODOL_319_COMPOSED_FIRST) {
        extern unsigned CODOL_319ServerAltToClient(int client, unsigned server_alt);
        int alt_client = ps->recipient_client_plus_one
                             ? (int)(ps->recipient_client_plus_one - 1u)
                             : (int)ps->client_num;
        unsigned cli_alt = CODOL_319ServerAltToClient(alt_client, (unsigned)value);
        if (cli_alt) value = (uint32_t)cli_alt;
    } else if (index == 39u && ps->weapon >= (uint32_t)CODOL_319_COMPOSED_FIRST) {
        /* Never let an archived plain/0 weapon id overwrite a valid composed weapon id
         * (plain ids render invisible), unless weap319 is actively holding a plain alt-mode
         * weapon paired to ps->weapon (weap319.weapon2 == ps->weapon). */
        uint32_t w2 = ps319_u32(ps->weap319, 1020);
        if (!value || w2 != ps->weapon) value = ps->weapon;
    }
    return value & 0x7FFu;
}

/* Legacy IW3 debug fallback (bg_weaponDispatch 1, ps->weap319 == NULL): maps the engine's
 * 33-slot CoD4 WeaponDef szXAnims index + 1-bit restart toggle to 3.19's 62-slot numbering
 * + 2-bit restart counter (bits 10..11, sub_421B90). Unused on the default 3.19 PM_Weapon path. */
static uint32_t fallback_weap_anim_319(const codol_qa_playerstate_t *ps, unsigned hand, uint32_t raw_anim)
{
    static const uint8_t to319[33] = {
        1, 1, 2, 3, 4, 7, 8, 9, 10, 11, 13, 15, 16, 17, 18, 20, 21, 22,
        24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 40, 41, 42, 56, 57
    };
    static uint32_t last_sent[2] = {0xFFFFFFFFu, 0xFFFFFFFFu};
    static uint32_t last_raw[64][2], count[64][2];
    static unsigned char seen[64][2];
    uint32_t slot = raw_anim & 0x1FFu;
    uint32_t raw_toggle = (raw_anim & 0x200u) ? 1u : 0u;
    uint32_t qa_slot = slot;
    unsigned c = ps->client_num & 63u;
    uint32_t out;

    if (slot < 33u) slot = to319[slot];
    if (slot == 0u) slot = 1u; /* 3.19 slot 0 is empty (bind pose); publish idle */
    if (!seen[c][hand]) {
        seen[c][hand] = 1;
        last_raw[c][hand] = raw_toggle;
        count[c][hand] = raw_toggle;
    } else if (last_raw[c][hand] != raw_toggle) {
        last_raw[c][hand] = raw_toggle;
        count[c][hand] = (count[c][hand] + 1u) & 3u;
    }
    out = (slot & 0x3FFu) | (count[c][hand] << 10);
    if (CODOL_319TraceWeaponAnims() && last_sent[hand] != out) {
        last_sent[hand] = out;
        CODOL_319Trace("3.19 fallback weapAnim hand %u: engine slot %u -> 3.19 slot %u (seq %u)\n",
                       hand, qa_slot, slot, count[c][hand]);
    }
    return out;
}

int R1XO_Write319PlayerStateFields(codol_msg_t *msg, const codol_qa_playerstate_t *ps)
{
    codol_msg_t w;
    ps319_field_t f[R1XO_319_PLAYERSTATE_FIELDS];
    unsigned n = 0, i, k, previous = 0, count;
    int bad = 0;
    const unsigned char *w319;
    const int send_anims = CODOL_319SendWeaponAnims();

    if (!msg || !ps || msg->failed || !msg->data) return 0;
    if (!all_finite(ps->origin, 3) || !all_finite(ps->velocity, 3) || !isfinite(ps->yaw) ||
        !isfinite(ps->pitch) || !isfinite(ps->view_height) || !isfinite(ps->move_speed_scale))
        return 0;
    if (ps->view_height_target < -128 || ps->view_height_target > 127 ||
        ps->speed > 0xFFFFu || ps->gravity > 0xFFFFu || ps->client_num > 255u || ps->pm_type > 255u ||
        ps->weapon > 0x7FFu || ps->offhand > 0x7FFu || ps->weaponstate > 63u)
        return 0;

    w319 = ps->weap319;

/* Single-pass emitter: enforces strictly ascending native 3.19 field indices (0..245). */
#define EMIT_P(i_, c_, v_, p_) do {                                             \
        unsigned idx_ = (unsigned)(i_);                                         \
        if (idx_ >= R1XO_319_PLAYERSTATE_FIELDS || n >= R1XO_319_PLAYERSTATE_FIELDS || \
            (n && idx_ <= f[n - 1].index)) { bad = 1; break; }                  \
        f[n].index = idx_; f[n].code = (c_);                                    \
        f[n].value = (uint32_t)(v_); f[n].param = (uint32_t)(p_); ++n;          \
    } while (0)
#define EMIT(i_, c_, v_) EMIT_P((i_), (c_), (v_), 0u)
#define EMIT_NZ(i_, c_, v_) do { uint32_t val_ = (uint32_t)(v_); if (val_) EMIT((i_), (c_), val_); } while (0)

    /* --- 0..31 --- */
    EMIT(0, PS319_TIME, ps->command_time);
    if (ps->event_sequence) EMIT(1, PS319_EVSEQ, ps->event_sequence & 0xFFu);
    if (w319) EMIT_NZ(3, PS319_S16, (uint32_t)(uint16_t)(int16_t)ps319_u32(w319, 704));
    else if (send_anims) EMIT_NZ(3, PS319_S16, (uint32_t)(uint16_t)(int16_t)ps->weapon_time);
    if (w319) EMIT_NZ(4, PS319_TIME, ps319_u32(w319, 1384));                    /* scope sway clock (-70 whole-word) */
    if (ps->torso_timer) EMIT(5, 16, ps->torso_timer & 0xFFFFu);
    if (w319) EMIT_NZ(6, PS319_FLOAT, ps319_u32(w319, 1032));                   /* aimSpreadScale */
    else if (isfinite(ps->aim_spread) && ps->aim_spread != 0.0f) EMIT(6, PS319_FLOAT, fbits(ps->aim_spread));
    if (ps->legs_anim) EMIT(7, 12, ps->legs_anim & 0xFFFu);                     /* legsAnim (3.19 12-bit) */
    EMIT(8, PS319_FLOAT, fbits(ps->origin[0]));
    if (w319) EMIT_NZ(9, 12, ps319_u32(w319, 700) & 0xFFFu);                    /* weapState[0].weapAnim (62-slot native) */
    else if (send_anims) EMIT_NZ(9, 12, fallback_weap_anim_319(ps, 0u, ps->weapon_anim));
    EMIT(10, PS319_FLOAT, fbits(ps->origin[2]));
    EMIT(11, PS319_FLOAT, fbits(ps->origin[1]));
    if (ps->bob_cycle) EMIT(12, 8, ps->bob_cycle & 0xFFu);
    EMIT(13, PS319_FLOAT, fbits(ps->velocity[1]));
    EMIT(14, PS319_FLOAT, fbits(ps->velocity[0]));
    if (ps->movement_dir) EMIT(15, PS319_S8, (uint32_t)(uint8_t)(int8_t)ps->movement_dir);
    EMIT(16, PS319_FLOAT, fbits(ps->velocity[2]));
    if (w319) EMIT_NZ(17, 6, ps319_u32(w319, 716) & 63u);                       /* weapState[0].weaponState */
    else if (send_anims) EMIT_NZ(17, 6, ps->weaponstate & 63u);
    EMIT(18, PS319_ANGLE, fangle(ps->yaw));
    EMIT(19, PS319_ANGLE, fangle(ps->pitch));
    EMIT_NZ(20, 32, (ps->pm_flags & ~ps->pm_flags_clear) | ps->link_pm_flags);  /* pm_flags */
    if (ps->events319) {
        for (k = 0; k < 4; ++k)                                                 /* events[4] (21..24) */
            if (ps->events[k]) EMIT_P(21u + k, PS319_EVENT, ps->events[k], ps->event_params[k]);
    }
    if (ps->torso_anim) EMIT(27, 12, ps->torso_anim & 0xFFFu);                  /* torsoAnim (3.19 12-bit) */
    if (ps->eflags) EMIT(28, PS319_FLAGS30, ps->eflags);                        /* eFlags */
    if (w319) EMIT_NZ(30, PS319_FLOAT, ps319_u32(w319, 664));
    if (ps->legs_timer) EMIT(31, 16, ps->legs_timer & 0xFFFFu);

    /* --- 34..63 --- */
    EMIT(34, PS319_FLOAT, fbits(ps->view_height));
    if (ps->last_sprint_start) EMIT(35, PS319_TIME, (uint32_t)ps->last_sprint_start);
    if (ps->last_sprint_end) EMIT(36, PS319_TIME, (uint32_t)ps->last_sprint_end);
    EMIT(38, PS319_S8, (uint32_t)(uint8_t)(int8_t)ps->view_height_target);
    if (w319) EMIT_NZ(39, 11, resolve_weap319_id(ps, 39u, ps319_u32(w319, 1016)));
    else EMIT_NZ(39, 11, ps->weapon & 0x7FFu);                                  /* weapCommon.weapon (11-bit) */
    if (w319) EMIT_NZ(40, 11, resolve_weap319_id(ps, 40u, ps319_u32(w319, 1020))); /* weapon2 / alt (11-bit) */
    if (w319) EMIT_NZ(41, PS319_FLOAT, ps319_u32(w319, 1028));                  /* fWeaponPosFrac */
    else if (ps->pos_frac != 0.0f) EMIT(41, PS319_FLOAT, fbits(ps->pos_frac));
    if (ps->sprint_max_length) EMIT(43, 16, ps->sprint_max_length & 0xFFFFu);
    if (w319) EMIT_NZ(44, PS319_S16, (uint32_t)(uint16_t)(int16_t)ps319_u32(w319, 708));
    else if (send_anims) EMIT_NZ(44, PS319_S16, (uint32_t)(uint16_t)(int16_t)ps->weapon_delay);
    EMIT(45, PS319_DELTA_ANGLE, fangle(ps->delta_angles[1]));
    EMIT(47, 11, entity_ref(ps->ground_entity));                                /* groundEntityNum */
    if (w319) EMIT_NZ(51, 12, ps319_u32(w319, 728) & 0xFFFu);                   /* weapState[1].weapAnim (62-slot native) */
    else if (ps->dual_wield && send_anims) EMIT_NZ(51, 12, fallback_weap_anim_319(ps, 1u, ps->hand1_anim));
    EMIT_NZ(52, PS319_S16, (uint32_t)(uint16_t)(int16_t)ps->pm_time);
    if (w319) EMIT_NZ(53, 11, ps319_u32(w319, 996) & 0x7FFu);                   /* offHandIndex (11-bit) */
    else if (ps->offhand) EMIT(53, 11, ps->offhand & 0x7FFu);
    /* 54 otherFlags (3.19 type -102, 31 bits): POF_PLAYER 0x1000 alive, 0x2000 spectating. */
    EMIT(54, PS319_FLAGS31, (ps->other_flags | ps->link_other_flags) & 0x7FFFFFFFu);
    if (ps->damage_yaw) EMIT(55, 8, ps->damage_yaw & 0xFFu);
    /* 56 viewmodelIndex (10 bits): 0 ("none") lets the 3.19 client pick its own arms model. */
    {
        uint32_t vm = !_stricmp(CODOL_319ArmsName(), "none") ? 0u : ((uint32_t)CODOL_319ArmsModel() & 0x3FFu);
        EMIT_NZ(56, 10, vm);
    }
    if (w319) EMIT_NZ(57, 11, ps319_u32(w319, 76) & 0x7FFu);                    /* throwbackGrenadeOwner */
    else EMIT(57, 11, CODOL_QA_ENTITY_NONE);
    EMIT(58, PS319_FLOAT0, fbits(ps->move_speed_scale));                        /* moveSpeedScaleMultiplier */
    EMIT(59, 8, ps->client_num);
    EMIT(60, 16, ps->speed);
    EMIT(61, 16, ps->viewlocked_ent1 ? ps->viewlocked_ent1 - 1u : CODOL_QA_ENTITY_NONE);
    if (w319) EMIT_NZ(62, 6, ps319_u32(w319, 744) & 63u);                       /* weapState[1].weaponState */
    else if (ps->dual_wield && send_anims) EMIT_NZ(62, 6, ps->hand1_state & 63u);
    EMIT(63, 16, ps->gravity);

    /* --- 66..99 --- */
    if (ps->damage_event) EMIT(66, 8, ps->damage_event & 0xFFu);
    if (ps->cursor_hint) EMIT(67, 11, ps->cursor_hint & 0x7FFu);
    EMIT(68, 11, ps->link_weapon_ent1 ? ps->link_weapon_ent1 - 1u : CODOL_QA_ENTITY_NONE);
    EMIT(70, PS319_DELTA_ANGLE, fangle(ps->delta_angles[0]));
    if (ps->viewlocked_ent1 && ps->viewlocked_type) EMIT(72, 2, ps->viewlocked_type & 3u);
    if (ps->damage_pitch) EMIT(73, 8, ps->damage_pitch & 0xFFu);
    if (ps->damage_count) EMIT(74, 7, ps->damage_count & 0x7Fu);
    if (w319) EMIT_NZ(77, 24, ps319_u32(w319, 1024) & 0xFFFFFFu);               /* weapFlags (3.19 24-bit) */
    else if (ps->weap_flags & 0x2u) EMIT(77, 24, ps->weap_flags & 0x2u);
    EMIT(78, 11, ps->cursor_hint ? (ps->cursor_hint_ent & 0x7FFu) : CODOL_QA_ENTITY_NONE);
    if (w319) EMIT_NZ(79, PS319_S16, (uint32_t)(uint16_t)(int16_t)ps319_u32(w319, 72));
    EMIT(80, PS319_S8, (uint32_t)(uint8_t)(int8_t)(ps->cursor_hint ? ps->cursor_hint_string : -1));
    if (ps->view_height_lerp_target) EMIT(81, PS319_S8, (uint32_t)(uint8_t)(int8_t)ps->view_height_lerp_target);
    EMIT_NZ(83, 8, ps->pm_type);
    if (ps->corpse_index) EMIT(84, 5, ps->corpse_index & 31u);                  /* corpseIndex (3.19 5-bit) */
    if (w319) EMIT_NZ(87, 3, ps319_u32(w319, 724) & 7u);                        /* weapState[0].weaponShotCount */
    else if (send_anims) EMIT_NZ(87, 3, ps->shot_count & 7u);
    if (ps->killstreak_count) EMIT(88, 8, ps->killstreak_count & 0xFFu);
    if (ps->view_clamp_base[0] != 0.0f) EMIT(90, PS319_FLOAT0, fbits(ps->view_clamp_base[0]));
    if (ps->view_clamp_base[1] != 0.0f) EMIT(91, PS319_FLOAT0, fbits(ps->view_clamp_base[1]));
    if (ps->view_height_lerp_time) EMIT(92, 32, (uint32_t)ps->view_height_lerp_time);
    if (ps->prone_direction != 0.0f) EMIT(94, PS319_FLOAT0, fbits(ps->prone_direction));
    if (ps->prone_torso_pitch != 0.0f) EMIT(95, PS319_FLOAT0, fbits(ps->prone_torso_pitch));
    if (ps->prone_direction_pitch != 0.0f) EMIT(96, PS319_FLOAT0, fbits(ps->prone_direction_pitch));
    if (ps->prone_time) EMIT(97, PS319_TIME, (uint32_t)ps->prone_time);
    if (ps->mantle_flags) EMIT(99, 8, ps->mantle_flags & 0xFFu);

    /* --- 100..158 --- */
    if (ps->action_slot_type[2]) EMIT(100, 2, ps->action_slot_type[2] & 3u);    /* actionSlotType[2] (ps+1608) */
    if (ps->shellshock_time) EMIT(103, PS319_TIME, (uint32_t)ps->shellshock_time);
    if (ps->shellshock_index) EMIT(105, 4, ps->shellshock_index & 15u);
    if (w319) EMIT_NZ(107, PS319_S16, (uint32_t)(uint16_t)(int16_t)ps319_u32(w319, 736));
    else if (ps->dual_wield && send_anims) EMIT_NZ(107, PS319_S16, (uint32_t)(uint16_t)(int16_t)ps->hand1_delay);
    if (ps->mantle_timer) EMIT(108, 32, (uint32_t)ps->mantle_timer);
    for (k = 0; k < 3; ++k)                                                     /* offhand_slot[0..2] (109..111) */
        if (ps->offhand_slot[k]) EMIT(109u + k, 32, ps->offhand_slot[k]);
    if (ps->knife_row) EMIT(112, 32, ps->knife_row);                            /* combat knife row (ps+1012) */
    if (ps->mantle_trans_index) EMIT(113, 4, ps->mantle_trans_index & 15u);
    if (ps->mantle_yaw != 0.0f) EMIT(115, PS319_FLOAT0, fbits(ps->mantle_yaw));
    if (w319) EMIT_NZ(117, PS319_S16, (uint32_t)(uint16_t)(int16_t)ps319_u32(w319, 80));
    if (w319) EMIT_NZ(118, 11, ps319_u32(w319, 84) & 0x7FFu);
    if (ps->view_clamp_range[1] != 0.0f) EMIT(119, PS319_FLOAT0, fbits(ps->view_clamp_range[1]));
    if (ps->view_clamp_range[0] != 0.0f) EMIT(120, PS319_FLOAT0, fbits(ps->view_clamp_range[0]));
    if (w319) EMIT_NZ(121, 3, ps319_u32(w319, 720) & 7u);                       /* weapState[0] fire latch (3.19 3-bit) */
    else if (send_anims) EMIT_NZ(121, 3, ps->weapon_latch & 1u);
    for (k = 0; k < 5; ++k)
        if (ps->killstreak_id[k]) EMIT(126u + k, 8, ps->killstreak_id[k]);
    for (k = 0; k < 5; ++k)
        if (ps->killstreak_target[k]) EMIT(131u + k, 5, ps->killstreak_target[k] & 31u);
    EMIT(136, 11, ps->delta_time ? entity_ref(ps->killcam_entity) : CODOL_QA_ENTITY_NONE);
    EMIT(137, 11, ps->delta_time ? entity_ref(ps->killcam_lookat_entity) : CODOL_QA_ENTITY_NONE);
    if (ps->action_slot_type[0]) EMIT(139, 2, ps->action_slot_type[0] & 3u);    /* actionSlotType[0] (ps+1600) */
    if (w319) EMIT_NZ(140, 3, ps319_u32(w319, 752) & 7u);                       /* weapState[1].weaponShotCount */
    else if (ps->dual_wield && send_anims) EMIT_NZ(140, 3, ps->hand1_shot_count & 7u);
    if (ps->action_slot_weapon[2]) EMIT(141, 11, ps->action_slot_weapon[2] & 0x7FFu); /* actionSlotWeapon[2] */
    if (ps->delta_time) EMIT(142, 32, (uint32_t)ps->delta_time);
    if (ps->location_selection_info) EMIT(143, 8, ps->location_selection_info & 0xFFu);
    if (ps->action_slot_weapon[0]) EMIT(144, 11, ps->action_slot_weapon[0] & 0x7FFu); /* actionSlotWeapon[0] */
    if (w319) EMIT_NZ(148, PS319_TIME, ps319_u32(w319, 1396));                  /* meleeChargeTime */
    else if (ps->melee_charge_time) EMIT(148, PS319_TIME, (uint32_t)ps->melee_charge_time);
    {
        /* 149 meleeChargeYaw (ps+1388, code -100): float degrees -> 16-bit angle short via fangle(). */
        float myaw = w319 ? ps319_f32(w319, 1388) : ps->melee_charge_yaw;
        if (myaw != 0.0f && isfinite(myaw)) EMIT(149, PS319_DELTA_ANGLE, fangle(myaw));
    }
    if (w319) EMIT_NZ(150, 8, ps319_u32(w319, 1392) & 0xFFu);                   /* meleeChargeDist */
    else if (ps->melee_charge_dist) EMIT(150, 8, ps->melee_charge_dist & 0xFFu);
    if (w319) EMIT_NZ(151, 14, ps319_u32(w319, 1400) & 0x3FFFu);
    if (w319) EMIT_NZ(152, 2, ps319_u32(w319, 1404) & 3u);
    if (ps->link_flags) {
        float v;
        memcpy(&v, &ps->link_angle_bits[1], sizeof(v));
        if (v != 0.0f && isfinite(v)) EMIT(153, PS319_DELTA_ANGLE, fangle(v));
        EMIT(154, 3, ps->link_flags & 7u);
        memcpy(&v, &ps->link_weapview_bits[0], sizeof(v));
        if (v != 0.0f && isfinite(v)) EMIT(155, PS319_DELTA_ANGLE, fangle(v));
        memcpy(&v, &ps->link_weapview_bits[1], sizeof(v));
        if (v != 0.0f && isfinite(v)) EMIT(156, PS319_DELTA_ANGLE, fangle(v));
    }
    if (w319) EMIT_NZ(158, PS319_FLOAT0, ps319_u32(w319, 1720));

    /* --- 161..245 (native 3.19 indices; no QA >191 shifting) --- */
    if (ps->ladder_vec[0] != 0.0f) EMIT(161, PS319_FLOAT0, fbits(ps->ladder_vec[0]));
    if (w319) EMIT_NZ(162, PS319_S16, (uint32_t)(uint16_t)(int16_t)ps319_u32(w319, 732));
    else if (ps->dual_wield && send_anims) EMIT_NZ(162, PS319_S16, (uint32_t)(uint16_t)(int16_t)ps->hand1_time);
    if (w319) EMIT_NZ(163, 3, ps319_u32(w319, 748) & 7u);                       /* weapState[1] fire latch (3.19 3-bit) */
    else if (ps->dual_wield && send_anims) EMIT_NZ(163, 3, ps->hand1_latch & 1u);
    if (ps->link_flags) {
        float v;
        memcpy(&v, &ps->link_angle_bits[0], sizeof(v));
        if (v != 0.0f && isfinite(v)) EMIT(164, PS319_DELTA_ANGLE, fangle(v));
        memcpy(&v, &ps->link_angle_bits[2], sizeof(v));
        if (v != 0.0f && isfinite(v)) EMIT(165, PS319_DELTA_ANGLE, fangle(v));
        memcpy(&v, &ps->link_weapview_bits[2], sizeof(v));
        if (v != 0.0f && isfinite(v)) EMIT(166, PS319_DELTA_ANGLE, fangle(v));
    }
    EMIT(168, 11, ps->link_camera_ent1 ? ps->link_camera_ent1 - 1u : CODOL_QA_ENTITY_NONE);
    if (ps->link_camera_tag) EMIT(169, 6, ps->link_camera_tag & 63u);
    EMIT(170, 11, ps->link_controls_ent1 ? ps->link_controls_ent1 - 1u : CODOL_QA_ENTITY_NONE);
    if (w319) EMIT_NZ(172, 16, ps319_u32(w319, 668) & 0xFFFFu);
    if (ps->action_slot_weapon[3]) EMIT(173, 11, ps->action_slot_weapon[3] & 0x7FFu); /* actionSlotWeapon[3] */
    if (ps->action_slot_type[3]) EMIT(174, 2, ps->action_slot_type[3] & 3u);    /* actionSlotType[3] (ps+1612) */
    if (ps->ladder_vec[1] != 0.0f) EMIT(177, PS319_FLOAT0, fbits(ps->ladder_vec[1]));
    if (ps->action_slot_type[1]) EMIT(187, 2, ps->action_slot_type[1] & 3u);    /* actionSlotType[1] (ps+1604) */
    if (ps->ladder_vec[2] != 0.0f) EMIT(188, PS319_FLOAT0, fbits(ps->ladder_vec[2]));
    if (w319) EMIT_NZ(189, PS319_S16, (uint32_t)(uint16_t)(int16_t)ps319_u32(w319, 712));
    else if (send_anims) EMIT_NZ(189, PS319_S16, (uint32_t)(uint16_t)(int16_t)ps->restrict_kick);
    if (w319) EMIT_NZ(190, PS319_S16, (uint32_t)(uint16_t)(int16_t)ps319_u32(w319, 740));
    else if (ps->dual_wield && send_anims) EMIT_NZ(190, PS319_S16, (uint32_t)(uint16_t)(int16_t)ps->hand1_restrict);
    EMIT(191, PS319_DELTA_ANGLE, fangle(ps->delta_angles[2]));
    if (ps->kill_counter) EMIT(192, 17, ps->kill_counter & 0x1FFFFu);           /* 3.19 kill counter hologram (ps+1380) */
    if (ps->spread_override) EMIT(193, 6, ps->spread_override & 63u);           /* spreadOverride (ps+1040) */
    if (ps->spread_override_state) EMIT(194, 2, ps->spread_override_state & 3u);/* spreadOverrideState (ps+1044) */
    EMIT(196, 11, CODOL_QA_ENTITY_NONE);                                        /* weapLockedEntnum (ps+1364) */
    if (ps->action_slot_weapon[1]) EMIT(204, 11, ps->action_slot_weapon[1] & 0x7FFu); /* actionSlotWeapon[1] */
    if (w319) EMIT_NZ(208, 2, ps319_u32(w319, 1724) & 3u);
    if (w319) EMIT_NZ(209, PS319_ZERO_BIT_57, ps319_u32(w319, 1732));
    /* 219 player scale (ps+172): absent = 0.0 -> zero-height hull / GAME_STAND_BLOCKED. */
    EMIT(219, PS319_FLOAT0, fbits(1.0f));
    if (w319) EMIT_NZ(220, 32, ps319_u32(w319, 1036));
    if (w319) EMIT_NZ(221, 16, ps319_u32(w319, 672) & 0xFFFFu);
    if (w319) EMIT_NZ(222, 3, ps319_u32(w319, 676) & 7u);
    if (ps->action_slot_weapon[4]) EMIT(225, 11, ps->action_slot_weapon[4] & 0x7FFu); /* actionSlotWeapon[4] */
    if (ps->action_slot_type[4]) EMIT(226, 2, ps->action_slot_type[4] & 3u);    /* actionSlotType[4] (ps+1616) */
    /* 231 camera entity ref (ps+584): absent = 0 -> local player entity -> doubled viewangles. */
    EMIT(231, 11, CODOL_QA_ENTITY_NONE);
    if (w319) EMIT_NZ(241, 5, ps319_u32(w319, 1352) & 31u);
    if (w319) EMIT_NZ(245, 11, ps319_u32(w319, 1356) & 0x7FFu);

#undef EMIT_NZ
#undef EMIT
#undef EMIT_P

    if (bad || !n) {
        static int reported;
        if (!reported++)
            fprintf(stderr, "3.19 playerstate: invalid field order or overflow (%u); frame not written\n", n);
        return 0;
    }
    count = f[n - 1].index + 1u;

    w = *msg;
    CODOL_WriteBits(&w, 0, 1);                                  /* deltaPlayerState: from zero */
    CODOL_WriteBits(&w, ps->predicted ? 1 : 0, 1);              /* predicted (authoritative hint-3) */
    CODOL_WriteBits(&w, count, 8);                              /* last changed index + 1 */
    for (i = 0; i < n; ++i) {
        gap(&w, f[i].index - previous + 1u);
        previous = f[i].index + 1u;
        field(&w, f[i].code, f[i].value, f[i].param);
    }
    for (k = 0; k < sizeof(hint2_319) / sizeof(hint2_319[0]); ++k) {
        if (hint2_319[k].index < count - 1u) {
            uint32_t hv = 0u;
            switch (hint2_319[k].index) {
            case 82:  hv = ps->radar_packed & 0x3Fu; break;
            case 89:  hv = ps->view_height_lerp_down & 1u; break;
            case 93:  hv = ps->sprint_delay & 1u; break;
            case 98:  hv = 0u; break;                           /* ps+0x258 use-hint; radar rides on 82 */
            case 101: hv = ps->sprint_button_up & 1u; break;
            case 104: hv = ps->shellshock_duration & 0xFFFFu; break;
            case 106: hv = w319 ? (w319[1048] & 1u) : (ps->dual_wield & 1u); break;
            default:  hv = 0u; break;
            }
            field(&w, hint2_319[k].code, hv, 0u);
        }
    }
    if (w.failed) {
        msg->failed = 1;
        return 0;
    }
    *msg = w;
    return 1;
}

int CODOL_WriteQAPlayerStateFields(codol_msg_t *msg, const codol_qa_playerstate_t *ps)
{
    return R1XO_Write319PlayerStateFields(msg, ps);
}
