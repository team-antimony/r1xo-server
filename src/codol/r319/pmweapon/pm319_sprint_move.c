/* CoD Online 3.19.26.22 PM_Weapon sprint, dive, NVG, inspect, stun, and timer updates.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "pm319_internal.h"

void pm319_set_weap_anim_if_diff(int hand, int anim, pm319_ps_t *ps)
{
    int32_t cur = ps->weapState[hand].weapAnim;
    if ((cur & 0x3FF) != anim && ps->pm_type < 8)
        ps->weapState[hand].weapAnim = (anim & 0x3FF) | (((((cur >> 10) & 3) + 1) & 3) << 10);
}

void pm319_clear_weap_anim_and_state(int hand, pm319_ps_t *ps)
{
    int32_t cur = ps->weapState[hand].weapAnim;
    if ((cur & 0x3FF) != 0 && ps->pm_type < 8)
        ps->weapState[hand].weapAnim = ((((cur >> 10) & 3) + 1) & 3) << 10;
    ps->weapState[hand].weaponState = 0;
}

int pm319_is_clip_empty_or_bullet(const pm319_ps_t *ps, const pm319_weapdef_t *def, int hand)
{
    int32_t idx = pm319_def_i32(def, DEF319_OFF_CLIP_INDEX);
    int i;
    for (i = 0; i < PM319_MAX_SLOTS; ++i) {
        if (ps->ammoClip[i].clipIndex == idx) {
            if (ps->ammoClip[i].ammo[hand] != 0)
                return 0;
            return pm319_def_i32(def, DEF319_OFF_WEAP_TYPE) == 0;
        }
    }
    return pm319_def_i32(def, DEF319_OFF_WEAP_TYPE) == 0;
}

int pm319_is_burst_or_auto_pending(const pm319_env_t *env, const pm319_weapdef_t *def, const pm319_ps_t *ps, int hand)
{
    (void)env;
    switch (pm319_def_i32(def, DEF319_OFF_FIRE_TYPE)) {
    case 1: case 4: case 7: case 8:
        return ps->weapState[hand].weaponShotCount != 0;
    case 2: case 3: case 5: case 6:
        return ps->weapState[hand].weaponShotCount >= pm319_def_i32(def, 4032);
    default:
        return 0;
    }
}

int pm319_can_fire_burst_continue(const pm319_env_t *env, const pm319_ps_t *ps, int hand)
{
    const pm319_weapdef_t *def;
    int32_t ft;
    if (ps->weapon == 0)
        return 0;
    def = pm319_env_def(env, ps->weapon);
    ft = pm319_def_i32(def, DEF319_OFF_FIRE_TYPE);
    return !pm319_is_clip_empty_or_bullet(ps, def, hand) &&
           ft != 0 && ft != 10 && ft != 9 &&
           ps->weapState[hand].weaponShotCount != 0 &&
           !pm319_is_burst_or_auto_pending(env, def, ps, hand);
}

int pm319_is_riot_shield_or_knife(const pm319_env_t *env, const pm319_ps_t *ps)
{
    const pm319_weapdef_t *def = pm319_env_def(env, ps->weapon);
    return (pm319_def_u8(def, 3851) != 0 && pm319_def_u8(def, DEF319_OFF_NO_CLIP) != 0) ||
           pm319_def_i32(def, DEF319_OFF_WEAP_TYPE) == 5;
}

int pm319_is_turret_or_special_ads_off(const pm319_env_t *env, const pm319_ps_t *ps)
{
    const pm319_weapdef_t *def = pm319_env_def(env, ps->weapon);
    if (env->level_state[717596] == 2 &&
        pm319_def_u8(def, 4004) != 0 && pm319_def_i32(def, DEF319_OFF_WEAP_TYPE) == 5)
        return 1;
    return (pm319_def_u8(def, 3012) != 0 ||
            (pm319_def_u8(def, 3013) != 0 && pm319_is_mode_allow_drop(env))) &&
           pm319_def_u8(def, DEF319_OFF_ADS_FIRE) == 0;
}

int pm319_is_melee_only_weapon(const pm319_env_t *env, const pm319_ps_t *ps)
{
    const pm319_weapdef_t *def = pm319_env_def(env, ps->weapon);
    return pm319_def_i32(def, DEF319_OFF_WEAP_TYPE) == 5 && pm319_def_u8(def, 3013) != 0;
}

int pm319_shield_deploy_try_start(pm319_env_t *env, const pm319_pmove_t *pm)
{
    pm319_ps_t *ps = pm->ps;
    const pm319_weapdef_t *def = pm319_env_def(env, ps->weapon);
    if (pm319_def_i32(def, DEF319_OFF_WEAP_CLASS) != 12 || pm319_def_u8(def, 3013) == 0)
        return 0;
    if ((ps->weapState[0].weaponFireLatch & 4) != 0)
        return 1;
    ps->weapState[0].weaponFireLatch |= 4;
    pm319_wr_i32(ps->raw, 676, 0);
    pm319_wr_i32(ps->raw, 672, 0);
    env->level_state[785704 + ps->clientNum] = 1;
    pm319_add_event(ps, 64, 1);
    return 1;
}

int pm319_shield_deploy_tick(pm319_env_t *env, const pm319_pmove_t *pm, const pm319_pml_t *pml)
{
    pm319_ps_t *ps = pm->ps;
    const pm319_weapdef_t *def = pm319_env_def(env, ps->weapon);
    int32_t st = ps->weapState[0].weaponState;
    int32_t t, next_t;
    if (pm319_def_i32(def, DEF319_OFF_WEAP_CLASS) != 12 || pm319_def_u8(def, 3013) == 0)
        return 0;
    if (st == 13 || st == 14 || st == 15)
        return 0;
    if (env->level_state[785704 + ps->clientNum] != 1 || (ps->weapState[0].weaponFireLatch & 4) == 0)
        return 0;
    t = pm319_rd_i32(ps->raw, 672);
    next_t = t + pml->msec;
    pm319_wr_i32(ps->raw, 672, next_t);
    if (t < 150 && next_t >= 150) {
        ps->weapState[0].weaponFireLatch &= ~4;
        pm319_wr_i32(ps->raw, 672, 0);
        env->level_state[785704 + ps->clientNum] = (pm->handler == 0) ? 2 : 4;
    }
    return 1;
}

void pm319_shield_melee_tick(pm319_env_t *env, const pm319_pmove_t *pm)
{
    const pm319_ps_t *ps = pm->ps;
    int32_t st = ps->weapState[0].weaponState;
    uint8_t *slot = &env->level_state[785704 + ps->clientNum];
    if (st == 13 || st == 14 || st == 15) {
        int32_t last_t = pm319_rd_i32(env->level_state, 785724);
        if (pm->handler == 0 && *slot == 4 && last_t != 0 &&
            last_t + 300 < pm319_rd_i32(env->level_state, 717580)) {
            *slot = 5;
        } else if (*slot >= 5 && *slot < 9) {
            if (pm->handler != 0)
                *slot = 9;
            else
                *slot = (uint8_t)(*slot + 1);
        }
    } else if (*slot >= 9) {
        if (pm->handler == 0)
            pm319_wr_i32(env->level_state, 785724, 0);
        *slot = 0;
    }
}

void pm319_shield_clear_fire_bits(const pm319_env_t *env, int force, pm319_pmove_t *pm)
{
    const pm319_ps_t *ps = pm->ps;
    int32_t st = ps->weapState[0].weaponState;
    if (st == 13 || st == 14 || st == 15)
        return;
    if (env->level_state[785704 + ps->clientNum] == 0 &&
        (((pm->cmd.buttons & 1u) != 0 && (pm->oldcmd.buttons & 1u) == 0) || force != 0)) {
        pm->cmd.buttons &= ~0x20000000u;
        pm->oldcmd.buttons &= ~0x20000000u;
    }
}

static uint32_t sprint_fire_btn(const pm319_env_t *env, int hand, int weapon, const pm319_ps_t *ps)
{
    const pm319_weapdef_t *def = pm319_env_def(env, weapon);
    if (pm319_def_i32(def, DEF319_OFF_WEAP_TYPE) == 1 && pm319_def_u8(def, 3835) != 0)
        return 0x100000u;
    if (ps->dualActive == 1)
        return hand != 0 ? 1u : 0x100000u;
    return hand != 0 ? 0x100000u : 1u;
}

void pm319_check_sprint_weapon(const pm319_env_t *env, pm319_ctx_t *ctx, pm319_pmove_t *pm, pm319_pml_t *pml)
{
    pm319_ps_t *ps = pm->ps;
    int w = pm319_active_weapon(ps);
    const pm319_weapdef_t *def = pm319_env_def(env, w);
    int32_t ft = pm319_def_i32(def, DEF319_OFF_FIRE_TYPE);
    uint32_t btn;
    int max_cap, ramp_t, div_t;

    if (pm319_def_i32(def, 1420) == 12)
        return;

    if (pm319_can_cool_overheat(env, 0, pm, w)) {
        if ((ps->weapState[0].weaponFireLatch & 4) != 0 &&
            (pm->oldcmd.buttons & 4u) == 0 && (pm->cmd.buttons & 4u) != 0) {
            ps->weapState[0].weaponFireLatch |= 2;
            pm319_clear_heat_latch(ps, 0);
            pm319_add_event(ps, 39, 0);
            pm319_start_weap_anim_both(ps, 34);
            pm319_anim_script_event(env, ps, 35, 0, 1, &pml->weaponUpdateFlags);
            return;
        }
        max_cap = pm319_clip_remaining_to_max(env, w, ps, 0);
        div_t = pm319_def_i32(def, 4044) / pm319_def_i32(def, 4040);
        btn = sprint_fire_btn(env, 0, ps->weapon, ps);
        if ((btn & pm->cmd.buttons) != 0) {
            if (pm319_can_fire_hand(env, w, 0, ps)) {
                pm319_overheat_weapon(env, ctx, pm, 0, 0, pml);
                return;
            }
        } else {
            if (ft == 10 && (btn & pm->oldcmd.buttons) != 0) {
                pm319_add_event(ps, 39, 0);
                pm319_clear_heat_latch(ps, 0);
                pm319_start_weap_anim_both(ps, 34);
                pm319_anim_script_event(env, ps, 35, 0, 1, &pml->weaponUpdateFlags);
            }
            ps->weapState[0].weaponFireLatch &= ~2;
        }
        if ((ps->weapState[0].weaponFireLatch & 4) != 0) {
            int32_t cur_h = pm319_rd_i32(ps->raw, 672);
            if (ft != 10 || (uint32_t)cur_h < pm319_def_u32(def, 4044)) {
                int32_t next_h = cur_h + pml->msec;
                pm319_wr_i32(ps->raw, 672, next_h);
                if (ft != 10) {
                    int32_t spin = pm319_def_i32(def, 2120);
                    if (spin <= next_h) {
                        if (cur_h >= spin) {
                            pm319_anim_script_event(env, ps, 34, 1, 0, &pml->weaponUpdateFlags);
                        } else {
                            pm319_start_weap_anim_both(ps, 33);
                            pm319_anim_script_event(env, ps, 34, 0, 1, &pml->weaponUpdateFlags);
                        }
                    }
                    ramp_t = next_h / div_t + 1;
                    if (ramp_t >= max_cap) {
                        ramp_t = max_cap;
                        if (env->dvars.d1975A04 != 0 && next_h - div_t * (max_cap - 1) > env->dvars.d19759E0) {
                            pm319_add_event(ps, 40, 0);
                            pm319_clear_heat_latch(ps, 0);
                            return;
                        }
                    }
                    if (ramp_t > pm319_rd_i32(ps->raw, 676))
                        pm319_add_event(ps, 37, (uint32_t)ramp_t);
                    pm319_wr_i32(ps->raw, 676, ramp_t);
                }
            }
        }
    } else if ((ps->weapState[0].weaponFireLatch & 4) != 0) {
        pm319_add_event(ps, 39, 0);
        pm319_clear_heat_latch(ps, 0);
    }
}

int BG_WeaponAllowed(const pm319_env_t *env, pm319_ps_t *ps)
{
    (void)env;
    if (ps->pm_type >= 8) {
        ps->weapFlags &= ~2u;
        ps->weapon = 0;
        return 0;
    }
    if ((ps->pm_flags & 0x400u) != 0 || (ps->eFlags & 0xC00u) != 0)
        return 0;
    return (ps->other_flags & 0x40000000u) == 0;
}

void pm319_clear_dive_flag(const pm319_env_t *env, pm319_ps_t *ps)
{
    int max_h = pm319_max_hand_held(env, ps);
    int h;
    for (h = 0; h <= max_h; ++h) {
        int32_t st = ps->weapState[h].weaponState;
        if (st >= 1 && st <= 5)
            return;
    }
    ps->weapFlags &= ~0x1000u;
}

void pm319_reset_reload_finish_time(const pm319_env_t *env, pm319_pmove_t *pm)
{
    pm319_ps_t *ps = pm->ps;
    int w = ps->weapon;
    if (w == 0)
        return;
    switch (pm319_def_i32(pm319_env_def(env, w), DEF319_OFF_FIRE_TYPE)) {
    case 2: case 3: case 5: case 6:
        if (ps->dualActive != 1) {
            if ((pm->cmd.buttons & 1u) != 0 && (pm->oldcmd.buttons & 1u) == 0)
                ps->weapState[0].weaponFireLatch |= 1;
            return;
        }
        if ((pm->cmd.buttons & 1u) != 0 && (pm->oldcmd.buttons & 1u) == 0)
            ps->weapState[1].weaponFireLatch |= 1;
        if ((pm->cmd.buttons & 0x100000u) != 0 && (pm->oldcmd.buttons & 0x100000u) == 0)
            ps->weapState[0].weaponFireLatch |= 1;
        break;
    default:
        break;
    }
}

int pm319_is_clash_hand_locked(const pm319_env_t *env, const pm319_pmove_t *pm)
{
    (void)pm;
    /* In 3.19 client: mode==2 reads cgame+20; cgame does not exist on server */
    if (env->level_state[717596] != 2)
        return 0;
    return 0;
}

static int should_auto_continue_fire(const pm319_env_t *env, const pm319_pmove_t *pm,
                                     const pm319_weapdef_t *def, int weapon, int hand)
{
    const pm319_ps_t *ps = pm->ps;
    int32_t st = ps->weapState[hand].weaponState;
    int32_t ft = pm319_def_i32(def, DEF319_OFF_FIRE_TYPE);
    int can_cont;
    int is_proj;
    uint32_t btn, held;

    if ((st >= 16 && st <= 21) || pm319_def_i32(pm319_env_def(env, weapon), DEF319_OFF_FIRE_TYPE) == 3)
        return 0;

    can_cont = (ps->weapState[hand].weaponFireLatch & 1) == 0 && pm319_is_burst_or_auto_pending(env, def, ps, hand) != 0;
    is_proj = (pm319_def_i32(def, DEF319_OFF_WEAP_TYPE) == 1 && pm319_def_u8(def, 3839) != 0);
    btn = pm->cmd.buttons;
    held = btn & sprint_fire_btn(env, hand, ps->weapon, ps);

    if (ps->dualActive != 1 && (ft == 8 || ft == 7)) {
        if (((ps->weapFlags & 0x100u) != 0 && held != 0) ||
            ((ps->weapFlags & 0x100u) == 0 && (btn & 0x100000u) != 0)) {
            can_cont = 0;
        }
        held |= (btn & 0x100000u);
    }

    return (can_cont || is_proj) && held != 0 && ps->weapon == (int)pm->cmd.weapon &&
           pm319_get_clip_ammo(env, weapon, ps, hand) != 0;
}

int BG_WeaponUpdateTimers(const pm319_env_t *env, pm319_pmove_t *pm, int hand, pm319_pml_t *pml)
{
    pm319_ps_t *ps = pm->ps;
    pm319_weapstate_t *ws = &ps->weapState[hand];
    const pm319_weapdef_t *def = pm319_env_def(env, ps->weapon);
    int dt = pm319_adjust_weap_time(env, hand, pml->msec, ps);

    if (ws->weaponRestrictKickTime > 0) {
        int32_t rem = ws->weaponRestrictKickTime - pml->msec;
        ws->weaponRestrictKickTime = rem < 0 ? 0 : rem;
    }

    if (ws->weaponTime != 0) {
        if ((ws->weaponDelay <= 0 || ws->weaponState != 6) && !pm319_is_clash_hand_locked(env, pm))
            ws->weaponTime -= dt;
        if (ws->weaponTime <= 0) {
            if (ws->weaponState == 6 && ps->weapon != 0) {
                int32_t ft = pm319_def_i32(def, DEF319_OFF_FIRE_TYPE);
                if (ft == 2 || ft == 3 || ft == 5 || ft == 6) {
                    if (!pm319_can_fire_burst_continue(env, ps, hand)) {
                        ws->weaponTime = 200;
                        pm319_set_weap_anim_if_diff(hand, 0, ps);
                        ws->weaponState = 0;
                        if (ft == 3)
                            ws->weaponShotCount = 0;
                        return 0;
                    }
                }
            }

            if (should_auto_continue_fire(env, pm, def, ps->weapon, hand)) {
                int32_t st = ws->weaponState;
                ws->weaponTime = 1;
                if (st == 8 || st == 10 || st == 12 || st == 11 || st == 9) {
                    ws->weaponTime = 0;
                    ws->weaponShotCount = 0;
                } else if (st == 7) {
                    pm319_weaprec_t *rec = pm319_get_weap_record2(env, ps->weapon, ps);
                    if (rec)
                        rec->flags[3 + hand] = 0; /* wait: 4258E0 wrote rec + a2 + 3! */
                    pm319_clear_weap_anim_and_state(hand, ps);
                } else if (st != 13 && st != 14) {
                    if (st == 6 || st == 15) {
                        pm319_set_weap_anim_if_diff(hand, 0, ps);
                        ws->weaponState = 0;
                    }
                } else {
                    ws->weaponTime = 0;
                }
            } else {
                if (((sprint_fire_btn(env, hand, ps->weapon, ps) & pm->cmd.buttons) == 0 ||
                     (ws->weaponFireLatch & 1) != 0) &&
                    !pm319_can_fire_burst_continue(env, ps, hand)) {
                    ws->weaponShotCount = 0;
                }
                ws->weaponTime = 0;
            }
        }
    }

    if (ws->weaponDelay == 0)
        return 0;
    {
        int32_t d = ws->weaponDelay - dt;
        ws->weaponDelay = d < 0 ? 0 : d;
        return ws->weaponDelay == 0;
    }
}

void pm319_end_sprint_states(const pm319_env_t *env, pm319_ps_t *ps, int hand)
{
    (void)env;
    ps->weapFlags &= ~2u;
    ps->pm_flags &= ~0x200u;
    ps->weapState[hand].weaponTime = 0;
    ps->weapState[hand].weaponDelay = 0;
    ps->weapState[hand].weaponState = 0;
    if (ps->pm_type < 8) {
        uint32_t seq = (uint32_t)((((ps->weapState[hand].weapAnim >> 10) & 3) + 1) & 3);
        ps->weapState[hand].weapAnim = (int32_t)(seq << 10);
    }
}

void BG_WeaponBeginSprintLoop(const pm319_env_t *env, pm319_ps_t *ps, int hand)
{
    (void)env;
    ps->weapState[hand].weaponState = 24;
    ps->weapState[hand].weaponTime = 0;
    ps->weapState[hand].weaponDelay = 0;
    if (ps->pm_type < 8) {
        uint32_t seq = (uint32_t)((((ps->weapState[hand].weapAnim >> 10) & 3) + 1) & 3);
        ps->weapState[hand].weapAnim = (int32_t)(seq << 10) | 0x1B;
    }
}

void BG_WeaponEndShieldDeploy(const pm319_env_t *env, pm319_ps_t *ps, int delayed)
{
    if (delayed == 0 || ps->weapon == 0) {
        pm319_end_sprint_states(env, ps, 0);
        return;
    }
    pm319_add_event(ps, 138, 0);
}

void BG_WeaponProcessReservedState(const pm319_env_t *env, pm319_ps_t *ps, int hand)
{
    (void)env;
    if (ps->weapState[hand].weaponTime == 0) {
        ps->weapState[hand].weaponState = 0;
        if (ps->pm_type < 8) {
            uint32_t seq = (uint32_t)((((ps->weapState[hand].weapAnim >> 10) & 3) + 1) & 3);
            ps->weapState[hand].weapAnim = (int32_t)(seq << 10);
        }
    }
}

void BG_WeaponBeginSprintRaise(const pm319_env_t *env, pm319_ps_t *ps)
{
    const pm319_weapdef_t *def = pm319_env_def(env, ps->weapon);
    int max_h = pm319_max_hand_held(env, ps);
    int h;
    for (h = 0; h <= max_h; ++h) {
        ps->weapState[h].weaponState = 23;
        ps->weapState[h].weaponTime = pm319_def_i32(def, 2220);
        ps->weapState[h].weaponDelay = 0;
        if (ps->pm_type < 8) {
            uint32_t seq = (uint32_t)((((ps->weapState[h].weapAnim >> 10) & 3) + 1) & 3);
            ps->weapState[h].weapAnim = (int32_t)(seq << 10) | 0x1A;
        }
    }
}

void BG_WeaponBeginSprintOut(const pm319_env_t *env, pm319_ps_t *ps)
{
    const pm319_weapdef_t *def = pm319_env_def(env, ps->weapon);
    int max_h = pm319_max_hand_held(env, ps);
    int h;
    for (h = 0; h <= max_h; ++h) {
        int32_t t;
        ps->weapState[h].weaponState = 25;
        if ((pm319_rd_u32(ps->raw, 1424) & 0x100000u) != 0) {
            int slot = 0;
            pm319_ability_lookup(&slot, 11);
            t = (int)((double)pm319_def_i32(def, 2228) / ps->abilityMods[slot]);
        } else {
            t = pm319_def_i32(def, 2228);
        }
        ps->weapState[h].weaponTime = t;
        ps->weapState[h].weaponDelay = 0;
        if (ps->pm_type < 8) {
            uint32_t seq = (uint32_t)((((ps->weapState[h].weapAnim >> 10) & 3) + 1) & 3);
            ps->weapState[h].weapAnim = (int32_t)(seq << 10) | 0x1C;
        }
    }
}

void BG_WeaponDtpIn(const pm319_env_t *env, pm319_ps_t *ps)
{
    const pm319_weapdef_t *def = pm319_env_def(env, ps->weapon);
    int max_h = pm319_max_hand_held(env, ps);
    int h;
    for (h = 0; h <= max_h; ++h) {
        int anim = !pm319_is_clip_empty_hand(env, h, ps) ? 0x26 : 0x29;
        ps->weapState[h].weaponState = 31;
        ps->weapState[h].weaponTime = pm319_def_i32(def, 2244);
        ps->weapState[h].weaponDelay = 0;
        if ((ps->weapState[h].weapAnim & 0x3FF) != anim && ps->pm_type < 8) {
            uint32_t seq = (uint32_t)((((ps->weapState[h].weapAnim >> 10) & 3) + 1) & 3);
            ps->weapState[h].weapAnim = (int32_t)(seq << 10) | anim;
        }
    }
}

void BG_WeaponBeginNightVisionWear(const pm319_env_t *env, pm319_pmove_t *pm, pm319_pml_t *pml)
{
    pm319_ps_t *ps = pm->ps;
    const pm319_weapdef_t *def = pm319_env_def(env, ps->weapon);
    int max_h = pm319_max_hand_held(env, ps);
    int h;
    for (h = 0; h <= max_h; ++h) {
        ps->weapState[h].weaponState = 26;
        ps->weapState[h].weaponTime = pm319_def_i32(def, 2232);
        ps->weapState[h].weaponDelay = 0;
        if (ps->pm_type < 8) {
            uint32_t seq = (uint32_t)((((ps->weapState[h].weapAnim >> 10) & 3) + 1) & 3);
            ps->weapState[h].weapAnim = (int32_t)(seq << 10) | 0x1D;
        }
    }
    {
        uint32_t dummy = 0;
        pm319_anim_script_event(env, ps, 0 /* nvg table unused on server */, 0, 1, pml ? &pml->weaponUpdateFlags : &dummy);
    }
}

void BG_WeaponBeginNightVisionLoop(const pm319_env_t *env, pm319_ps_t *ps, int hand)
{
    (void)env;
    ps->weapState[hand].weaponState = 27;
    ps->weapState[hand].weaponTime = 0;
    ps->weapState[hand].weaponDelay = 0;
    if (ps->pm_type < 8) {
        uint32_t seq = (uint32_t)((((ps->weapState[hand].weapAnim >> 10) & 3) + 1) & 3);
        ps->weapState[hand].weapAnim = (int32_t)(seq << 10) | 0x1E;
    }
}

void BG_WeaponBeginNightVisionRemove(const pm319_env_t *env, pm319_ps_t *ps)
{
    const pm319_weapdef_t *def = pm319_env_def(env, ps->weapon);
    int max_h = pm319_max_hand_held(env, ps);
    int h;
    for (h = 0; h <= max_h; ++h) {
        ps->weapState[h].weaponState = 28;
        ps->weapState[h].weaponTime = pm319_def_i32(def, 2240);
        ps->weapState[h].weaponDelay = 0;
        if (ps->pm_type < 8) {
            uint32_t seq = (uint32_t)((((ps->weapState[h].weapAnim >> 10) & 3) + 1) & 3);
            ps->weapState[h].weapAnim = (int32_t)(seq << 10) | 0x1F;
        }
    }
}

static void BG_WeaponBeginInspect(const pm319_env_t *env, pm319_ps_t *ps)
{
    const pm319_weapdef_t *def = pm319_env_def(env, ps->weapon);
    int max_h = pm319_max_hand_held(env, ps);
    int h;
    for (h = 0; h <= max_h; ++h) {
        ps->weapState[h].weaponState = 34;
        ps->weapState[h].weaponTime = pm319_def_i32(def, 2280);
        ps->weapState[h].weaponDelay = 0;
        if (ps->pm_type < 8) {
            uint32_t seq = (uint32_t)((((ps->weapState[h].weapAnim >> 10) & 3) + 1) & 3);
            ps->weapState[h].weapAnim = (int32_t)(seq << 10) | 0x2C;
        }
    }
}

int pm319_update_ladder_or_mantle(const pm319_env_t *env, pm319_pmove_t *pm, const pm319_pml_t *pml)
{
    pm319_ps_t *ps = pm->ps;
    int w;
    const pm319_weapdef_t *def;
    int32_t t;
    if ((ps->weapFlags & 2u) != 0) {
        w = ps->offHandIndex;
    } else {
        w = ps->weapon;
        if (w == 0)
            return 0;
    }
    def = pm319_env_def(env, w);
    if (pm319_def_i32(def, DEF319_OFF_WEAP_TYPE) != 1)
        return 0;
    t = ps->throwbackGrenadeTimeLeft;
    if (t == 0)
        return 0;
    if (t < 0) {
        if (pm319_def_u8(def, 3811) != 0) {
            pm319_continue_melee(env, pm, 0); /* wait: 42A0C0 calls 429B90(ps) */
            return 1;
        }
        ps->throwbackGrenadeTimeLeft = 0;
        return 0;
    }
    if (pm319_def_u8(def, 3811) != 0)
        ps->throwbackGrenadeTimeLeft = t - pml->msec;
    if (ps->throwbackGrenadeTimeLeft > 0)
        return 0;
    ps->throwbackGrenadeTimeLeft = -1;
    pm319_add_event(ps, 137, (uint32_t)ps->offHandIndex);
    if (ps->throwbackGrenadeOwner == 2047 && pm319_get_clip_ammo(env, w, ps, 0) > 0)
        pm319_consume_clip_ammo(env, w, ps, 1, 0);
    return 1;
}

void pm319_update_shield_deploy(const pm319_env_t *env, pm319_pmove_t *pm)
{
    pm319_ps_t *ps = pm->ps;
    int w = ps->weapon;
    const pm319_weapdef_t *def;
    int32_t st;
    if (w == 0)
        return;
    def = pm319_env_def(env, w);
    if (pm319_def_i32(def, DEF319_OFF_WEAP_TYPE) != 1 || pm319_def_u8(def, 3835) == 0)
        return;
    st = ps->weapState[0].weaponState;
    if (st != 22 && (st < 8 || st > 12) && st != 6 && st != 7 &&
        st != 13 && st != 14 && st != 15 && (st < 1 || st > 5) &&
        (st < 16 || st > 21) && st != 29 && st != 30 && (st < 31 || st > 33) &&
        (pm->cmd.buttons & 1u) != 0) {
        ps->weapState[0].weaponState = 22;
        ps->weapState[0].weaponTime = pm319_def_i32(def, 2124);
        ps->weapState[0].weaponDelay = pm319_def_i32(def, 2104);
        pm319_start_weap_anim(35, ps, 0);
    }
}

void pm319_update_riot_or_special(const pm319_env_t *env, pm319_pmove_t *pm)
{
    pm319_ps_t *ps = pm->ps;
    int32_t st = ps->weapState[0].weaponState;
    const pm319_weapdef_t *off_def = pm319_env_def(env, ps->offHandIndex);
    if (st == 17) {
        if (pm319_def_u8(off_def, 3839) != 0) {
            if ((pm->cmd.buttons & 0x1C000u) == 0)
                pm319_continue_melee(env, pm, 0);
            return;
        }
        if (pm319_def_u8(off_def, DEF319_OFF_OFFHAND_CANCEL) == 0)
            return;
    } else if (st != 16 || pm319_def_u8(off_def, DEF319_OFF_OFFHAND_CANCEL) == 0) {
        int w = ps->weapon;
        if (w != 0) {
            const pm319_weapdef_t *def = pm319_env_def(env, w);
            if (pm319_def_i32(def, DEF319_OFF_WEAP_TYPE) == 1 && st == 6 &&
                pm319_def_u8(def, 3839) != 0 && (pm->cmd.buttons & 1u) == 0) {
                pm319_end_sprint_states(env, ps, 0);
                pm319_start_weap_anim(1, ps, 0);
            }
        }
        return;
    }
    if ((pm->cmd.buttons & 0x400000u) != 0)
        pm319_continue_melee(env, pm, 0);
}

void BG_WeaponCheckForInspect(const pm319_env_t *env, pm319_pmove_t *pm)
{
    pm319_ps_t *ps = pm->ps;
    int32_t st;
    if (pm->cmd.weapon == 0)
        return;
    st = ps->weapState[0].weaponState;
    if (st == 34) {
        int max_h = pm319_max_hand_held(env, ps);
        int h;
        if ((ps->pm_flags & 1u) != 0) {
            for (h = 0; h <= max_h; ++h) {
                if (ps->weapState[h].weaponState == 34) {
                    ps->weapState[h].weaponTime = 0;
                    pm319_start_weap_anim(2, ps, h);
                }
            }
        }
        for (h = 0; h <= max_h; ++h) {
            if (ps->weapState[h].weaponTime <= 0) {
                pm319_end_sprint_states(env, ps, h);
                if (ps->pm_type < 8) {
                    uint32_t seq = (uint32_t)((((ps->weapState[h].weapAnim >> 10) & 3) + 1) & 3);
                    ps->weapState[h].weapAnim = (int32_t)(seq << 10) | 2;
                }
            }
        }
    } else if (st == 0 && ps->weapState[1].weaponState == 0 &&
               ps->weapState[0].weaponTime == 0 && ps->weapState[1].weaponTime == 0 &&
               !pm319_can_fire_burst_continue(env, ps, 0) &&
               !pm319_can_fire_burst_continue(env, ps, 1) &&
               (ps->pm_flags & 0x1Du) == 0) {
        const pm319_weapdef_t *def = pm319_env_def(env, ps->weapon);
        if (pm319_def_i32(def, 2280) != 0) {
            int max_h = pm319_max_hand_held(env, ps);
            int h;
            for (h = 0; h <= max_h; ++h) {
                if (pm319_def_u8(def, 3872) != 0 && pm319_get_clip_ammo(env, ps->weapon, ps, h) == 0)
                    return;
            }
            if ((pm->cmd.buttons & 0x4000000u) != 0 && (pm->oldcmd.buttons & 0x4000000u) == 0)
                BG_WeaponBeginInspect(env, ps);
        }
    }
}

void BG_WeaponUpdateNightVision(const pm319_env_t *env, pm319_pmove_t *pm)
{
    pm319_ps_t *ps = pm->ps;
    int32_t st;
    if (pm->cmd.weapon == 0)
        return;
    st = ps->weapState[0].weaponState;
    if (st != 6 && st != 7 && st != 13 && st != 14 && st != 15 &&
        (st < 1 || st > 5) && (st < 16 || st > 21) && st != 29 && st != 30 &&
        (st < 31 || st > 33) && (ps->pm_flags & 0x100000u) == 0) {
        int32_t nvg_t = pm319_rd_i32(ps->raw, 14112);
        if (nvg_t < pm->cmd.serverTime) {
            if (st == 26 || st == 27)
                BG_WeaponBeginNightVisionRemove(env, ps);
        } else if (st != 26 && st != 27) {
            BG_WeaponBeginNightVisionWear(env, pm, NULL);
        }
    }
}

void pm319_update_inspect(const pm319_env_t *env, pm319_pmove_t *pm)
{
    pm319_ps_t *ps = pm->ps;
    const pm319_weapdef_t *def = pm319_env_def(env, ps->weapon);
    if ((pm319_def_u8(def, 3851) != 0 && pm319_def_u8(def, DEF319_OFF_NO_CLIP) != 0) ||
        pm319_def_i32(def, DEF319_OFF_WEAP_TYPE) == 5) {
        pm->cmd.buttons &= ~1u;
        if (ps->dualActive == 1)
            pm->cmd.buttons &= ~0x20000800u;
    }
    if (pm319_is_turret_or_special_ads_off(env, ps))
        pm->cmd.buttons &= ~0x20000800u;
}
