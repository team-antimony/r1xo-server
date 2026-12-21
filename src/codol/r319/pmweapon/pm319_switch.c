/* CoD Online 3.19.26.22 PM_Weapon weapon switching, raise, drop, and double-tap.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "pm319_internal.h"

int pm319_adjust_weap_time(const pm319_env_t *env, int hand, int ms, const pm319_ps_t *ps)
{
    const pm319_weapdef_t *def = pm319_env_def(env, ps->weapon);
    int32_t st = ps->weapState[hand].weaponState;
    uint32_t perk = pm319_rd_u32(ps->raw, 1424);
    int slot = 0;

    if ((st == 8 || st == 10 || st == 12 || st == 11 || st == 9) &&
        (perk & 0x40000000u) != 0 && pm319_def_u8(def, 3800) != 0) {
        if (pm319_ability_lookup(&slot, 1))
            ms = (int)((float)(ps->abilityMods[slot] * (double)ms) + 9.313225746154785e-10);
    } else if ((perk & 0x200u) != 0 && st >= 1 && st <= 5) {
        if (pm319_ability_lookup(&slot, 22))
            ms = (int)((float)(ps->abilityMods[slot] * (double)ms) + 9.313225746154785e-10);
    } else if ((st == 6 || st == 7) && (perk & 0x100u) != 0) {
        float val = (float)pm319_ability_val(23, ps);
        ms = (int)((float)((double)val * (double)ms) + 9.313225746154785e-10);
    }

    if (env->level_state[717596] == 1) {
        if ((st == 8 || st == 10 || st == 12 || st == 11 || st == 9) &&
            pm319_has_weapon(env, ps->weapon, (pm319_ps_t *)ps)) {
            /* Note: 4254E0 calls r319_sub_432590(ps, 6, ps->weapon) */
            const pm319_weapdef_t *wd = pm319_env_def(env, ps->weapon);
            uint32_t pf = pm319_rd_u32(ps->raw, 1428);
            if (((pf & 0x1000u) != 0 && (pm319_def_u8(wd, 3909) == 6 || pm319_def_u8(wd, 3908) == 6)) ||
                ((pf & 0x2000u) != 0 && pm319_def_u8(wd, 3908) == 6)) {
                return (int)((float)((double)ms + (double)ms) + 9.313225746154785e-10);
            }
        }
        if (st == 6 || st == 7) {
            const pm319_weapdef_t *wd = pm319_env_def(env, ps->weapon);
            uint32_t pf = pm319_rd_u32(ps->raw, 1428);
            if (((pf & 0x1000u) != 0 && (pm319_def_u8(wd, 3909) == 7 || pm319_def_u8(wd, 3908) == 7)) ||
                ((pf & 0x2000u) != 0 && pm319_def_u8(wd, 3908) == 7)) {
                double factor = (perk & 0x100u) != 0 ? 1.2000000476837158 : 1.5;
                return (int)((float)((double)ms * factor) + 9.313225746154785e-10);
            }
        }
    }
    return ms;
}

int pm319_check_alt_switch(const pm319_env_t *env, int new_w, int cur_w, const pm319_ps_t *ps)
{
    const pm319_weapdef_t *def;
    if (new_w == 0 || cur_w == 0)
        return 0;
    def = pm319_env_def(env, new_w);
    return cur_w == pm319_def_i32(def, DEF319_OFF_ALT_WEAPON_INDEX) ||
           (pm319_def_i32(def, DEF319_OFF_INVENTORY_TYPE) == 3 && ps->weapon2 == cur_w);
}

int pm319_get_weap_switch_type(const pm319_env_t *env, int weapon)
{
    return weapon != 0 &&
           pm319_def_u8(pm319_env_def(env, weapon), 3809) != 0 &&
           env->level_state[717596] == 9;
}

static void set_raise_hand_state(pm319_ps_t *ps, int anim, int hand, int time_ms, float spread, int is_alt)
{
    ps->weapState[hand].weaponState = is_alt ? 2 : 1;
    ps->weapState[hand].weaponTime = time_ms;
    ps->aimSpreadScale = spread;
    if ((ps->pm_flags & 1u) != 0)
        ps->pm_flags |= 0x200u;
    if (ps->pm_type < 8) {
        uint32_t seq = (uint32_t)((((ps->weapState[hand].weapAnim >> 10) & 3) + 1) & 3);
        ps->weapState[hand].weapAnim = (anim & 0x3FF) | (int32_t)(seq << 10);
    }
}

static void take_empty_auto_weapon(const pm319_env_t *env, pm319_ps_t *ps, int old_w)
{
    const pm319_weapdef_t *def;
    if (old_w == 0 || !pm319_has_weapon(env, old_w, ps))
        return;
    def = pm319_env_def(env, old_w);
    if (pm319_def_u8(def, 3812) != 0 &&
        pm319_get_clip_total(env, old_w, ps) == 0 &&
        pm319_get_ammo_count(env, old_w, ps) == 0 &&
        pm319_def_u8(def, 3835) == 0) {
        pm319_take_weapon(env, ps, old_w);
    }
}

void pm319_check_weapon_out_of_ammo_event(const pm319_env_t *env, pm319_ps_t *ps)
{
    int w = ps->weapon;
    const pm319_weapdef_t *def = pm319_env_def(env, w);
    if (pm319_def_u8(def, DEF319_OFF_NO_CLIP) == 0 &&
        pm319_is_clip_empty(env, ps) &&
        pm319_get_ammo_count(env, w, ps) == 0 &&
        pm319_def_u8(def, 3835) == 0) {
        pm319_add_event(ps, 19, 0);
    }
}

static void sync_dual_ammo_on_raise(const pm319_env_t *env, pm319_ps_t *ps, int old_w, int new_w)
{
    const pm319_weapdef_t *def = pm319_env_def(env, new_w);
    pm319_sync_chambered_on_switch(env, ps, old_w, new_w);
    if (pm319_def_u8(def, DEF319_OFF_AKIMBO) != 0) {
        /* 3.19 sub_424400 unconditionally calls sub_42C5D0 (split_clip_dual) on every akimbo raise to support
         * single<->dual transforming alt-mode weapons sharing one clipIndex, which also re-balances independent
         * left/right magazines across ordinary weapon swaps (forcing both guns to reload after firing only one).
         * Only split when switching from a single-wield mode on the same clipIndex, when ammoPerShot > 1 or a
         * remainder is pending, or when hand 0 exceeds single-hand clip capacity (an unsplit merged clip). */
        int32_t new_clip = pm319_def_i32(def, DEF319_OFF_CLIP_INDEX);
        int32_t old_clip = old_w ? pm319_def_i32(pm319_env_def(env, old_w), DEF319_OFF_CLIP_INDEX) : -1;
        int old_single_shared = (old_w != 0 && old_clip == new_clip &&
                                 pm319_def_u8(pm319_env_def(env, old_w), DEF319_OFF_AKIMBO) == 0);
        int32_t step = pm319_def_i32(def, 2060);
        pm319_clip_t *c = pm319_get_clip_slot(ps, new_clip);
        int max_c = pm319_clip_size(env, new_w, ps);
        if (old_single_shared || step > 1 || pm319_rd_i32(ps->raw, 1352) > 0 ||
            (c && max_c > 0 && c->ammo[0] > max_c)) {
            pm319_split_clip_dual(env, ps, &new_w, (const uint32_t *)&old_w);
        }
    } else {
        pm319_merge_clip_single(env, ps, &new_w, (const uint32_t *)&old_w);
    }
}

static int can_dive_divein_check(pm319_env_t *env, pm319_pmove_t *pm)
{
    const pm319_ps_t *ps = pm->ps;
    uint32_t pf = ps->pm_flags;
    if ((pf & 0x1000000u) != 0) {
        pm319_add_event((pm319_ps_t *)ps, 16, 0);
        return 0;
    }
    if ((pf & 1u) != 0) {
        pm319_add_event((pm319_ps_t *)ps, 16, 2);
        return 0;
    }
    if ((pf & 4u) != 0) {
        pm319_add_event((pm319_ps_t *)ps, 16, 3);
        return 0;
    }
    if (ps->groundEntityNum == 2047) {
        pm319_add_event((pm319_ps_t *)ps, 16, 4);
        return 0;
    }
    (void)env;
    /* Note: 425B60 (pm319_check_dive_collision) returns 0 on server (handler_trace returns 0) */
    pm319_add_event((pm319_ps_t *)ps, 16, 1);
    return 0;
}

void pm319_begin_weapon_change(pm319_env_t *env, pm319_pmove_t *pm, int new_weap, int quick, pm319_pml_t *pml)
{
    pm319_ps_t *ps = pm->ps;
    const pm319_weapdef_t *new_def;
    const pm319_weapdef_t *old_def;
    int old_weap, is_special_new, is_special_old, is_alt, no_drop_anim = 0;
    int32_t st;

    if (new_weap != 0 && env->dvars.d32A78C0 == 0 && !pm319_get_weap_record(env, new_weap, ps))
        return;

    st = ps->weapState[0].weaponState;
    if (st == 3 || st == 4 || st == 5)
        return;

    new_def = pm319_env_def(env, new_weap);
    if (pm319_def_u8(new_def, 3816) != 0 && pm319_get_total_ammo(env, ps, new_weap) == 0)
        return;

    old_weap = ps->weapon;
    is_special_new = pm319_get_weap_switch_type(env, new_weap);
    if (is_special_new == 0) {
        if (old_weap != 0 && pm319_has_weapon(env, old_weap, ps) && ps->throwbackGrenadeTimeLeft <= 0)
            no_drop_anim = 0;
        else
            no_drop_anim = 1;
        no_drop_anim |= (int)(ps->weapFlags & 0x10000u);
    }

    /* MW2 quick-drop class hook: CheyTac -> TMP/G18/PP2000 */
    if (new_weap != 0 && BG_WeaponSwitchQuickClass(new_weap, pm319_def_i32(new_def, DEF319_OFF_WEAP_CLASS) == 5))
        quick = 1;

    if ((ps->other_flags & 0x80000u) != 0)
        quick = 0;

    if (st == 8 || st == 10 || st == 12 || st == 11 || st == 9)
        pm319_add_event(ps, 2, (uint32_t)st);

    if (pm319_def_i32(new_def, DEF319_OFF_WEAP_TYPE) == 3)
        ps->weapFlags |= 0x1000u;
    else
        ps->weapFlags &= ~0x1000u;

    ps->weapState[0].weaponDelay = 0;
    ps->weapState[1].weaponDelay = 0;
    pm319_wr_i32(ps->raw, 1724, 0);
    pm319_wr_i32(ps->raw, 1728, 0);
    pm319_wr_u8(ps->raw, 1732, 0);

    old_def = pm319_env_def(env, old_weap);
    if ((uint32_t)(pm319_def_i32(old_def, DEF319_OFF_FIRE_TYPE) - 4) <= 2u ||
        (uint32_t)(pm319_def_i32(new_def, DEF319_OFF_FIRE_TYPE) - 4) <= 2u) {
        pm319_clear_heat_latch(ps, 0);
    }

    if (no_drop_anim != 0) {
        int new_st = quick ? 4 : 3;
        ps->weapState[0].weaponTime = 0;
        ps->weapState[0].weaponState = new_st;
        if (ps->dualActive == 1) {
            ps->weapState[1].weaponTime = 0;
            ps->weapState[1].weaponState = new_st;
        }
        ps->throwbackGrenadeTimeLeft = 0;
        if ((ps->pm_flags & 1u) != 0)
            ps->pm_flags |= 0x200u;
        return;
    }

    is_alt = pm319_check_alt_switch(env, old_weap, new_weap, ps);
    is_special_old = pm319_get_weap_switch_type(env, old_weap);
    if (is_alt && is_special_new && !is_special_old)
        pm319_wr_f32(ps->raw, 15220, ps->viewangles[1]);

    ps->throwbackGrenadeTimeLeft = 0;
    pm319_add_event(ps, 35, (uint32_t)new_weap);
    if (!is_alt) {
        pm319_add_event(ps, 33, 0);
        if ((ps->pm_flags & 0x4000u) == 0) {
            int max_h = pm319_max_hand_held(env, ps);
            int h;
            for (h = 0; h <= max_h; ++h) {
                int anim = pm319_is_clip_empty_hand(env, h, ps) ? 24 : (quick ? 22 : 11);
                pm319_start_weap_anim(anim, ps, h);
            }
        }
        if ((ps->pm_flags & 4u) == 0) {
            pm319_update_anim_conditions(env, 0, pm);
            pm319_anim_script_event(env, ps, 6, 0, 1, &pml->weaponUpdateFlags);
        }
    } else {
        pm319_add_event(ps, 34, 0);
        pm319_start_weap_anim_both(ps, 20);
        if (is_special_new) {
            pm319_update_anim_conditions(env, 0, pm);
            pm319_anim_script_event(env, ps, 38, 0, 1, &pml->weaponUpdateFlags);
            pm319_add_event(ps, 183, 0);
        }
    }

    if (is_special_old && !is_special_new) {
        pm319_add_event(ps, 12, 0);
        pm319_update_anim_conditions(env, 0, pm);
        pm319_anim_script_event(env, ps, 39, 0, 1, &pml->weaponUpdateFlags);
        pm319_add_event(ps, 184, 0);
    }

    ps->weapState[0].weaponState = is_alt ? 5 : (quick ? 4 : 3);
    if (ps->dualActive == 1)
        ps->weapState[1].weaponState = ps->weapState[0].weaponState;
    if ((ps->pm_flags & 1u) != 0)
        ps->pm_flags |= 0x200u;

    {
        int max_h = pm319_max_hand_held(env, ps);
        int h;
        for (h = 0; h <= max_h; ++h) {
            int32_t drop_t;
            if (is_alt)
                drop_t = pm319_def_i32(old_def, 2196);
            else if (quick)
                drop_t = pm319_def_i32(old_def, 2200);
            else if (pm319_is_clip_empty_hand(env, h, ps))
                drop_t = pm319_def_i32(old_def, 2216);
            else
                drop_t = pm319_def_i32(old_def, 2188);
            ps->weapState[h].weaponTime = drop_t;
        }
    }
}

void pm319_begin_weapon_raise(pm319_env_t *env, pm319_pmove_t *pm, int prev_state, pm319_pml_t *pml)
{
    pm319_ps_t *ps = pm->ps;
    uint32_t pf = ps->pm_flags;
    uint16_t req_w = pm->cmd.weapon;
    uint16_t req_w2;
    int old_w, anim, raise_t, max_h, h, is_alt_state, raise_event = 0;
    int never_used;
    pm319_weaprec_t *rec;
    const pm319_weapdef_t *def;
    float spread;

    if (pm319_is_mantle_active(ps) || (pf & 8u) != 0 ||
        (env->dvars.d32A78C0 == 0 && !pm319_get_weap_record(env, req_w, ps)) ||
        (int8_t)(ps->weapFlags & 0xFFu) < 0 ||
        ((ps->eFlags & 0x100000u) != 0 && (ps->other_flags & 0x400000u) == 0) ||
        req_w >= (uint16_t)(PM319_MAX_WEAPONS) ||
        (env->dvars.d32A78C0 == 0 && !pm319_get_weap_record(env, req_w, ps))) {
        req_w = 0;
    }

    req_w2 = req_w ? pm->cmd.weapon2 : 0;
    if (req_w2 >= (uint16_t)(PM319_MAX_WEAPONS) ||
        (env->dvars.d32A78C0 == 0 && !pm319_get_weap_record(env, req_w2, ps))) {
        req_w2 = 0;
    }

    old_w = ps->weapon;
    ps->weapon = req_w;
    ps->weapon2 = req_w2;
    ps->weapState[0].weaponFireLatch = 0;
    ps->weapState[1].weaponFireLatch = 0;
    if (pm319_def_i32(pm319_env_def(env, req_w), DEF319_OFF_INVENTORY_TYPE) == 3 && req_w2 == 0)
        ps->weapon = 0;

    rec = pm319_get_weap_record2(env, ps->weapon, ps);
    if (!rec)
        return;

    sync_dual_ammo_on_raise(env, ps, old_w, req_w);
    {
        pm319_weaprec_t *r0 = pm319_get_weap_record(env, req_w, ps);
        const pm319_weapdef_t *d0 = pm319_env_def(env, req_w);
        ps->dualActive = (r0 && req_w > 0 && req_w < PM319_MAX_WEAPONS && env->defs[req_w] &&
                          r0->flags[1] != 0 && pm319_def_u8(d0, DEF319_OFF_AKIMBO) != 0) ? 1 : 0;
    }
    {
        pm319_weaprec_t *r1 = pm319_get_weap_record(env, ps->weapon, ps);
        never_used = (r1 == NULL || r1->flags[0] == 0);
    }
    rec->flags[0] = 1;
    def = pm319_env_def(env, ps->weapon);
    is_alt_state = (prev_state == 5);

    if (prev_state == 5) {
        int has_alt_anim = (ps->dualActive == 1 && *pm319_def_str(def, DEF319_OFF_ANIMS_LEFT) != 0)
                           ? (*pm319_def_str(def, 460) != 0)
                           : (*pm319_def_str(def, 212) != 0);
        raise_t = pm319_def_i32(def, 3724);
        if (has_alt_anim) {
            if (pm319_def_u8(def, 3861) == 0) {
                if (pm319_is_clip_empty_hand(env, 0, ps))
                    raise_t = pm319_def_i32(def, 3728);
            } else {
                const pm319_weapdef_t *alt_d = NULL;
                if (pm319_def_i32(def, DEF319_OFF_INVENTORY_TYPE) == 3) {
                    alt_d = def;
                } else {
                    int32_t alt_idx = pm319_def_i32(def, DEF319_OFF_ALT_WEAPON_INDEX);
                    if (alt_idx != 0)
                        alt_d = pm319_env_def(env, alt_idx);
                }
                if (alt_d && pm319_get_clip_ammo(env, (int)(alt_d == def ? ps->weapon : pm319_def_i32(def, DEF319_OFF_ALT_WEAPON_INDEX)), ps, 0) == 0)
                    raise_t = pm319_def_i32(alt_d, 3728);
            }
        }
        spread = ps->aimSpreadScale >= 128.0f ? ps->aimSpreadScale : 128.0f;
        anim = 21;
    } else {
        spread = 255.0f;
        if (pm319_is_clip_empty_hand(env, 0, ps)) {
            anim = 25;
            raise_t = pm319_def_i32(def, 2212);
        } else if (never_used) {
            anim = 13;
            if ((ps->other_flags & 0x80000u) != 0 && pm319_weap_has_anim(env, ps->weapon, 19, ps, 0))
                raise_t = pm319_def_i32(def, 2208);
            else
                raise_t = pm319_def_i32(def, 3764);
        } else if (prev_state == 4) {
            anim = 23;
            raise_t = pm319_def_i32(def, 2204);
        } else {
            anim = 12;
            if ((ps->other_flags & 0x80000u) != 0 && pm319_weap_has_anim(env, ps->weapon, 19, ps, 0))
                raise_t = pm319_def_i32(def, 2208);
            else
                raise_t = pm319_def_i32(def, 2192);
        }
        if (old_w != 0) {
            pm319_add_event(ps, never_used ? 32 : 31, 0);
            raise_event = 1;
        }
    }

    ps->weapState[0].weaponState = 0;
    ps->weapState[1].weaponState = 0;
    max_h = pm319_max_hand_held(env, ps);
    for (h = 0; h <= max_h; ++h)
        set_raise_hand_state(ps, anim, h, raise_t, spread, is_alt_state);

    {
        uint32_t *cs = (uint32_t *)(env->level_state + 717648 + 1104 * ps->clientNum);
        int32_t wt = pm319_def_i32(def, 1412);
        int32_t wc = pm319_def_i32(def, DEF319_OFF_WEAP_CLASS);
        cs[187] = 0; cs[188] = 0;
        cs[(wt >> 5) + 187] |= 1u << (wt & 0x1F);
        cs[217] = 0; cs[218] = 0;
        cs[(wt >> 5) + 217] |= 1u << (wt & 0x1F);
        cs[189] = 0; cs[190] = 0;
        cs[(wc >> 5) + 189] |= 1u << (wc & 0x1F);
    }
    if (raise_event) {
        if (pm319_def_i32(def, 1412) == env->dvars.turretAds * 0 + 0 && 0) /* 19784AC is 0 on server */
            pm319_anim_script_event(env, ps, 7, 1, 1, &pml->weaponUpdateFlags);
        else
            pm319_anim_script_event(env, ps, 7, 0, 0, &pml->weaponUpdateFlags);
    }
    take_empty_auto_weapon(env, ps, old_w);
}

void pm319_check_for_change_weapon(pm319_env_t *env, pm319_pmove_t *pm, pm319_pml_t *pml)
{
    pm319_ps_t *ps = pm->ps;
    int32_t st = ps->weapState[0].weaponState;
    int cur_w = ps->weapon;
    uint16_t req_w = pm->cmd.weapon;

    if (st == 13 || st == 14 || st == 15 ||
        (st >= 16 && st <= 21) ||
        (st >= 31 && st <= 33) ||
        st == 29 || st == 30 ||
        (pm319_get_weap_switch_type(env, cur_w) && st == 2) ||
        (ps->weapState[0].weaponTime != 0 && st != 8 && st != 10 && st != 12 && st != 11 && st != 9 && st != 7 &&
         (st == 6 || ps->weapState[0].weaponDelay != 0))) {
        return;
    }

    if (pm319_is_mantle_active(ps) || (ps->pm_flags & 8u) != 0) {
        if (cur_w != 0)
            pm319_begin_weapon_change(env, pm, 0, 1, pml);
        return;
    }

    if ((int8_t)(ps->weapFlags & 0xFFu) < 0) {
        if (cur_w != 0)
            pm319_begin_weapon_change(env, pm, 0, 0, pml);
        return;
    }

    if ((ps->eFlags & 0x100000u) != 0 && (ps->other_flags & 0x400000u) == 0) {
        if (cur_w != 0)
            pm319_begin_weapon_change(env, pm, 0, 0, pml);
        return;
    }

    if (cur_w != (int)req_w) {
        int allow_zero = ((ps->pm_flags & 0xC00u) != 0) || (cur_w == 0) || (pm->cmd.serverTime - ps->respawnTime > 200);
        if (req_w != 0 || allow_zero) {
            if (req_w == 0 ||
                (pm319_is_valid_weapon(env, req_w, ps) &&
                 (!pm319_get_weap_switch_type(env, req_w) || can_dive_divein_check(env, pm)))) {
                pm319_begin_weapon_change(env, pm, req_w, (ps->mantleFlags & 0x10u) != 0, pml);
                return;
            }
        }
    }

    cur_w = ps->weapon;
    if (cur_w == (int)req_w && (st == 3 || st == 4 || st == 5)) {
        int32_t rem = ps->weapState[0].weaponTime;
        if (BG_LegacyDoubleTapEnabled() == 1) {
            int i;
            ps->weapFlags &= ~2u;
            ps->pm_flags &= ~0x200u;
            for (i = 0; i <= pm319_max_hand_held(env, ps); ++i) {
                ps->weapState[i].weaponTime = 0;
                ps->weapState[i].weaponDelay = 0;
                ps->weapState[i].weaponState = 0;
                /* 3.19 sub_58DC50 blends anim 1 over 0.5 s; anim 2 is the 0.0 s instant-cut
                 * force-idle matching IW3/IW4 WEAP_ANIM_FORCE_IDLE on double-tap cancel. */
                pm319_start_weap_anim(2, ps, i);
            }
            rem = 0;
        } else {
            pm319_begin_weapon_raise(env, pm, st, pml);
        }
        if (rem > 1) {
            int i;
            for (i = 0; i <= pm319_max_hand_held(env, ps); ++i)
                pm319_start_weap_anim(1, ps, i);
        }
    } else if (cur_w != 0 && !pm319_has_weapon(env, cur_w, ps)) {
        pm319_begin_weapon_change(env, pm, 0, 0, pml);
    }
}
