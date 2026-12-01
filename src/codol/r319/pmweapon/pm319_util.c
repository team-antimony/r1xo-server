/* CoD Online 3.19.26.22 PM_Weapon utility, ammo, clip, and animation helpers.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "pm319_internal.h"

int pm319_ability_lookup(int *slot_out, int ability_id)
{
    int slot = 0;
    int r = pm319_ability_slot(ability_id, &slot);
    if (r != 1) {
        pm319_ability_lookup_failed(ability_id, -r);
        return 0;
    }
    *slot_out = slot;
    return 1;
}

double pm319_ability_val(int ability_id, const pm319_ps_t *ps)
{
    int slot = 0;
    if (!pm319_ability_lookup(&slot, ability_id))
        return 0.0;
    return ps->abilityMods[slot];
}

double pm319_fabsf_d(float x) { return (float)fabs(x); }
double pm319_sqrtf_d(float x) { return (float)sqrt(x); }

double pm319_clamp_range(float a, float b, float c)
{
    float lo = (a - c < 0.0f) ? a : c;
    float d = b - a;
    if (d < 0.0f)
        return lo;
    return (float)b;
}

double pm319_angle_delta(float a, float b)
{
    float diff = a - b;
    float scaled = diff * 0.0027777778450399637f;
    float shifted = scaled + 0.5f;
    return (float)(((double)scaled - (float)floor(shifted)) * 360.0);
}

void pm319_vec3_ma(const float *v, float s, const float *b, float *out)
{
    out[0] = b[0] * s + v[0];
    out[1] = b[1] * s + v[1];
    out[2] = s * b[2] + v[2];
}

void pm319_vec3_len_noop(const float *v)
{
    float sq = v[1] * v[1] + v[0] * v[0] + v[2] * v[2];
    (void)pm319_sqrtf_d(sq);
}

int pm319_get_ammo_count(const pm319_env_t *env, int weapon, const pm319_ps_t *ps)
{
    int32_t idx = pm319_def_i32(pm319_env_def(env, weapon), DEF319_OFF_AMMO_INDEX);
    int i;
    for (i = 0; i < PM319_MAX_SLOTS; ++i) {
        if (ps->ammo[i].ammoIndex == idx)
            return ps->ammo[i].count;
    }
    return 0;
}

int pm319_has_overheat_weapon(const pm319_env_t *env, const pm319_ps_t *ps)
{
    int w = ps->weapon;
    const pm319_weapdef_t *def = pm319_env_def(env, w);
    int32_t ft = pm319_def_i32(def, DEF319_OFF_FIRE_TYPE);
    return w > 0 && w < PM319_MAX_WEAPONS && env->defs[w] &&
           pm319_def_i32(def, DEF319_OFF_WEAP_CLASS) == 13 &&
           (uint32_t)(ft - 4) <= 2u &&
           (!pm319_is_clip_empty(env, ps) || pm319_get_ammo_count(env, w, ps) != 0 || pm319_def_u8(def, 3835) != 0) &&
           (double)pm319_rd_i32(ps->raw, 672) > 0.0;
}

static int32_t *anim_find_cond_table(const int32_t *table, const uint8_t *client_state, int *out_idx)
{
    int n = table[0];
    int idx;
    if (n <= 0)
        return NULL;
    for (idx = 0; idx < n; ++idx) {
        int32_t *entry = (int32_t *)(uintptr_t)table[1 + idx];
        int cond_count;
        int c;
        int match = 1;
        if (!entry)
            continue;
        cond_count = entry[0];
        for (c = 0; c < cond_count; ++c) {
            int32_t *cond = entry + 1 + 3 * c;
            int cond_id = cond[0];
            /* r319_dword_E608C8[2 * cond_id] is always 0 on server (bitmask check) */
            uint32_t lo = pm319_rd_u32(client_state, (size_t)(8 * cond_id + 748));
            uint32_t hi = pm319_rd_u32(client_state, (size_t)(8 * cond_id + 752));
            if ((lo & (uint32_t)cond[1]) == 0 && (hi & (uint32_t)cond[2]) == 0) {
                match = 0;
                break;
            }
        }
        if (match) {
            *out_idx = idx;
            return entry;
        }
    }
    return NULL;
}

static int anim_set_move_state(const pm319_env_t *env, int duration, int anim, int restart, pm319_ps_t *ps,
                               int type, int allow_same, int force)
{
    int changed = 0;
    if (duration == 0)
        duration = pm319_rd_i32(env->anim_table, (size_t)(104 * anim + 72)) + 50;
    if (type == 1 || type == 3) {
        if (pm319_rd_i32(ps->raw, 216) < 50 || force) {
            if (!allow_same || (ps->legsAnim & 0x3FF) != anim) {
                uint8_t seq = (uint8_t)((((ps->legsAnim >> 10) & 3) + 1) & 3);
                changed = 1;
                pm319_wr_i32(ps->raw, 232, duration);
                ps->legsAnim = (anim & 0x3FF) | ((int)seq << 10);
                if (restart)
                    pm319_wr_i32(ps->raw, 216, duration);
            } else if (restart && (int8_t)pm319_rd_u8(env->anim_table, (size_t)(104 * anim + 80)) < 0) {
                pm319_wr_i32(ps->raw, 216, duration);
            }
        }
        if (type == 3)
            anim = 0;
        else
            return changed ? duration : -1;
    } else if (type != 2) {
        return -1;
    }

    if (ps->torsoTimer < 50 || force) {
        if (allow_same && (ps->torsoAnim & 0x3FF) == anim) {
            if (restart && (int8_t)pm319_rd_u8(env->anim_table, (size_t)(104 * anim + 80)) < 0)
                ps->torsoTimer = duration;
        } else {
            uint8_t seq = (uint8_t)((((ps->torsoAnim >> 10) & 3) + 1) & 3);
            ps->torsoAnim = (anim & 0x3FF) | ((int)seq << 10);
            if (restart)
                ps->torsoTimer = duration;
            pm319_wr_i32(ps->raw, 236, duration);
        }
    }
    return changed ? duration : -1;
}

static int anim_run_entry(const pm319_env_t *env, const int16_t *entry, pm319_ps_t *ps,
                          int restart, int allow_same, int force, int dur_override)
{
    int dur = -1;
    int any_legs = 0;
    if ((ps->other_flags & 0x20000000u) != 0) {
        int32_t base_dur = pm319_rd_i32(env->anim_table, 72) + 50;
        if ((ps->legsAnim & 0x3FF) != 0) {
            pm319_wr_i32(ps->raw, 232, base_dur);
            ps->legsAnim = ((((ps->legsAnim >> 10) & 3) + 1) & 3) << 10;
        }
        if ((ps->torsoAnim & 0x3FF) != 0) {
            ps->torsoAnim = ((((ps->torsoAnim >> 10) & 3) + 1) & 3) << 10;
            pm319_wr_i32(ps->raw, 236, base_dur);
        }
        return -1;
    }
    if (entry[0] != 0) {
        dur = dur_override > 0 ? dur_override : (entry[4] + 50);
        if (entry[0] == 1 || entry[0] == 3)
            any_legs = anim_set_move_state(env, dur, entry[2], restart, ps, entry[0], allow_same, force) > -1;
        else
            anim_set_move_state(env, dur, entry[2], restart, ps, entry[0], allow_same, force);
    }
    if (entry[1] != 0) {
        dur = dur_override > 0 ? dur_override : (entry[4] + 50);
        if (entry[0] == 1 || entry[0] == 3)
            any_legs = anim_set_move_state(env, dur, entry[3], restart, ps, entry[1], allow_same, force) > -1;
        else
            anim_set_move_state(env, dur, entry[3], restart, ps, entry[1], allow_same, force);
    }
    return any_legs ? dur : -1;
}

int pm319_anim_script_event_timed(const pm319_env_t *env, pm319_ps_t *ps, int event,
                                  int is_continue, int force, uint32_t *rand_seed, int dur)
{
    int idx = -1;
    const uint8_t *table_base;
    int32_t entry_ptr;
    int count;
    const uint8_t *cs = env->level_state + 717648 + 1104 * ps->clientNum;
    if (event != 1 && ps->pm_type >= 8)
        return -1;
    table_base = env->anim_table + 155520 + 516 * event;
    if (pm319_rd_i32(table_base, 0) == 0)
        return -1;
    anim_find_cond_table((const int32_t *)table_base, cs, &idx);
    if (idx == -1)
        return -1;
    *rand_seed = 214013u * (*rand_seed) + 2531011u;
    entry_ptr = pm319_rd_i32(table_base, (size_t)(4 * idx + 4));
    if (!entry_ptr)
        return -1;
    count = pm319_rd_i32((const void *)(uintptr_t)entry_ptr, 232);
    if (!count)
        return -1;
    return anim_run_entry(env, (const int16_t *)((uintptr_t)entry_ptr + 236 + 12u * ((*rand_seed >> 17) % (unsigned)count)),
                          ps, 1, is_continue, force, dur);
}

int pm319_anim_script_event(const pm319_env_t *env, pm319_ps_t *ps, int event,
                            int is_continue, int force, uint32_t *rand_seed)
{
    return pm319_anim_script_event_timed(env, ps, event, is_continue, force, rand_seed, 0);
}

int pm319_anim_find_move(const pm319_env_t *env, int event, int unused, const pm319_ps_t *ps)
{
    int idx = -1;
    const uint8_t *cs = env->level_state + 717648 + 1104 * ps->clientNum;
    (void)unused;
    anim_find_cond_table((const int32_t *)(env->anim_table + 155520 + 516 * event), cs, &idx);
    return idx;
}

int pm319_anim_is_looping(const pm319_env_t *env, const pm319_ps_t *ps, int anim, int idx)
{
    int32_t ptr, count;
    int16_t t;
    if (ps->pm_type >= 8 || pm319_rd_i32(env->anim_table, 164292) == 0)
        return 0;
    ptr = pm319_rd_i32(env->anim_table, (size_t)(164296 + 4 * anim));
    if (!ptr)
        return 0;
    count = pm319_rd_i32((const void *)(uintptr_t)ptr, 232);
    if (!count)
        return 0;
    t = pm319_rd_i16((const void *)(uintptr_t)ptr, (size_t)(236 + 12 * (idx % count)));
    return t == 1 || t == 3;
}

void pm319_update_anim_conditions(pm319_env_t *env, int fallback_weap, const pm319_pmove_t *pm)
{
    const pm319_ps_t *ps = pm->ps;
    int w = pm319_active_weapon(ps);
    const pm319_weapdef_t *def = pm319_env_def(env, w);
    const pm319_weapdef_t *held_def;
    uint8_t *cs = env->level_state + 717648 + 1104 * ps->clientNum;
    int32_t v;

    if (env->level_state[717596] == 2 && w == 0 && fallback_weap != 0)
        def = pm319_env_def(env, fallback_weap);

    v = pm319_def_i32(def, 1412);
    pm319_wr_u32(cs, 748, 0);
    pm319_wr_u32(cs, 752, 0);
    pm319_wr_u32(cs, (size_t)(748 + 4 * (v >> 5)), 1u << (v & 0x1F));

    held_def = pm319_env_def(env, ps->weapon);
    v = pm319_def_i32(held_def, 1412);
    pm319_wr_u32(cs, 868, 0);
    pm319_wr_u32(cs, 872, 0);
    pm319_wr_u32(cs, (size_t)(868 + 4 * (v >> 5)), 1u << (v & 0x1F));

    v = pm319_def_i32(def, DEF319_OFF_WEAP_CLASS);
    pm319_wr_u32(cs, 756, 0);
    pm319_wr_u32(cs, 760, 0);
    pm319_wr_u32(cs, (size_t)(756 + 4 * (v >> 5)), 1u << (v & 0x1F));

    v = pm319_rd_i32(ps->raw, 14616);
    pm319_wr_u32(cs, 884, 0);
    pm319_wr_u32(cs, 888, 0);
    pm319_wr_u32(cs, (size_t)(884 + 4 * (v >> 5)), 1u << (v & 0x1F));

    pm319_wr_i32(cs, 892, pm319_rd_i32(ps->raw, 14472));
    pm319_wr_i32(cs, 896, 0);
    {
        uint64_t dual = (ps->dualActive == 1) ? 1u : 0u;
        uint64_t f12 = (ps->weapFlags & 0x1000u) ? 1u : 0u;
        memcpy(cs + 852, &dual, 8);
        memcpy(cs + 860, &f12, 8);
    }
    pm319_wr_i32(cs, 804, ((ps->pm_flags & 0x10u) != 0 || pm319_has_overheat_weapon(env, ps)) ? 1 : 0);
    pm319_wr_i32(cs, 808, 0);

    if ((ps->eFlags & 0xC00u) != 0) {
        pm319_wr_i32(cs, 764, 1);
    } else if (ps->weapon != 0 && pm319_def_u8(held_def, 3809) != 0 && env->level_state[717596] == 9) {
        pm319_wr_i32(cs, 764, 2);
    } else {
        pm319_wr_i32(cs, 764, 0);
    }
    pm319_wr_i32(cs, 768, 0);
    pm319_wr_i32(cs, 800, 0);
    pm319_wr_i32(cs, 796, (pm->raw[8] & 1u) != 0 ? 1 : 0);
    pm319_wr_i32(cs, 820, 0);
    pm319_wr_i32(cs, 824, 0);
}

int pm319_anim_has_notetrack_flag(const pm319_env_t *env, pm319_ctx_t *ctx, int16_t anim)
{
    uint32_t idx = (uint32_t)anim & 0x3FFu;
    uint32_t count = pm319_rd_u32(env->anim_table, 106496);
    int32_t flags;
    if (idx >= count) {
        pm319_set_error(ctx, 2, "");
        return 0;
    }
    flags = pm319_rd_i32(env->anim_table, (size_t)(104u * idx + 80u));
    return (flags & 0x300) != 0 || (flags & 8) != 0;
}

double pm319_min_f(float a, float b) { return (a <= (double)b) ? a : b; }

double pm319_vec3_norm_inplace(float *v)
{
    float sq = v[1] * v[1] + v[0] * v[0] + v[2] * v[2];
    float len = (float)pm319_sqrtf_d(sq);
    double res = len;
    float inv;
    if (-len >= 0.0f)
        len = 1.0f;
    inv = 1.0f / len;
    v[0] *= inv;
    v[1] *= inv;
    v[2] *= inv;
    return res;
}

int pm319_is_mantle_up(const pm319_env_t *env, const pm319_ps_t *ps)
{
    return env->dvars.d2332 != 0 && (ps->pm_flags & 0x40000000u) != 0 && pm319_rd_i32(ps->raw, 208) < 0;
}

void pm319_vec3_scale(const float *in, float s, float *out)
{
    out[0] = in[0] * s;
    out[1] = in[1] * s;
    out[2] = s * in[2];
}

double pm319_viewheight_stand(const pm319_ps_t *ps)
{
    int slot = 0;
    if ((pm319_rd_u32(ps->raw, 1428) & 0x400u) != 0) {
        if (pm319_ability_lookup(&slot, 53))
            return (float)(ps->abilityMods[slot] * 39.0f);
    }
    return 39.0f;
}

int pm319_check_stand_height(const pm319_ps_t *ps, const float *v, float *out)
{
    float h = 39.0f;
    int slot = 0;
    if ((pm319_rd_u32(ps->raw, 1428) & 0x400u) != 0 && pm319_ability_lookup(&slot, 53))
        h = ps->abilityMods[slot] * 39.0f;
    if (h + pm319_rd_f32(ps->raw, 212) <= v[2])
        return 0;
    *out = 18.0f;
    if (h + pm319_rd_f32(ps->raw, 212) < *out + v[2])
        *out = (float)pm319_viewheight_stand(ps) + pm319_rd_f32(ps->raw, 212) - v[2];
    return 1;
}

int pm319_is_standing_high(const pm319_ps_t *ps)
{
    float h = 39.0f;
    int slot = 0;
    if ((pm319_rd_u32(ps->raw, 1428) & 0x400u) != 0 && pm319_ability_lookup(&slot, 53))
        h = ps->abilityMods[slot] * 39.0f;
    return pm319_rd_f32(ps->raw, 212) + h <= ps->origin[2];
}

void pm319_adjust_fall_vel(pm319_ps_t *ps)
{
    float h = 39.0f;
    int slot = 0;
    float d, v;
    if ((pm319_rd_u32(ps->raw, 1428) & 0x400u) != 0 && pm319_ability_lookup(&slot, 53))
        h = ps->abilityMods[slot] * 39.0f;
    d = pm319_rd_f32(ps->raw, 212) + h - ps->origin[2];
    if (d < 0.10000000149011612f) {
        ps->velocity[2] = 0.0f;
        return;
    }
    v = (float)pm319_sqrtf_d((float)((double)ps->gravity * (d + d)));
    if ((double)v < (double)ps->velocity[2])
        ps->velocity[2] = v;
}

int pm319_is_mantle_active(const pm319_ps_t *ps)
{
    /* r319_dword_E601D4[3 * mantleTransIndex] is 0 on server (!= 10) */
    return (ps->pm_flags & 4u) != 0;
}

pm319_weaprec_t *pm319_get_weap_record(const pm319_env_t *env, int weapon, pm319_ps_t *ps)
{
    int i;
    if (weapon == 0)
        return NULL;
    if (env->dvars.d32A78C0 != 0)
        return (pm319_weaprec_t *)(ps->raw + 984);
    for (i = 0; i < PM319_MAX_SLOTS; ++i) {
        if (ps->weapons[i] == weapon)
            return &ps->weapRecords[i];
    }
    return NULL;
}

int pm319_has_weapon(const pm319_env_t *env, int weapon, pm319_ps_t *ps)
{
    return env->dvars.d32A78C0 != 0 || pm319_get_weap_record(env, weapon, ps) != NULL;
}

void pm319_vec3_lerp(float *out, const float *a, const float *b, float t)
{
    out[0] = (a[0] - b[0]) * t + b[0];
    out[1] = (a[1] - b[1]) * t + b[1];
    out[2] = t * (a[2] - b[2]) + b[2];
}

void pm319_vec3_madd_proj(const float *a, const float *b, float *out)
{
    float dot = a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
    double ad = pm319_fabsf_d(dot);
    float s = -(float)(dot - ad * 0.0010000000474974513);
    out[0] = b[0] * s + a[0];
    out[1] = s * b[1] + a[1];
    out[2] = s * b[2] + a[2];
}

void pm319_vec3_clip_slope(const float *n, const float *v, float *out)
{
    float xy = v[1] * v[1] + v[0] * v[0];
    if (pm319_fabsf_d(n[2]) < 0.001f || xy == 0.0f) {
        out[0] = v[0];
        out[1] = v[1];
        out[2] = v[2];
    } else {
        float vz = -(n[1] * v[1] + v[0] * n[0]) / n[2];
        float len = (float)pm319_sqrtf_d((float)((double)(v[2] * v[2] + xy) / (double)(xy + vz * vz)));
        if (len < 1.0f || vz < 0.0f || v[2] > 0.0f) {
            out[0] = v[0] * len;
            out[1] = v[1] * len;
            out[2] = len * vz;
        }
    }
}

int pm319_stance_index(const pm319_ps_t *ps)
{
    int vh = ps->viewHeightTarget;
    if (vh == 22)
        return 3;
    if (vh == (int)(pm319_rd_f32(ps->raw, 172) * 40.0f))
        return 2;
    return vh == (int)(pm319_rd_f32(ps->raw, 172) * 11.0f);
}

int pm319_is_coop_allowed(const pm319_env_t *env, const pm319_pmove_t *pm)
{
    unsigned st = (unsigned)pm319_stance_index(pm->ps);
    const char *gt = env->dvars.gametype;
    return (!gt || pm319_is_coop_gametype(gt) || st == 0) && st <= 2u && pm319_rd_f32(pm->raw, 252) >= 0.0f;
}

int pm319_is_mode_allow_drop(const pm319_env_t *env)
{
    return (env->level_state[717599] == 0 || env->level_state[717596] == 7) &&
           (env->level_state[717596] != 2 || env->level_state[717597] == 4);
}

pm319_weaprec_t *pm319_get_weap_record2(const pm319_env_t *env, int weapon, pm319_ps_t *ps)
{
    return pm319_get_weap_record(env, weapon, ps);
}

int pm319_get_clip_total_def(const pm319_weapdef_t *def, const pm319_ps_t *ps)
{
    int32_t idx = pm319_def_i32(def, DEF319_OFF_CLIP_INDEX);
    int i;
    for (i = 0; i < PM319_MAX_SLOTS; ++i) {
        if (ps->ammoClip[i].clipIndex == idx)
            return ps->ammoClip[i].ammo[0] + ps->ammoClip[i].ammo[1];
    }
    return 0;
}

int pm319_get_clip_ammo(const pm319_env_t *env, int weapon, const pm319_ps_t *ps, int hand)
{
    int32_t idx = pm319_def_i32(pm319_env_def(env, weapon), DEF319_OFF_CLIP_INDEX);
    int i;
    for (i = 0; i < PM319_MAX_SLOTS; ++i) {
        if (ps->ammoClip[i].clipIndex == idx)
            return ps->ammoClip[i].ammo[hand];
    }
    return 0;
}

int pm319_get_clip_total(const pm319_env_t *env, int weapon, const pm319_ps_t *ps)
{
    return pm319_get_clip_total_def(pm319_env_def(env, weapon), ps);
}

int pm319_can_switch_with_ammo(const pm319_env_t *env, int weapon, const pm319_ps_t *ps)
{
    const pm319_weapdef_t *def = pm319_env_def(env, weapon);
    int32_t need = (pm319_rd_u8(ps->raw, 14640) != 0 && pm319_def_u8(def, 4004) != 0)
                   ? pm319_def_i32(def, 4012) : pm319_def_i32(def, 2076);
    return pm319_rd_i32(ps->raw, 1400) / 100 >= need;
}

void pm319_start_weap_anim(int anim, pm319_ps_t *ps, int hand)
{
    if (ps->pm_type < 8) {
        uint32_t seq = (uint32_t)((((ps->weapState[hand].weapAnim >> 10) & 3) + 1) & 3);
        ps->weapState[hand].weapAnim = (anim & 0x3FF) | (int32_t)(seq << 10);
    }
}

void pm319_start_weap_anim_both(pm319_ps_t *ps, int anim)
{
    if (ps->pm_type < 8) {
        int32_t a = anim & 0x3FF;
        ps->weapState[0].weapAnim = a | (int32_t)(((((ps->weapState[0].weapAnim >> 10) & 3) + 1) & 3) << 10);
        if (ps->dualActive == 1)
            ps->weapState[1].weapAnim = a | (int32_t)(((((ps->weapState[1].weapAnim >> 10) & 3) + 1) & 3) << 10);
        else
            ps->weapState[1].weapAnim = 0;
    }
}

void pm319_clear_heat_latch(pm319_ps_t *ps, int hand)
{
    int clear_heat = 0;
    if (hand == 1)
        clear_heat = (ps->weapState[0].weaponFireLatch & 4) == 0;
    else if (hand == 0)
        clear_heat = (ps->weapState[1].weaponFireLatch & 4) == 0;
    if (clear_heat || (ps->pm_flags & 0x10000000u) != 0) {
        pm319_wr_i32(ps->raw, 672, 0);
        pm319_wr_i32(ps->raw, 676, 0);
    }
    ps->weapState[hand].weaponFireLatch &= ~4;
}

int pm319_clip_remaining_to_max(const pm319_env_t *env, int weapon, const pm319_ps_t *ps, int hand)
{
    const pm319_weapdef_t *def = pm319_env_def(env, weapon);
    int cur = pm319_get_clip_ammo(env, weapon, ps, hand);
    int max_cap = pm319_def_i32(def, 4040);
    return (pm319_def_u8(def, DEF319_OFF_NO_CLIP) == 0 && cur < max_cap) ? cur : max_cap;
}

void pm319_overheat_weapon(const pm319_env_t *env, pm319_ctx_t *ctx, pm319_pmove_t *pm,
                           int hand, uint8_t unused, pm319_pml_t *pml)
{
    pm319_ps_t *ps = pm->ps;
    int w = pm319_active_weapon(ps);
    const pm319_weapdef_t *def = pm319_env_def(env, w);
    int32_t t;
    (void)unused;
    pm319_end_sprint_states(env, ps, 0);
    if ((hand == 1 && (ps->weapState[0].weaponFireLatch & 4) != 0) ||
        (hand == 0 && (ps->weapState[1].weaponFireLatch & 4) != 0)) {
        pm319_set_error(ctx, 2, "1220");
        return;
    }
    ps->weapState[hand].weaponFireLatch |= 4;
    pm319_wr_i32(ps->raw, 676, 0);
    pm319_wr_i32(ps->raw, 672, 0);
    t = pm319_def_i32(def, 4048);
    if (t == 0)
        t = 1;
    ps->weapState[hand].weaponTime = t;
    pm319_start_weap_anim_both(ps, 32);
    pm319_anim_script_event(env, ps, 33, 0, 1, &pml->weaponUpdateFlags);
    pm319_add_event(ps, 38, (uint32_t)w);
}

int pm319_can_cool_overheat(const pm319_env_t *env, int hand, const pm319_pmove_t *pm, int weapon)
{
    const pm319_ps_t *ps = pm->ps;
    int32_t st, ft;
    if ((int8_t)(ps->weapFlags & 0xFFu) < 0 || (ps->pm_flags & 0x10000000u) != 0)
        return 0;
    st = ps->weapState[hand].weaponState;
    if ((st >= 7 && st <= 12) || (st >= 1 && st <= 5))
        return 0;
    if ((ps->pm_flags & 1u) != 0 && (pm->raw[30] != 0 || pm->raw[31] != 0))
        return 0;
    if (ps->weapState[0].weaponState >= 31 && ps->weapState[0].weaponState <= 33)
        return 0;
    if ((ps->weapState[hand].weaponFireLatch & 4) == 0 && (ps->pm_flags & 0x4000u) != 0)
        return 0;
    ft = pm319_def_i32(pm319_env_def(env, weapon), DEF319_OFF_FIRE_TYPE);
    return (uint32_t)(ft - 4) <= 2u || ft == 10;
}

int pm319_can_fire_hand(const pm319_env_t *env, int weapon, int hand, const pm319_ps_t *ps)
{
    const pm319_weapdef_t *def = pm319_env_def(env, weapon);
    int32_t st = ps->weapState[hand].weaponState;
    return (ps->weapState[hand].weaponTime == 0 || st == 32 || st == 33 || st == 34) &&
           (ps->pm_flags & 0x4000u) == 0 &&
           (ps->weapState[hand].weaponFireLatch & 6) == 0 &&
           (pm319_get_clip_ammo(env, weapon, ps, hand) != 0 || pm319_def_u8(def, DEF319_OFF_NO_CLIP) != 0) &&
           st != 6;
}

void pm319_save_old_anims(const pm319_pmove_t *pm, int *out_arr, int16_t torso_w, int16_t legs_w)
{
    const pm319_ps_t *ps = pm->ps;
    if (ps->pm_type != 5 && (ps->other_flags & 0x800u) == 0) {
        out_arr[6] = ((ps->torsoAnim & 0x3FF) == 0 || (ps->torsoAnim & 0x3FF) == (torso_w & 0x3FF)) ? 0 : ps->torsoAnim;
        out_arr[7] = ((ps->legsAnim & 0x3FF) == 0 || (ps->legsAnim & 0x3FF) == (legs_w & 0x3FF)) ? 0 : ps->legsAnim;
    }
}

int pm319_get_max_ammo_for_weapon(const pm319_env_t *env, int weapon, const pm319_ps_t *ps)
{
    const pm319_weapdef_t *def = pm319_env_def(env, weapon);
    int32_t extra = env->clip_extra[3 * weapon];
    uint8_t mode = env->level_state[717596];
    if (mode == 8 && pm319_def_u8(def, 3812) == 0)
        return 250;
    if (mode == 12 && pm319_def_u8(def, 3812) == 0)
        return 999999;
    if (pm319_def_u8(def, 3865) != 0)
        return (extra + pm319_def_i32(def, 2040)) * pm319_clip_size(env, weapon, ps);
    if ((env->level_state[717599] != 0 || mode == 8) && pm319_def_i32(def, DEF319_OFF_WEAP_TYPE) == 3 && pm319_def_u8(def, 2692) != 0)
        return pm319_def_i32(def, 2696);
    return pm319_def_i32(def, 2040) + extra * pm319_clip_size(env, weapon, ps);
}

int pm319_get_total_ammo(const pm319_env_t *env, pm319_ps_t *ps, int weapon)
{
    const pm319_weapdef_t *def = pm319_env_def(env, weapon);
    int32_t ammo_idx = pm319_def_i32(def, DEF319_OFF_AMMO_INDEX);
    int32_t clip_idx = pm319_def_i32(def, DEF319_OFF_CLIP_INDEX);
    int res = 0, clip = 0, total, i;
    pm319_weaprec_t *rec;
    for (i = 0; i < PM319_MAX_SLOTS; ++i) {
        if (ps->ammo[i].ammoIndex == ammo_idx) { res = ps->ammo[i].count; break; }
    }
    for (i = 0; i < PM319_MAX_SLOTS; ++i) {
        if (ps->ammoClip[i].clipIndex == clip_idx) { clip = ps->ammoClip[i].ammo[0]; break; }
    }
    total = clip + res;
    rec = pm319_get_weap_record(env, weapon, ps);
    if (rec && env->defs[weapon] && rec->flags[1] != 0 && pm319_def_u8(def, DEF319_OFF_AKIMBO) != 0)
        total += pm319_get_clip_ammo(env, weapon, ps, 1);
    return total;
}

static int has_att_mag_type(const pm319_env_t *env, const pm319_ps_t *ps, char kind, int weapon)
{
    const pm319_weapdef_t *def;
    uint32_t flags = pm319_rd_u32(ps->raw, 1428);
    if (!weapon || ((flags & 0x2000u) == 0 && (flags & 0x1000u) == 0))
        return 0;
    def = pm319_env_def(env, weapon);
    if ((flags & 0x1000u) != 0 && ((int8_t)pm319_def_u8(def, 3909) == kind || (int8_t)pm319_def_u8(def, 3908) == kind))
        return 1;
    if ((flags & 0x2000u) != 0 && (int8_t)pm319_def_u8(def, 3908) == kind)
        return 1;
    return 0;
}

int pm319_get_max_ammo(const pm319_env_t *env, const pm319_ps_t *ps, int weapon)
{
    const pm319_weapdef_t *def = pm319_env_def(env, weapon);
    int32_t ammo_idx;
    int total = 0, i;
    if (pm319_def_i32(def, 2052) >= 0)
        return pm319_def_i32(def, 2056);
    if (pm319_def_u8(def, 3812) != 0)
        return pm319_clip_size(env, weapon, ps);
    ammo_idx = pm319_def_i32(def, DEF319_OFF_AMMO_INDEX);
    for (i = 0; i < PM319_MAX_SLOTS; ++i) {
        int w = ps->weapons[i];
        if (w != 0) {
            const pm319_weapdef_t *wd = pm319_env_def(env, w);
            if (pm319_def_i32(wd, DEF319_OFF_AMMO_INDEX) == ammo_idx &&
                !(pm319_def_i32(wd, DEF319_OFF_INVENTORY_TYPE) == 3 &&
                  pm319_def_i32(def, DEF319_OFF_ALT_WEAPON_INDEX) == w && weapon == 0)) {
                if (pm319_def_i32(wd, 2052) >= 0)
                    return pm319_def_i32(wd, 2056);
                total += pm319_get_max_ammo_for_weapon(env, w, ps);
            }
        }
    }
    return total;
}

int pm319_get_ammo_across_group(const pm319_env_t *env, int weapon, const pm319_ps_t *ps)
{
    const pm319_weapdef_t *def = pm319_env_def(env, weapon);
    int32_t grp = pm319_def_i32(def, 2052);
    uint8_t seen_ammo[1700];
    uint8_t seen_clip[1700];
    int total = 0, i;
    memset(seen_ammo, 0, sizeof(seen_ammo));
    memset(seen_clip, 0, sizeof(seen_clip));
    if (grp >= 0) {
        for (i = 0; i < PM319_MAX_SLOTS; ++i) {
            int w = ps->weapons[i];
            if (w != 0) {
                const pm319_weapdef_t *wd = pm319_env_def(env, w);
                if (pm319_def_i32(wd, 2052) == grp) {
                    if (pm319_def_u8(wd, 3812) != 0) {
                        int32_t ci = pm319_def_i32(wd, DEF319_OFF_CLIP_INDEX);
                        if (ci >= 0 && ci < 1700 && !seen_clip[ci]) {
                            seen_clip[ci] = 1;
                            total += pm319_get_clip_total(env, w, ps);
                        }
                    } else {
                        int32_t ai = pm319_def_i32(wd, DEF319_OFF_AMMO_INDEX);
                        if (ai >= 0 && ai < 1700 && !seen_ammo[ai]) {
                            seen_ammo[ai] = 1;
                            total += pm319_get_ammo_count(env, w, ps);
                        }
                    }
                }
            }
        }
        return total;
    }
    if (pm319_def_u8(def, 3812) != 0)
        return pm319_get_clip_total(env, weapon, ps);
    return pm319_get_ammo_count(env, weapon, ps);
}

pm319_clip_t *pm319_get_clip_slot(pm319_ps_t *ps, int clip_index)
{
    int i;
    for (i = 0; i < PM319_MAX_SLOTS; ++i) {
        if (ps->ammoClip[i].clipIndex == clip_index)
            return &ps->ammoClip[i];
    }
    for (i = 0; i < PM319_MAX_SLOTS; ++i) {
        if (ps->ammoClip[i].clipIndex == 0) {
            ps->ammoClip[i].clipIndex = clip_index;
            ps->ammoClip[i].ammo[0] = 0;
            ps->ammoClip[i].ammo[1] = 0;
            return &ps->ammoClip[i];
        }
    }
    ps->ammoClip[0].clipIndex = clip_index;
    return &ps->ammoClip[0];
}

void pm319_consume_clip_ammo(const pm319_env_t *env, int weapon, pm319_ps_t *ps, int amount, int hand)
{
    const pm319_weapdef_t *def = pm319_env_def(env, weapon);
    const char *perk_str;
    int slot = 0;
    pm319_clip_t *c;
    if (pm319_def_u8(def, DEF319_OFF_NO_CLIP) != 0)
        return;
    perk_str = pm319_def_str(def, 3332);
    if (perk_str && strstr(perk_str, "specialty_bow_fury") != NULL) {
        if (pm319_ability_lookup(&slot, 69) && ps->abilityMods[slot] > 0.0f)
            return;
    }
    c = pm319_get_clip_slot(ps, pm319_def_i32(def, DEF319_OFF_CLIP_INDEX));
    c->ammo[hand] = (c->ammo[hand] - amount < 0) ? 0 : (c->ammo[hand] - amount);
}

int pm319_ammo_per_shot(const pm319_env_t *env, const pm319_ps_t *ps)
{
    int32_t n = pm319_def_i32(pm319_env_def(env, ps->weapon), 2060);
    return n <= 0 ? 1 : n;
}

int pm319_split_clip_dual(const pm319_env_t *env, pm319_ps_t *ps, const int *weap, const uint32_t *extra)
{
    const pm319_weapdef_t *def = pm319_env_def(env, *weap);
    pm319_clip_t *c = pm319_get_clip_slot(ps, pm319_def_i32(def, DEF319_OFF_CLIP_INDEX));
    int32_t prev_rem = pm319_rd_i32(ps->raw, 1352);
    int total = c->ammo[1] + c->ammo[0];
    int step = pm319_def_i32(def, 2060);
    if (prev_rem > 0 && (int32_t)*extra == pm319_rd_i32(ps->raw, 1356))
        total += prev_rem;
    if (step <= 0)
        step = 1;
    pm319_wr_i32(ps->raw, 1352, total % step);
    pm319_wr_i32(ps->raw, 1356, *weap);
    if (step <= 1) {
        int max_c = pm319_clip_size(env, *weap, ps);
        int half = total / 2;
        if (half >= 0) {
            if (half > max_c)
                half = max_c;
            c->ammo[0] = half + (total & 1);
            c->ammo[1] = half;
            return half;
        }
        c->ammo[0] = total & 1;
        c->ammo[1] = 0;
        return 0;
    } else {
        int units = (total - total % step) / step;
        int rem = units % 2;
        units /= 2;
        c->ammo[0] = step * (units + rem);
        c->ammo[1] = step * units;
        return c->ammo[1];
    }
}

int pm319_merge_clip_single(const pm319_env_t *env, pm319_ps_t *ps, const int *weap, const uint32_t *extra)
{
    const pm319_weapdef_t *def = pm319_env_def(env, *weap);
    pm319_clip_t *c = pm319_get_clip_slot(ps, pm319_def_i32(def, DEF319_OFF_CLIP_INDEX));
    int total = c->ammo[1] + c->ammo[0];
    int step = pm319_def_i32(def, 2060);
    int32_t prev_rem = pm319_rd_i32(ps->raw, 1352);
    if (step <= 0)
        step = 1;
    if (prev_rem > 0 && (int32_t)*extra == pm319_rd_i32(ps->raw, 1356))
        total += prev_rem;
    pm319_wr_i32(ps->raw, 1356, *weap);
    pm319_wr_i32(ps->raw, 1352, total % step);
    c->ammo[0] = total - total % step;
    c->ammo[1] = 0;
    return total / step;
}

int pm319_is_clip_empty_hand(const pm319_env_t *env, int hand, const pm319_ps_t *ps)
{
    const pm319_weapdef_t *def = pm319_env_def(env, ps->weapon);
    int32_t idx;
    int i;
    if (pm319_def_u8(def, DEF319_OFF_NO_CLIP) != 0)
        return 0;
    idx = pm319_def_i32(def, DEF319_OFF_CLIP_INDEX);
    for (i = 0; i < PM319_MAX_SLOTS; ++i) {
        if (ps->ammoClip[i].clipIndex == idx)
            return ps->ammoClip[i].ammo[hand] == 0;
    }
    return 1;
}

int pm319_is_clip_empty(const pm319_env_t *env, const pm319_ps_t *ps)
{
    int32_t idx = pm319_def_i32(pm319_env_def(env, ps->weapon), DEF319_OFF_CLIP_INDEX);
    int i;
    for (i = 0; i < PM319_MAX_SLOTS; ++i) {
        if (ps->ammoClip[i].clipIndex == idx)
            return (ps->ammoClip[i].ammo[0] + ps->ammoClip[i].ammo[1]) == 0;
    }
    return 1;
}

void pm319_add_ammo_to_clip(const pm319_env_t *env, pm319_ps_t *ps, int hand, int amount)
{
    const pm319_weapdef_t *def = pm319_env_def(env, ps->weapon);
    int32_t ammo_idx = pm319_def_i32(def, DEF319_OFF_AMMO_INDEX);
    pm319_clip_t *c = pm319_get_clip_slot(ps, pm319_def_i32(def, DEF319_OFF_CLIP_INDEX));
    int delta = amount;
    c->ammo[hand] = (amount + c->ammo[hand] < 0) ? 0 : (amount + c->ammo[hand]);
    if (pm319_def_u8(def, 3793) != 0) {
        int32_t rem = pm319_rd_i32(ps->raw, 1352);
        if (rem > 0 && ps->weapon == pm319_rd_i32(ps->raw, 1356)) {
            delta = amount - rem;
            pm319_wr_i32(ps->raw, 1352, 0);
        }
    }
    pm319_add_reserve_ammo(ammo_idx, ps, -delta);
}

void pm319_reload_clip(const pm319_env_t *env, pm319_ps_t *ps, int hand)
{
    int w = ps->weapon;
    const pm319_weapdef_t *def = pm319_env_def(env, w);
    int32_t st = ps->weapState[hand].weaponState;
    int reserve, in_clip, add, clip_cap;
    if ((st == 10 || st == 11) && pm319_def_i32(def, 2568) == 0)
        return;
    reserve = pm319_get_ammo_count(env, w, ps);
    in_clip = pm319_get_clip_ammo(env, w, ps, hand);
    clip_cap = pm319_clip_size(env, w, ps);
    if ((ps->weapFlags & 0x400000u) != 0)
        add = clip_cap;
    else
        add = clip_cap - in_clip;
    if (add > reserve)
        add = reserve;
    if (st == 10 || st == 11) {
        int32_t limit = pm319_def_i32(def, 2568);
        if (limit < clip_cap && add > limit)
            add = limit;
    } else {
        /* composed table fallback: own def */
        if (in_clip != 0 || pm319_def_u8(def, 3825) == 0) {
            int32_t limit = pm319_def_i32(def, 2564);
            if (limit != 0 && limit < clip_cap && add > limit)
                add = limit;
        }
    }
    if (add != 0) {
        if ((ps->weapFlags & 0x400000u) != 0) {
            pm319_clip_t *c = pm319_get_clip_slot(ps, pm319_def_i32(def, DEF319_OFF_CLIP_INDEX));
            c->ammo[hand] = (c->ammo[hand] - in_clip < 0) ? 0 : (c->ammo[hand] - in_clip);
        }
        pm319_add_ammo_to_clip(env, ps, hand, add);
        pm319_add_event(ps, 30, 0);
    }
    if (pm319_def_u8(def, 3805) != 0) {
        pm319_weaprec_t *r0 = pm319_get_weap_record(env, w, ps);
        uint8_t prev_flag = r0 ? r0->flags[2] : 0;
        pm319_weaprec_t *r1 = pm319_get_weap_record2(env, w, ps);
        if (r1)
            r1->flags[2] = ((!env->defs[w] || pm319_def_u8(def, 3805) != 0) && prev_flag == 0) ? 1 : 0;
    }
}

int pm319_weap_has_anim(const pm319_env_t *env, int weapon, int anim_slot, const pm319_ps_t *ps, int hand)
{
    const pm319_weapdef_t *def = pm319_env_def(env, weapon);
    const char *left_base = pm319_def_str(def, DEF319_OFF_ANIMS_LEFT);
    const char *s;
    if (ps->dualActive != 1 || !left_base || !*left_base)
        s = pm319_def_str(def, DEF319_OFF_ANIMS_RIGHT + 4u * (unsigned)anim_slot);
    else if (hand != 0)
        s = pm319_def_str(def, 620u + 4u * (unsigned)anim_slot);
    else
        s = pm319_def_str(def, DEF319_OFF_ANIMS_LEFT + 4u * (unsigned)anim_slot);
    return s && *s != 0;
}

int pm319_is_scoped_ads(const pm319_env_t *env, const pm319_ps_t *ps)
{
    int32_t zm = pm319_def_i32(pm319_env_def(env, ps->weapon), DEF319_OFF_ADS_ZOOM_MODE);
    return zm != 0 && zm != 3 && ps->fWeaponPosFrac > 0.0f;
}

int pm319_is_scoped_ads_not_binoc(const pm319_env_t *env, const pm319_ps_t *ps)
{
    const pm319_weapdef_t *def = pm319_env_def(env, ps->weapon);
    int32_t zm = pm319_def_i32(def, DEF319_OFF_ADS_ZOOM_MODE);
    return zm != 0 && zm != 3 && ps->fWeaponPosFrac > 0.0f &&
           pm319_def_i32(def, DEF319_OFF_WEAP_CLASS) != 11 &&
           (pm319_rd_u32(ps->raw, 1424) & 0x20u) == 0;
}

int pm319_is_valid_weapon(const pm319_env_t *env, unsigned weapon, pm319_ps_t *ps)
{
    return weapon != 0 && weapon < PM319_MAX_WEAPONS && pm319_has_weapon(env, (int)weapon, ps);
}

void pm319_take_weapon_single(const pm319_env_t *env, int weapon, pm319_ps_t *ps)
{
    const pm319_weapdef_t *def = pm319_env_def(env, weapon);
    int32_t ammo_idx = pm319_def_i32(def, DEF319_OFF_AMMO_INDEX);
    int32_t clip_idx = pm319_def_i32(def, DEF319_OFF_CLIP_INDEX);
    int shared = 0, i;
    for (i = 0; i < PM319_MAX_SLOTS; ++i) {
        if (ps->weapons[i] == weapon)
            ps->weapons[i] = 0;
        else if (pm319_def_i32(pm319_env_def(env, ps->weapons[i]), DEF319_OFF_AMMO_INDEX) == ammo_idx)
            shared = 1;
    }
    if (!shared) {
        for (i = 0; i < PM319_MAX_SLOTS; ++i) {
            if (ps->ammo[i].ammoIndex == ammo_idx) {
                ps->ammo[i].ammoIndex = 0;
                ps->ammo[i].count = 0;
                break;
            }
        }
    }
    for (i = 0; i < PM319_MAX_SLOTS; ++i) {
        if (ps->ammoClip[i].clipIndex == clip_idx) {
            ps->ammoClip[i].clipIndex = 0;
            ps->ammoClip[i].ammo[0] = 0;
            ps->ammoClip[i].ammo[1] = 0;
            break;
        }
    }
}

int pm319_take_weapon(const pm319_env_t *env, pm319_ps_t *ps, int weapon)
{
    int alt;
    if (!pm319_has_weapon(env, weapon, ps))
        return 0;
    pm319_take_weapon_single(env, weapon, ps);
    for (alt = pm319_def_i32(pm319_env_def(env, weapon), DEF319_OFF_ALT_WEAPON_INDEX);
         alt != 0;
         alt = pm319_def_i32(pm319_env_def(env, alt), DEF319_OFF_ALT_WEAPON_INDEX)) {
        if (!env->dvars.d32A78C0 && !pm319_get_weap_record(env, alt, ps))
            break;
        if (alt == ps->weapon)
            ps->weapon = 0;
        pm319_take_weapon_single(env, alt, ps);
    }
    if (weapon == ps->weapon)
        ps->weapon = 0;
    return 1;
}

int pm319_clip_size(const pm319_env_t *env, int weapon, const pm319_ps_t *ps)
{
    int sz = pm319_def_i32(pm319_env_def(env, weapon), 3688);
    int orig_sz = sz;
    if (ps != NULL && env->level_state[717596] == 1) {
        if (has_att_mag_type(env, ps, 2, weapon))
            sz *= 3;
        else if (has_att_mag_type(env, ps, 1, weapon))
            sz *= 2;
        else if (has_att_mag_type(env, ps, 3, weapon))
            sz += 2;
        orig_sz = sz;
    }
    if (sz > 1) {
        sz = (int)(env->clip_mult[weapon] * (double)orig_sz);
        orig_sz = sz;
    }
    if (ps == NULL || (pm319_rd_u32(ps->raw, 1428) & 2u) == 0 || sz <= 1)
        return sz;
    {
        int slot = 0, res;
        if (!pm319_ability_lookup(&slot, 62))
            return sz;
        res = (int)(ps->abilityMods[slot] * (double)orig_sz);
        return res > 999 ? 999 : res;
    }
}

int pm319_sync_chambered_on_switch(const pm319_env_t *env, pm319_ps_t *ps, int old_w, int new_w)
{
    int32_t old_clip = pm319_def_i32(pm319_env_def(env, old_w), DEF319_OFF_CLIP_INDEX);
    int32_t new_clip = pm319_def_i32(pm319_env_def(env, new_w), DEF319_OFF_CLIP_INDEX);
    if (old_clip != new_clip && pm319_rd_i32(ps->raw, 1352) > 0) {
        pm319_clip_t *c = pm319_get_clip_slot(ps, old_clip);
        c->ammo[0] += c->ammo[1];
        if (old_w == pm319_rd_i32(ps->raw, 1356))
            c->ammo[0] += pm319_rd_i32(ps->raw, 1352);
        c->ammo[1] = 0;
        pm319_wr_i32(ps->raw, 1352, 0);
        pm319_wr_i32(ps->raw, 1356, new_w);
    }
    return new_w;
}

int pm319_max_hand_active(const pm319_env_t *env, pm319_ps_t *ps)
{
    int w = pm319_active_weapon(ps);
    pm319_weaprec_t *rec = pm319_get_weap_record(env, w, ps);
    const pm319_weapdef_t *def = pm319_env_def(env, w);
    return rec && w > 0 && w < PM319_MAX_WEAPONS && env->defs[w] &&
           rec->flags[1] != 0 && pm319_def_u8(def, DEF319_OFF_AKIMBO) != 0;
}

int pm319_max_hand_held(const pm319_env_t *env, pm319_ps_t *ps)
{
    int w = ps->weapon;
    pm319_weaprec_t *rec = pm319_get_weap_record(env, w, ps);
    const pm319_weapdef_t *def = pm319_env_def(env, w);
    return rec && w > 0 && w < PM319_MAX_WEAPONS && env->defs[w] &&
           rec->flags[1] != 0 && pm319_def_u8(def, DEF319_OFF_AKIMBO) != 0;
}

void pm319_set_reserve_ammo(int ammo_index, pm319_ps_t *ps, int amount)
{
    int i;
    for (i = 0; i < PM319_MAX_SLOTS; ++i) {
        if (ps->ammo[i].ammoIndex == ammo_index) {
            ps->ammo[i].count = amount;
            return;
        }
    }
    for (i = 0; i < PM319_MAX_SLOTS; ++i) {
        if (ps->ammo[i].ammoIndex == 0) {
            ps->ammo[i].ammoIndex = ammo_index;
            ps->ammo[i].count = amount;
            return;
        }
    }
    ps->ammo[0].ammoIndex = ammo_index;
    ps->ammo[0].count = amount;
}

void pm319_add_reserve_ammo(int ammo_index, pm319_ps_t *ps, int delta)
{
    int i;
    for (i = 0; i < PM319_MAX_SLOTS; ++i) {
        if (ps->ammo[i].ammoIndex == ammo_index) {
            ps->ammo[i].count += delta;
            return;
        }
    }
    for (i = 0; i < PM319_MAX_SLOTS; ++i) {
        if (ps->ammo[i].ammoIndex == 0) {
            ps->ammo[i].ammoIndex = ammo_index;
            ps->ammo[i].count = delta;
            return;
        }
    }
    ps->ammo[0].ammoIndex = ammo_index;
    ps->ammo[0].count = delta;
}

int pm319_scaled_fire_time(const pm319_env_t *env, int weapon, int shots)
{
    const pm319_weapdef_t *def = pm319_env_def(env, weapon);
    double start_t = (double)pm319_def_f32(def, 4052) * 1000.0;
    int32_t base_t = pm319_def_i32(def, 3696);
    int32_t ramp_shots = pm319_def_i32(def, 4056);
    int32_t mode = pm319_def_i32(def, 4060);
    float frac;
    int res;
    if ((int)start_t == 0 || ramp_shots == 0)
        return base_t;
    if (mode == 0)
        return shots < ramp_shots ? (int)start_t : base_t;
    if (mode != 1)
        return base_t;
    frac = (float)((double)shots / (double)ramp_shots);
    res = (int)start_t + (int)(pm319_min_f(1.0f, frac) * (double)(base_t - (int)start_t) + 0.5);
    return res <= 50 ? 50 : res;
}

int pm319_has_special_alt(const pm319_env_t *env, int weapon)
{
    int32_t alt;
    if (weapon == 0)
        return 0;
    alt = pm319_def_i32(pm319_env_def(env, weapon), DEF319_OFF_ALT_WEAPON_INDEX);
    return alt != 0 && pm319_def_u8(pm319_env_def(env, alt), 3809) != 0 && env->level_state[717596] == 9;
}
