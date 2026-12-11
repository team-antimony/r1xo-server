/* CoD Online 3.19.26.22 PM_Weapon firing, melee, offhand grenades, and detonate.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "pm319_internal.h"

static void apply_clash_melee_ammo(const pm319_env_t *env, pm319_ps_t *ps, int hand, int weapon)
{
    const pm319_weapdef_t *def = pm319_env_def(env, weapon);
    int step, max_ammo, off_w, use_alt_w, used_alt = 0;

    if (pm319_def_u8(def, 3876) == 0)
        return;
    step = pm319_def_i32(def, 2060);
    if (step <= 0)
        step = 1;
    max_ammo = pm319_get_max_ammo(env, ps, weapon);
    off_w = ps->offhandSlots[0];
    use_alt_w = off_w;
    if (ps->dualActive != 1 && pm319_def_i32(def, DEF319_OFF_FIRE_TYPE) == 7) {
        used_alt = (ps->weapFlags & 0x100u) != 0;
        if (used_alt) {
            use_alt_w = ps->offhandSlots[2];
            off_w = use_alt_w;
        }
    }
    if (off_w != 0 && pm319_def_u8(pm319_env_def(env, off_w), 3877) != 0 &&
        pm319_get_ammo_across_group(env, off_w, ps) >= step) {
        int next_cnt;
        pm319_consume_clip_ammo(env, use_alt_w, ps, step, hand);
        next_cnt = step + pm319_get_total_ammo(env, ps, weapon);
        if (next_cnt >= step + max_ammo)
            next_cnt = step + max_ammo;
        pm319_set_reserve_ammo(pm319_def_i32(def, DEF319_OFF_AMMO_INDEX), ps, next_cnt < 0 ? 0 : next_cnt);
    } else if (used_alt) {
        pm319_weaprec_t *rec = pm319_get_weap_record2(env, weapon, ps);
        if (rec) {
            int32_t v = (int32_t)rec->extra - step;
            if (v >= max_ammo)
                v = max_ammo;
            rec->extra = (uint32_t)(v < 0 ? 0 : v);
        }
    }
}

static void set_fire_anim(const pm319_env_t *env, int mode, pm319_ps_t *ps, int hand)
{
    int anim;
    int w = ps->weapon;
    const pm319_weapdef_t *def = pm319_env_def(env, w);
    int32_t ft = pm319_def_i32(def, DEF319_OFF_FIRE_TYPE);
    int is_overheat_ft = (uint32_t)(ft - 4) <= 2u;

    if (mode == 1) {
        anim = 45;
    } else if (mode == 2) {
        anim = 46;
    } else if (ps->fWeaponPosFrac > 0.75f || pm319_ability_val(69, ps) > 0.0) {
        if (!is_overheat_ft || (uint32_t)pm319_rd_i32(ps->raw, 676) < (uint32_t)pm319_clip_remaining_to_max(env, w, ps, hand))
            anim = pm319_is_clip_empty_hand(env, hand, ps) + 6;
        else
            anim = 7;
    } else {
        if (!is_overheat_ft || (uint32_t)pm319_rd_i32(ps->raw, 676) < (uint32_t)pm319_clip_remaining_to_max(env, w, ps, hand))
            anim = pm319_is_clip_empty_hand(env, hand, ps) + 3;
        else
            anim = 4;
    }
    if (ps->pm_type < 8) {
        uint32_t seq = (uint32_t)((((ps->weapState[hand].weapAnim >> 10) & 3) + 1) & 3);
        ps->weapState[hand].weapAnim = (anim & 0x3FF) | (int32_t)(seq << 10);
    }
}

static void apply_fire_spread(const pm319_env_t *env, pm319_ps_t *ps)
{
    if (1.0f != (double)ps->fWeaponPosFrac) {
        float next = pm319_def_f32(pm319_env_def(env, ps->weapon), 2412) * 255.0f + ps->aimSpreadScale;
        if (next > 255.0f)
            next = 255.0f;
        ps->aimSpreadScale = next;
    }
}

static void add_fire_event(const pm319_env_t *env, int hand, int mode, pm319_ps_t *ps)
{
    int is_left = (hand != 0);
    int last_shot = pm319_is_clip_empty_hand(env, hand, ps) &&
                    pm319_def_i32(pm319_env_def(env, ps->weapon), DEF319_OFF_FIRE_TYPE) != 8;
    int ev;
    if (mode == 1)
        ev = 58;
    else if (mode == 2)
        ev = 59;
    else if (last_shot)
        ev = 2 * is_left + 55;
    else
        ev = 2 * is_left + 54;
    pm319_add_event(ps, ev, 0);
}

static void start_firing_hand(const pm319_env_t *env, pm319_ps_t *ps, int delay_flag, uint32_t *seed, int hand, int mode)
{
    int w = ps->weapon;
    const pm319_weapdef_t *def = pm319_env_def(env, w);
    pm319_weapstate_t *ws = &ps->weapState[hand];

    if (pm319_def_i32(def, DEF319_OFF_WEAP_TYPE) != 1 && pm319_def_u8(def, 3876) == 0) {
        int ft = pm319_scaled_fire_time(env, w, ws->weaponShotCount);
        ws->weaponDelay = pm319_def_i32(def, 2088);
        if (mode == 1)
            ft = pm319_def_i32(def, 4020);
        else if (mode == 2)
            ft = pm319_def_i32(def, 4024);

        if (pm319_ability_val(69, ps) <= 0.0)
            ws->weaponTime = ft;
        else
            ws->weaponTime = (int)((double)ft * 0.5);

        if (pm319_def_u8(def, 3814) != 0) {
            float inv = 1.0f / pm319_def_f32(def, DEF319_OFF_ADS_RATE_IN);
            if ((pm319_rd_u32(ps->raw, 1424) & 0x200000u) != 0) {
                int slot = 0;
                if (pm319_ability_lookup(&slot, 10))
                    inv /= ps->abilityMods[slot];
            }
            ws->weaponDelay = (int)((1.0f - ps->fWeaponPosFrac) * inv);
        }

        if (pm319_def_u8(def, 3804) != 0 && ws->weaponState != 2) {
            pm319_weaprec_t *rec = pm319_get_weap_record2(env, w, ps);
            if (rec)
                rec->flags[3 + hand] = 1;
        }
        if (ws->weaponState != 6) {
            if (ps->fWeaponPosFrac >= 1.0f)
                ws->weaponRestrictKickTime = pm319_def_i32(def, 2088) + ft * pm319_def_i32(def, 3028);
            else
                ws->weaponRestrictKickTime = pm319_def_i32(def, 2088) + ft * pm319_def_i32(def, 3120);
        }
        pm319_anim_script_event(env, ps, 2, 0, 1, seed);
    } else {
        if (delay_flag == 0) {
            if (pm319_get_clip_ammo(env, w, ps, hand) != 0) {
                ps->throwbackGrenadeTimeLeft = pm319_def_i32(def, 2284);
                pm319_start_weap_anim(32, ps, hand);
                pm319_add_event(ps, 36, (uint32_t)w);
            }
            ws->weaponDelay = pm319_def_i32(def, 2120);
            ws->weaponTime = 0;
        } else {
            pm319_anim_script_event(env, ps, 2, 0, 1, seed);
        }
    }

    ws->weaponState = 6;
    if ((ps->pm_flags & 1u) != 0)
        ps->pm_flags |= 0x200u;
    {
        int32_t ftype = pm319_def_i32(def, DEF319_OFF_FIRE_TYPE);
        if ((ftype != 0 && ws->weaponShotCount == 0) || ftype == 10)
            ws->weaponFireLatch &= ~1;
        if (ftype != 0 || 0.0f != pm319_def_f32(def, 4052)) {
            if ((uint32_t)(++ws->weaponShotCount) > 7u)
                ws->weaponShotCount = 7;
        }
    }
}

static int check_for_empty_hand(const pm319_env_t *env, pm319_ps_t *ps, uint32_t *seed, int hand, int is_alt)
{
    int w = ps->weapon;
    const pm319_weapdef_t *def = pm319_env_def(env, w);
    int32_t ft = pm319_def_i32(def, DEF319_OFF_FIRE_TYPE);
    int32_t need;
    int clip, eff_clip, has_ammo;

    if ((uint32_t)(ft - 4) > 2u || env->dvars.b3356 != 0) {
        int32_t aps = pm319_def_i32(def, 2060);
        need = aps < 2 ? 1 : aps;
    } else {
        need = pm319_rd_i32(ps->raw, 676);
    }

    clip = pm319_get_clip_ammo(env, w, ps, hand);
    eff_clip = clip;
    if (pm319_def_u8(def, 3876) != 0 && ps->dualActive != 1 && ft == 7) {
        pm319_weaprec_t *rec = pm319_get_weap_record2(env, w, ps);
        int32_t extra = rec ? (int32_t)rec->extra : 0;
        int match = is_alt ? (extra != 0) : (extra != pm319_get_total_ammo(env, ps, w));
        eff_clip = match ? clip : 0;
    }

    if (need <= eff_clip && (ps->weapFlags & 0x100000u) == 0)
        return 1;
    if (ps->weapState[hand].weaponTime > 0)
        return 0;

    if (pm319_get_ammo_count(env, w, ps) >= 1 && (ps->weapFlags & 0x100000u) == 0) {
        has_ammo = 1;
    } else {
        has_ammo = 0;
        if (pm319_def_u8(def, DEF319_OFF_AKIMBO) != 0 && pm319_get_clip_total(env, w, ps) / need == 1)
            return 1;
    }

    if (pm319_def_i32(def, DEF319_OFF_WEAP_TYPE) == 1) {
        if (!has_ammo) {
            pm319_weaprec_t *rec = pm319_get_weap_record2(env, w, ps);
            if (rec)
                rec->flags[3 + hand] = 0;
            pm319_set_weap_anim_if_diff(hand, 0, ps);
            return 0;
        }
    } else if (!has_ammo) {
        if (pm319_clip_size(env, w, ps) > 0)
            pm319_add_event(ps, 19, 0);
        pm319_weaprec_t *rec = pm319_get_weap_record2(env, w, ps);
        if (rec)
            rec->flags[3 + hand] = 0;
        pm319_set_weap_anim_if_diff(hand, 0, ps);
        ps->weapState[hand].weaponTime += 500;
        return 0;
    }

    pm319_begin_reload(env, ps, seed, hand);
    return 0;
}

int pm319_check_fire_or_continue(const pm319_env_t *env, pm319_pmove_t *pm, int force, int hand)
{
    pm319_ps_t *ps = pm->ps;
    int w = ps->weapon;
    const pm319_weapdef_t *def = pm319_env_def(env, w);
    uint32_t btn_mask;
    int pressed, cont;
    int32_t st, ft;

    if (pm319_def_u8(def, 3836) != 0)
        return 0;

    btn_mask = pm319_is_fire_button_for_hand(env, hand, w, ps);
    pressed = (pm->cmd.buttons & btn_mask) != 0;
    st = ps->weapState[0].weaponState;
    if ((st >= 16 && st <= 21) || st == 29 || st == 30)
        return 0;

    {
        /* 3.19 sub_4261A0: directly test the hand's pending-rechamber byte (rec->flags[3 + hand]), not the
         * rebolt-during-reload predicate sub_4237C0 (which returns 0 outside state 12 or when iRechamberBoltTime==0). */
        pm319_weaprec_t *rec = pressed ? pm319_get_weap_record(env, w, ps) : NULL;
        if ((pm319_def_u8(def, 3840) != 0 && ps->groundEntityNum == 2047) ||
            (rec && rec->flags[3 + hand] != 0)) {
            pressed = 0;
        }
    }

    cont = force != 0 || pm319_can_fire_burst_continue(env, ps, hand);
    ft = pm319_def_i32(def, DEF319_OFF_FIRE_TYPE);
    if (ft == 9)
        pressed = pressed && (pm319_rd_f32(ps->raw, 1720) >= 1.0f);
    if ((uint32_t)(ft - 4) <= 2u || ft == 10)
        pressed = pm319_need_fire_release_on_ads_or_overheat(env, w, ps, pm, hand);

    if (!pressed && !cont) {
        pm319_weapstate_t *ws = &ps->weapState[hand];
        if (ws->weaponState == 6 && (ps->weapFlags & 0x800100u) == 0)
            pm319_set_weap_anim_if_diff(hand, 0, ps);
        if (ws->weaponTime <= 0 && ws->weaponState != 0 && ws->weaponState != 34)
            ws->weaponState = 0;
        return 0;
    }
    return 1;
}

static int has_secondary_trigger_mode2(const pm319_ps_t *ps)
{
    int slot = 0;
    return (pm319_rd_u32(ps->raw, 1432) & 0x20000u) != 0 &&
           pm319_ability_lookup(&slot, 78) &&
           1.0f == ps->abilityMods[slot];
}

void pm319_fire_weapon_hand(const pm319_env_t *env, pm319_pmove_t *pm, int delay_flag,
                            uint32_t *seed, int hand, int mode)
{
    pm319_ps_t *ps = pm->ps;
    int w = ps->weapon;
    const pm319_weapdef_t *def = pm319_env_def(env, w);
    int is_alt, fire_t, aps;

    is_alt = (ps->dualActive != 1 && pm319_def_i32(def, DEF319_OFF_FIRE_TYPE) == 7);

    {
        /* 0x00426BC0: allow fire if d197823C == 0 || def+3867 != 1 || (def+3876 != 0 && sd && sd+3867 == 0) */
        int allow_linked = 0;
        if (pm319_def_u8(def, 3876) != 0) {
            int slot_w = is_alt ? ((pm->cmd.buttons & 0x100000u) ? ps->offhandSlots[2] : ps->offhandSlots[0])
                                : pm319_def_i32(def, 3900);
            const pm319_weapdef_t *sd = (slot_w == 0)
                ? &env->empty_def
                : ((slot_w > 0 && slot_w < PM319_MAX_WEAPONS) ? env->defs[slot_w] : NULL);
            if (sd != NULL)
                allow_linked = (pm319_def_u8(sd, 3867) == 0);
        }
        if (env->dvars.d197823C != 0 && pm319_def_u8(def, 3867) == 1 && !allow_linked)
            return;
    }

    if (pm319_def_u8(def, DEF319_OFF_NO_CLIP) == 0 && !check_for_empty_hand(env, ps, seed, hand, is_alt))
        return;

    if ((uint32_t)(pm319_def_i32(def, DEF319_OFF_FIRE_TYPE) - 4) <= 2u ||
        pm319_def_i32(def, DEF319_OFF_FIRE_TYPE) == 10) {
        ps->weapState[hand].weaponFireLatch &= ~4;
    }

    fire_t = pm319_scaled_fire_time(env, w, ps->weapState[hand].weaponShotCount);
    if (fire_t == 0)
        return;

    start_firing_hand(env, ps, delay_flag, seed, hand, mode);
    if (ps->weapState[hand].weaponDelay != 0)
        return;

    if (pm319_def_u8(def, 3796) != 0 && (pm319_rd_u8(ps->raw, 1360) & 2u) == 0) {
        pm319_add_event(ps, 148, 0);
        return;
    }
    if (pm319_def_u8(def, 3795) != 0) {
        uint32_t f = pm319_rd_u32(ps->raw, 1360);
        if ((f & 2u) != 0 && (f & 0x10u) != 0) {
            pm319_add_event(ps, 146, 0);
            return;
        }
        if ((f & 0x20u) != 0) {
            pm319_add_event(ps, 147, 0);
            return;
        }
    }

    if ((ps->dualActive != 1 && pm319_def_i32(def, DEF319_OFF_FIRE_TYPE) == 8) ||
        is_alt || (pm319_rd_u32(ps->raw, 1432) & 0x40000u) != 0) {
        if ((pm->cmd.buttons & 0x100000u) != 0)
            ps->weapFlags |= 0x100u;
        else
            ps->weapFlags &= ~0x100u;
    }

    if (has_secondary_trigger_mode2(ps)) {
        /* 0x00426BC0 calls 0x00428690 */
        if ((int8_t)pm->cmd.buttons < 0)
            ps->weapFlags |= 0x800000u;
        else
            ps->weapFlags &= ~0x800000u;
    }

    aps = pm319_def_i32(def, 2060);
    if (aps <= 0)
        aps = 1;

    if (pm319_def_u8(def, DEF319_OFF_AKIMBO) != 0 &&
        pm319_get_clip_ammo(env, w, ps, hand) < aps &&
        pm319_get_clip_total(env, w, ps) / aps == 1) {
        if ((ps->eFlags & 0xC00u) == 0) {
            int rem_need = aps - pm319_get_clip_ammo(env, w, ps, hand);
            int i;
            for (i = 0; i < 2; ++i) {
                if (hand == i)
                    pm319_consume_clip_ammo(env, w, ps, pm319_get_clip_ammo(env, w, ps, i), i);
                else
                    pm319_consume_clip_ammo(env, w, ps, rem_need, i);
            }
            if (is_alt)
                apply_clash_melee_ammo(env, ps, hand, w);
        }
    } else if (pm319_get_clip_ammo(env, w, ps, hand) != -1 && (ps->eFlags & 0xC00u) == 0) {
        pm319_consume_clip_ammo(env, w, ps, pm319_ammo_per_shot(env, ps), hand);
        if (is_alt)
            apply_clash_melee_ammo(env, ps, hand, w);
    }

    if (pm319_def_i32(def, DEF319_OFF_WEAP_TYPE) == 1)
        ps->weapState[hand].weaponTime = fire_t;
    set_fire_anim(env, mode, ps, hand);
    add_fire_event(env, hand, mode, ps);
    {
        /* 422CF0: clear hold breath flag 4 and add recovery time if scoped */
        const pm319_weapdef_t *active_def = pm319_env_def(env, pm319_active_weapon(ps));
        int32_t zm = pm319_def_i32(def, DEF319_OFF_ADS_ZOOM_MODE);
        if (zm != 0 && zm != 3 && ps->fWeaponPosFrac > 0.0f &&
            pm319_def_i32(active_def, DEF319_OFF_WEAP_CLASS) != 11) {
            int32_t ht = pm319_rd_i32(ps->raw, 668);
            if (ht < 4500) {
                ht -= 0;
                if (ht > 4500) ht = 4500;
                pm319_wr_i32(ps->raw, 668, ht);
            }
            ps->weapFlags &= ~4u;
        }
    }
    apply_fire_spread(env, ps);
    pm319_check_weapon_out_of_ammo_event(env, ps);
}

void pm319_fire_primary_hand0(const pm319_env_t *env, pm319_pmove_t *pm, int delay_flag, uint32_t *seed)
{
    pm319_ps_t *ps = pm->ps;
    if (ps->dualActive == 1 || pm319_def_i32(pm319_env_def(env, ps->weapon), DEF319_OFF_FIRE_TYPE) != 8) {
        ps->weapFlags &= ~0x200u;
        return;
    }
    ps->weapFlags &= ~0x200u;
    if ((pm->cmd.buttons & 0x100000u) != 0) {
        if ((pm->cmd.buttons & 1u) != 0 && pm319_get_clip_ammo(env, ps->weapon, ps, 0) > 1)
            ps->weapFlags |= 0x200u;
        pm319_fire_weapon_hand(env, pm, delay_flag, seed, 0, 0);
    }
}

void pm319_fire_akimbo_alt(const pm319_env_t *env, int delay_flag, uint32_t *seed, pm319_pmove_t *pm)
{
    pm319_ps_t *ps = pm->ps;
    if (ps->dualActive != 1 &&
        pm319_def_i32(pm319_env_def(env, ps->weapon), DEF319_OFF_FIRE_TYPE) == 7 &&
        (pm->cmd.buttons & 0x100000u) != 0) {
        pm319_fire_weapon_hand(env, pm, delay_flag, seed, 0, 0);
    }
}

void pm319_fire_secondary_trigger(const pm319_env_t *env, pm319_pmove_t *pm, int delay_flag, uint32_t *seed)
{
    pm319_ps_t *ps = pm->ps;
    if ((pm->cmd.buttons & 1u) != 0)
        return;
    if ((pm319_rd_u32(ps->raw, 1432) & 0x40000u) != 0 && (pm->cmd.buttons & 0x100000u) != 0) {
        pm319_fire_weapon_hand(env, pm, delay_flag, seed, 0, 1);
    } else if (has_secondary_trigger_mode2(ps) && (int8_t)pm->cmd.buttons < 0) {
        pm319_fire_weapon_hand(env, pm, delay_flag, seed, 0, 2);
    }
}

void pm319_clear_other_flags_bit27(pm319_ps_t *ps)
{
    if ((int32_t)ps->pm_flags < 0)
        pm319_add_event(ps, 178, 0);
    ps->other_flags &= ~0x08000000u;
}

int pm319_has_melee_charge_anim(const pm319_env_t *env, const pm319_ps_t *ps)
{
    const pm319_weapdef_t *def = pm319_env_def(env, ps->weapon);
    const char *s;
    if (ps->dualActive == 1 && *pm319_def_str(def, DEF319_OFF_ANIMS_LEFT) != 0)
        s = pm319_def_str(def, 412); /* v1[103] */
    else
        s = pm319_def_str(def, 164); /* v1[41] */
    return s && *s != 0;
}

int pm319_has_melee_lunge_anim(const pm319_env_t *env, const pm319_ps_t *ps)
{
    const pm319_weapdef_t *def = pm319_env_def(env, ps->weapon);
    const char *s;
    if (ps->dualActive == 1 && *pm319_def_str(def, DEF319_OFF_ANIMS_LEFT) != 0)
        s = pm319_def_str(def, 532); /* v1[133] */
    else
        s = pm319_def_str(def, 284); /* v1[71] */
    return s && *s != 0;
}

void pm319_check_fire_delay(const pm319_env_t *env, pm319_pmove_t *pm, int hand, pm319_pml_t *pml)
{
    pm319_ps_t *ps = pm->ps;
    if ((int8_t)(ps->weapFlags & 0xFFu) < 0) {
        ps->weapState[hand].weaponState = 0;
        ps->weapState[hand].weaponTime = 0;
        ps->weapState[hand].weaponDelay = 0;
        ps->weapon = 0;
    } else {
        const pm319_weapdef_t *def = pm319_env_def(env, ps->weapon);
        if ((pm319_def_u8(def, 3851) != 0 && pm319_def_u8(def, DEF319_OFF_NO_CLIP) != 0) ||
            pm319_def_i32(def, DEF319_OFF_WEAP_TYPE) == 5 ||
            pm319_def_i32(def, 40) == 0) {
            pm319_end_sprint_states(env, ps, hand);
        } else {
            ps->weapState[hand].weaponState = 15;
            ps->weapState[hand].weaponTime = pm319_def_i32(def, 2204);
            ps->weapState[hand].weaponDelay = 0;
            pm319_start_weap_anim(pm319_is_clip_empty_hand(env, hand, ps) ? 25 : 23, ps, hand);
            if ((ps->pm_flags & 1u) != 0)
                ps->pm_flags |= 0x200u;
        }
    }
    pm319_add_event(ps, 71, 0);
    (void)pml;
    pm319_wr_i32((void *)(env->level_state + 717648 + 1104 * ps->clientNum), 948, 0);
    if (env->level_state[717596] == 2)
        pm319_clear_other_flags_bit27(ps);
}

void pm319_check_rechamber_finish(const pm319_env_t *env, pm319_ps_t *ps, int hand)
{
    (void)env;
    ps->weapState[hand].weaponState = 14;
    if (hand != 0) {
        if (ps->dualActive != 1)
            return;
        pm319_add_event(ps, 71, 0);
    } else if ((ps->eFlags & 0x100000u) == 0) {
        pm319_add_event(ps, 61, 0);
    }
    if ((ps->pm_flags & 1u) != 0)
        ps->pm_flags |= 0x200u;
}

void pm319_fire_weapon_full(const pm319_env_t *env, pm319_pmove_t *pm, int hand, pm319_pml_t *pml)
{
    (void)env; (void)pm; (void)hand; (void)pml;
    /* Only active in Clash mode when cgame animation notetracks exist; server has empty anim_table. */
}

void pm319_start_melee(pm319_env_t *env, pm319_pmove_t *pm, const pm319_pml_t *pml, uint32_t *seed, int hand, int mode)
{
    pm319_ps_t *ps = pm->ps;
    int w = ps->weapon;
    const pm319_weapdef_t *def = pm319_env_def(env, w);
    pm319_weapstate_t *ws = &ps->weapState[hand];
    int lunge = 0, quick_lunge = 0, time_ms, delay_ms;
    int anim;

    if (pm319_def_u8(def, 3851) != 0) {
        float min_d = (pm319_def_i32(def, DEF319_OFF_WEAP_TYPE) == 5) ? pm319_def_f32(def, 3920) : 64.0f;
        if ((ps->pm_flags & 0x10000u) != 0 && (double)ps->meleeChargeDist > (double)min_d &&
            pm319_has_melee_charge_anim(env, ps) && pm319_def_i32(def, 2132) != 0) {
            lunge = 1;
        }
        if (pm319_def_u8(def, 3013) != 0 && pm319_rd_u8(ps->raw, 14640) != 0) {
            if ((ps->pm_flags & 0x10000u) != 0 && ps->meleeChargeDist > 0 &&
                pm319_has_melee_lunge_anim(env, ps) && pm319_def_i32(def, 2136) != 0) {
                time_ms = pm319_def_i32(def, 2136);
                delay_ms = pm319_def_i32(def, 2100);
                quick_lunge = 1;
                lunge = 0;
            } else {
                time_ms = pm319_scaled_fire_time(env, w, ws->weaponShotCount);
                delay_ms = pm319_def_i32(def, 2088);
            }
        } else if (lunge) {
            time_ms = pm319_def_i32(def, 2132);
            delay_ms = pm319_def_i32(def, 2096);
        } else {
            time_ms = pm319_def_i32(def, 2128);
            delay_ms = pm319_def_i32(def, 2092);
        }
    } else if (pm319_def_i32(def, DEF319_OFF_WEAP_TYPE) == 5) {
        float min_d = pm319_def_f32(def, 3920);
        if ((ps->pm_flags & 0x10000u) != 0 && (double)ps->meleeChargeDist > (double)min_d &&
            pm319_has_melee_charge_anim(env, ps) && pm319_def_i32(def, 2132) != 0) {
            lunge = 1;
        }
        if (lunge) {
            time_ms = pm319_def_i32(def, 2132);
            delay_ms = pm319_def_i32(def, 2096);
        } else {
            time_ms = pm319_def_i32(def, 2128);
            delay_ms = pm319_def_i32(def, 2092);
        }
    } else {
        if ((ps->pm_flags & 0x10000u) != 0 && 64.0 < (double)ps->meleeChargeDist && pm319_has_melee_charge_anim(env, ps))
            lunge = 1;
        if (lunge) {
            time_ms = pm319_def_i32(def, 2132);
            delay_ms = pm319_def_i32(def, 2096);
        } else {
            time_ms = pm319_def_i32(def, 2128);
            delay_ms = pm319_def_i32(def, 2092);
        }
        pm319_wr_i32(env->level_state + 717648 + 1104 * ps->clientNum, 948, ps->commandTime + time_ms - 100);
    }

    ws->weaponTime = time_ms < 0 ? 0 : time_ms;
    ws->weaponDelay = delay_ms < 0 ? 0 : delay_ms;

    if (lunge || pm319_def_i32(def, DEF319_OFF_WEAP_TYPE) != 5) {
        if (env->level_state[717596] == 12) {
            ws->weaponState = 13;
            return;
        }
        pm319_wr_i32(ps->raw, 1404, 0);
    } else {
        int n_anims = pm319_weap_has_anim(env, w, 9, ps, hand);
        if (pm319_weap_has_anim(env, w, 3, ps, hand)) ++n_anims;
        if ((pm319_def_u8(def, 4004) == 0 || pm319_rd_u8(ps->raw, 14640) != 0) && pm319_weap_has_anim(env, w, 40, ps, hand))
            ++n_anims;
        if (pm319_def_u8(def, 3013) != 0 && pm319_rd_u8(ps->raw, 14640) != 0) {
            pm319_wr_i32(ps->raw, 1404, (quick_lunge && pm319_weap_has_anim(env, w, 40, ps, hand))
                         ? 2 : pm319_weap_has_anim(env, w, 3, ps, hand));
        } else if (pm319_def_u8(def, 3870) == 0) {
            int var = 0;
            if (mode == 1 && pm319_weap_has_anim(env, w, 3, ps, hand)) var = 1;
            else if (mode == 2 && pm319_weap_has_anim(env, w, 40, ps, hand)) var = 2;
            pm319_wr_i32(ps->raw, 1404, var);
        } else {
            uint32_t s = *seed;
            s = 214013u * (214013u * (214013u * (214013u * s + 2531011u) + 2531011u) + 2531011u) + 2531011u;
            s = 214013u * s + 2531011u;
            *seed = s;
            pm319_wr_i32(ps->raw, 1404, n_anims > 0 ? (int)(((uint64_t)n_anims * (s >> 17)) >> 15) : 0);
        }
    }

    if (pm319_def_i32(def, 40) != 0)
        pm319_anim_script_event(env, ps, lunge ? 19 : 18, 0, 1, seed);

    anim = 9;
    if (pm319_rd_u8(ps->raw, 14640) != 0 && pm319_def_u8(def, 3013) != 0) {
        if (quick_lunge) {
            anim = 6;
            if ((pm->cmd.meleeChargeDist & 0x7FFu) <= 0x12u) { /* wait: 7383 checks *((WORD*)v52 + 19) */
                pm319_add_event(ps, 63, pm319_rd_u16(pm->raw, 38) & 0x7FFu);
            }
        } else {
            anim = 3;
        }
        if (pm319_rd_i32(env->level_state, 785724) == 0)
            pm319_wr_i32(env->level_state, 785724, pm319_rd_i32(env->level_state, 717580));
    } else if (lunge) {
        anim = 10;
    }

    if (ps->dualActive == 1)
        pm319_start_weap_anim(anim, ps, hand);
    else
        pm319_start_weap_anim_both(ps, anim);

    ws->weaponState = 13;
    if ((ps->eFlags & 0x100000u) == 0)
        pm319_add_event(ps, 60, 0);
    if ((ps->pm_flags & 1u) != 0)
        ps->pm_flags |= 0x200u;
    pm319_update_ads_lerp(env, pm, pml);
}

void pm319_check_for_melee(pm319_env_t *env, pm319_pmove_t *pm, pm319_pml_t *pml)
{
    pm319_ps_t *ps = pm->ps;
    (void)env;
    (void)pml;
    if ((pm->oldcmd.buttons & 0x80000u) == 0 && (pm->cmd.buttons & 0x80000u) != 0) {
        if ((ps->weapFlags & 0x40u) != 0) {
            ps->weapFlags &= ~0x40u;
            pm319_add_event(ps, 140, 0);
        } else {
            ps->weapFlags |= 0x40u;
            pm319_add_event(ps, 139, 0);
        }
    }
}

void pm319_continue_melee(const pm319_env_t *env, pm319_pmove_t *pm, int hand)
{
    pm319_ps_t *ps = pm->ps;
    int max_h, h;
    (void)hand;
    if (ps->weapon != 0) {
        const pm319_weapdef_t *def = pm319_env_def(env, ps->weapon);
        max_h = pm319_max_hand_held(env, ps);
        for (h = 0; h <= max_h; ++h) {
            int32_t t = pm319_def_i32(def, 2204);
            if ((pm319_rd_u32(ps->raw, 1424) & 8u) != 0) {
                int slot = 0;
                if (pm319_ability_lookup(&slot, 28))
                    t = (int)((double)t / ps->abilityMods[slot]);
            }
            ps->weapState[h].weaponTime = t;
            ps->weapState[h].weaponDelay = 0;
            ps->weapState[h].weaponState = 21;
            pm319_start_weap_anim(pm319_is_clip_empty_hand(env, h, ps) ? 25 : 23, ps, h);
        }
    } else {
        ps->weapState[0].weaponTime = 0;
        ps->weapState[0].weaponDelay = 1;
        ps->weapState[0].weaponState = 21;
    }
    ps->weapFlags &= ~2u;
    ps->pm_flags &= ~0x200u;
    pm319_wr_i32(ps->raw, 80, 0);
    pm319_wr_i32(ps->raw, 84, 0);
    ps->throwbackGrenadeOwner = 2047;
    pm319_add_event(ps, 23, 0);
}

void pm319_begin_melee(const pm319_env_t *env, pm319_pmove_t *pm, int hand)
{
    pm319_ps_t *ps = pm->ps;
    const pm319_weapdef_t *off_def = pm319_env_def(env, ps->offHandIndex);
    (void)hand;
    if (pm319_def_u8(off_def, 3839) == 0 &&
        (int8_t)(ps->weapFlags & 0xFFu) >= 0 &&
        ((pm->cmd.buttons & 0x1C000u) != 0) &&
        (pm->oldcmd.buttons & 0x1C000u) != 0) {
        if ((pm319_def_u8(off_def, DEF319_OFF_OFFHAND_CANCEL) != 0 && (pm->cmd.buttons & 0x400000u) != 0) ||
            ((ps->pm_flags & 8u) != 0 && pm319_def_u8(off_def, 3868) == 1)) {
            pm319_continue_melee(env, pm, 0);
            ps->throwbackGrenadeTimeLeft = 0;
        } else {
            ps->weapState[0].weaponDelay = 1;
        }
    } else if (pm319_def_u8(off_def, 3829) != 0) {
        pm319_continue_melee(env, pm, 0);
    } else {
        int32_t t = pm319_def_i32(off_def, 3696);
        int32_t d = pm319_def_i32(off_def, 2088);
        ps->weapState[0].weaponState = 19;
        if ((pm319_rd_u32(ps->raw, 1424) & 8u) != 0) {
            int slot = 0;
            if (pm319_ability_lookup(&slot, 28)) {
                t = (int)((double)t / ps->abilityMods[slot]);
                d = (int)((double)d / ps->abilityMods[slot]);
            }
        }
        ps->weapState[0].weaponTime = t;
        ps->weapState[0].weaponDelay = d;
        ps->weapFlags |= 2u;
        pm319_start_weap_anim(3, ps, 0);
        /* 429960 calls anim_script_event(ps, 2, ...) */
    }
}

static void start_offhand_throw(const pm319_env_t *env, pm319_ps_t *ps, int is_throwback)
{
    int prev_st = ps->weapState[0].weaponState;
    int is_drop = (prev_st == 3 || prev_st == 4 || prev_st == 5);
    int max_h, h;

    pm319_add_event(ps, 35, (uint32_t)ps->offHandIndex);
    ps->weapFlags = (ps->weapFlags & ~0x10002u);
    ps->weapState[0].weaponState = 16;
    ps->weapState[0].weaponDelay = 0;
    ps->throwbackGrenadeOwner = 2047;
    if (is_throwback) {
        int32_t tb_time = pm319_rd_i32(ps->raw, 80);
        if (tb_time > 0)
            ps->throwbackGrenadeTimeLeft = tb_time;
    }
    if (ps->throwbackGrenadeTimeLeft < 0)
        ps->throwbackGrenadeTimeLeft = 0;
    pm319_add_event(ps, 24, 0);
    ps->pm_flags &= ~0x10u;

    if (ps->weapon != 0) {
        if (!is_drop) {
            const pm319_weapdef_t *def = pm319_env_def(env, ps->weapon);
            int is_sprint = (uint32_t)(prev_st - 23) <= 2u;
            max_h = pm319_max_hand_held(env, ps);
            for (h = 0; h <= max_h; ++h) {
                int32_t t = 0;
                if (!is_sprint) {
                    t = pm319_def_i32(def, 2200);
                    pm319_start_weap_anim(pm319_is_clip_empty_hand(env, h, ps) ? 24 : 22, ps, h);
                }
                if ((pm319_rd_u32(ps->raw, 1424) & 8u) != 0) {
                    int slot = 0;
                    if (pm319_ability_lookup(&slot, 28))
                        t = (int)((double)t / ps->abilityMods[slot]);
                }
                ps->weapState[h].weaponTime = t;
            }
        }
    } else {
        ps->weapState[0].weaponTime = 100;
    }

    (void)is_throwback;
    if (pm319_def_i32(pm319_env_def(env, ps->offHandIndex), DEF319_OFF_WEAP_CLASS) == 9) {
        const pm319_weapdef_t *od = pm319_env_def(env, ps->offHandIndex);
        ps->weapState[0].weaponState = 17;
        ps->weapState[0].weaponTime = pm319_def_i32(od, 2120);
        ps->weapState[0].weaponDelay = 0;
        ps->weapFlags |= 2u;
        if (ps->throwbackGrenadeOwner == 2047) {
            if (pm319_def_u8(od, 3835) != 0 && pm319_get_total_ammo(env, ps, ps->offHandIndex) == 0) {
                ps->weapState[0].weaponState = 20;
                ps->weapState[0].weaponTime = pm319_def_i32(od, 2124);
                ps->weapState[0].weaponDelay = pm319_def_i32(od, 2104);
                pm319_start_weap_anim(35, ps, 0);
            } else {
                pm319_add_event(ps, 72, (uint32_t)ps->offHandIndex);
                pm319_start_weap_anim(0x20, ps, 0);
            }
        } else {
            pm319_start_weap_anim(0x15, ps, 0);
        }
        if ((pm319_rd_u32(ps->raw, 1424) & 8u) != 0) {
            int slot = 0;
            if (pm319_ability_lookup(&slot, 28))
                ps->weapState[0].weaponTime = (int)((double)ps->weapState[0].weaponTime / ps->abilityMods[slot]);
        }
        if ((ps->pm_flags & 1u) != 0)
            ps->pm_flags |= 0x200u;
    }
}

void pm319_check_for_offhand(pm319_env_t *env, pm319_ctx_t *ctx, pm319_pmove_t *pm, pm319_pml_t *pml)
{
    pm319_ps_t *ps = pm->ps;
    uint32_t ef = ps->eFlags;
    uint32_t btns = pm->cmd.buttons;
    uint32_t old_btns = pm->oldcmd.buttons;
    int32_t st;
    int cmd_off, off_w;
    const pm319_weapdef_t *od;

    (void)pml;
    if ((ef & 0xC00u) != 0 || (int8_t)(ps->weapFlags & 0xFFu) < 0)
        return;
    if ((btns & 0x1C000u) == 0 || (ef & 0x100000u) != 0 || (ps->pm_flags & 0x4000u) != 0)
        return;

    /* Check riot/shield offhand block (429D30) */
    if (ps->weapon != 0) {
        const pm319_weapdef_t *hd = pm319_env_def(env, ps->weapon);
        if (pm319_def_i32(hd, DEF319_OFF_WEAP_TYPE) == 1 && pm319_def_u8(hd, 3839) == 0) {
            uint32_t fb = pm319_is_fire_button_for_hand(env, 0, ps->weapon, ps);
            if ((fb & btns) != 0)
                return;
        }
    }

    st = ps->weapState[0].weaponState;
    if ((st >= 16 && st <= 20) || (st >= 31 && st <= 33) || st == 29 || st == 30)
        return;

    cmd_off = pm->cmd.offHandIndex;
    /* MW2 offhand-out-of-melee hook */
    if (BG_LegacyAnimsEnabled() != 1 &&
        pm319_def_u8(pm319_env_def(env, cmd_off), DEF319_OFF_OFFHAND_CANCEL) != 0 &&
        (st == 13 || st == 14 || st == 15)) {
        return;
    }

    if (pm319_has_weapon(env, cmd_off, ps))
        ps->offHandIndex = cmd_off;

    /* Throwback check (429DA0) */
    if ((btns & 0x4000u) != 0 && pm319_rd_i32(ps->raw, 80) > 0 && ps->cursorHintEntIndex != 2047) {
        int tb_w = pm319_rd_i32(ps->raw, 84);
        if (tb_w != 0) {
            pm319_add_event(ps, 74, (uint32_t)tb_w);
            ps->offHandIndex = tb_w;
            start_offhand_throw(env, ps, 1);
            return;
        }
    }

    if ((btns & 0x4000u) != 0 && (ps->weapFlags & 0x20000u) == 0 && (old_btns & 0x4000u) == 0)
        off_w = ps->offhandSlots[0];
    else if ((btns & 0x8000u) != 0 && (ps->weapFlags & 0x40000u) == 0 && (old_btns & 0x8000u) == 0)
        off_w = ps->offhandSlots[1];
    else if ((btns & 0x10000u) != 0 && (ps->weapFlags & 0x80000u) == 0 && (old_btns & 0x10000u) == 0)
        off_w = ps->offhandSlots[2];
    else
        return;

    od = pm319_env_def(env, off_w);
    if ((env->dvars.d197823C != 0 && pm319_def_u8(od, 3867) == 1) ||
        ((ps->pm_flags & 8u) != 0 && pm319_def_u8(od, 3868) == 1) ||
        (pm319_get_clip_ammo(env, off_w, ps, 0) == 0 && pm319_def_u8(od, 3835) == 0) ||
        (pm319_def_u8(od, 3840) != 0 && ps->groundEntityNum == 2047)) {
        return;
    }

    if (pm319_def_i32(pm319_env_def(env, ps->weapon), DEF319_OFF_FIRE_TYPE) == 10) {
        if ((ps->weapState[1].weaponFireLatch & 4) == 0 || (ps->pm_flags & 0x10000000u) != 0) {
            pm319_wr_i32(ps->raw, 672, 0);
            pm319_wr_i32(ps->raw, 676, 0);
        }
        ps->weapState[0].weaponFireLatch &= ~6;
    }

    pm319_add_event(ps, 74, (uint32_t)off_w);
    ps->offHandIndex = off_w;
    if (pm319_def_i32(od, DEF319_OFF_WEAP_TYPE) != 1) {
        pm319_set_error(ctx, 2, "94 %s");
        return;
    }
    if (pm319_def_i32(od, 1436) == 0) {
        pm319_set_error(ctx, 2, "95 %s");
        return;
    }
    if (ps->cursorHintEntIndex == 2047 && (ps->weapon == 0 || ps->weapState[0].weaponState == 21)) {
        ps->weapState[0].weaponState = 17;
        ps->weapState[0].weaponTime = pm319_def_i32(od, 2120);
        ps->weapFlags |= 2u;
        ps->weapState[0].weaponDelay = 0;
        if (ps->throwbackGrenadeOwner == 2047) {
            if (pm319_def_u8(od, 3835) != 0 && pm319_get_total_ammo(env, ps, off_w) == 0) {
                ps->weapState[0].weaponState = 20;
                ps->weapState[0].weaponTime = pm319_def_i32(od, 2124);
                ps->weapState[0].weaponDelay = pm319_def_i32(od, 2104);
                pm319_start_weap_anim(35, ps, 0);
            } else {
                pm319_add_event(ps, 72, (uint32_t)off_w);
                pm319_start_weap_anim(0x20, ps, 0);
            }
        } else {
            pm319_start_weap_anim(0x15, ps, 0);
        }
        if ((pm319_rd_u32(ps->raw, 1424) & 8u) != 0) {
            int slot = 0;
            if (pm319_ability_lookup(&slot, 28))
                ps->weapState[0].weaponTime = (int)((double)ps->weapState[0].weaponTime / ps->abilityMods[slot]);
        }
        if ((ps->pm_flags & 1u) != 0)
            ps->pm_flags |= 0x200u;
    } else {
        start_offhand_throw(env, ps, 0);
    }
}

void BG_WeaponCheckForSprint(pm319_env_t *env, pm319_pmove_t *pm, pm319_pml_t *pml)
{
    (void)pml;
    pm319_ps_t *ps = pm->ps;
    int32_t st, h1_st;
    const pm319_weapdef_t *def;
    int h, max_h;
    if (pm->cmd.weapon == 0)
        return;
    st = ps->weapState[0].weaponState;
    if (st == 6 || st == 7 || st == 13 || st == 14 || st == 15)
        return;
    h1_st = ps->weapState[1].weaponState;
    if (h1_st == 6 || h1_st == 7 || h1_st == 13 || h1_st == 14 || h1_st == 15)
        return;
    if ((st >= 1 && st <= 5) || (st >= 16 && st <= 21) || st == 29 || st == 30 || (st >= 31 && st <= 33))
        return;
    if ((st == 8 || st == 10 || st == 12 || st == 11 || st == 9) &&
        (pm319_rd_u32(ps->raw, 1432) & 0x800u) != 0) {
        return;
    }
    if ((ps->pm_flags & 0x4000u) != 0 && (st < 23 || st > 25)) {
        BG_WeaponBeginSprintRaise(env, ps);
    } else if ((ps->pm_flags & 0x4000u) == 0 && (st == 23 || st == 24)) {
        BG_WeaponBeginSprintOut(env, ps);
    }
    (void)def; (void)h; (void)max_h;
    goto done;
done:
    return;
}

void BG_WeaponCheckForDtp(pm319_env_t *env, pm319_pmove_t *pm, pm319_pml_t *pml)
{
    pm319_ps_t *ps = pm->ps;
    int32_t st;
    (void)pml;
    if (pm->cmd.weapon == 0)
        return;
    st = ps->weapState[0].weaponState;
    if (st != 6 && st != 7 && st != 13 && st != 14 && st != 15 &&
        (st < 1 || st > 5) && (st < 16 || st > 21) && (st < 31 || st > 33) &&
        (ps->pm_flags & 0x40000000u) != 0 && !pm319_is_mantle_up(env, ps)) {
        BG_WeaponDtpIn(env, ps);
    }
}

void BG_WeaponDtpOut(const pm319_env_t *env, pm319_pmove_t *pm, int hand)
{
    /* 3.19 sub_42A6C0 (case 32 -> 33 dive/slide exit): transitions all held hands. */
    pm319_ps_t *ps = pm->ps;
    const pm319_weapdef_t *def = pm319_env_def(env, ps->weapon);
    int max_h = pm319_max_hand_held(env, ps);
    int h;
    (void)hand;
    for (h = 0; h <= max_h; ++h) {
        int anim = !pm319_is_clip_empty_hand(env, h, ps) ? 0x28 : 0x2B;
        ps->weapState[h].weaponState = 33;
        ps->weapState[h].weaponTime = pm319_def_i32(def, 2252);
        ps->weapState[h].weaponDelay = 0;
        pm319_set_weap_anim_if_diff(h, anim, ps);
    }
}

void BG_WeaponDtpLoop(const pm319_env_t *env, pm319_pmove_t *pm, int hand)
{
    /* 3.19 sub_42A7A0 (case 31 -> 32 dive/slide loop): transitions all held hands. */
    pm319_ps_t *ps = pm->ps;
    int max_h = pm319_max_hand_held(env, ps);
    int h;
    (void)hand;
    for (h = 0; h <= max_h; ++h) {
        int anim = !pm319_is_clip_empty_hand(env, h, ps) ? 0x27 : 0x2A;
        ps->weapState[h].weaponState = 32;
        ps->weapState[h].weaponTime = 0;
        ps->weapState[h].weaponDelay = 0;
        pm319_set_weap_anim_if_diff(h, anim, ps);
    }
}

void pm319_update_offhand_cook(const pm319_env_t *env, pm319_pmove_t *pm, pm319_pml_t *pml)
{
    (void)env; (void)pm; (void)pml;
    /* Clash-only xanim notetrack mover; server anim_table is empty. */
}
