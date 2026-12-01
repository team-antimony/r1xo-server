/* CoD Online 3.19.26.22 PM_Weapon environment, definitions, and math helpers.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef PM319_DEFS_H
#define PM319_DEFS_H

#include "pm319_types.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    int         d2332;       /* 1974518: default 1 */
    int         d19745A0;    /* default 0 */
    int         d19759E0;    /* default 0 */
    int         d1975A04;    /* default 0 */
    int         thirdPerson; /* 1975A20: default 0 */
    float       f210;        /* 1975B6C: default 250.0f */
    int         b3356;       /* 1975B78: default 1 */
    int         d197823C;    /* default 0 */
    float       f168;        /* 1978294: default 110.0f */
    int         d32A78C0;    /* default 0 */
    int         turretAds;   /* 19782E8: synced from CODOL_TurretAdsAllowed() */
    const char *gametype;    /* Dvar_FindVar("g_gametype") */
} pm319_dvars_t;

typedef struct {
    int            initialized;
    pm319_weapdef_t *defs[PM319_MAX_WEAPONS];
    pm319_weapdef_t  empty_def;
    uint8_t        def_from_dump[PM319_MAX_WEAPONS];
    uint8_t        def_is_composed[PM319_MAX_WEAPONS];
    unsigned       defs_loaded;
    unsigned       defs_raw;
    unsigned       defs_zone;
    unsigned       composed_gen;
    float          clip_mult[PM319_MAX_WEAPONS];
    int32_t        clip_extra[PM319_MAX_WEAPONS * 3];
    uint8_t        level_state[0x100000];
    uint8_t        anim_table[0x30000];
    pm319_dvars_t  dvars;
    int            now_ms;
    char           att_dir[260];
    char           last_gametype[64];
    char           last_mapname[64];
    int            gamemode_set;
    char           last_error[160];
} pm319_env_t;

pm319_env_t *pm319_default_env(void);
void         pm319_env_init(pm319_env_t *env);
void         pm319_env_load_defs(pm319_env_t *env, const char *dir);
int          pm319_env_ensure_def(pm319_env_t *env, int id);
void         pm319_env_set_alt_link(pm319_env_t *env, int id, int link);
int          pm319_env_attach_slot_setting(pm319_env_t *env, unsigned weapon, unsigned offset);
void         pm319_env_set_game_mode(pm319_env_t *env, const char *gametype, const char *mapname);

static inline const pm319_weapdef_t *pm319_env_def(const pm319_env_t *env, int id)
{
    if (id > 0 && id < PM319_MAX_WEAPONS && env->defs[id])
        return env->defs[id];
    return &env->empty_def;
}

static inline pm319_weapdef_t *pm319_env_def_mut(pm319_env_t *env, int id)
{
    if (id > 0 && id < PM319_MAX_WEAPONS && env->defs[id])
        return env->defs[id];
    return (pm319_weapdef_t *)&env->empty_def;
}

/* Math / CRT / game helpers */
double  pm319_approach(float target, float current, float rate, float dt);
double  pm319_vec3_normalize(const float *in, float *out);
double  pm319_vectoyaw(const float *vec);
float  *pm319_rotate2d(float *out, const float *in, float deg);
int32_t pm319_prng(int32_t *state);
int     pm319_is_coop_gametype(const char *g);
int     pm319_ability_slot(int id, int *slot);
void    pm319_ability_lookup_failed(int id, int reason);

/* Entry points implemented in pm319_weapon.c / pm319_ads.c */
void pm319_update_ads_flag(pm319_env_t *env, pm319_pmove_t *pm);
void pm319_weapon(pm319_env_t *env, pm319_ctx_t *ctx, pm319_pmove_t *pm, pm319_pml_t *pml);
int  pm319_run_with_env(pm319_env_t *env, void *pm, void *pml);

#ifdef __cplusplus
}
#endif

#endif /* PM319_DEFS_H */
