/* CoD Online 3.19.26.22 PM_Weapon ADS flag, ADS lerp, spread, and hold-breath.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "pm319_internal.h"

static int is_third_person_ads_blocked(const pm319_env_t *env, const pm319_ps_t *ps)
{
    if (env->dvars.thirdPerson == 0)
        return 0;
    if (ps->pm_type == 5 || ps->pm_type == 6)
        return 0;
    if ((ps->other_flags & 2u) != 0)
        return 0;
    if ((pm319_rd_u8(ps->raw, 40) & 4u) != 0)
        return 0;
    if ((ps->eFlags & 0x100000u) != 0)
        return 0;
    return !pm319_is_scoped_ads(env, ps) || 1.0f != ps->fWeaponPosFrac;
}

static int has_ads_scope_toggle_anim(const pm319_env_t *env, int weapon, const pm319_ps_t *ps)
{
    const pm319_weapdef_t *def = pm319_env_def(env, weapon);
    const char *s;
    if (0.0f == pm319_def_f32(def, 3104))
        return 0;
    if (ps->dualActive == 1 && *pm319_def_str(def, DEF319_OFF_ANIMS_LEFT) != 0)
        s = pm319_def_str(def, 604);
    else
        s = pm319_def_str(def, 356);
    return s && *s != 0;
}

static uint32_t fire_button_for_hand(const pm319_env_t *env, int hand, int weapon, const pm319_ps_t *ps)
{
    const pm319_weapdef_t *def = pm319_env_def(env, weapon);
    if (pm319_def_i32(def, DEF319_OFF_WEAP_TYPE) == 1 && pm319_def_u8(def, 3835) != 0)
        return 0x100000u;
    if (ps->dualActive == 1)
        return hand != 0 ? 1u : 0x100000u;
    return hand != 0 ? 0x100000u : 1u;
}

int pm319_is_ads_allowed(const pm319_env_t *env, pm319_ps_t *ps)
{
    uint32_t wf;
    int w;
    const pm319_weapdef_t *def;
    int32_t st;

    if (ps->dualActive == 1 && (ps->eFlags & 0xC00u) == 0)
        return 0;
    switch (ps->pm_type) {
    case 2: case 3: case 5: case 6: case 8: case 9:
        return 0;
    default:
        break;
    }
    if ((ps->other_flags & 0x1000u) == 0)
        return 0;
    if ((ps->eFlags & 0xC00u) != 0)
        return env->dvars.turretAds != 0;

    wf = ps->weapFlags;
    w = (wf & 2u) ? ps->offHandIndex : ps->weapon;
    def = pm319_env_def(env, w);
    if (pm319_def_u8(def, DEF319_OFF_ADS_FIRE) == 0)
        return 0;

    st = ps->weapState[0].weaponState;
    if (st >= 16 && st <= 21)
        return 0;
    if (st == 13 || st == 14 || st == 15 ||
        (st >= 1 && st <= 5) ||
        st == 29 || st == 30 ||
        (st >= 31 && st <= 33) ||
        (wf & 0x20u) != 0 ||
        (pm319_def_u8(def, 3798) != 0 && pm319_get_clip_ammo(env, w, ps, 0) == 0)) {
        return 0;
    }
    return !pm319_has_special_alt(env, w);
}

void pm319_exit_ads(pm319_ps_t *ps)
{
    pm319_add_event(ps, 24, 0);
    ps->pm_flags &= ~0x10u;
}

void pm319_update_ads_flag(pm319_env_t *env, pm319_pmove_t *pm)
{
    pm319_ps_t *ps = pm->ps;
    int w = pm319_active_weapon(ps);
    const pm319_weapdef_t *def = pm319_env_def(env, w);
    int allowed, want_ads;
    uint8_t *cs;

    ps->pm_flags &= ~0x10u;
    allowed = pm319_is_ads_allowed(env, ps);
    want_ads = (pm->cmd.buttons & 0x800u) != 0;
    if (pm319_def_i32(def, DEF319_OFF_INVENTORY_TYPE) == 2 &&
        pm319_def_i32(def, DEF319_OFF_WEAP_CLASS) == 11) {
        const char *name = pm319_def_str(def, DEF319_OFF_NAME);
        if (name && strncmp(name, "binoculars_so", 13) == 0)
            want_ads = 1;
    }

    if (ps->weapState[0].weaponState == 6 && (ps->pm_flags & 1u) == 0) {
        if ((pm->cmd.buttons & 0x100u) != 0)
            pm319_exit_ads(ps);
    }

    if ((pm->cmd.buttons & 0x20000000u) != 0) {
        int alt_fire = (pm->cmd.buttons & 2u) != 0 && (pm->oldcmd.buttons & 2u) == 0;
        if (alt_fire && !pm319_is_scoped_ads_not_binoc(env, ps) &&
            (!is_third_person_ads_blocked(env, ps) || 0.0f == ps->fWeaponPosFrac)) {
            pm319_exit_ads(ps);
            allowed = 0;
        }
    }

    if ((pm->cmd.buttons & 0x2000000u) != 0) {
        pm319_add_event(ps, 24, 0);
        ps->pm_flags &= ~0x10u;
        allowed = 0;
    }

    if (want_ads && allowed) {
        int max_h = pm319_max_hand_held(env, ps);
        int h;
        for (h = 0; h <= max_h; ++h) {
            if (ps->weapState[h].weaponState == 34) {
                ps->weapState[h].weaponTime = 0;
                if (ps->pm_type < 8) {
                    uint32_t seq = (uint32_t)((((ps->weapState[h].weapAnim >> 10) & 3) + 1) & 3);
                    ps->weapState[h].weapAnim = (int32_t)(seq << 10) | 2;
                }
            }
        }
        if ((ps->pm_flags & 1u) == 0 || pm319_is_scoped_ads(env, ps)) {
            ps->pm_flags |= 0x10u;
        } else if ((pm->oldcmd.buttons & 0x800u) == 0 || (pm->cmd.forwardmove == 0 && pm->cmd.rightmove == 0)) {
            ps->pm_flags |= 0x210u;
        }
    }

    cs = env->level_state + 717648 + 1104 * ps->clientNum;
    if ((ps->pm_flags & 0x10u) != 0 || pm319_has_overheat_weapon(env, ps)) {
        pm319_wr_i32(cs, 804, 1);
        pm319_wr_i32(cs, 808, 0);
    } else {
        pm319_wr_i32(cs, 804, 0);
        pm319_wr_i32(cs, 808, 0);
    }
}

void pm319_update_ads_spread_init(const pm319_env_t *env, const pm319_pml_t *pml, const pm319_pmove_t *pm)
{
    pm319_ps_t *ps = pm->ps;
    const pm319_weapdef_t *def = pm319_env_def(env, pm319_active_weapon(ps));
    if (pm319_def_i32(def, DEF319_OFF_FIRE_TYPE) == 9) {
        float rate = (pm->cmd.buttons & 1u) != 0
                     ? (float)(1.0 / (double)pm319_def_i32(def, 3652))
                     : (float)(-1.0 / (double)pm319_def_i32(def, 3656));
        float cur = pm319_rd_f32(ps->raw, 1720);
        float next = (float)((double)pml->msec * rate + cur);
        pm319_wr_f32(ps->raw, 1720, (float)pm319_clamp_range(next, 0.0f, 1.0f));
    } else {
        pm319_wr_f32(ps->raw, 1720, 0.0f);
    }
}

void pm319_update_spread_decay(const pm319_env_t *env, pm319_pmove_t *pm)
{
    pm319_ps_t *ps = pm->ps;
    int w = pm319_active_weapon(ps);
    const pm319_weapdef_t *held_def = pm319_env_def(env, ps->weapon);
    const pm319_weapdef_t *act_def = pm319_env_def(env, w);
    int32_t zm = pm319_def_i32(held_def, DEF319_OFF_ADS_ZOOM_MODE);
    int zoom_dir, cur_idx, next_idx;
    uint32_t btn_mask;

    if (zm == 0 || zm == 3 || ps->fWeaponPosFrac <= 0.0f) {
        if (!has_ads_scope_toggle_anim(env, w, ps)) {
            if (pm319_rd_i32(ps->raw, 1724) != 0) {
                pm319_wr_i32(ps->raw, 1724, 0);
                pm319_wr_i32(ps->raw, 1728, 0);
                pm319_wr_u8(ps->raw, 1732, 0);
            }
            return;
        }
    }
    if (0.0f != ps->fWeaponPosFrac) {
        zoom_dir = (zm != 0 && zm != 3 && 0.0f < ps->fWeaponPosFrac);
        cur_idx = pm319_rd_i32(ps->raw, 1724);
        next_idx = (cur_idx + 1) % 3;
        btn_mask = zoom_dir ? 4u : 0x8000000u;
        if (pm319_def_f32(act_def, (size_t)(3100 + 4 * next_idx)) == 0.0f)
            next_idx = 0;
        if (cur_idx != 0 || next_idx != 0) {
            int32_t last_t = pm319_rd_i32(ps->raw, 1728);
            if (pm319_rd_u8(ps->raw, 1732) != 0 || pm->cmd.serverTime - last_t <= 40 || (btn_mask & pm->cmd.buttons) == 0) {
                if (pm->cmd.serverTime - last_t > 40 && (btn_mask & pm->cmd.buttons) == 0) {
                    pm319_wr_u8(ps->raw, 1732, 0);
                    pm319_wr_i32(ps->raw, 1728, pm->cmd.serverTime);
                }
            } else {
                pm319_wr_i32(ps->raw, 1724, next_idx);
                pm319_wr_u8(ps->raw, 1732, 1);
                pm319_wr_i32(ps->raw, 1728, pm->cmd.serverTime);
                if (zoom_dir)
                    pm319_add_event(ps, 160, 0);
            }
        }
    }
}

void pm319_update_ads_lerp(const pm319_env_t *env, pm319_pmove_t *pm, const pm319_pml_t *pml)
{
    pm319_ps_t *ps = pm->ps;
    int w = pm319_active_weapon(ps);
    const pm319_weapdef_t *def = pm319_env_def(env, w);
    float dt = (float)pml->msec;
    int32_t st = ps->weapState[0].weaponState;
    int target_ads;

    if ((ps->eFlags & 0xC00u) != 0) {
        double val = 0.0;
        if (env->dvars.f210 <= 0.0f) {
            if ((ps->pm_flags & 0x10u) != 0)
                val = 1.0;
        } else {
            float inv = 1.0f / env->dvars.f210;
            double v = ((ps->pm_flags & 0x10u) != 0) ? (inv * dt + ps->fWeaponPosFrac) : (ps->fWeaponPosFrac - inv * dt);
            ps->fWeaponPosFrac = (float)v;
            val = pm319_clamp_range(ps->fWeaponPosFrac, 0.0f, 1.0f);
        }
        ps->fWeaponPosFrac = (float)val;
        pm319_wr_i32(ps->raw, 1036, 0);
        return;
    }

    if (pm319_def_u8(def, DEF319_OFF_ADS_FIRE) == 0 || st == 13 || st == 14 || st == 15) {
        ps->fWeaponPosFrac = 0.0f;
        pm319_wr_i32(ps->raw, 1036, 0);
        return;
    }

    target_ads = 0;
    if ((pm319_def_u8(def, 3808) == 0 &&
         ((pm319_def_u8(def, DEF319_OFF_SEGMENTED_RELOAD) == 0 && st == 8 &&
           (int32_t)(ps->weapState[0].weaponTime - pm319_def_i32(def, DEF319_OFF_POS_RELOAD_TRANS)) > 0) ||
          (pm319_def_u8(def, DEF319_OFF_SEGMENTED_RELOAD) != 0 &&
           (st == 8 || st == 9 || st == 10 || st == 11 ||
            (st == 12 && (int32_t)(ps->weapState[0].weaponTime - pm319_def_i32(def, DEF319_OFF_POS_RELOAD_TRANS)) > 0))))) ||
        (pm319_def_u8(def, 3807) == 0 && st == 7)) {
        target_ads = 0;
    } else if ((ps->pm_flags & 0x10u) != 0) {
        target_ads = 1;
    }

    if (pm319_def_u8(def, 3814) != 0 &&
        ((ps->weapState[0].weaponDelay != 0 && st == 6) ||
         (ps->weapState[1].weaponDelay != 0 && ps->weapState[1].weaponState == 6))) {
        target_ads = 1;
    }

    pm319_wr_i32(ps->raw, 1036, 0);
    if (target_ads) {
        if (1.0f == (double)ps->fWeaponPosFrac)
            return;
    } else {
        if (0.0f == (double)ps->fWeaponPosFrac)
            return;
    }

    if ((pm319_rd_u32(ps->raw, 1424) & 0x200000u) != 0)
        dt = (float)(pm319_ability_val(10, ps) * dt);
    if (is_third_person_ads_blocked(env, ps))
        dt += dt;

    if (target_ads)
        ps->fWeaponPosFrac = (float)(pm319_def_f32(def, DEF319_OFF_ADS_RATE_IN) * dt + ps->fWeaponPosFrac);
    else
        ps->fWeaponPosFrac = (float)(ps->fWeaponPosFrac - pm319_def_f32(def, DEF319_OFF_ADS_RATE_OUT) * dt);
    ps->fWeaponPosFrac = (float)pm319_clamp_range(ps->fWeaponPosFrac, 0.0f, 1.0f);
}

void pm319_update_hold_breath(const pm319_env_t *env, pm319_pmove_t *pm, const pm319_pml_t *pml)
{
    pm319_ps_t *ps = pm->ps;
    int max_hold = 4500;
    if ((pm319_rd_u32(ps->raw, 1424) & 0x40000u) != 0) {
        int slot = 0;
        pm319_ability_lookup(&slot, 13);
        max_hold = 4500 - (int)(ps->abilityMods[slot] * -1000.0f);
        if (max_hold <= 0) {
            ps->weapFlags &= ~4u;
            ps->holdBreathScale = 1.0f;
            pm319_wr_i32(ps->raw, 668, 0);
            return;
        }
    }

    if (1.0f == (double)ps->fWeaponPosFrac && pm319_is_scoped_ads_not_binoc(env, ps) &&
        (pm->cmd.buttons & 0x2000u) != 0) {
        if (pm319_rd_i32(ps->raw, 668) == 0)
            ps->weapFlags |= 4u;
    } else {
        ps->weapFlags &= ~4u;
    }

    {
        uint32_t wf = ps->weapFlags;
        int32_t hold_t = pm319_rd_i32(ps->raw, 668);
        float target, rate;
        if ((wf & 4u) != 0)
            hold_t += pml->msec;
        else
            hold_t -= pml->msec;
        if (hold_t < 0)
            hold_t = 0;
        if ((wf & 4u) != 0 && hold_t > max_hold) {
            hold_t = max_hold + 1000;
            ps->weapFlags = wf & ~4u;
        }
        pm319_wr_i32(ps->raw, 668, hold_t);
        if ((ps->weapFlags & 4u) != 0) {
            target = 0.0f;
            rate = 1.0f;
        } else {
            float frac = (float)((double)hold_t / (double)(max_hold + 1000));
            target = frac * 3.5f + 1.0f;
            rate = 6.0f;
        }
        ps->holdBreathScale = (float)pm319_approach((target - 1.0f) * ps->fWeaponPosFrac + 1.0f,
                                                    ps->holdBreathScale, rate, pml->frametime);
        if ((pm319_rd_u32(ps->raw, 1424) & 0x20u) != 0) {
            int slot = 0;
            pm319_ability_lookup(&slot, 26);
            ps->holdBreathScale = ps->abilityMods[slot];
        }
    }
}

int pm319_need_fire_release_on_ads_or_overheat(const pm319_env_t *env, int weapon, pm319_ps_t *ps,
                                               const pm319_pmove_t *pm, int hand)
{
    const pm319_weapdef_t *def = pm319_env_def(env, weapon);
    int32_t heat = pm319_rd_i32(ps->raw, 672);
    int held_off, need_cool = 0;
    int32_t ft;

    if (heat < pm319_def_i32(def, 4048))
        return 0;
    held_off = (fire_button_for_hand(env, hand, ps->weapon, ps) & pm->cmd.buttons) == 0;
    if (pm319_def_u8(def, 4036) != 0) {
        uint32_t max_heat = pm319_def_u32(def, 4040);
        uint32_t shots = (uint32_t)pm319_rd_i32(ps->raw, 676);
        if (shots >= max_heat) {
            int32_t cool = (int32_t)(shots - 1u) * (pm319_def_i32(def, 4044) / (int32_t)max_heat);
            if ((uint32_t)(heat - cool) > (uint32_t)env->dvars.d19745A0)
                need_cool = 1;
        }
    }
    if ((ps->pm_flags & 0x4000u) != 0)
        need_cool = 1;
    ft = pm319_def_i32(def, DEF319_OFF_FIRE_TYPE);
    if (ft == 10) {
        if (heat >= pm319_def_i32(def, 4044) && !held_off) {
            if ((ps->weapState[hand].weaponFireLatch & 4) != 0)
                ps->weapState[hand].weaponFireLatch |= 2;
            return 1;
        }
    } else if (held_off || need_cool) {
        if ((ps->weapState[hand].weaponFireLatch & 4) != 0) {
            if (!need_cool)
                return 1;
            if (ft != 6)
                ps->weapState[hand].weaponFireLatch |= 2;
            return 1;
        }
    }
    return 0;
}
