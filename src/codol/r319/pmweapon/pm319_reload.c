/* CoD Online 3.19.26.22 PM_Weapon reload, segmented reload, ammo transfer, and rebolt-by-reload.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "pm319_internal.h"

static int get_reload_delay_time(const pm319_env_t *env, int hand, const pm319_ps_t *ps)
{
    int w = ps->weapon;
    const pm319_weapdef_t *def = pm319_env_def(env, w);
    int32_t st = ps->weapState[hand].weaponState;
    int32_t res = 0;

    if (st == 10 || st == 11) {
        int32_t loop_t = pm319_def_i32(def, 2180);
        if (loop_t != 0) {
            int32_t add_t = pm319_def_i32(def, 2176);
            if (loop_t < add_t)
                return loop_t;
            return add_t;
        }
        return 0;
    }

    if (pm319_is_clip_empty_or_bullet(ps, def, hand)) {
        pm319_weaprec_t *rec = pm319_get_weap_record(env, w, (pm319_ps_t *)ps);
        if (pm319_def_u8(def, 3805) != 0 && rec && rec->flags[2] != 0) {
            res = pm319_def_i32(def, 2172);
            if (res == 0 || res >= pm319_def_i32(def, 2156))
                return pm319_def_i32(def, 2156);
        } else {
            res = pm319_def_i32(def, 2168);
            if (res == 0 || res >= pm319_def_i32(def, 2152))
                return pm319_def_i32(def, 2152);
        }
    } else {
        pm319_weaprec_t *rec = pm319_get_weap_record(env, w, (pm319_ps_t *)ps);
        if (pm319_def_u8(def, 3805) != 0 && rec && rec->flags[2] != 0) {
            res = pm319_def_i32(def, 2164);
            if (res == 0 || res >= pm319_def_i32(def, 2144))
                return pm319_def_i32(def, 2144);
        } else {
            res = pm319_def_i32(def, 2160);
            if (res == 0 || res >= pm319_def_i32(def, 2140))
                res = pm319_def_i32(def, 2140);
            if (ps->weapFlags == 0x400000u)
                return (int)((float)((double)res * 0.8500000238418579) + 9.313225746154785e-10);
        }
    }
    return res;
}

int pm319_check_for_rechamber(const pm319_env_t *env, pm319_ps_t *ps, int hand, const pm319_weapdef_t *def)
{
    pm319_weaprec_t *rec = pm319_get_weap_record(env, ps->weapon, ps);
    if (!rec || rec->flags[3 + hand] == 0)
        return 0;
    /* MW2 rebolt-by-reload hook: 3.19 restricts rebolt to state 12; bg_legacyAnims=1 allows it from any state
     * only when iRechamberBoltTime (+2116) > 0 (otherwise update_reload_delay clamps weaponDelay to 1 ms,
     * causing a frame-1 instant swap on the 76 3.19 bolt-action weapons whose iRechamberBoltTime is 0). */
    if (BG_LegacyAnimsEnabled() == 1)
        return pm319_def_i32(def, 2116) > 0;
    if (pm319_def_u8(def, DEF319_OFF_SEGMENTED_RELOAD) != 0 || pm319_def_i32(def, DEF319_OFF_RECHAMBER_TIME) > 0)
        return ps->weapState[hand].weaponState == 12;
    return 1;
}

static void update_reload_delay(const pm319_env_t *env, int hand, pm319_ps_t *ps)
{
    int delay = get_reload_delay_time(env, hand, ps);
    const pm319_weapdef_t *def = pm319_env_def(env, ps->weapon);
    if (pm319_def_u8(def, 3804) != 0 && pm319_check_for_rechamber(env, ps, hand, def)) {
        int32_t rec_t;
        if (delay == 0)
            delay = ps->weapState[hand].weaponTime;
        rec_t = pm319_def_i32(def, 2116);
        if (rec_t < delay)
            delay = rec_t;
        if (delay == 0)
            delay = 1;
        ps->weapState[hand].weaponDelay = delay;
    } else if (delay != 0) {
        ps->weapState[hand].weaponDelay = delay;
    }
}

static int reload_ammo_transfer(const pm319_env_t *env, int hand, pm319_ps_t *ps)
{
    int w = ps->weapon;
    pm319_weaprec_t *rec = pm319_get_weap_record2(env, w, ps);
    const pm319_weapdef_t *def;
    int32_t st;
    if (!rec)
        return 0;
    def = pm319_env_def(env, w);
    if (pm319_def_u8(def, 3804) != 0 && pm319_check_for_rechamber(env, ps, hand, def)) {
        pm319_weaprec_t *r2 = pm319_get_weap_record2(env, w, ps);
        if (r2)
            r2->flags[3 + hand] = 0;
        pm319_add_event(ps, hand != 0 ? 49 : 46, 0);
        if ((uint32_t)(pm319_def_i32(def, DEF319_OFF_FIRE_TYPE) - 4) <= 2u)
            pm319_clear_heat_latch(ps, hand);
        st = ps->weapState[hand].weaponState;
        if (((st != 10 && st != 11) || pm319_def_i32(def, 2180) != 0) && st != 12) {
            if (ps->weapState[hand].weaponTime != 0) {
                int delay = get_reload_delay_time(env, hand, ps);
                int32_t rec_t = pm319_def_i32(def, 2116);
                int32_t rem;
                if (rec_t >= delay)
                    rec_t = 1;
                rem = delay - rec_t;
                if (rem >= 1) {
                    ps->weapState[hand].weaponDelay = rem;
                    ps->weapFlags &= ~0x400000u;
                    return 1;
                }
            }
            pm319_reload_clip(env, ps, hand);
            ps->weapFlags &= ~0x400000u;
        }
        return 1;
    }
    if (ps->weapState[hand].weaponState == 12)
        return 0;
    pm319_reload_clip(env, ps, hand);
    ps->weapFlags &= ~0x400000u;
    return 1;
}

static int reload_fire_btn_down(const pm319_env_t *env, int hand, const pm319_ps_t *ps, const pm319_pmove_t *pm)
{
    const pm319_weapdef_t *def = pm319_env_def(env, ps->weapon);
    uint32_t btn;
    if (pm319_def_i32(def, DEF319_OFF_WEAP_TYPE) == 1 && pm319_def_u8(def, 3835) != 0)
        return (pm->cmd.buttons & 0x100000u) != 0;
    if (ps->dualActive == 1)
        btn = hand != 0 ? 1u : 0x100000u;
    else
        btn = hand != 0 ? 0x100000u : 1u;
    return (btn & pm->cmd.buttons) != 0;
}

int pm319_reload_cancel(const pm319_env_t *env, pm319_ps_t *ps, int allow_cancel, int hand)
{
    int w = ps->weapon;
    const pm319_weapdef_t *def = pm319_env_def(env, w);
    pm319_weapstate_t *ws = &ps->weapState[hand];
    int32_t st = ws->weaponState;
    pm319_weaprec_t *rec;

    if ((st >= 16 && st <= 21) || (st >= 31 && st <= 33) || pm319_def_u8(def, 3804) == 0)
        return 0;
    rec = pm319_get_weap_record(env, w, ps);
    if (!rec || rec->flags[3 + hand] == 0) {
        if (ws->weaponState == 7 && ws->weaponTime == 0 && ws->weaponDelay == 0) {
            pm319_weaprec_t *r2 = pm319_get_weap_record2(env, w, ps);
            if (r2)
                r2->flags[3 + hand] = 0;
            pm319_clear_weap_anim_and_state(hand, ps);
        }
        return 0;
    }
    if (ws->weaponState == 7 && allow_cancel != 0) {
        pm319_add_event(ps, hand != 0 ? 49 : 46, 0);
        if (ws->weaponTime != 0)
            return 1;
    } else if (ws->weaponTime != 0) {
        if (st == 6 || st == 7 || st == 13 || st == 14 || st == 15 || ws->weaponDelay != 0)
            return 0;
    }
    if (ws->weaponState == 7) {
        pm319_weaprec_t *r2 = pm319_get_weap_record2(env, w, ps);
        if (r2)
            r2->flags[3 + hand] = 0;
        pm319_clear_weap_anim_and_state(hand, ps);
        return allow_cancel != 0;
    }
    if (ws->weaponState != 0)
        return 0;
    pm319_start_weap_anim(ps->fWeaponPosFrac <= 0.75f ? 5 : 8, ps, hand);
    ws->weaponState = 7;
    ws->weaponTime = (ps->dualActive == 1) ? pm319_def_i32(def, 2112) : pm319_def_i32(def, DEF319_OFF_RECHAMBER_TIME);
    {
        int32_t rt = pm319_def_i32(def, 2116);
        ws->weaponDelay = (rt != 0 && rt < ws->weaponTime) ? rt : 1;
    }
    pm319_add_event(ps, 45, 0);
    return 0;
}

void pm319_finish_reload_anim(const pm319_env_t *env, pm319_ps_t *ps, int hand)
{
    int w = ps->weapon;
    pm319_weaprec_t *rec = pm319_get_weap_record(env, w, ps);
    int flag2 = rec ? rec->flags[2] : 0;
    const pm319_weapdef_t *def = pm319_env_def(env, w);
    pm319_weapstate_t *ws = &ps->weapState[hand];
    int32_t t;
    if (pm319_def_u8(def, DEF319_OFF_NO_CLIP) != 0)
        return;
    if (pm319_is_clip_empty_or_bullet(ps, def, hand)) {
        if (pm319_def_u8(def, 3805) != 0 && flag2 != 0) {
            pm319_start_weap_anim(17, ps, hand);
            t = pm319_def_i32(def, 2156);
        } else {
            pm319_start_weap_anim(16, ps, hand);
            t = pm319_def_i32(def, 2152);
        }
        ws->weaponTime = t;
        pm319_add_event(ps, 26, 0);
    } else {
        if (pm319_def_u8(def, 3805) != 0 && flag2 != 0) {
            pm319_start_weap_anim(15, ps, hand);
            t = pm319_def_i32(def, 2144);
        } else {
            pm319_start_weap_anim(14, ps, hand);
            if (ps->weapFlags == 0x400000u)
                t = (int)((float)((double)pm319_def_i32(def, 2140) * 0.8500000238418579) + 9.313225746154785e-10);
            else
                t = pm319_def_i32(def, 2140);
        }
        ws->weaponTime = t;
        pm319_add_event(ps, 25, 0);
    }
    ws->weaponState = (ws->weaponState == 11) ? 9 : 8;
    update_reload_delay(env, hand, ps);
}

void pm319_begin_reload(const pm319_env_t *env, pm319_ps_t *ps, uint32_t *seed, int hand)
{
    int w = ps->weapon;
    const pm319_weapdef_t *def = pm319_env_def(env, w);
    pm319_weapstate_t *ws = &ps->weapState[hand];
    int32_t st = ws->weaponState;

    if ((st != 0 && st != 34 && st != 6 && st != 7 && (st < 23 || st > 25)) || w == 0)
        return;
    if (w >= PM319_MAX_WEAPONS)
        return;

    if (pm319_def_u8(def, 3812) == 0)
        pm319_anim_script_event(env, ps, 10, 0, 1, seed);

    ws->weaponShotCount = 0;
    if (pm319_def_u8(def, 3808) == 0)
        pm319_add_event(ps, 24, 0);
    pm319_add_event(ps, 29, 0);

    if ((uint32_t)(pm319_def_i32(def, DEF319_OFF_FIRE_TYPE) - 4) <= 2u)
        pm319_clear_heat_latch(ps, hand);
    if (pm319_def_i32(def, DEF319_OFF_FIRE_TYPE) == 10)
        ws->weaponFireLatch &= ~2;

    /* Composed table fallback: own def */
    if ((pm319_is_clip_empty_or_bullet(ps, def, hand) && pm319_def_u8(def, 3825) != 0) ||
        pm319_def_u8(def, DEF319_OFF_SEGMENTED_RELOAD) == 0 ||
        pm319_def_i32(def, 2176) == 0) {
        pm319_finish_reload_anim(env, ps, hand);
    } else {
        pm319_start_weap_anim(18, ps, hand);
        ws->weaponTime = pm319_def_i32(def, 2176);
        ws->weaponState = 10;
        pm319_add_event(ps, 27, 0);
        update_reload_delay(env, hand, ps);
    }
}

int pm319_can_reload_hand(const pm319_env_t *env, pm319_ps_t *ps, int hand)
{
    int w = ps->weapon;
    const pm319_weapdef_t *def = pm319_env_def(env, w);
    int cur = pm319_get_clip_ammo(env, w, ps, hand);
    int res = pm319_get_ammo_count(env, w, ps);
    int cap;
    if (w == pm319_rd_i32(ps->raw, 1356)) {
        int32_t rem = pm319_rd_i32(ps->raw, 1352);
        if (rem > 0)
            cur += rem;
    }
    if (res == 0)
        return 0;
    cap = pm319_clip_size(env, w, ps);
    if (cur >= cap)
        return 0;
    if (pm319_def_u8(def, 3823) == 0)
        return 1;
    {
        int32_t add = pm319_def_i32(def, 2564);
        if (add != 0 && add < cap)
            return (cap - cur >= add) ? 1 : 0;
    }
    return cur == 0;
}

void pm319_reload_add_ammo_step(const pm319_env_t *env, pm319_pmove_t *pm, int hand, int do_transfer)
{
    pm319_ps_t *ps = pm->ps;
    const pm319_weapdef_t *def = pm319_env_def(env, ps->weapon);
    pm319_weapstate_t *ws = &ps->weapState[hand];
    if (do_transfer != 0)
        reload_ammo_transfer(env, hand, ps);
    if (ws->weaponTime == 0) {
        if (pm319_def_u8(def, DEF319_OFF_SEGMENTED_RELOAD) != 0 && reload_fire_btn_down(env, hand, ps, pm))
            ws->weaponState = 11;
        if (ws->weaponState != 11 || pm319_get_clip_ammo(env, ps->weapon, ps, hand) == 0) {
            if (pm319_can_reload_hand(env, ps, hand)) {
                pm319_finish_reload_anim(env, ps, hand);
                return;
            }
        }
        if (pm319_def_i32(def, 2184) != 0) {
            ws->weaponState = 12;
            pm319_start_weap_anim(19, ps, hand);
            ws->weaponTime = pm319_def_i32(def, 2184);
            pm319_add_event(ps, 28, 0);
            if (BG_LegacyAnimsEnabled() == 1) {
                /* Match IW4 PM_Weapon_FinishReloadStart (0x578460): clear pending rechamber and leave
                 * weaponDelay = 0 so WEAPON_RELOAD_END runs its full duration with no mid-end fast-swap tick. */
                pm319_weaprec_t *r2 = pm319_get_weap_record2(env, ps->weapon, ps);
                if (r2)
                    r2->flags[3 + hand] = 0;
            } else {
                update_reload_delay(env, hand, ps);
            }
        } else {
            pm319_weaprec_t *r2 = pm319_get_weap_record2(env, ps->weapon, ps);
            if (r2)
                r2->flags[3 + hand] = 0;
            ws->weaponState = 0;
            pm319_start_weap_anim(0, ps, hand);
        }
    }
}

void pm319_reload_end_step(const pm319_env_t *env, pm319_pmove_t *pm, int hand, int do_transfer)
{
    pm319_ps_t *ps = pm->ps;
    const pm319_weapdef_t *def = pm319_env_def(env, ps->weapon);
    pm319_weapstate_t *ws = &ps->weapState[hand];
    if (do_transfer != 0) {
        reload_ammo_transfer(env, hand, ps);
        if (ws->weaponTime != 0)
            return;
    }
    if (ws->weaponTime == 0) {
        if (pm319_def_u8(def, DEF319_OFF_SEGMENTED_RELOAD) != 0 && reload_fire_btn_down(env, hand, ps, pm))
            ws->weaponState = 9;
        if ((uint32_t)(pm319_def_i32(def, DEF319_OFF_FIRE_TYPE) - 4) <= 2u)
            pm319_clear_heat_latch(ps, hand);
        if (pm319_def_u8(def, DEF319_OFF_SEGMENTED_RELOAD) != 0) {
            if (ws->weaponState != 9 && pm319_can_reload_hand(env, ps, hand)) {
                pm319_finish_reload_anim(env, ps, hand);
                return;
            }
            if (pm319_def_i32(def, 2184) != 0) {
                ws->weaponState = 12;
                pm319_start_weap_anim(19, ps, hand);
                ws->weaponTime = pm319_def_i32(def, 2184);
                pm319_add_event(ps, 28, 0);
                if (BG_LegacyAnimsEnabled() == 1) {
                    /* Match IW4 PM_Weapon_FinishReload (0x578592): clear pending rechamber, no state-12 delay. */
                    pm319_weaprec_t *r2 = pm319_get_weap_record2(env, ps->weapon, ps);
                    if (r2)
                        r2->flags[3 + hand] = 0;
                } else {
                    update_reload_delay(env, hand, ps);
                }
                return;
            }
        }
        {
            pm319_weaprec_t *r2 = pm319_get_weap_record2(env, ps->weapon, ps);
            if (r2)
                r2->flags[3 + hand] = 0;
        }
        ws->weaponState = 0;
        pm319_start_weap_anim(0, ps, hand);
    }
}

void pm319_reload_finish_clear(const pm319_env_t *env, pm319_ps_t *ps, int hand, int do_transfer)
{
    if (do_transfer != 0)
        reload_ammo_transfer(env, hand, ps);
    if (BG_LegacyAnimsEnabled() == 1 && ps->weapState[hand].weaponTime != 0)
        return;
    ps->weapState[hand].weaponState = 0;
    if (ps->pm_type < 8) {
        uint32_t seq = (uint32_t)((((ps->weapState[hand].weapAnim >> 10) & 3) + 1) & 3);
        ps->weapState[hand].weapAnim = (int32_t)(seq << 10);
    }
}

int pm319_can_fast_reload(const pm319_env_t *env, pm319_ps_t *ps)
{
    int w = ps->weapon;
    pm319_weaprec_t *rec = pm319_get_weap_record(env, w, ps);
    const pm319_weapdef_t *def;
    if (rec && rec->flags[2] != 0)
        return 0;
    def = pm319_env_def(env, w);
    return pm319_def_u8(def, 4119) != 0 &&
           pm319_def_i32(def, DEF319_OFF_WEAP_CLASS) != 4 &&
           pm319_def_u8(def, DEF319_OFF_SEGMENTED_RELOAD) == 0 &&
           pm319_def_u8(def, 3805) == 0 &&
           (pm319_def_i32(def, DEF319_OFF_INVENTORY_TYPE) != 3 ||
            pm319_def_i32(pm319_env_def(env, ps->weapon2), DEF319_OFF_WEAP_CLASS) != 4);
}

void pm319_check_for_reload(const pm319_env_t *env, pm319_pmove_t *pm, pm319_pml_t *pml)
{
    pm319_ps_t *ps = pm->ps;
    int32_t st = ps->weapState[0].weaponState;
    const pm319_weapdef_t *def = pm319_env_def(env, ps->weapon);
    int want_reload, h, max_h;

    if ((st >= 16 && st <= 21) || st == 13 || st == 14 || st == 15 ||
        (st >= 31 && st <= 33) || (ps->other_flags & 0x80000u) != 0) {
        return;
    }

    want_reload = (pm->cmd.buttons & 0x50u) != 0;
    if ((pm->cmd.buttons & 0x40u) != 0 && pm319_can_fast_reload(env, ps))
        ps->weapFlags |= 0x400000u;
    if ((ps->weapFlags & 1u) != 0) {
        ps->weapFlags &= ~1u;
        want_reload = 1;
    }

    max_h = pm319_max_hand_held(env, ps);
    for (h = 0; h <= max_h; ++h) {
        pm319_weapstate_t *ws = &ps->weapState[h];
        if (pm319_def_u8(def, DEF319_OFF_SEGMENTED_RELOAD) != 0) {
            int32_t hst = ws->weaponState;
            if (hst == 10 || hst == 8) {
                uint32_t btn = (uint32_t)pm319_is_fire_button_for_hand(env, h, ps->weapon, ps);
                if ((btn & pm->cmd.buttons) != 0 && (btn & pm->oldcmd.buttons) == 0) {
                    if (hst == 10 && pm319_def_i32(def, 2176) != 0) {
                        float frac = (float)((double)(pm319_def_i32(def, 2176) - ws->weaponTime) /
                                             (double)pm319_def_i32(def, 2176));
                        if (frac > 0.4000000059604645f)
                            ws->weaponState = 11;
                    } else if (hst == 8) {
                        ws->weaponState = 9;
                    }
                }
            }
        }
        switch (ws->weaponState) {
        case 1: case 2: case 3: case 4: case 5:
            return;
        case 8: case 9: case 10: case 11: case 12:
            if (pm->cmd.forwardmove != 0 || pm->cmd.rightmove != 0) {
                if (pm319_def_u8(def, 3812) == 0)
                    pm319_anim_script_event(env, ps, 10, 0, 1, &pml->weaponUpdateFlags);
            }
            break;
        default: {
            int do_reload = want_reload ? pm319_can_reload_hand(env, ps, h) : 0;
            if ((pm319_is_clip_empty_hand(env, h, ps) &&
                 pm319_get_ammo_count(env, ps->weapon, ps) != 0 &&
                 ws->weaponState != 6 &&
                 (ws->weaponState < 23 || ws->weaponState > 25 || (pm319_rd_u32(ps->raw, 1432) & 0x800u) != 0)) ||
                do_reload) {
                if (pm319_def_i32(def, DEF319_OFF_INVENTORY_TYPE) != 3 ||
                    pm319_get_ammo_count(env, ps->weapon, ps) + pm319_get_clip_total_def(def, ps) >= pm319_ammo_per_shot(env, ps)) {
                    pm319_begin_reload(env, ps, &pml->weaponUpdateFlags, h);
                }
            }
            break;
        }
        }
    }
}
