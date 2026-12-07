/* CoD Online 3.19.26.22 PM_Weapon top-level orchestration, ADS flag, and hand state machine.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "pm319_internal.h"
#include <stdio.h>
#include <string.h>

static int is_td_ability_locked(const pm319_env_t *env, const pm319_ps_t *ps)
{
    int i;
    if (env->level_state[717596] != 1 || ps->pm_type >= 8 || (ps->pm_flags & 0x400u) != 0)
        return 0;
    if (pm319_rd_i32(ps->raw, 14488) == 1 && pm319_rd_i32(ps->raw, 14492) == 6)
        return 1;
    for (i = 0; i < 3; ++i) {
        int32_t t = pm319_rd_i32(ps->raw, 14488 + i * 20);
        int32_t v = pm319_rd_i32(ps->raw, 14492 + i * 20);
        if ((t == 5 || t == 3 || t == 7 || t == 4 || t == 8 || t == 9) && v != 0)
            return 1;
    }
    return 0;
}

static void update_melee_charge(const pm319_env_t *env, const pm319_pmove_t *pm, const pm319_pml_t *pml)
{
    pm319_ps_t *ps = pm->ps;
    uint32_t pmf = ps->pm_flags;
    int ground_ok = (ps->groundEntityNum == 2047 && ps->pm_type != 1 && ps->pm_type != 7 && pml->msec == 0);
    if ((pmf & 0x110000u) != 0 || pm->cmd.meleeChargeDist == 0 || ps->pm_type != 0 ||
        (ps->eFlags & 0xC00u) != 0 || (pmf & 0xCu) != 0 || ground_ok) {
        ps->pm_flags &= ~0x10000u;
        ps->meleeChargeYaw = 0.0f;
        ps->meleeChargeDist = 0;
        ps->meleeChargeTime = 0;
    } else {
        (void)env;
        ps->pm_flags |= 0x10000u;
        ps->meleeChargeYaw = pm->cmd.meleeChargeYaw;
        ps->meleeChargeDist = pm->cmd.meleeChargeDist;
        ps->meleeChargeTime = 0;
    }
}

static void start_offhand_charge(const pm319_env_t *env, pm319_ps_t *ps)
{
    int w = ps->offHandIndex;
    const pm319_weapdef_t *def = pm319_env_def(env, w);
    ps->weapState[0].weaponState = 17;
    ps->weapState[0].weaponTime = pm319_def_i32(def, 2120);
    ps->weapState[0].weaponDelay = 0;
    ps->weapFlags |= 2u;

    if (ps->throwbackGrenadeOwner == 2047) {
        if (pm319_def_u8(def, 3835) != 0 && pm319_get_total_ammo(env, ps, w) == 0) {
            ps->weapState[0].weaponState = 20;
            ps->weapState[0].weaponTime = pm319_def_i32(def, 2124);
            ps->weapState[0].weaponDelay = pm319_def_i32(def, 2104);
            pm319_start_weap_anim(35, ps, 0);
        } else {
            pm319_add_event(ps, 72, (uint32_t)w);
            if (ps->pm_type < 8)
                pm319_start_weap_anim(0x20, ps, 0);
        }
    } else if (ps->pm_type < 8) {
        pm319_start_weap_anim(0x15, ps, 0);
    }

    if ((pm319_rd_u32(ps->raw, 1424) & 8u) != 0) {
        int slot = 0;
        pm319_ability_lookup(&slot, 28);
        if (slot >= 0 && slot < 16 && ps->abilityMods[slot] != 0.0f)
            ps->weapState[0].weaponTime = (int32_t)((double)ps->weapState[0].weaponTime / (double)ps->abilityMods[slot]);
    }
    if ((ps->pm_flags & 1u) != 0)
        ps->pm_flags |= 0x200u;
}

static void start_offhand_throwback(const pm319_env_t *env, pm319_ps_t *ps)
{
    ps->weapFlags |= 2u;
    ps->weapState[0].weaponState = 18;
    ps->weapState[0].weaponTime = 0;
    ps->weapState[0].weaponDelay = 0;
    if (ps->throwbackGrenadeOwner == 2047) {
        const pm319_weapdef_t *def = pm319_env_def(env, ps->offHandIndex);
        int32_t fuse = pm319_def_i32(def, 2284);
        if ((pm319_rd_u8(ps->raw, 1431) & 1u) != 0) {
            int slot = 0;
            pm319_ability_lookup(&slot, 39);
            if (slot >= 0 && slot < 16)
                fuse += 1000 * (int32_t)ps->abilityMods[slot];
        }
        ps->throwbackGrenadeTimeLeft = fuse;
    }
}

static void fire_offhand_round(const pm319_env_t *env, pm319_ps_t *ps)
{
    int w = ps->offHandIndex;
    pm319_add_event(ps, 73, (uint32_t)w);
    if (ps->throwbackGrenadeOwner == 2047) {
        if (pm319_get_clip_ammo(env, w, ps, 0) == 0) {
            pm319_add_event(ps, 21, 0);
            ps->weapFlags |= 2u;
            return;
        }
        pm319_consume_clip_ammo(env, w, ps, 1, 0);
    }
    ps->weapFlags |= 2u;
}

static int is_riot_shield_fire_blocked(const pm319_env_t *env, const pm319_pmove_t *pm)
{
    const pm319_ps_t *ps = pm->ps;
    const pm319_weapdef_t *def;
    uint32_t fire_btn;
    if (ps->weapon == 0)
        return 0;
    def = pm319_env_def(env, ps->weapon);
    if (pm319_def_i32(def, DEF319_OFF_WEAP_TYPE) != 1 || pm319_def_u8(def, 3839) != 0)
        return 0;
    if (pm319_def_u8(def, 3835) != 0)
        fire_btn = 0x100000u;
    else
        fire_btn = (ps->dualActive != 1) ? 1u : 0x100000u;
    return (pm->cmd.buttons & fire_btn) != 0;
}

void BG_WeaponIntermission(const pm319_env_t *env, pm319_pmove_t *pm, pm319_pml_t *pml,
                               int delayed, uint32_t *seed)
{
    pm319_ps_t *ps = pm->ps;
    const pm319_weapdef_t *def = pm319_env_def(env, ps->weapon);
    int is_clash_mode = (env->level_state[717596] == 2 && env->level_state[717597] != 4);
    int had_melee_bit;
    int deploy_anim = 0;
    int max_h, h;

    if (is_td_ability_locked(env, ps) || (ps->pm_flags & 0x8000000u) != 0 ||
        (pm319_rd_u8(ps->raw, 1430) & 1u) != 0) {
        return;
    }

    if (is_clash_mode) {
        int32_t st = ps->weapState[0].weaponState;
        if (st != 13 && st != 14 && st != 15)
            pm319_clear_other_flags_bit27(ps);
    }

    pm319_shield_melee_tick((pm319_env_t *)env, pm);

    {
        int32_t st = ps->weapState[0].weaponState;
        int32_t ft = pm319_def_i32(def, DEF319_OFF_FIRE_TYPE);
        if (st == 13 || st == 14 || st == 15 || (st >= 16 && st <= 21) ||
            st == 29 || st == 30 || st == 26 || st == 27 || (st >= 31 && st <= 33) ||
            pm319_def_i32(def, 2072) == 0 ||
            pm319_shield_deploy_tick((pm319_env_t *)env, pm, pml) != 0 ||
            delayed != 0 ||
            ((uint32_t)(ft - 4) <= 2u && (pm->cmd.buttons & 1u) != 0)) {
            return;
        }
    }

    had_melee_bit = (pm->cmd.buttons & 4u) != 0;
    if (pm319_is_riot_shield_or_knife(env, ps)) {
        max_h = pm319_max_hand_held(env, ps);
        for (h = 0; h <= max_h; ++h) {
            if (h == 0 || ps->dualActive == 1) {
                int32_t st = ps->weapState[h].weaponState;
                if (st != 13 && st != 14 && st != 15) {
                    uint32_t mask = (ps->dualActive != 1 || h != 0) ? 1u : 0x20000800u;
                    if ((pm->cmd.buttons & mask) != 0) {
                        pm->cmd.buttons |= 4u;
                        if (pm319_def_u8(def, 3013) == 0)
                            deploy_anim = 1;
                    }
                    if ((pm->oldcmd.buttons & mask) != 0) {
                        pm->oldcmd.buttons |= 4u;
                        if (pm319_def_u8(def, 3013) == 0)
                            deploy_anim = 1;
                    }
                }
            }
        }
    }

    if (pm319_is_turret_or_special_ads_off(env, ps)) {
        int is_melee_only = pm319_is_melee_only_weapon(env, ps);
        max_h = pm319_max_hand_held(env, ps);
        for (h = 0; h <= max_h; ++h) {
            int32_t st;
            if (h != 0 && ps->dualActive != 1)
                break;
            st = ps->weapState[h].weaponState;
            if (st == 13 || st == 14 || st == 15)
                break;
            if (is_clash_mode) {
                if ((pm->cmd.buttons & 0x20000800u) != 0) {
                    pm->cmd.buttons |= 4u;
                    had_melee_bit = 1;
                }
                if ((pm->oldcmd.buttons & 0x20000800u) != 0) {
                    pm->oldcmd.buttons |= 4u;
                    if ((ps->pm_flags & 0x10u) == 0)
                        pm319_exit_ads(ps);
                }
                break;
            }
            if (is_melee_only) {
                uint8_t st8 = env->level_state[ps->clientNum + 785704];
                if (st8 != 4) {
                    if (st8 == 0) {
                        if ((pm->cmd.buttons & 0x100000u) != 0)
                            pm->cmd.buttons |= 4u;
                        if ((pm->oldcmd.buttons & 0x100000u) != 0)
                            pm->oldcmd.buttons |= 4u;
                        pm319_shield_clear_fire_bits(env, had_melee_bit, pm);
                    }
                    break;
                }
                deploy_anim = 2;
                if ((pm->cmd.buttons & 4u) == 0)
                    pm->cmd.buttons |= 0x20000004u;
                if ((pm->oldcmd.buttons & 4u) != 0)
                    pm->oldcmd.buttons &= 0xDFFFF7FBu;
                break;
            }
            if ((pm->cmd.buttons & 0x100000u) != 0) {
                pm->cmd.buttons |= 4u;
                deploy_anim = 2;
            }
            if ((pm->oldcmd.buttons & 0x100000u) != 0) {
                pm->oldcmd.buttons |= 4u;
                deploy_anim = 2;
            }
        }
    }

    if ((pm->cmd.buttons & 4u) == 0 || (pm->oldcmd.buttons & 4u) != 0 ||
        (ps->fWeaponPosFrac > 0.0f && pm319_def_i32(def, 2348) != 0)) {
        return;
    }

    if (pm319_def_i32(def, DEF319_OFF_FIRE_TYPE) == 10) {
        if ((pm319_rd_u8(ps->raw, 748) & 4u) == 0 || (ps->pm_flags & 0x10000000u) != 0) {
            pm319_wr_i32(ps->raw, 672, 0);
            pm319_wr_i32(ps->raw, 676, 0);
        }
        ps->weapState[0].weaponFireLatch &= ~6;
    }

    if (is_clash_mode && (ps->pm_flags & 1u) != 0)
        return;

    max_h = pm319_max_hand_held(env, ps);
    for (h = 0; h <= max_h; ++h) {
        int32_t st = ps->weapState[h].weaponState;
        if (ps->weapState[h].weaponDelay != 0 &&
            st != 8 && st != 10 && st != 12 && st != 11 && st != 9) {
            return;
        }
        if (st > 0 && st <= 5)
            return;
    }

    pm319_wr_u8(ps->raw, 14640, 0);
    {
        uint32_t alt_mask = is_clash_mode ? 0x20000800u : 0x20000000u;
        int is_melee_only = (pm319_is_turret_or_special_ads_off(env, ps))
                            ? pm319_is_melee_only_weapon(env, ps) : 0;
        if ((pm->cmd.buttons & alt_mask) == 0 &&
            !(is_melee_only && (pm->oldcmd.buttons & alt_mask) != 0)) {
            if (is_melee_only && (pm->oldcmd.buttons & alt_mask) == 0)
                pm319_add_event(ps, 64, 0);
        } else {
            if (is_clash_mode) {
                if (pm319_def_u8(def, 3013) == 0)
                    goto do_melee;
                pm319_wr_u8(ps->raw, 14640, 1);
                pm319_exit_ads(ps);
            } else if (is_melee_only) {
                uint8_t *slot_byte = (uint8_t *)env->level_state + ps->clientNum + 785704;
                if (*slot_byte == 0 && pm319_shield_deploy_try_start((pm319_env_t *)env, pm) != 0)
                    return;
                if (*slot_byte != 4)
                    return;
                if (pm->handler != 0)
                    *slot_byte = 5;
                pm319_wr_u8(ps->raw, 14640, 1);
                pm319_exit_ads(ps);
            } else {
                pm319_exit_ads(ps);
            }
        }
    }

do_melee:
    if (pm319_def_i32(def, DEF319_OFF_WEAP_TYPE) == 5) {
        int32_t cost;
        if (!pm319_can_switch_with_ammo(env, ps->weapon, ps))
            return;
        cost = (pm319_rd_u8(ps->raw, 14640) != 0 && pm319_def_u8(def, 3013) != 0)
               ? pm319_def_i32(def, 4012) : pm319_def_i32(def, 2076);
        pm319_wr_i32(ps->raw, 1400, pm319_rd_i32(ps->raw, 1400) - 100 * cost);
    }

    if (ps->dualActive == 1) {
        max_h = pm319_max_hand_held(env, ps);
        for (h = 0; h <= max_h; ++h) {
            int32_t st = ps->weapState[h].weaponState;
            if (st != 13 && st != 14 && st != 15) {
                uint32_t btn = (ps->dualActive != 1 || h != 0) ? 1u : 0x100000u;
                if (had_melee_bit || (pm->cmd.buttons & btn) != 0) {
                    if (h == 0)
                        update_melee_charge(env, pm, pml);
                    pm319_start_melee((pm319_env_t *)env, pm, pml, seed, h, deploy_anim);
                }
            }
        }
    } else {
        update_melee_charge(env, pm, pml);
        pm319_start_melee((pm319_env_t *)env, pm, pml, seed, 0, deploy_anim);
    }
}

void BG_WeaponProcessState(const pm319_env_t *env, pm319_ctx_t *ctx, pm319_pmove_t *pm,
                          pm319_pml_t *pml, int delayed, int hand)
{
    (void)ctx;
    pm319_ps_t *ps = pm->ps;
    switch (ps->weapState[hand].weaponState) {
    case 1:
    case 2:
        if (hand == 0) {
            ps->weapFlags &= ~0x10000u;
            ps->weapState[0].weaponState = 0;
            /* 3.19 sub_42AF70: v4[186] = 0 (ps+744 = weapState[1].weaponState), not weapState[0].weaponShotCount;
             * leaving hand 1 in WEAPON_RAISING/RAISING_ALTSWITCH locked out akimbo left-gun fire after every raise. */
            ps->weapState[1].weaponState = 0;
            pm319_start_weap_anim_both(ps, 0);
        }
        break;
    case 3:
    case 4:
    case 5:
        if (hand == 0)
            pm319_begin_weapon_raise((pm319_env_t *)env, pm, ps->weapState[0].weaponState, pml);
        break;
    case 8:
    case 9:
        pm319_reload_end_step(env, pm, hand, delayed);
        break;
    case 10:
    case 11:
        pm319_reload_add_ammo_step(env, pm, hand, delayed);
        break;
    case 12:
        pm319_reload_finish_clear(env, ps, hand, delayed);
        break;
    case 13:
        if (pm319_is_clash_hand_locked(env, pm))
            pm319_fire_weapon_full(env, pm, hand, pml);
        else
            pm319_check_rechamber_finish(env, ps, hand);
        break;
    case 14:
        pm319_check_fire_delay(env, pm, hand, pml);
        break;
    case 15:
    case 21:
    case 25:
    case 28:
    case 33:
        pm319_end_sprint_states(env, ps, hand);
        break;
    case 16:
        if (hand == 0)
            start_offhand_charge(env, ps);
        break;
    case 17:
        if (hand == 0)
            start_offhand_throwback(env, ps);
        break;
    case 18:
        if (hand == 0) {
            if (ps->throwbackGrenadeTimeLeft < 0)
                pm319_continue_melee(env, pm, 0);
            else
                pm319_begin_melee(env, pm, 0);
        }
        break;
    case 19:
        if (hand == 0) {
            if (delayed != 0)
                fire_offhand_round(env, ps);
            else
                pm319_continue_melee(env, pm, 0);
        }
        break;
    case 20:
        if (hand == 0) {
            if (delayed != 0)
                pm319_add_event(ps, 138, 0);
            else
                pm319_continue_melee(env, pm, 0);
        }
        break;
    case 22:
        BG_WeaponEndShieldDeploy(env, ps, delayed);
        break;
    case 23:
        BG_WeaponBeginSprintLoop(env, ps, hand);
        break;
    case 24:
    case 27:
        break;
    case 26:
        BG_WeaponBeginNightVisionLoop(env, ps, hand);
        break;
    case 29:
    case 30:
        BG_WeaponProcessReservedState(env, ps, hand);
        break;
    case 31:
        BG_WeaponDtpLoop(env, pm, hand);
        break;
    case 32:
        /* 3.19 sub_42AF70 (0x42B1CE): test DWORD PTR [ebx+0xC], 0x40000000 (pm_flags, not eFlags). */
        if (pm319_is_mantle_up(env, ps) || (ps->pm_flags & 0x40000000u) == 0)
            BG_WeaponDtpOut(env, pm, hand);
        break;
    default:
        break;
    }
}

static int hand_state_handled(int state)
{
    switch (state) {
    case 1: case 2: case 3: case 4: case 5:
    case 8: case 9: case 10: case 11: case 12:
    case 13: case 14: case 15: case 16: case 17:
    case 18: case 19: case 20: case 21: case 22:
    case 23: case 24: case 25: case 26: case 27:
    case 28: case 29: case 30: case 31: case 32:
    case 33:
        return 1;
    default:
        return 0;
    }
}

static void run_hand_weapon(const pm319_env_t *env, pm319_ctx_t *ctx, pm319_pmove_t *pm,
                            pm319_pml_t *pml, int delayed, int hand)
{
    pm319_ps_t *ps = pm->ps;
    int32_t st;
    int clash_block = 0, clash_lock = 0, allow_fire = 1, clash_mode = 0;

    if (pm319_reload_cancel(env, ps, delayed, hand))
        return;

    if (env->level_state[717596] == 2 && pm319_is_clash_hand_locked(env, pm)) {
        uint32_t f357 = pm319_rd_u32(ps->raw, 1428);
        clash_block = (f357 & 0x40u) != 0;
        clash_lock = (int)(f357 & 1u);
    }
    if (env->level_state[717596] == 2 && env->level_state[717597] != 4) {
        clash_mode = 1;
        if ((ps->weapState[hand].weaponTime != 0 || ps->weapState[hand].weaponDelay != 0) && !clash_block) {
            pm319_update_offhand_cook(env, pm, pml);
            /* 41E2B0: client-only HUD sync; skip when pm->handler != 0 */
        }
        if (clash_lock)
            allow_fire = 0;
    }

    st = ps->weapState[hand].weaponState;
    if (delayed == 0 && (ps->weapState[hand].weaponTime != 0 || ps->weapState[hand].weaponDelay != 0) &&
        st != 34 && !clash_block && allow_fire) {
        return;
    }

    if (hand_state_handled(st)) {
        BG_WeaponProcessState(env, ctx, pm, pml, delayed, hand);
        return;
    }

    if (clash_mode && (clash_block || clash_lock ||
        pm319_def_i32(pm319_env_def(env, ps->weapon), DEF319_OFF_WEAP_TYPE) == 5)) {
        return;
    }

    if (ps->weapon == 0) {
        ps->weapState[hand].weaponState = 0;
        return;
    }
    if ((pm319_rd_u8(ps->raw, 1024) & 8u) != 0) {
        ps->throwbackGrenadeTimeLeft = 0;
        return;
    }
    if (delayed != 0 && is_riot_shield_fire_blocked(env, pm)) {
        ps->weapState[0].weaponDelay = 1;
        return;
    }
    if ((ps->pm_flags & 0x10000800u) == 0) {
        pm319_fire_primary_hand0(env, pm, delayed, &pml->weaponUpdateFlags);
        pm319_fire_akimbo_alt(env, delayed, &pml->weaponUpdateFlags, pm);
        pm319_fire_secondary_trigger(env, pm, delayed, &pml->weaponUpdateFlags);
        if (pm319_check_fire_or_continue(env, pm, delayed, hand))
            pm319_fire_weapon_hand(env, pm, delayed, &pml->weaponUpdateFlags, hand, 0);
    }
}

void BG_Weapon(pm319_env_t *env, pm319_ctx_t *ctx, pm319_pmove_t *pm, pm319_pml_t *pml)
{
    pm319_ps_t *ps = pm->ps;
    int hand_delayed[2] = { 0, 0 };
    int h, max_h;

    if (BG_WeaponAllowed(env, ps)) {
        pm319_clear_dive_flag(env, ps);
        pm319_update_ads_lerp(env, pm, pml);
        pm319_update_ads_spread_init(env, pml, pm);
        pm319_update_spread_decay(env, pm);
        pm319_update_hold_breath(env, pm, pml);
        pm319_check_sprint_weapon(env, ctx, pm, pml);

        if (!pm319_update_ladder_or_mantle(env, pm, pml)) {
            pm319_reset_reload_finish_time(env, pm);
            max_h = pm319_max_hand_active(env, ps);
            for (h = 0; h <= max_h && h < 2; ++h)
                hand_delayed[h] = BG_WeaponUpdateTimers(env, pm, h, pml);

            if (!pm319_can_fire_burst_continue(env, ps, 0) && !pm319_can_fire_burst_continue(env, ps, 1)) {
                int max_delay;
                BG_WeaponCheckForInspect(env, pm);
                BG_WeaponUpdateNightVision(env, pm);
                pm319_check_for_melee(env, pm, pml);
                BG_WeaponCheckForSprint(env, pm, pml);
                BG_WeaponCheckForDtp(env, pm, pml);
                pm319_check_for_offhand(env, ctx, pm, pml);
                pm319_check_for_change_weapon(env, pm, pml);
                pm319_check_for_reload(env, pm, pml);
                max_delay = (hand_delayed[0] >= hand_delayed[1]) ? hand_delayed[0] : hand_delayed[1];
                BG_WeaponIntermission(env, pm, pml, max_delay, &pml->weaponUpdateFlags);
                pm319_update_inspect(env, pm);
                pm319_update_shield_deploy(env, pm);
                pm319_update_riot_or_special(env, pm);
            }

            {
                int32_t st0 = ps->weapState[0].weaponState;
                if (((ps->pm_flags & 1u) != 0 &&
                     (pm->cmd.forwardmove != 0 || pm->cmd.rightmove != 0) &&
                     1.0f != ps->fWeaponPosFrac) ||
                    st0 == 13 || st0 == 14 || st0 == 15) {
                    ps->aimSpreadScale = 255.0f;
                }
            }

            max_h = pm319_max_hand_active(env, ps);
            for (h = 0; h <= max_h && h < 2; ++h)
                run_hand_weapon(env, ctx, pm, pml, hand_delayed[h], h);
        }
    } else {
        if ((ps->eFlags & 0xC00u) != 0)
            pm319_update_ads_lerp(env, pm, pml);
        if ((ps->other_flags & 0x40000000u) != 0) {
            max_h = pm319_max_hand_held(env, ps);
            for (h = 0; h <= max_h; ++h)
                BG_WeaponBeginSprintLoop(env, ps, h);
        }
    }
}

int pm319_run_with_env(pm319_env_t *env, void *pm_raw, void *pml_raw)
{
    pm319_ctx_t ctx;
    pm319_pmove_t *pm = (pm319_pmove_t *)pm_raw;
    pm319_pml_t *pml = (pm319_pml_t *)pml_raw;

    if (!env->initialized)
        pm319_env_init(env);
    env->last_error[0] = '\0';
    memset(&ctx, 0, sizeof(ctx));

    env->dvars.turretAds = CODOL_TurretAdsAllowed();
    pm319_update_ads_flag(env, pm);
    BG_Weapon(env, &ctx, pm, pml);

    if (ctx.error) {
        snprintf(env->last_error, sizeof(env->last_error), "%s", ctx.error_msg);
        return 0;
    }
    return 1;
}

int  CODOL_319TraceAdsOn(void);
void CODOL_319TraceAdsLine(const char *fmt, ...);

int BG_WeaponExecute(void *pm_raw, void *pml_raw)
{
    pm319_env_t *env = pm319_default_env();
    pm319_pmove_t *pm = (pm319_pmove_t *)pm_raw;
    pm319_pml_t *pml = (pm319_pml_t *)pml_raw;
    pm319_ps_t *ps = pm->ps;
    int st0 = ps->weapState[0].weaponState;
    int t0 = ps->weapState[0].weaponTime;
    float a0 = ps->fWeaponPosFrac;
    float s0 = ps->aimSpreadScale;
    uint32_t flags;
    int ok;

    if (!env->initialized)
        pm319_env_init(env);
    env->last_error[0] = '\0';
    env->dvars.turretAds = CODOL_TurretAdsAllowed();

    {
        pm319_ctx_t ctx;
        memset(&ctx, 0, sizeof(ctx));
        pm319_update_ads_flag(env, pm);
        flags = ps->pm_flags;
        BG_Weapon(env, &ctx, pm, pml);
        if (ctx.error) {
            snprintf(env->last_error, sizeof(env->last_error), "%s", ctx.error_msg);
            ok = 0;
        } else {
            ok = 1;
        }
    }

    {
        static int calls[64];
        int c = ps->clientNum;
        int now = ps->commandTime;
        if (CODOL_319TraceAdsOn() == 2 && c >= 0 && c < 64 && ++calls[c] % 100 == 0) {
            CODOL_319TraceAdsLine(
                "3.19 spread: client %d time %d pmf 0x%x state %d spread %.1f->%.1f ads %.3f\n",
                c, now, flags, ps->weapState[0].weaponState, s0, ps->aimSpreadScale, ps->fWeaponPosFrac);
        }
    }

    if (CODOL_319TraceAdsOn() && ((st0 >= 7 && st0 <= 12) ||
        (ps->weapState[0].weaponState >= 7 && ps->weapState[0].weaponState <= 12))) {
        const pm319_weapdef_t *def = (ps->weapon > 0 && ps->weapon < PM319_MAX_WEAPONS)
                                     ? env->defs[ps->weapon] : NULL;
        CODOL_319TraceAdsLine(
            "3.19 ads: client %d msec %d state %d->%d time %d->%d pmf 0x%x ads %.3f->%.3f "
            "weapon %d trans %d flags %d %d %d wflags 0x%x\n",
            ps->clientNum, pml->msec, st0, ps->weapState[0].weaponState, t0,
            ps->weapState[0].weaponTime, flags, a0, ps->fWeaponPosFrac, ps->weapon,
            def ? pm319_def_i32(def, 3216) : -1,
            def ? (int)pm319_def_u8(def, 3806) : -1,
            def ? (int)pm319_def_u8(def, 3808) : -1,
            def ? (int)pm319_def_u8(def, 3824) : -1,
            ps->weapFlags);
    }

    return ok;
}

#ifdef CODOL_SSP
void __stack_chk_fail(void)
{
    void *at = __builtin_return_address(0);
    fprintf(stderr, "SSP: stack canary failed, return site %p\n", at);
    fflush(stderr);
    {
        FILE *f = fopen("ssp_hit.txt", "a");
        if (f) { fprintf(f, "SSP: stack canary failed, return site %p\n", at); fclose(f); }
    }
    *(volatile int *)0 = 0x55505353;
    for (;;) {}
}
#endif

