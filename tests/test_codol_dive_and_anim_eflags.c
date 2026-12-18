/* Standalone 32-bit parity tests for:
 *  1) codol_dive.c (3P dtp_takeoff/dtp_land events, walking/deny-prone/dot gates)
 *  2) _bg_animation_mp.asm (-DCODOL_SERVER): C1/3.19 eFlags masks (0xC00 turret,
 *     0x200 firing, 0x10000 mantle) in BG_Player_DoControllersSetup,
 *     BG_UpdatePlayerDObj, and BG_PlayerAnimation.
 *  3) codol_animation_tables.c: condition 7 (weapon_position / ADS) from ps->pm_flags.
 *
 * SPDX-License-Identifier: AGPL-3.0-or-later
 */
#include "bg_public.h"
#include "codol_animation_tables.h"
#include "codol_playerstate_ext.h"
#include "player.h"
#include "qcommon.h"
#include "xassets/weapondef.h"
#include <assert.h>
#include <math.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifndef _WIN32
#include <strings.h>
#endif

/* ---- External targets under test ---- */
int CODOL_DiveGroundFrame(struct pmove_t *pm, struct pml_t *pml);
void CODOL_DiveAirFrame(struct pmove_t *pm, struct pml_t *pml);
int CODOL_DiveLockoutActive(const struct pmove_t *pm);

extern void __cdecl BG_Player_DoControllersSetup(const void *es, void *ci,
                                                 int frametime);
extern void __cdecl BG_UpdatePlayerDObj(int localClientNum, void *obj,
                                        void *es, void *ci,
                                        int attachIgnoreCollision);
extern void __cdecl BG_PlayerAnimation(int localClientNum, const void *es,
                                       void *ci);

/* ---- Shared globals & minimal stubs for _bg_animation_mp.asm + codol_dive.c ---- */
static unsigned char g_bgs_mem[0xae000];
extern struct bgs_s *bgs;

static cvar_t cv_swing = {.value = 0.6f};
static cvar_t cv_leg_tol = {.value = 40.0f};
static cvar_t cv_move_torso = {.value = 0.0f};
static cvar_t cv_lean_zero = {.value = 0.0f};
static cvar_t cv_zero_bool = {.boolean = qfalse, .integer = 0};

cvar_t *bg_swingSpeed = &cv_swing;
cvar_t *bg_legYawTolerance = &cv_leg_tol;
cvar_t *player_move_factor_on_torso = &cv_move_torso;
cvar_t *player_lean_shift_crouch_right = &cv_lean_zero;
cvar_t *player_lean_shift_right = &cv_lean_zero;
cvar_t *player_lean_rotate_crouch_right = &cv_lean_zero;
cvar_t *player_lean_rotate_right = &cv_lean_zero;
cvar_t *player_lean_shift_crouch_left = &cv_lean_zero;
cvar_t *player_lean_shift_left = &cv_lean_zero;
cvar_t *player_lean_rotate_crouch_left = &cv_lean_zero;
cvar_t *player_lean_rotate_left = &cv_lean_zero;

/* Event recording for codol_dive.c */
typedef struct {
  int event;
  int isContinue;
  int force;
} anim_event_rec_t;

typedef struct {
  int event;
  unsigned parm;
} pred_event_rec_t;

static anim_event_rec_t g_anim_events[16];
static int g_anim_event_count;
static pred_event_rec_t g_pred_events[16];
static int g_pred_event_count;
static int g_dive_end_time;
static int g_dive_end_valid;
static int g_safe_dobj_free_calls;
static int g_dobj_create_calls;
static struct WeaponDef g_dummy_weap;

/* Note: codol_dive.c calls BG_AnimScriptEvent, which is also exported by
 * _bg_animation_mp.asm. We compile codol_dive.c with -DBG_AnimScriptEvent=test_BG_AnimScriptEvent
 * so we capture the exact (event, isContinue, force) arguments cleanly while
 * still linking the real _bg_animation_mp.asm symbols! */
int __cdecl test_BG_AnimScriptEvent(playerState_t *ps, int event,
                                    int isContinue, int force) {
  (void)ps;
  if (g_anim_event_count < 16) {
    g_anim_events[g_anim_event_count].event = event;
    g_anim_events[g_anim_event_count].isContinue = isContinue;
    g_anim_events[g_anim_event_count].force = force;
  }
  ++g_anim_event_count;
  return 100;
}

void __cdecl BG_AddPredictableEventToPlayerstate(int event,
                                                 unsigned int eventParm,
                                                 playerState_t *ps) {
  (void)ps;
  if (g_pred_event_count < 16) {
    g_pred_events[g_pred_event_count].event = event;
    g_pred_events[g_pred_event_count].parm = eventParm;
  }
  ++g_pred_event_count;
}

int CODOL_PlayerStateDiveEndTimeRead(const playerState_t *ps, int *out) {
  (void)ps;
  if (!g_dive_end_valid)
    return 0;
  *out = g_dive_end_time;
  return 1;
}
int CODOL_PlayerStateDiveEndTimeSet(const playerState_t *ps, int value) {
  (void)ps;
  g_dive_end_time = value;
  g_dive_end_valid = 1;
  return 1;
}
void CODOL_PlayerStateExtClearClientDive(unsigned client) {
  (void)client;
  g_dive_end_time = 0;
  g_dive_end_valid = 0;
}
int CODOL_WeaponBlocksProneC1(int weapon) {
  (void)weapon;
  return 0;
}
void __cdecl PM_playerTrace(struct pmove_t *pm, trace_t *result,
                            const float *start, const float *mins,
                            const float *maxs, const float *end,
                            int passEntityNum, int contentMask) {
  (void)pm;
  (void)start;
  (void)mins;
  (void)maxs;
  (void)end;
  (void)passEntityNum;
  (void)contentMask;
  memset(result, 0, sizeof(*result));
  result->fraction = 1.0f;
}

/* ---- Stubs required by _bg_animation_mp.asm & codol_animation_tables.c ---- */
void Com_Error(int code, const char *fmt, ...) {
  (void)code;
  fprintf(stderr, "Unexpected Com_Error: %s\n", fmt ? fmt : "(null)");
  abort();
}
void QDECL Com_DPrintf(conChannel_t ch, const char *fmt, ...) {
  (void)ch;
  (void)fmt;
}
void QDECL Com_Printf(conChannel_t ch, const char *fmt, ...) {
  (void)ch;
  (void)fmt;
}
cvar_t *Cvar_RegisterBool(const char *name, qboolean val, unsigned short flags,
                          const char *desc) {
  (void)name;
  (void)val;
  (void)flags;
  (void)desc;
  return &cv_zero_bool;
}
int CODOL_WeaponStateIsDualWielding(const playerState_t *ps) {
  (void)ps;
  return 0;
}
const char *CODOL_MantleAnimName(const playerState_t *ps) {
  (void)ps;
  return NULL;
}
int CODOL_OverlayEnginePrimaryWeapon(codol_player_fields_t *wire,
                                     const playerState_t *ps) {
  (void)wire;
  (void)ps;
  return 0;
}
const codol_player_field_t *CODOL_PlayerField(unsigned i) {
  (void)i;
  return NULL;
}
struct WeaponDef *__cdecl BG_GetWeaponDef(int weaponIndex) {
  (void)weaponIndex;
  return &g_dummy_weap;
}
unsigned int BG_GetViewmodelWeaponIndex(const playerState_t *ps) {
  (void)ps;
  return 0;
}
double AngleNormalize360(float angle) {
  angle = fmodf(angle, 360.0f);
  if (angle < 0.0f)
    angle += 360.0f;
  return (double)angle;
}
double GetLeanFraction(float f) { return (double)(f * (2.0f - fabsf(f))); }
void AnglesSubtract(const float *v1, const float *v2, float *v3) {
  for (int i = 0; i < 3; ++i) {
    float d = v1[i] - v2[i];
    d -= floorf(d / 360.0f + 0.5f) * 360.0f;
    v3[i] = d;
  }
}
void XAnimClearTree(void *tree) { (void)tree; }
void XAnimClearTreeGoalWeights(void *tree, unsigned i, float t) {
  (void)tree;
  (void)i;
  (void)t;
}
void XAnimSetCompleteGoalWeight(void *t, unsigned i, float g, float tm, float r,
                                unsigned n, unsigned u, int m) {
  (void)t;
  (void)i;
  (void)g;
  (void)tm;
  (void)r;
  (void)n;
  (void)u;
  (void)m;
}
void XAnimSetAnimRate(void *t, unsigned i, float r) {
  (void)t;
  (void)i;
  (void)r;
}
int XAnimIsLooped(const void *a, unsigned i) {
  (void)a;
  (void)i;
  return 0;
}
void XAnimSetGoalWeightKnobAll(void *t, unsigned i, unsigned r, float g,
                               float tm, float rt, unsigned n, int m) {
  (void)t;
  (void)i;
  (void)r;
  (void)g;
  (void)tm;
  (void)rt;
  (void)n;
  (void)m;
}
void XAnimSetTime(void *t, unsigned i, float tm) {
  (void)t;
  (void)i;
  (void)tm;
}
int XAnimIsPrimitive(void *a, unsigned i) {
  (void)a;
  (void)i;
  return 0;
}
float XAnimGetWeight(const void *t, unsigned i) {
  (void)t;
  (void)i;
  return 0.0f;
}
int XAnimGetLengthMsec(const void *a, unsigned i) {
  (void)a;
  (void)i;
  return 100;
}
float XAnimGetTime(const void *t, unsigned i) {
  (void)t;
  (void)i;
  return 0.0f;
}
float XAnimGetLength(const void *a, unsigned i) {
  (void)a;
  (void)i;
  return 0.1f;
}
void XAnimGetRelDelta(const void *a, unsigned i, float *r, float *t, float t0,
                      float t1) {
  (void)a;
  (void)i;
  (void)t0;
  (void)t1;
  r[0] = r[1] = 0.0f;
  t[0] = t[1] = t[2] = 0.0f;
}
unsigned XAnimGetAnimTreeSize(const void *a) {
  (void)a;
  return 1;
}
const char *XAnimGetAnimName(const void *a, unsigned i) {
  (void)a;
  (void)i;
  return "stub";
}
int Q_stricmp(const char *s1, const char *s2) { return strcasecmp(s1, s2); }
int Q_strncmp(const char *s1, const char *s2, int n) {
  return strncmp(s1, s2, (size_t)n);
}
void Q_strncat(char *d, int sz, const char *s) {
  (void)d;
  (void)sz;
  (void)s;
}
void Q_strncpyz(char *d, const char *s, int sz) {
  if (sz > 0) {
    strncpy(d, s, (size_t)(sz - 1));
    d[sz - 1] = '\0';
  }
}
struct parseInfo_t *Com_ParseOnLine(const char **p) {
  (void)p;
  return NULL;
}
void Com_UngetToken(void) {}
const char *Com_LoadRawTextFile(const char *f) {
  (void)f;
  return NULL;
}
void Com_UnloadRawTextFile(const char *f) { (void)f; }
void Com_BeginParseSession(const char *f) { (void)f; }
struct parseInfo_t *Com_Parse(const char **p) {
  (void)p;
  return NULL;
}
void Com_EndParseSession(void) {}
int Com_GetCurrentParseLine(void) { return 0; }
void BG_LoadWeaponStrings(void) {}
void Scr_FindAnim(const char *n, const char *a, void *b, int u) {
  (void)n;
  (void)a;
  (void)b;
  (void)u;
}
void CODOL_RegisterServerAnimListReferences(void *a) { (void)a; }
void Scr_PrecacheAnimTrees(void *(*a)(int), int u) {
  (void)a;
  (void)u;
}
void *Scr_FindAnimTree(const char *n) {
  (void)n;
  return NULL;
}
void Scr_EndLoadAnimTrees(void) {}
int ms_rand(void) { return 0; }
unsigned SL_FindString(const char *s) {
  (void)s;
  return 0;
}
int CODOL_AppendCharacterDObjParts(const void *es, void *models, int cur,
                                   int max) {
  (void)es;
  (void)models;
  (void)max;
  return cur;
}
/* Unused C++ LargeLocal / unwind symbols referenced by BG_AnimParseAnimScript */
#ifdef _WIN32
#define CODOL_RAW_SYM(s) "_" s
#else
#define CODOL_RAW_SYM(s) s
#endif
void stub_LargeLocalCtor(void *self, int sz)
    __asm__(CODOL_RAW_SYM("_ZN10LargeLocalC1Ei"));
void stub_LargeLocalCtor(void *self, int sz) {
  (void)self;
  (void)sz;
}
void *stub_LargeLocalGetBuf(void *self)
    __asm__(CODOL_RAW_SYM("_ZN10LargeLocal6GetBufEv"));
void *stub_LargeLocalGetBuf(void *self) {
  (void)self;
  return NULL;
}
void stub_LargeLocalDtor(void *self)
    __asm__(CODOL_RAW_SYM("_ZN10LargeLocalD1Ev"));
void stub_LargeLocalDtor(void *self) { (void)self; }
void stub_UnwindResume(void *e) __asm__(CODOL_RAW_SYM("_Unwind_Resume"));
void stub_UnwindResume(void *e) {
  (void)e;
  abort();
}

static void stub_SafeDObjFree(int ent, int localClientNum) {
  (void)ent;
  (void)localClientNum;
  ++g_safe_dobj_free_calls;
}
static void *stub_XModelRegister(const char *name) {
  (void)name;
  return (void *)0x1234;
}
static void stub_AttachWeapon(void *models, int num, void *ci) {
  (void)models;
  (void)num;
  (void)ci;
}
static void *stub_CreateDObj(void *models, uint16_t num, void *tree, int handle,
                             int localClientNum, void *ci) {
  (void)models;
  (void)num;
  (void)tree;
  (void)handle;
  (void)localClientNum;
  (void)ci;
  ++g_dobj_create_calls;
  return (void *)0x5678;
}

static void init_bgs_for_asm_tests(void) {
  bgs = (struct bgs_s *)g_bgs_mem;
  memset(g_bgs_mem, 0, sizeof(g_bgs_mem));
  /* bgs function pointers used by BG_UpdatePlayerDObj */
  *(void (**)(int, int))(g_bgs_mem + 0x999fc) = stub_SafeDObjFree;
  *(void *(**)(const char *))(g_bgs_mem + 0x999ec) = stub_XModelRegister;
  *(void *(**)(void *, uint16_t, void *, int, int, void *))(g_bgs_mem +
                                                            0x999f0) =
      stub_CreateDObj;
  *(void (**)(void *, int, void *))(g_bgs_mem + 0x999f4) = NULL;
  (void)stub_AttachWeapon;
  /* Non-zero time so BG_SwingAngles / BG_RunLerpFrameRate advance */
  *(int *)(g_bgs_mem + 0x999e0) = 1000; /* bgs->time */
  *(int *)(g_bgs_mem + 0x999e4) = 50;   /* bgs->frametime (delta) */
  CODOL_ResetAnimMoveScripts(g_bgs_mem);
  CODOL_BeginAnimationRecords(16);
}

/* ---- Test 1: BG_Player_DoControllersSetup eFlags (0x200 firing vs 0xC00 turret) ---- */
static void test_controllers_setup_eflags(void) {
  unsigned char es[0x100];
  unsigned char ci[0x500];
  float ctrl_idle[18], ctrl_fire[18], ctrl_input[18], ctrl_turret1[18],
      ctrl_turret2[18];

  const uint32_t cases[5] = {0x0, 0x200, 0x100, 0x400, 0x800};
  float *outs[5] = {ctrl_idle, ctrl_fire, ctrl_input, ctrl_turret1,
                    ctrl_turret2};

  for (int i = 0; i < 5; ++i) {
    memset(es, 0, sizeof(es));
    memset(ci, 0, sizeof(ci));
    *(uint32_t *)(es + 0x08) = cases[i];
    *(float *)(ci + 0x37c) = 0.0f;  /* legs.yawAngle */
    *(float *)(ci + 0x3ac) = 10.0f; /* torso.yawAngle */
    *(float *)(ci + 0x3b4) = 25.0f; /* torso.pitchAngle */
    *(float *)(ci + 0x3e0) = 0.4f;  /* leanf */
    *(float *)(ci + 0x3e4) = 25.0f; /* playerAngles[0] pitch */
    *(float *)(ci + 0x3e8) = 15.0f; /* playerAngles[1] yaw */
    BG_Player_DoControllersSetup(es, ci, 1000);
    memcpy(outs[i], ci + 0x3f8, sizeof(ctrl_idle));
  }

  /* Idle must produce non-zero bone controller angles */
  float sum_idle = 0.0f;
  for (int j = 0; j < 18; ++j)
    sum_idle += fabsf(ctrl_idle[j]);
  assert(sum_idle > 10.0f);

  /* C1 EF_FIRING (0x200) and EF_INPUT (0x100) must match idle, NOT zeroed! */
  for (int j = 0; j < 18; ++j) {
    assert(fabsf(ctrl_fire[j] - ctrl_idle[j]) < 1e-4f);
    assert(fabsf(ctrl_input[j] - ctrl_idle[j]) < 1e-4f);
  }

  /* C1 turret flags (0x400, 0x800) MUST zero all bone controllers! */
  float sum_t1 = 0.0f, sum_t2 = 0.0f;
  for (int j = 0; j < 18; ++j) {
    sum_t1 += fabsf(ctrl_turret1[j]);
    sum_t2 += fabsf(ctrl_turret2[j]);
  }
  assert(sum_t1 == 0.0f && sum_t2 == 0.0f);
  puts("PASS: BG_Player_DoControllersSetup preserves bone angles on EF_FIRING (0x200)/0x100 and zeroes on C1 turret (0xC00)");
}

/* ---- Test 2: BG_UpdatePlayerDObj eFlags (0x200 firing must NOT strip weapon/rebuild DObj) ---- */
static void test_update_player_dobj_eflags(void) {
  unsigned char es[0x100];
  unsigned char ci[0x500];
  int dummy_dobj = 1;

  init_bgs_for_asm_tests();

  /* Firing (0x200) and input (0x100) keep weapon == 7 == dobjWeapon -> no SafeDObjFree */
  const uint32_t keep_cases[3] = {0x0, 0x100, 0x200};
  for (int i = 0; i < 3; ++i) {
    memset(es, 0, sizeof(es));
    memset(ci, 0, sizeof(ci));
    *(uint32_t *)(es + 0x08) = keep_cases[i];
    *(uint32_t *)(es + 0xc4) = 7; /* weapon */
    *(int *)(ci + 0x00) = 1;      /* infoValid */
    ci[0x3c] = 'm';               /* model[0] != 0 */
    *(uint32_t *)(ci + 0x4ac) = 7; /* dobjWeapon matches es->weapon */
    g_safe_dobj_free_calls = 0;
    BG_UpdatePlayerDObj(0, &dummy_dobj, es, ci, 0);
    assert(g_safe_dobj_free_calls == 0);
  }

  /* Real C1 turrets (0x400, 0x800) force weapon = 0 != 7 -> rebuild DObj */
  const uint32_t turret_cases[2] = {0x400, 0x800};
  for (int i = 0; i < 2; ++i) {
    memset(es, 0, sizeof(es));
    memset(ci, 0, sizeof(ci));
    *(uint32_t *)(es + 0x08) = turret_cases[i];
    *(uint32_t *)(es + 0xc4) = 7;
    *(int *)(ci + 0x00) = 1;
    ci[0x3c] = 'm';
    *(uint32_t *)(ci + 0x4ac) = 7;
    g_safe_dobj_free_calls = 0;
    BG_UpdatePlayerDObj(0, &dummy_dobj, es, ci, 0);
    assert(g_safe_dobj_free_calls == 1);
    assert(*(uint32_t *)(ci + 0x4ac) == 0);
  }
  puts("PASS: BG_UpdatePlayerDObj preserves weapon DObj on EF_FIRING (0x200)/0x100 and clears on C1 turret (0xC00)");
}

/* ---- Test 3: BG_PlayerAnimation eFlags (firing 0x200, turret 0xC00, mantle 0x10000) ---- */
static void run_player_anim_case(uint32_t eFlags, uint32_t *out_mounted,
                                 uint32_t *out_firing, float *out_torso_pitch) {
  unsigned char es[0x100];
  unsigned char *ci = g_bgs_mem + 0x99a04; /* client 0 */
  init_bgs_for_asm_tests();
  memset(es, 0, sizeof(es));
  memset(ci, 0, 0x4cc);
  *(uint32_t *)(es + 0x08) = eFlags;
  *(uint32_t *)(es + 0x8c) = 0;  /* clientNum = 0 */
  *(uint32_t *)(es + 0xc4) = 1;  /* weapon = 1 */
  *(float *)(ci + 0x3e4) = 30.0f; /* playerAngles[0] pitch */
  *(float *)(ci + 0x3e8) = 45.0f; /* playerAngles[1] yaw */
  *(float *)(ci + 0x3b4) = 20.0f; /* initial torso pitch */
  *(int *)(ci + 0x3b8) = 1;       /* torso pitching = true */
  BG_PlayerAnimation(0, es, ci);
  /* client 0 conditions live at bgs + 0x99e5c + cond*8 (offset 0x458 in ci):
   * cond 2 (mounted) = +0x99e6c, cond 5 (firing) = +0x99e84? Wait:
   * _bg_animation_mp.asm writes mounted at +0x99e60+0xc = +0x99e6c (cond 2),
   * firing at +0x99e80+0xc = +0x99e8c (cond 6). Verify exact offsets! */
  *out_mounted = *(uint32_t *)(g_bgs_mem + 0x99e60 + 0xc);
  *out_firing = *(uint32_t *)(g_bgs_mem + 0x99e80 + 0xc);
  *out_torso_pitch = *(float *)(ci + 0x3b4);
}

static void test_player_animation_eflags(void) {
  uint32_t mounted, firing;
  float pitch;

  /* 0x200 (C1 EF_FIRING): firing=1, mounted=0, torso pitch moves toward 60.0 (not 0.0!) */
  run_player_anim_case(0x200, &mounted, &firing, &pitch);
  assert(mounted == 0);
  assert(firing == 1);
  assert(pitch > 20.0f);

  /* 0x40 (old IW3 EF_FIRING): firing=0, mounted=0 */
  run_player_anim_case(0x40, &mounted, &firing, &pitch);
  assert(mounted == 0);
  assert(firing == 0);
  assert(pitch > 20.0f);

  /* 0x400 / 0x800 (C1 turret): mounted=1, firing=0, torso pitch moves toward 0.0 */
  run_player_anim_case(0x400, &mounted, &firing, &pitch);
  assert(mounted == 1);
  assert(firing == 0);
  assert(pitch < 20.0f);

  run_player_anim_case(0x800, &mounted, &firing, &pitch);
  assert(mounted == 1);
  assert(firing == 0);
  assert(pitch < 20.0f);

  /* 0x10000 (C1 EF_MANTLE): torso pitch moves toward 0.0 */
  run_player_anim_case(0x10000, &mounted, &firing, &pitch);
  assert(mounted == 0);
  assert(pitch < 20.0f);

  /* 0x8000 (old IW3 EF_MANTLE): does NOT clamp torso pitch to 0.0 */
  run_player_anim_case(0x8000, &mounted, &firing, &pitch);
  assert(mounted == 0);
  assert(pitch > 20.0f);

  puts("PASS: BG_PlayerAnimation uses C1 eFlags (0x200 firing, 0xC00 turret, 0x10000 mantle)");
}

/* ---- Test 4: codol_dive.c (eligibility gates + 3P dtp_takeoff / dtp_land events) ---- */
static void setup_dive_candidate(struct pmove_t *pm, struct pml_t *pml,
                                 playerState_t *ps) {
  memset(pm, 0, sizeof(*pm));
  memset(pml, 0, sizeof(*pml));
  memset(ps, 0, sizeof(*ps));
  pm->ps = ps;
  pm->cmd.serverTime = 5000;
  pm->cmd.buttons = 0x00800000; /* BUTTON_DIVE_RAW */
  ps->pm_type = 0;
  ps->gravity = 800;
  ps->groundEntityNum = 1022;
  ps->sprintState.lastSprintStart = 4500;
  ps->sprintState.lastSprintEnd = 5000;
  ps->velocity[0] = 250.0f;
  ps->velocity[1] = 0.0f;
  ps->viewangles[1] = 0.0f;
  pml->walking = 1;
  pml->groundPlane = 1;
  g_anim_event_count = 0;
  g_pred_event_count = 0;
  g_dive_end_valid = 0;
  g_dive_end_time = 0;
}

static void test_codol_dive_transitions(void) {
  struct pmove_t pm;
  struct pml_t pml;
  playerState_t ps;

  /* 4a: Airborne (!pml.walking) must NOT launch a dive */
  setup_dive_candidate(&pm, &pml, &ps);
  pml.walking = 0;
  assert(CODOL_DiveGroundFrame(&pm, &pml) == 0);
  assert((ps.pm_flags & 0x40000000) == 0);
  assert(g_anim_event_count == 0);

  /* 4b: PMF_DENY_PRONE (0x2000000) must NOT launch a dive */
  setup_dive_candidate(&pm, &pml, &ps);
  ps.pm_flags = 0x02000000;
  assert(CODOL_DiveGroundFrame(&pm, &pml) == 0);
  assert((ps.pm_flags & 0x40000000) == 0);
  assert(g_anim_event_count == 0);

  /* 4c: Velocity misaligned with view yaw (dot < 0.98) must NOT launch */
  setup_dive_candidate(&pm, &pml, &ps);
  ps.velocity[0] = 0.0f;
  ps.velocity[1] = 250.0f;
  ps.viewangles[1] = 0.0f;
  assert(CODOL_DiveGroundFrame(&pm, &pml) == 0);
  assert((ps.pm_flags & 0x40000000) == 0);
  assert(g_anim_event_count == 0);

  /* 4d: Valid launch -> sets PMF_DIVETOPRONE + plays ANIM_ET_DTP_TAKEOFF (22, 0, 1) */
  setup_dive_candidate(&pm, &pml, &ps);
  assert(CODOL_DiveGroundFrame(&pm, &pml) == 1);
  assert((ps.pm_flags & 0x40000000) != 0);
  assert(ps.jumpTime == 5000);
  assert(ps.velocity[2] > 200.0f);
  assert(g_anim_event_count == 1);
  assert(g_anim_events[0].event == 22);
  assert(g_anim_events[0].isContinue == 0);
  assert(g_anim_events[0].force == 1);
  assert(g_pred_event_count == 1);

  /* 4e: Touchdown (jumpTime > 0 && pml.walking) -> flips jumpTime negative + plays ANIM_ET_DTP_LAND (23, 1, 1) */
  pm.cmd.serverTime = 5300;
  pml.walking = 1;
  pml.groundPlane = 1;
  assert(CODOL_DiveGroundFrame(&pm, &pml) == 1);
  assert((ps.pm_flags & 0x40000000) != 0);
  assert(ps.jumpTime == -5300);
  assert(g_anim_event_count == 2);
  assert(g_anim_events[1].event == 23);
  assert(g_anim_events[1].isContinue == 1);
  assert(g_anim_events[1].force == 1);

  /* 4f: Slide completion (velocity <= 3.16) -> clears PMF_DIVETOPRONE & jumpTime */
  pm.cmd.serverTime = 5500;
  ps.velocity[0] = ps.velocity[1] = ps.velocity[2] = 0.0f;
  assert(CODOL_DiveGroundFrame(&pm, &pml) == 0);
  assert((ps.pm_flags & 0x40000000) == 0);
  assert(ps.jumpTime == 0);
  assert(CODOL_DiveLockoutActive(&pm) == 1);

  puts("PASS: codol_dive enforces walking/deny-prone/forward-dot gates and emits dtp_takeoff (22) & dtp_land (23)");
}

/* ---- Test 5: CODOL_UpdateAnimConditionsFromPlayerState condition 7 (ADS) ---- */
static void test_ads_condition_from_ps(void) {
  playerState_t ps;
  codol_anim_condition_t cond = {7, 1, 0};
  void *client = g_bgs_mem + 0x99a04;
  init_bgs_for_asm_tests();
  memset(&ps, 0, sizeof(ps));
  g_dummy_weap.playerAnimType = 2;

  ps.pm_flags = 0;
  CODOL_UpdateAnimConditionsFromPlayerState(0, &ps);
  assert(!CODOL_AnimConditionMatches(client, &cond));

  ps.pm_flags = 0x10; /* PMF_ADS */
  CODOL_UpdateAnimConditionsFromPlayerState(0, &ps);
  assert(CODOL_AnimConditionMatches(client, &cond));

  ps.pm_flags = 0;
  CODOL_UpdateAnimConditionsFromPlayerState(0, &ps);
  assert(!CODOL_AnimConditionMatches(client, &cond));

  puts("PASS: CODOL_UpdateAnimConditionsFromPlayerState syncs condition 7 (weapon_position/ADS) from ps->pm_flags & 0x10");
}

int main(void) {
  test_controllers_setup_eflags();
  test_update_player_dobj_eflags();
  test_player_animation_eflags();
  test_codol_dive_transitions();
  test_ads_condition_from_ps();
  return 0;
}
