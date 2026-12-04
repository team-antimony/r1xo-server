/* CoD Online 3.19.26.22 PM_Weapon internal module interface.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef PM319_INTERNAL_H
#define PM319_INTERNAL_H

#include "pm319_defs.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef __cplusplus
extern "C" {
#endif

/* External hooks preserved across the refactor */
int  BG_LegacyAnimsEnabled(void);
int  BG_LegacyDoubleTapEnabled(void);
int  BG_WeaponSwitchQuickClass(int weapon, int pistol319);
int  CODOL_TurretAdsAllowed(void);

static inline void pm319_set_error(pm319_ctx_t *ctx, int code, const char *fmt)
{
    ctx->error = 1;
    snprintf(ctx->error_msg, sizeof(ctx->error_msg), "Com_Error(%d, %s)", code, fmt ? fmt : "");
}

static inline void pm319_add_event(pm319_ps_t *ps, int event, uint32_t parm)
{
    uint32_t seq = ps->eventSequence & 3u;
    ps->events[seq].event = event;
    ps->events[seq].parm = parm;
    ps->eventSequence = (uint8_t)(ps->eventSequence + 1u);
}

static inline int pm319_active_weapon(const pm319_ps_t *ps)
{
    return (ps->weapFlags & 2u) ? ps->offHandIndex : ps->weapon;
}

/* ---- pm319_util.c ---- */
int     pm319_ability_lookup(int *slot_out, int ability_id);                                    /* 0x404100 */
double  pm319_ability_val(int ability_id, const pm319_ps_t *ps);                                /* 0x4041C0 */
double  pm319_fabsf_d(float x);                                                                 /* 0x4042C0 */
double  pm319_sqrtf_d(float x);                                                                 /* 0x4042E0 */
double  pm319_clamp_range(float a, float b, float c);                                           /* 0x404340 */
double  pm319_angle_delta(float a, float b);                                                    /* 0x4043A0 */
void    pm319_vec3_ma(const float *v, float s, const float *b, float *out);                     /* 0x4044D0 */
void    pm319_vec3_len_noop(const float *v);                                                    /* 0x404540 */
int     pm319_get_ammo_count(const pm319_env_t *env, int weapon, const pm319_ps_t *ps);         /* 0x404670 */
int     pm319_has_overheat_weapon(const pm319_env_t *env, const pm319_ps_t *ps);                /* 0x4046C0 */

int     pm319_anim_script_event_timed(const pm319_env_t *env, pm319_ps_t *ps, int event,
                                      int is_continue, int force, uint32_t *rand_seed, int dur); /* 0x407E10 / 0x407D90 */
int     pm319_anim_script_event(const pm319_env_t *env, pm319_ps_t *ps, int event,
                                int is_continue, int force, uint32_t *rand_seed);               /* 0x407E10 */
int     pm319_anim_find_move(const pm319_env_t *env, int event, int unused, const pm319_ps_t *ps); /* 0x407BB0 */
int     pm319_anim_is_looping(const pm319_env_t *env, const pm319_ps_t *ps, int anim, int idx); /* 0x407D10 */
void    pm319_update_anim_conditions(pm319_env_t *env, int fallback_weap, const pm319_pmove_t *pm); /* 0x407EA0 */
int     pm319_anim_has_notetrack_flag(const pm319_env_t *env, pm319_ctx_t *ctx, int16_t anim);  /* 0x408210 */

double  pm319_min_f(float a, float b);                                                          /* 0x40B540 */
double  pm319_vec3_norm_inplace(float *v);                                                      /* 0x40B5C0 */
int     pm319_is_mantle_up(const pm319_env_t *env, const pm319_ps_t *ps);                       /* 0x40B920 */
void    pm319_vec3_scale(const float *in, float s, float *out);                                 /* 0x40C120 */
double  pm319_viewheight_stand(const pm319_ps_t *ps);                                           /* 0x40C180 */
int     pm319_check_stand_height(const pm319_ps_t *ps, const float *v, float *out);             /* 0x40C1D0 */
int     pm319_is_standing_high(const pm319_ps_t *ps);                                           /* 0x40C2C0 */
void    pm319_adjust_fall_vel(pm319_ps_t *ps);                                                  /* 0x40C400 */

int     pm319_is_mantle_active(const pm319_ps_t *ps);                                           /* 0x40DF80 */
pm319_weaprec_t *pm319_get_weap_record(const pm319_env_t *env, int weapon, pm319_ps_t *ps);     /* 0x40E140 */
int     pm319_has_weapon(const pm319_env_t *env, int weapon, pm319_ps_t *ps);                   /* 0x40E190 */
void    pm319_vec3_lerp(float *out, const float *a, const float *b, float t);                   /* 0x40E1C0 */
void    pm319_vec3_madd_proj(const float *a, const float *b, float *out);                       /* 0x413F90 */
void    pm319_vec3_clip_slope(const float *n, const float *v, float *out);                      /* 0x414010 */
int     pm319_stance_index(const pm319_ps_t *ps);                                               /* 0x414120 */
int     pm319_is_coop_allowed(const pm319_env_t *env, const pm319_pmove_t *pm);                 /* 0x418A80 */
int     pm319_is_mode_allow_drop(const pm319_env_t *env);                                       /* 0x4219B0 */

pm319_weaprec_t *pm319_get_weap_record2(const pm319_env_t *env, int weapon, pm319_ps_t *ps);    /* 0x4219F0 */
int     pm319_get_clip_total_def(const pm319_weapdef_t *def, const pm319_ps_t *ps);             /* 0x421A40 */
int     pm319_get_clip_ammo(const pm319_env_t *env, int weapon, const pm319_ps_t *ps, int hand); /* 0x421A70 */
int     pm319_get_clip_total(const pm319_env_t *env, int weapon, const pm319_ps_t *ps);         /* 0x421AB0 */
int     pm319_can_switch_with_ammo(const pm319_env_t *env, int weapon, const pm319_ps_t *ps);   /* 0x421AF0 */
void    pm319_start_weap_anim(int anim, pm319_ps_t *ps, int hand);                              /* 0x421B40 */
void    pm319_start_weap_anim_both(pm319_ps_t *ps, int anim);                                   /* 0x421B90 */

void    pm319_clear_heat_latch(pm319_ps_t *ps, int hand);                                       /* 0x422370 */
int     pm319_clip_remaining_to_max(const pm319_env_t *env, int weapon, const pm319_ps_t *ps, int hand); /* 0x4223C0 */
void    pm319_overheat_weapon(const pm319_env_t *env, pm319_ctx_t *ctx, pm319_pmove_t *pm,
                              int hand, uint8_t unused, pm319_pml_t *pml);                      /* 0x422410 */
int     pm319_can_cool_overheat(const pm319_env_t *env, int hand, const pm319_pmove_t *pm, int weapon); /* 0x422510 */
int     pm319_can_fire_hand(const pm319_env_t *env, int weapon, int hand, const pm319_ps_t *ps); /* 0x4225E0 */

void    pm319_save_old_anims(const pm319_pmove_t *pm, int *out_arr, int16_t torso_w, int16_t legs_w); /* 0x42BEA0 */
int     pm319_get_max_ammo_for_weapon(const pm319_env_t *env, int weapon, const pm319_ps_t *ps); /* 0x42BF80 */
int     pm319_get_total_ammo(const pm319_env_t *env, pm319_ps_t *ps, int weapon);               /* 0x42C040 */
int     pm319_get_max_ammo(const pm319_env_t *env, const pm319_ps_t *ps, int weapon);           /* 0x42C0E0 */
int     pm319_get_ammo_across_group(const pm319_env_t *env, int weapon, const pm319_ps_t *ps);  /* 0x42C380 */
pm319_clip_t *pm319_get_clip_slot(pm319_ps_t *ps, int clip_index);                              /* 0x42C4C0 */
void    pm319_consume_clip_ammo(const pm319_env_t *env, int weapon, pm319_ps_t *ps, int amount, int hand); /* 0x42C510 */
int     pm319_ammo_per_shot(const pm319_env_t *env, const pm319_ps_t *ps);                      /* 0x42C5B0 */
int     pm319_split_clip_dual(const pm319_env_t *env, pm319_ps_t *ps, const int *weap, const uint32_t *extra); /* 0x42C5D0 */
int     pm319_merge_clip_single(const pm319_env_t *env, pm319_ps_t *ps, const int *weap, const uint32_t *extra); /* 0x42C6B0 */
int     pm319_is_clip_empty_hand(const pm319_env_t *env, int hand, const pm319_ps_t *ps);       /* 0x42C730 */
int     pm319_is_clip_empty(const pm319_env_t *env, const pm319_ps_t *ps);                      /* 0x42C790 */
void    pm319_add_ammo_to_clip(const pm319_env_t *env, pm319_ps_t *ps, int hand, int amount);   /* 0x42C7E0 */
void    pm319_reload_clip(const pm319_env_t *env, pm319_ps_t *ps, int hand);                    /* 0x42C870 */

int     pm319_weap_has_anim(const pm319_env_t *env, int weapon, int anim_slot, const pm319_ps_t *ps, int hand); /* 0x4328C0 */
int     pm319_is_scoped_ads(const pm319_env_t *env, const pm319_ps_t *ps);                      /* 0x432920 */
int     pm319_is_scoped_ads_not_binoc(const pm319_env_t *env, const pm319_ps_t *ps);            /* 0x432960 */
int     pm319_is_valid_weapon(const pm319_env_t *env, unsigned weapon, pm319_ps_t *ps);         /* 0x432A30 */
void    pm319_take_weapon_single(const pm319_env_t *env, int weapon, pm319_ps_t *ps);           /* 0x432A80 */
int     pm319_take_weapon(const pm319_env_t *env, pm319_ps_t *ps, int weapon);                  /* 0x432B30 */
int     pm319_clip_size(const pm319_env_t *env, int weapon, const pm319_ps_t *ps);              /* 0x432E90 */
int     pm319_sync_chambered_on_switch(const pm319_env_t *env, pm319_ps_t *ps, int old_w, int new_w); /* 0x432F70 */
int     pm319_max_hand_active(const pm319_env_t *env, pm319_ps_t *ps);                          /* 0x432FE0 */
int     pm319_max_hand_held(const pm319_env_t *env, pm319_ps_t *ps);                            /* 0x433030 */
void    pm319_set_reserve_ammo(int ammo_index, pm319_ps_t *ps, int amount);                     /* 0x4331A0 */
void    pm319_add_reserve_ammo(int ammo_index, pm319_ps_t *ps, int delta);                      /* 0x433200 */
int     pm319_scaled_fire_time(const pm319_env_t *env, int weapon, int shots);                  /* 0x433360 */
int     pm319_has_special_alt(const pm319_env_t *env, int weapon);                              /* 0x4287A0 */

/* ---- pm319_ads.c ---- */
int     pm319_is_ads_allowed(const pm319_env_t *env, pm319_ps_t *ps);                           /* 0x421C60 */
void    pm319_exit_ads(pm319_ps_t *ps);                                                         /* 0x422070 */
void    pm319_update_ads_spread_init(const pm319_env_t *env, const pm319_pml_t *pml, const pm319_pmove_t *pm); /* 0x4220B0 */
int     pm319_need_fire_release_on_ads_or_overheat(const pm319_env_t *env, int weapon, pm319_ps_t *ps,
                                                   const pm319_pmove_t *pm, int hand); /* 0x422980 */
void    pm319_update_spread_decay(const pm319_env_t *env, pm319_pmove_t *pm);                   /* 0x4221B0 */
void    pm319_update_ads_lerp(const pm319_env_t *env, pm319_pmove_t *pm, const pm319_pml_t *pml); /* 0x422A90 */
void    pm319_update_hold_breath(const pm319_env_t *env, pm319_pmove_t *pm, const pm319_pml_t *pml); /* 0x422D90 */

/* ---- pm319_sprint_move.c ---- */
void    pm319_check_sprint_weapon(const pm319_env_t *env, pm319_ctx_t *ctx, pm319_pmove_t *pm, pm319_pml_t *pml); /* 0x422670 */
int     BG_WeaponAllowed(const pm319_env_t *env, pm319_ps_t *ps);                         /* 0x42AED0 */
void    pm319_clear_dive_flag(const pm319_env_t *env, pm319_ps_t *ps);                          /* 0x42B490 */
void    pm319_reset_reload_finish_time(const pm319_env_t *env, pm319_pmove_t *pm);              /* 0x425440 */
int     BG_WeaponUpdateTimers(const pm319_env_t *env, pm319_pmove_t *pm, int hand, pm319_pml_t *pml); /* 0x4258E0 */
int     pm319_is_clash_hand_locked(const pm319_env_t *env, const pm319_pmove_t *pm);            /* 0x425740 */
int     pm319_update_ladder_or_mantle(const pm319_env_t *env, pm319_pmove_t *pm, const pm319_pml_t *pml); /* 0x42A0C0 */
void    BG_WeaponCheckForInspect(const pm319_env_t *env, pm319_pmove_t *pm);                     /* 0x42AA10 */
void    BG_WeaponUpdateNightVision(const pm319_env_t *env, pm319_pmove_t *pm);                            /* 0x42AE40 */
void    pm319_update_inspect(const pm319_env_t *env, pm319_pmove_t *pm);                        /* 0x428810 */
void    BG_WeaponBeginSprintLoop(const pm319_env_t *env, pm319_ps_t *ps, int hand);                     /* 0x42A4A0 */
void    BG_WeaponEndShieldDeploy(const pm319_env_t *env, pm319_ps_t *ps, int delayed);             /* 0x42A360 */
void    BG_WeaponProcessReservedState(const pm319_env_t *env, pm319_ps_t *ps, int hand);               /* 0x42A3B0 */
void    BG_WeaponBeginNightVisionLoop(const pm319_env_t *env, pm319_ps_t *ps, int hand);              /* 0x42AD40 */
void    BG_WeaponBeginSprintRaise(const pm319_env_t *env, pm319_ps_t *ps);                       /* 0x42A410 */
void    BG_WeaponDtpIn(const pm319_env_t *env, pm319_ps_t *ps);                            /* 0x42A5E0 */
void    BG_WeaponBeginNightVisionWear(const pm319_env_t *env, pm319_pmove_t *pm, pm319_pml_t *pml);      /* 0x42AC20 */
void    BG_WeaponBeginNightVisionRemove(const pm319_env_t *env, pm319_ps_t *ps);                         /* 0x42ADB0 */
void    BG_WeaponBeginSprintOut(const pm319_env_t *env, pm319_ps_t *ps);                         /* 0x42A510 */
void    pm319_update_shield_deploy(const pm319_env_t *env, pm319_pmove_t *pm);                  /* 0x42A1A0 */
void    pm319_update_riot_or_special(const pm319_env_t *env, pm319_pmove_t *pm);                /* 0x42A2A0 */
void    pm319_end_sprint_states(const pm319_env_t *env, pm319_ps_t *ps, int hand);              /* 0x4293E0 */
void    pm319_set_weap_anim_if_diff(int hand, int anim, pm319_ps_t *ps);                        /* 0x421C10 */
void    pm319_clear_weap_anim_and_state(int hand, pm319_ps_t *ps);                              /* 0x4233F0 */
int     pm319_is_riot_shield_or_knife(const pm319_env_t *env, const pm319_ps_t *ps);            /* 0x428650 */
int     pm319_is_turret_or_special_ads_off(const pm319_env_t *env, const pm319_ps_t *ps);       /* 0x4286E0 */
int     pm319_is_melee_only_weapon(const pm319_env_t *env, const pm319_ps_t *ps);               /* 0x428770 */
int     pm319_shield_deploy_try_start(pm319_env_t *env, const pm319_pmove_t *pm);               /* 0x428AC0 */
int     pm319_shield_deploy_tick(pm319_env_t *env, const pm319_pmove_t *pm, const pm319_pml_t *pml); /* 0x428B60 */
void    pm319_shield_melee_tick(pm319_env_t *env, const pm319_pmove_t *pm);                     /* 0x428C40 */
void    pm319_shield_clear_fire_bits(const pm319_env_t *env, int force, pm319_pmove_t *pm);     /* 0x428CD0 */
int     pm319_is_burst_or_auto_pending(const pm319_env_t *env, const pm319_weapdef_t *def, const pm319_ps_t *ps, int hand); /* 0x425360 */
int     pm319_can_fire_burst_continue(const pm319_env_t *env, const pm319_ps_t *ps, int hand);  /* 0x4253D0 */
int     pm319_is_clip_empty_or_bullet(const pm319_ps_t *ps, const pm319_weapdef_t *def, int hand); /* 0x4233B0 */

/* ---- pm319_switch.c ---- */
void    pm319_check_for_change_weapon(pm319_env_t *env, pm319_pmove_t *pm, pm319_pml_t *pml); /* 0x425EE0 */
void    pm319_begin_weapon_change(pm319_env_t *env, pm319_pmove_t *pm, int new_weap, int quick, pm319_pml_t *pml); /* 0x423CF0 */
void    pm319_begin_weapon_raise(pm319_env_t *env, pm319_pmove_t *pm, int prev_state, pm319_pml_t *pml); /* 0x424470 */
void    pm319_check_weapon_out_of_ammo_event(const pm319_env_t *env, pm319_ps_t *ps);           /* 0x424390 */
int     pm319_adjust_weap_time(const pm319_env_t *env, int hand, int ms, const pm319_ps_t *ps); /* 0x4254E0 */
int     pm319_check_alt_switch(const pm319_env_t *env, int new_w, int cur_w, const pm319_ps_t *ps); /* 0x423CB0 */
int     pm319_get_weap_switch_type(const pm319_env_t *env, int weapon);                         /* 0x4287E0 */

static inline uint32_t pm319_is_fire_button_for_hand(const pm319_env_t *env, int hand, int weapon, const pm319_ps_t *ps)
{
    const pm319_weapdef_t *def = pm319_env_def(env, weapon);
    if (pm319_def_i32(def, DEF319_OFF_WEAP_TYPE) == 1 && pm319_def_u8(def, 3835) != 0)
        return 0x100000u;
    if (ps->dualActive == 1)
        return hand != 0 ? 1u : 0x100000u;
    return hand != 0 ? 0x100000u : 1u;
}

/* ---- pm319_reload.c ---- */
void    pm319_check_for_reload(const pm319_env_t *env, pm319_pmove_t *pm, pm319_pml_t *pml); /* 0x425040 */
void    pm319_begin_reload(const pm319_env_t *env, pm319_ps_t *ps, uint32_t *seed, int hand); /* 0x423A80 */
void    pm319_reload_add_ammo_step(const pm319_env_t *env, pm319_pmove_t *pm, int hand, int do_transfer); /* 0x424CD0 */
void    pm319_reload_end_step(const pm319_env_t *env, pm319_pmove_t *pm, int hand, int do_transfer); /* 0x424E50 */
void    pm319_reload_finish_clear(const pm319_env_t *env, pm319_ps_t *ps, int hand, int do_transfer); /* 0x424FE0 */
int     pm319_check_for_rechamber(const pm319_env_t *env, pm319_ps_t *ps, int hand, const pm319_weapdef_t *def); /* 0x4237C0 */
int     pm319_reload_cancel(const pm319_env_t *env, pm319_ps_t *ps, int allow_cancel, int hand); /* 0x423440 */
void    pm319_finish_reload_anim(const pm319_env_t *env, pm319_ps_t *ps, int hand);             /* 0x4238C0 */
int     pm319_can_reload_hand(const pm319_env_t *env, pm319_ps_t *ps, int hand);                /* 0x424A40 */
int     pm319_can_fast_reload(const pm319_env_t *env, pm319_ps_t *ps);                          /* 0x4252E0 */

/* ---- pm319_fire.c ---- */
void    pm319_fire_weapon_hand(const pm319_env_t *env, pm319_pmove_t *pm, int delay_flag,
                               uint32_t *seed, int hand, int mode);                             /* 0x426BC0 */
void    pm319_fire_primary_hand0(const pm319_env_t *env, pm319_pmove_t *pm, int delay_flag, uint32_t *seed); /* 0x426FA0 */
void    pm319_fire_akimbo_alt(const pm319_env_t *env, int delay_flag, uint32_t *seed, pm319_pmove_t *pm); /* 0x427030 */
void    pm319_fire_secondary_trigger(const pm319_env_t *env, pm319_pmove_t *pm, int delay_flag, uint32_t *seed); /* 0x427080 */
int     pm319_check_fire_or_continue(const pm319_env_t *env, pm319_pmove_t *pm, int force, int hand); /* 0x4261A0 */
void    pm319_clear_other_flags_bit27(pm319_ps_t *ps);                                          /* 0x427190 */
int     pm319_has_melee_charge_anim(const pm319_env_t *env, const pm319_ps_t *ps);              /* 0x4270F0 */
int     pm319_has_melee_lunge_anim(const pm319_env_t *env, const pm319_ps_t *ps);               /* 0x427140 */
void    pm319_start_melee(pm319_env_t *env, pm319_pmove_t *pm, const pm319_pml_t *pml,
                          uint32_t *seed, int hand, int mode);                                  /* 0x427C20 */
void    pm319_check_fire_delay(const pm319_env_t *env, pm319_pmove_t *pm, int hand, pm319_pml_t *pml); /* 0x427290 */
void    pm319_check_rechamber_finish(const pm319_env_t *env, pm319_ps_t *ps, int hand);         /* 0x427470 */
void    pm319_fire_weapon_full(const pm319_env_t *env, pm319_pmove_t *pm, int hand, pm319_pml_t *pml); /* 0x4275E0 */
void    pm319_check_for_melee(pm319_env_t *env, pm319_pmove_t *pm, pm319_pml_t *pml);           /* 0x41BBD0 */
void    pm319_continue_melee(const pm319_env_t *env, pm319_pmove_t *pm, int hand);              /* 0x429B90 */
void    pm319_begin_melee(const pm319_env_t *env, pm319_pmove_t *pm, int hand);                 /* 0x429960 */
void    pm319_check_for_offhand(pm319_env_t *env, pm319_ctx_t *ctx, pm319_pmove_t *pm, pm319_pml_t *pml); /* 0x429E10 */
void    BG_WeaponCheckForSprint(pm319_env_t *env, pm319_pmove_t *pm, pm319_pml_t *pml);        /* 0x42A8F0 */
void    BG_WeaponCheckForDtp(pm319_env_t *env, pm319_pmove_t *pm, pm319_pml_t *pml);       /* 0x42ABA0 */
void    BG_WeaponDtpOut(const pm319_env_t *env, pm319_pmove_t *pm, int hand);            /* 0x42A6C0 */
void    BG_WeaponDtpLoop(const pm319_env_t *env, pm319_pmove_t *pm, int hand);           /* 0x42A7A0 */
void    pm319_update_offhand_cook(const pm319_env_t *env, pm319_pmove_t *pm, pm319_pml_t *pml); /* 0x41DF50 */

/* ---- pm319_weapon.c ---- */
void    BG_WeaponProcessState(const pm319_env_t *env, pm319_ctx_t *ctx, pm319_pmove_t *pm,
                             pm319_pml_t *pml, int delayed, int hand);                          /* 0x42AF70 */
void    BG_WeaponIntermission(const pm319_env_t *env, pm319_pmove_t *pm, pm319_pml_t *pml,
                                  int delayed, uint32_t *seed);                                 /* 0x428D40 */

#ifdef __cplusplus
}
#endif

#endif /* PM319_INTERNAL_H */
