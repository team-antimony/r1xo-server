/* Differential & golden-regression test for 3.19 PM_Weapon modular replacement.
 * - With -DPM319_DIFF_ORACLE: runs both legacy (gen.c+glue.c) and new (pmweapon
 * modules) side-by-side across the deterministic scenarios (bg_legacy*=0 and 1)
 * + 10,000+ fuzz ticks, asserting 0 diffs.
 * - Standalone (after gen.c/glue.c removal): runs every scenario with golden
 * regression asserts, including one per 3.19 weapon state in the 23..34 range
 * (sprint, night vision, reserved, dive-to-prone, inspect), plus 10,000+ fuzz
 * ticks. SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_319_pmweapon.h"
#include "pm319_defs.h"
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* ---- Controllable external hooks ---- */
static int g_legacy_anims = 0;
static int g_legacy_timings = 0;
static int g_legacy_doubletap = 0;
static int g_turret_ads = 1;

int BG_LegacyAnimsEnabled(void) { return g_legacy_anims; }
int BG_LegacyTimingsEnabled(void) { return g_legacy_timings; }
int BG_LegacyDoubleTapEnabled(void) { return g_legacy_doubletap; }
int CODOL_TurretAdsAllowed(void) { return g_turret_ads; }
int BG_WeaponSwitchQuickClass(int weapon, int pistol319);
int CODOL_319TraceAdsOn(void) { return 0; }
void CODOL_319TraceAdsLine(const char *fmt, ...) { (void)fmt; }
void Com_Printf(int channel, const char *fmt, ...) {
  (void)channel;
  (void)fmt;
}
int CODOL_319ZoneWeaponRecord(const char *name, unsigned char *out,
                              const char **strings) {
  (void)name;
  (void)out;
  (void)strings;
  return 0;
}
const unsigned char *CODOL_319WeaponRecord(const char *name) {
  (void)name;
  return NULL;
}
unsigned CODOL_319ComposedGeneration(void) { return 0; }
int CODOL_319ResolveDataFile(const char *dir, const char *file, char *out,
                             int out_sz) {
  if (!out || out_sz <= 0)
    return 0;
  snprintf(out, (size_t)out_sz, "%s/%s", dir ? dir : ".", file ? file : "");
  return 1;
}

typedef struct {
  const char *name;
  int columnCount, rowCount;
  const char **values;
} diff_engine_table_t;
static char g_ab_cells[101 * 3][16];
static const char *g_ab_ptrs[101 * 3];
static diff_engine_table_t g_ab_table = {"mp/coAbilityModifiersTable.csv", 3,
                                         101, g_ab_ptrs};

int CODOL_LoadEngineStringTable(const char *name,
                                const diff_engine_table_t **out) {
  if (name && strstr(name, "coAbilityModifiersTable") && out) {
    int id;
    for (id = 0; id < 101; ++id) {
      snprintf(g_ab_cells[id * 3 + 0], 16, "%d", id);
      snprintf(g_ab_cells[id * 3 + 1], 16, "a%d", id);
      snprintf(g_ab_cells[id * 3 + 2], 16, "%d", id % 16);
      g_ab_ptrs[id * 3 + 0] = g_ab_cells[id * 3 + 0];
      g_ab_ptrs[id * 3 + 1] = g_ab_cells[id * 3 + 1];
      g_ab_ptrs[id * 3 + 2] = g_ab_cells[id * 3 + 2];
    }
    *out = &g_ab_table;
    return 1;
  }
  if (out)
    *out = NULL;
  return 0;
}

static const char *g_weap_names[PM319_MAX_WEAPONS];
const char *CODOL_319WeaponName(unsigned id) {
  return (id < PM319_MAX_WEAPONS && g_weap_names[id]) ? g_weap_names[id] : "";
}
unsigned CODOL_319WeaponId(const char *name) {
  unsigned i;
  if (!name)
    return 0;
  for (i = 1; i < PM319_MAX_WEAPONS; ++i) {
    if (g_weap_names[i] && strcmp(g_weap_names[i], name) == 0)
      return i;
  }
  return 0;
}
unsigned CODOL_319ComposedFirst(void) { return 1800; }
unsigned CODOL_319ComposedCount(void) { return 0; }
const char *CODOL_319ComposedText(unsigned idx) {
  (void)idx;
  return "";
}
const char *CODOL_319ComposedAltName(const char *text) {
  (void)text;
  return NULL;
}

/* pm319_defs.c polls the v461 attachment reader; the synthetic defs never come
 * from a mounted zone, so keep that reader (and its zone/fastfile chain) out of
 * this standalone link. */
int V461_AttachIsLoaded(void) { return 0; }
int V461_AttachBuild(void) { return 0; }
const uint8_t *V461_AttachDefaultEntries(uint32_t *out_count) {
  if (out_count)
    *out_count = 0;
  return NULL;
}
const uint8_t *V461_AttachWeaponSlotEntries(unsigned weapon_id,
                                            unsigned part_slot,
                                            uint32_t *out_count) {
  (void)weapon_id;
  (void)part_slot;
  if (out_count)
    *out_count = 0;
  return NULL;
}
unsigned V461_AttachTotalPairs(void) { return 0; }
int V461_AttachSlotSetting(unsigned weapon_id, unsigned offset) {
  (void)weapon_id;
  (void)offset;
  return 0;
}

#ifdef PM319_DIFF_ORACLE
extern int r319_dword_1988B50[PM319_MAX_WEAPONS];
extern int r319_dword_827F738;
extern unsigned char *BG_WeaponDefMut(int id);
#endif

static pm319_env_t g_env;
static pm319_weapdef_t g_synth_defs[19];
static char g_synth_names[19][64];

enum {
  W_RIFLE = 1700,
  W_CHEYTAC = 1701,
  W_TMP = 1702,
  W_G18 = 1703,
  W_PP2000 = 1704,
  W_AKIMBO = 1705,
  W_ALT_GL = 1706,
  W_SEGREL = 1707,
  W_OVERHEAT = 1708,
  W_FRAG = 1709,
  W_MELEE = 1710,
  W_LINKED = 1711,
  W_LINK_ALLOW = 1712,
  W_LINK_BLOCK = 1713,
  W_SCOPED = 1714,
  W_OFF_CL11 = 1715,
  W_M1014_NONSEG = 1716,
  W_M1014_SEG = 1717,
  W_USP = 1718
};

static void setup_synth_def(int id, const char *name, int weap_type,
                            int weap_class, int fire_type, int clip_sz,
                            int max_ammo, int fire_t, int reload_t, int raise_t,
                            int drop_t) {
  int slot = id - W_RIFLE;
  pm319_weapdef_t *d = &g_synth_defs[slot];
  const pm319_weapdef_t *base = &g_env.empty_def;
  int j;
  for (j = 1; j < W_RIFLE; ++j) {
    if (g_env.defs[j] &&
        pm319_def_i32(g_env.defs[j], DEF319_OFF_WEAP_TYPE) == 0) {
      base = g_env.defs[j];
      break;
    }
  }
  *d = *base;
  snprintf(g_synth_names[slot], sizeof(g_synth_names[slot]), "%s", name);
  g_weap_names[id] = g_synth_names[slot];
  pm319_wr_ptr(d->raw, 0, g_synth_names[slot]);
  pm319_wr_i32(d->raw, DEF319_OFF_WEAP_TYPE, weap_type);
  pm319_wr_i32(d->raw, DEF319_OFF_WEAP_CLASS, weap_class);
  pm319_wr_i32(d->raw, DEF319_OFF_FIRE_TYPE, fire_type);
  pm319_wr_i32(d->raw, DEF319_OFF_AMMO_INDEX, slot + 1);
  pm319_wr_i32(d->raw, DEF319_OFF_CLIP_INDEX, slot + 1);
  pm319_wr_i32(d->raw, 0x7EC, slot + 1);    /* 3.19 ammo key */
  pm319_wr_i32(d->raw, 0x7F4, slot + 1);    /* 3.19 clip key */
  pm319_wr_i32(d->raw, 2040, max_ammo);     /* iMaxAmmo */
  pm319_wr_i32(d->raw, 2044, max_ammo / 2); /* iStartAmmo */
  pm319_wr_i32(d->raw, 2048, clip_sz);      /* iClipSize */
  pm319_wr_i32(d->raw, 3688, clip_sz);      /* 3.19 clip size (+0xE68) */
  pm319_wr_i32(d->raw, 2056, 1);            /* iShotCount / ammoPerShot */
  pm319_wr_i32(d->raw, 2076, fire_t);       /* iFireDelay / melee */
  pm319_wr_i32(d->raw, 3696, fire_t);       /* iFireTime */
  pm319_wr_i32(d->raw, 2128, 300);          /* iMeleeTime */
  pm319_wr_i32(d->raw, 2092, 100);          /* iMeleeDelay */
  pm319_wr_i32(d->raw, 2140, reload_t);     /* iReloadTime */
  pm319_wr_i32(d->raw, 2144, reload_t);     /* iReloadEmptyTime */
  pm319_wr_i32(d->raw, 2192, raise_t);      /* iRaiseTime (+0x890) */
  pm319_wr_i32(d->raw, 3764, raise_t);      /* iFirstRaiseTime (+0xEB4) */
  pm319_wr_i32(d->raw, 2188, drop_t);       /* iDropTime */
  /* 3.19 state timers for the 23..34 scenario coverage. The loaded base
   * record's values are not portable across weapons, so make them deterministic
   * here. */
  pm319_wr_i32(d->raw, 2220,
               150); /* sprint raise (BG_WeaponBeginSprintRaise) */
  pm319_wr_i32(d->raw, 2228, 120); /* sprint out (BG_WeaponBeginSprintOut) */
  pm319_wr_i32(d->raw, 2232,
               100); /* night vision wear (BG_WeaponBeginNightVisionWear) */
  pm319_wr_i32(d->raw, 2240,
               100); /* night vision remove (BG_WeaponBeginNightVisionRemove) */
  pm319_wr_i32(d->raw, 2244, 100); /* dive-to-prone in (BG_WeaponDtpIn) */
  pm319_wr_i32(d->raw, 2252, 100); /* dive-to-prone out (BG_WeaponDtpOut) */
  pm319_wr_i32(d->raw, 2280, 200); /* inspect hold (BG_WeaponBeginInspect) */
  pm319_wr_i32(d->raw, DEF319_OFF_ADS_TRANS_IN_TIME, 200);
  pm319_wr_i32(d->raw, DEF319_OFF_ADS_TRANS_OUT_TIME, 200);
  pm319_wr_f32(d->raw, DEF319_OFF_ADS_RATE_IN, 5.0f);
  pm319_wr_f32(d->raw, DEF319_OFF_ADS_RATE_OUT, 5.0f);
  pm319_wr_f32(d->raw, 2412, 0.1f); /* fAdsSpread / fireSpread */
  pm319_wr_ptr(d->raw, 3332, "");
  pm319_wr_u8(d->raw, DEF319_OFF_ADS_FIRE, 1);
  pm319_wr_u8(d->raw, 3808, 1);

  g_env.defs[id] = d;
#ifdef PM319_DIFF_ORACLE
  r319_dword_1988B50[id] = (int)(uintptr_t)d;
#endif
}

static void init_all_defs(void) {
  int i;
  pm319_env_init(&g_env);
  pm319_env_load_defs(&g_env, "D:/CODOL_v3.19.26.22");
#ifdef PM319_DIFF_ORACLE
  BG_WeaponDefLoad("D:/CODOL_v3.19.26.22");
  r319_dword_827F738 = 2047;
#else
  BG_WeaponDefLoad("D:/CODOL_v3.19.26.22");
#endif
  for (i = 1; i < W_RIFLE; ++i) {
    const pm319_weapdef_t *d = pm319_env_def(&g_env, i);
    const char *nm = *(const char *const *)d->raw;
    if (nm && nm[0])
      g_weap_names[i] = nm;
  }

  setup_synth_def(W_RIFLE, "m4_mp", 0, 0, 0, 30, 180, 80, 1500, 400, 300);
  setup_synth_def(W_CHEYTAC, "cheytac_mp", 0, 3, 1, 5, 30, 400, 2000, 500, 350);
  pm319_wr_i32(g_synth_defs[W_CHEYTAC - W_RIFLE].raw, DEF319_OFF_RECHAMBER_TIME,
               600);
  pm319_wr_i32(g_synth_defs[W_CHEYTAC - W_RIFLE].raw, 2200, 250); /* quickDropTime */
  setup_synth_def(W_USP, "usp_mp", 0, 5, 1, 12, 72, 79, 1625, 550, 449);
  setup_synth_def(W_TMP, "tmp_mp", 0, 1, 0, 15, 90, 60, 1200, 250, 200);
  setup_synth_def(W_G18, "g18_mp", 0, 2, 0, 33, 132, 55, 1300, 250, 200);
  setup_synth_def(W_PP2000, "pp2000_mp", 0, 1, 0, 20, 120, 70, 1250, 250, 200);
  setup_synth_def(W_AKIMBO, "akimbo_mp", 0, 2, 1, 12, 72, 100, 1400, 300, 250);
  pm319_wr_u8(g_synth_defs[W_AKIMBO - W_RIFLE].raw, DEF319_OFF_AKIMBO, 1);
  setup_synth_def(W_ALT_GL, "gl_alt_mp", 0, 4, 7, 1, 2, 200, 1800, 350, 250);
  setup_synth_def(W_SEGREL, "shotgun_mp", 0, 5, 1, 8, 48, 300, 500, 400, 300);
  pm319_wr_u8(g_synth_defs[W_SEGREL - W_RIFLE].raw, DEF319_OFF_SEGMENTED_RELOAD,
              1);
  pm319_wr_i32(g_synth_defs[W_SEGREL - W_RIFLE].raw, 2148, 400);
  pm319_wr_i32(g_synth_defs[W_SEGREL - W_RIFLE].raw, 2152, 400);
  pm319_wr_i32(g_synth_defs[W_SEGREL - W_RIFLE].raw, 2156, 350);
  setup_synth_def(W_OVERHEAT, "minigun_mp", 0, 6, 4, 200, 200, 50, 2000, 500,
                  400);
  pm319_wr_i32(g_synth_defs[W_OVERHEAT - W_RIFLE].raw, 4040, 100);
  pm319_wr_i32(g_synth_defs[W_OVERHEAT - W_RIFLE].raw, 4044, 2000);
  setup_synth_def(W_FRAG, "frag_grenade_mp", 1, 8, 0, 1, 2, 100, 100, 100, 100);
  pm319_wr_i32(g_synth_defs[W_FRAG - W_RIFLE].raw, 1436, 1); /* offhandClass = FRAG */
  pm319_wr_i32(g_synth_defs[W_FRAG - W_RIFLE].raw, 2120, 250);
  pm319_wr_i32(g_synth_defs[W_FRAG - W_RIFLE].raw, 2284, 3500);
  setup_synth_def(W_MELEE, "knife_mp", 5, 0, 0, 1, 1, 300, 300, 200, 200);
  pm319_wr_u8(g_synth_defs[W_MELEE - W_RIFLE].raw, 3851, 1);

  setup_synth_def(W_LINK_ALLOW, "link_allow_mp", 0, 0, 0, 30, 180, 80, 1500, 400, 300);
  pm319_wr_u8(g_synth_defs[W_LINK_ALLOW - W_RIFLE].raw, 3867, 0);
  setup_synth_def(W_LINK_BLOCK, "link_block_mp", 0, 0, 0, 30, 180, 80, 1500, 400, 300);
  pm319_wr_u8(g_synth_defs[W_LINK_BLOCK - W_RIFLE].raw, 3867, 1);
  setup_synth_def(W_LINKED, "linked_mp", 0, 0, 0, 30, 180, 80, 1500, 400, 300);
  pm319_wr_u8(g_synth_defs[W_LINKED - W_RIFLE].raw, 3876, 1);
  pm319_wr_u8(g_synth_defs[W_LINKED - W_RIFLE].raw, 3867, 1);
  pm319_wr_u8(g_synth_defs[W_LINKED - W_RIFLE].raw, 3795, 0);
  pm319_wr_u8(g_synth_defs[W_LINKED - W_RIFLE].raw, 3796, 0);
  pm319_wr_u8(g_synth_defs[W_LINKED - W_RIFLE].raw, 3836, 0);
  pm319_wr_u8(g_synth_defs[W_LINKED - W_RIFLE].raw, 3840, 0);
  pm319_wr_u8(g_synth_defs[W_LINKED - W_RIFLE].raw, 2020, 0);
  pm319_wr_i32(g_synth_defs[W_LINKED - W_RIFLE].raw, 2060, 1);
  pm319_wr_i32(g_synth_defs[W_LINKED - W_RIFLE].raw, 2088, 0);
  pm319_wr_i32(g_synth_defs[W_LINKED - W_RIFLE].raw, 2120, 0);
  pm319_wr_i32(g_synth_defs[W_LINKED - W_RIFLE].raw, 3900, W_LINK_ALLOW);

  setup_synth_def(W_SCOPED, "scoped_mp", 0, 3, 0, 5, 30, 400, 2000, 500, 350);
  pm319_wr_i32(g_synth_defs[W_SCOPED - W_RIFLE].raw, DEF319_OFF_ADS_ZOOM_MODE, 1);
  pm319_wr_i32(g_synth_defs[W_SCOPED - W_RIFLE].raw, 2060, 1);
  pm319_wr_i32(g_synth_defs[W_SCOPED - W_RIFLE].raw, 2088, 0);
  pm319_wr_u8(g_synth_defs[W_SCOPED - W_RIFLE].raw, 3876, 0);
  pm319_wr_u8(g_synth_defs[W_SCOPED - W_RIFLE].raw, 3814, 0);
  pm319_wr_u8(g_synth_defs[W_SCOPED - W_RIFLE].raw, 3795, 0);
  pm319_wr_u8(g_synth_defs[W_SCOPED - W_RIFLE].raw, 3796, 0);
  pm319_wr_u8(g_synth_defs[W_SCOPED - W_RIFLE].raw, 3836, 0);
  pm319_wr_u8(g_synth_defs[W_SCOPED - W_RIFLE].raw, 3840, 0);
  pm319_wr_u8(g_synth_defs[W_SCOPED - W_RIFLE].raw, 2020, 0);

  setup_synth_def(W_OFF_CL11, "off_cl11_mp", 1, 11, 0, 1, 2, 100, 100, 100, 100);
  pm319_wr_u8(g_synth_defs[W_OFF_CL11 - W_RIFLE].raw, 3798, 0);

  /* M1014 pump-reload NAC variants (IW4 timings: fire=200, rechamberBolt=550,
   * reload=566, reloadAdd=250, reloadStart=1000, reloadStartAdd=600,
   * reloadEnd=360, drop=829, raise=1000). */
  for (i = 0; i < 2; ++i) {
    int id = (i == 0) ? W_M1014_NONSEG : W_M1014_SEG;
    unsigned char *raw = g_synth_defs[id - W_RIFLE].raw;
    setup_synth_def(id, (i == 0) ? "m1014_nonseg_mp" : "m1014_seg_mp",
                    0, 5, 1, 8, 48, 200, 566, 1000, 829);
    pm319_wr_i32(raw, DEF319_OFF_RECHAMBER_TIME, 0);
    pm319_wr_i32(raw, 2116, 550); /* iRechamberBoltTime */
    pm319_wr_i32(raw, 2152, 566); /* iReloadEmptyTime */
    pm319_wr_i32(raw, 2160, 250); /* iReloadAddTime */
    pm319_wr_i32(raw, 2168, 250); /* iReloadEmptyAddTime */
    pm319_wr_i32(raw, 2176, 1000); /* iReloadStartTime */
    pm319_wr_i32(raw, 2180, 600);  /* iReloadStartAddTime */
    pm319_wr_i32(raw, 2184, 360);  /* iReloadEndTime */
    pm319_wr_i32(raw, 2200, 250);  /* quickDropTime */
    pm319_wr_i32(raw, 2204, 500);  /* quickRaiseTime */
    pm319_wr_i32(raw, 2212, 750);  /* iEmptyRaiseTime */
    pm319_wr_i32(raw, 2216, 430);  /* iEmptyDropTime */
    pm319_wr_u8(raw, 3804, 1);     /* bBoltAction */
    pm319_wr_u8(raw, DEF319_OFF_SEGMENTED_RELOAD, (uint8_t)i);
    pm319_wr_u8(raw, 3823, (uint8_t)i); /* bReloadAmmoAdd */
    pm319_wr_i32(raw, 2564, i ? 1 : 0); /* iReloadAmmoAdd */
    pm319_wr_i32(raw, 2568, i ? 1 : 0); /* iReloadStartAdd */
  }

#ifdef PM319_DIFF_ORACLE
  /* Ensure oracle defs[id] match g_env.defs[id] for loaded 3.19 weapons */
  for (i = 1; i < W_RIFLE; ++i) {
    unsigned char *od = (unsigned char *)(uintptr_t)r319_dword_1988B50[i];
    if (od && g_env.defs[i]) {
      memcpy(od, g_env.defs[i]->raw, PM319_WEAPDEF_SIZE);
      if (!pm319_rd_ptr(od, 3332))
        pm319_wr_ptr(od, 3332, "");
    }
  }
#endif
}

typedef struct {
  pm319_ps_t ps;
  pm319_pmove_t pm;
  pm319_pml_t pml;
} sim_state_t;

static void init_sim(sim_state_t *s, int weapon, int alt_weapon) {
  memset(s, 0, sizeof(*s));
  s->pm.ps = &s->ps;
  s->pm.handler = 1; /* server */
  s->ps.pm_type = 0;
  s->ps.other_flags = 0x1000u;
  s->ps.groundEntityNum = 1022;
  s->ps.throwbackGrenadeOwner = 2047;
  s->ps.weapon = weapon;
  s->ps.weapons[0] = weapon;
  s->ps.weapons[1] = alt_weapon;
  s->ps.weapons[2] = W_CHEYTAC;
  s->ps.weapons[3] = W_TMP;
  s->ps.offHandIndex = W_FRAG;
  s->ps.offhandSlots[0] = W_FRAG;
  s->ps.ammo[0].ammoIndex = (weapon >= W_RIFLE) ? (weapon - W_RIFLE + 1) : 1;
  s->ps.ammo[0].count = 120;
  s->ps.ammoClip[0].clipIndex = s->ps.ammo[0].ammoIndex;
  s->ps.ammoClip[0].ammo[0] = 30;
  s->ps.ammoClip[0].ammo[1] = 30;
  s->ps.ammo[1].ammoIndex =
      (alt_weapon >= W_RIFLE) ? (alt_weapon - W_RIFLE + 1) : 2;
  s->ps.ammo[1].count = 90;
  s->ps.ammoClip[1].clipIndex = s->ps.ammo[1].ammoIndex;
  s->ps.ammoClip[1].ammo[0] = 15;
  s->ps.ammoClip[1].ammo[1] = 15;
  s->pm.cmd.weapon = (uint16_t)weapon;
  s->pm.oldcmd.weapon = (uint16_t)weapon;
  s->pml.msec = 16;
  s->pml.frametime = 0.016f;
  s->pml.weaponUpdateFlags = 12345u;
}

static int step_and_compare(const char *scen, int tick, sim_state_t *a,
                            sim_state_t *b, uint32_t buttons,
                            uint16_t cmd_weapon, uint32_t pm_flags) {
  int mismatches = 0;
#ifdef PM319_DIFF_ORACLE
  a->pm.oldcmd = a->pm.cmd;
  b->pm.oldcmd = b->pm.cmd;
  a->pm.cmd.serverTime = tick * 16;
  b->pm.cmd.serverTime = tick * 16;
  a->pm.cmd.buttons = buttons;
  b->pm.cmd.buttons = buttons;
  a->pm.cmd.weapon = cmd_weapon;
  b->pm.cmd.weapon = cmd_weapon;
  a->ps.commandTime = tick * 16;
  b->ps.commandTime = tick * 16;
  a->ps.pm_flags = pm_flags;
  b->ps.pm_flags = pm_flags;

  BG_WeaponSetTime(tick * 16);
  g_env.now_ms = tick * 16;

  BG_WeaponExecute(&a->pm, &a->pml);
  pm319_run_with_env(&g_env, &b->pm, &b->pml);

  /* Zero legacy protected-value fn ptrs at ps+16..39 (gen.c uses E60B78/E60B74
   * fn ptrs) */
  {
    pm319_ps_t pa = a->ps, pb = b->ps;
    memset(pa.raw + 16, 0, 24);
    memset(pb.raw + 16, 0, 24);
    /* Also normalize pm.ps ptr before comparing pm */
    pm319_pmove_t pma = a->pm, pmb = b->pm;
    pma.ps = NULL;
    pmb.ps = NULL;
    if (memcmp(&pa, &pb, sizeof(pa)) != 0) {
      int off;
      printf("DIFF [%s tick %d] ps mismatch:", scen, tick);
      for (off = 0; off < (int)sizeof(pa); ++off) {
        if (pa.raw[off] != pb.raw[off]) {
          printf(" +0x%X(%d vs %d)", off, pa.raw[off], pb.raw[off]);
          if (++mismatches >= 8)
            break;
        }
      }
      printf("\n");
      return 1;
    }
    if (memcmp(&pma, &pmb, sizeof(pma)) != 0 ||
        memcmp(&a->pml, &b->pml, sizeof(a->pml)) != 0) {
      printf("DIFF [%s tick %d] pm/pml mismatch\n", scen, tick);
      return 1;
    }
  }
#else
  (void)scen;
  (void)b;
  a->pm.oldcmd = a->pm.cmd;
  a->pm.cmd.serverTime = tick * 16;
  a->pm.cmd.buttons = buttons;
  a->pm.cmd.weapon = cmd_weapon;
  a->ps.commandTime = tick * 16;
  a->ps.pm_flags = pm_flags;
  g_env.now_ms = tick * 16;
  if (!pm319_run_with_env(&g_env, &a->pm, &a->pml)) {
    printf("ERR [%s tick %d]: %s\n", scen, tick, g_env.last_error);
    return 1;
  }
#endif
  (void)mismatches;
  return 0;
}

typedef struct {
  int state[160];
  int n;
} trace_t;

/* Same runner plus an optional per-tick ps mutation hook and a per-tick
 * weapon-state trace. The hook runs on both sides of the oracle build, so a
 * field it writes can never masquerade as a legacy/new diff. */
static int run_scenario_ex(const char *name, int weapon, int alt_w,
                           int legacy_mode, int ticks,
                           uint32_t (*btn_fn)(int t), uint16_t (*w_fn)(int t),
                           uint32_t (*pmf_fn)(int t),
                           void (*setup_fn)(sim_state_t *s),
                           void (*tick_fn)(sim_state_t *s, int t),
                           trace_t *trace, sim_state_t *out_final) {
  sim_state_t a, b;
  int t, errs = 0;
  g_legacy_anims = legacy_mode;
  g_legacy_timings = legacy_mode;
  g_legacy_doubletap = legacy_mode;
  printf("-> %s (legacy=%d)\n", name, legacy_mode);

  init_sim(&a, weapon, alt_w);
  if (setup_fn)
    setup_fn(&a);
#ifdef PM319_DIFF_ORACLE
  BG_WeaponEncodeValue(a.ps.raw);
#endif
  b = a;
  b.pm.ps = &b.ps;

  for (t = 1; t <= ticks; ++t) {
    uint32_t btn, pmf;
    uint16_t w;
    if (tick_fn) {
      tick_fn(&a, t);
      tick_fn(&b, t);
    }
    btn = btn_fn ? btn_fn(t) : 0;
    w = w_fn ? w_fn(t) : (uint16_t)weapon;
    pmf = pmf_fn ? pmf_fn(t) : a.ps.pm_flags;
    errs += step_and_compare(name, t, &a, &b, btn, w, pmf);
    if (trace &&
        trace->n < (int)(sizeof(trace->state) / sizeof(trace->state[0])))
      trace->state[trace->n++] = a.ps.weapState[0].weaponState;
    if (errs)
      break;
  }
  if (out_final)
    *out_final = a;
  return errs;
}

static int run_scenario(const char *name, int weapon, int alt_w,
                        int legacy_mode, int ticks, uint32_t (*btn_fn)(int t),
                        uint16_t (*w_fn)(int t), uint32_t (*pmf_fn)(int t),
                        void (*setup_fn)(sim_state_t *s),
                        sim_state_t *out_final) {
  return run_scenario_ex(name, weapon, alt_w, legacy_mode, ticks, btn_fn, w_fn,
                         pmf_fn, setup_fn, NULL, NULL, out_final);
}

static uint32_t btn_fire_burst(int t) { return (t >= 2 && t <= 6) ? 1u : 0u; }
static uint32_t btn_reload_then_sprint(int t) {
  return (t == 2) ? 0x10u : (t == 10 ? 2u : 0u);
}
static uint32_t btn_shot_then_reload(int t) {
  return (t == 2) ? 1u : (t >= 8 ? 0x10u : 0u);
}
static uint16_t w_reload_switch(int t) { return (t >= 10) ? W_TMP : W_RIFLE; }
static uint32_t btn_ads_hold(int t) { return (t >= 2) ? 0x800u : 0u; }
static uint32_t btn_melee(int t) { return (t == 3) ? 4u : 0u; }
static uint32_t btn_offhand(int t) {
  return (t >= 2 && t <= 12) ? 0x8000u : 0u;
}
static uint32_t btn_offhand_slot0(int t) { return (t == 2) ? 0x4000u : 0u; }
static uint32_t btn_offhand_slot1(int t) { return (t == 2) ? 0x8000u : 0u; }
static uint32_t btn_offhand_slot2(int t) { return (t == 2) ? 0x10000u : 0u; }
static void setup_all_offhand_slots(sim_state_t *s) {
  s->ps.offhandSlots[0] = W_FRAG;
  s->ps.offhandSlots[1] = W_FRAG;
  s->ps.offhandSlots[2] = W_FRAG;
  s->ps.offHandIndex = 0;
}
static uint32_t btn_akimbo_both(int t) {
  return (t >= 2 && t <= 6) ? (1u | 0x100000u) : 0u;
}
static uint16_t w_doubletap(int t) {
  return (t >= 2 && t <= 4) ? W_TMP : (t >= 5 ? W_CHEYTAC : W_CHEYTAC);
}
static uint32_t pmf_sprint(int t) {
  return (t >= 10 && t <= 15) ? 0x8000u : 0u;
}
static void setup_akimbo(sim_state_t *s) {
  s->ps.dualActive = 1;
  s->ps.weapRecords[0].flags[1] = 1;
}
static void setup_throwback(sim_state_t *s) {
  s->ps.throwbackGrenadeOwner = 1;
  s->ps.throwbackGrenadeTimeLeft = 2000;
  s->ps.weapState[0].weaponState = 16;
}

/* --- 3.19 weapon states 23..34 -------------------------------------------
 * Each scenario drives the retail transition and asserts the state order the
 * 3.19 writer chain produces (0x42A443 sprint raise, 0x42A4AC sprint loop,
 * 0x42A550 sprint out, 0x42AC53 NV wear, 0x42AD4C NV loop, 0x42ADE3 NV
 * remove, 0x42A613 DTP in, 0x42A7C5 DTP loop, 0x42A6F3 DTP out, 0x42A893
 * inspect). States 29/30 have no 3.19 producer; the reserved-state handler
 * (BG_WeaponProcessReservedState) must retire them to idle. */

static uint32_t pmf_sprint_state(int t) {
  return (t >= 3 && t <= 30) ? 0x4000u : 0u; /* PMF_SPRINTING */
}

static void hook_night_vision(sim_state_t *s, int t) {
  if (t == 3)
    pm319_wr_i32(s->ps.raw, 14112, 21 * 16); /* nvg time vs cmd.serverTime */
}

static void hook_dive(sim_state_t *s, int t) {
  if (t == 3) {
    s->ps.pm_flags |= 0x40000000u; /* dive input */
    s->ps.eFlags |= 0x40000000u;   /* still diving */
  }
  if (t == 41) {
    s->ps.pm_flags &= ~0x40000000u;
    s->ps.eFlags &= ~0x40000000u;
  }
}

static uint32_t btn_inspect(int t) { return (t == 3) ? 0x4000000u : 0u; }

static void setup_reserved29(sim_state_t *s) {
  s->ps.weapState[0].weaponState = 29;
  s->ps.weapState[0].weaponTime = 96;
}
static void setup_reserved30(sim_state_t *s) {
  s->ps.weapState[0].weaponState = 30;
  s->ps.weapState[0].weaponTime = 96;
}

static void print_state_trace(const trace_t *tr) {
  int i, prev = -1;
  for (i = 0; i < tr->n; ++i) {
    if (tr->state[i] != prev)
      printf(" %d", tr->state[i]);
    prev = tr->state[i];
  }
}

static int trace_in_order(const trace_t *tr, const int *want, int count) {
  int i, j = 0;
  for (i = 0; i < tr->n && j < count; ++i)
    if (tr->state[i] == want[j])
      ++j;
  return j == count;
}

static int check_state_scenario(const char *name, const char *tag, int mode,
                                int ticks, uint32_t (*btn_fn)(int t),
                                uint32_t (*pmf_fn)(int t),
                                void (*setup_fn)(sim_state_t *s),
                                void (*tick_fn)(sim_state_t *s, int t),
                                const int *want, int want_n) {
  trace_t tr;
  sim_state_t fin;
  int errs;
  memset(&tr, 0, sizeof(tr));
  memset(&fin, 0, sizeof(fin));
  errs = run_scenario_ex(name, W_RIFLE, W_TMP, mode, ticks, btn_fn, NULL,
                         pmf_fn, setup_fn, tick_fn, &tr, &fin);
  if (errs || !trace_in_order(&tr, want, want_n) ||
      fin.ps.weapState[0].weaponState != 0) {
    printf("FAIL: %s (%s) states:", name, tag);
    print_state_trace(&tr);
    printf(" final=%d\n", fin.ps.weapState[0].weaponState);
    if (!errs)
      ++errs;
  }
  return errs;
}

int main(void) {
  int errs = 0, mode, i;
  sim_state_t fin;
  setvbuf(stdout, NULL, _IONBF, 0);
  init_all_defs();

  for (mode = 0; mode <= 1; ++mode) {
    const char *tag = mode ? "legacy=1" : "legacy=0";
    errs += run_scenario("01_stock_fire", W_RIFLE, W_TMP, mode, 25,
                         btn_fire_burst, NULL, NULL, NULL, &fin);
    if (fin.ps.ammoClip[0].ammo[0] >= 30) {
      printf("FAIL: 01_stock_fire (%s) clip=%d st=%d w=%d\n", tag,
             fin.ps.ammoClip[0].ammo[0], fin.ps.weapState[0].weaponState,
             fin.ps.weapon);
      ++errs;
    }

    errs += run_scenario("02_segmented_rel", W_SEGREL, W_TMP, mode, 40,
                         btn_reload_then_sprint, NULL, NULL, NULL, NULL);
    errs += run_scenario("03_sprint_cancel", W_RIFLE, W_TMP, mode, 30,
                         btn_reload_then_sprint, NULL, pmf_sprint, NULL, NULL);
    errs += run_scenario("04_ads_lerp", W_RIFLE, W_TMP, mode, 30, btn_ads_hold,
                         NULL, NULL, NULL, &fin);
    if (fin.ps.fWeaponPosFrac <= 0.0f) {
      printf("FAIL: 04_ads_lerp (%s) fWeaponPosFrac=0 pmf=0x%x of=0x%x st=%d\n",
             tag, fin.ps.pm_flags, fin.ps.other_flags,
             fin.ps.weapState[0].weaponState);
      ++errs;
    }

    errs += run_scenario("05_rebolt_reload", W_CHEYTAC, W_TMP, mode, 35,
                         btn_fire_burst, NULL, NULL, NULL, NULL);
    /* 06 (retail): requesting the gun being put away again raises it (state 1,
     * raise time; retail's own sub_425EE0 then restarts the idle anim 1 on
     * every hand). (legacy): it is the MW2 double-tap cancel - every hand ready
     * at once, idle anim 1 (0.5 s smooth blend back to idle in sub_58DC50,
     * matching IW4 sub_578BC0 -> sub_5754E0(1)). */
    errs += run_scenario("06_doubletap_sw", W_CHEYTAC, W_TMP, mode, 5, NULL,
                         w_doubletap, NULL, NULL, &fin);
    if (!mode) {
      if (fin.ps.weapState[0].weaponState != 1 ||
          fin.ps.weapState[0].weaponTime <= 0) {
        printf("FAIL: 06_doubletap_sw (retail) st=%d time=%d anim=%d\n",
               fin.ps.weapState[0].weaponState, fin.ps.weapState[0].weaponTime,
               fin.ps.weapState[0].weapAnim);
        ++errs;
      }
    } else if (fin.ps.weapState[0].weaponState != 0 ||
               fin.ps.weapState[0].weaponTime != 0 ||
               (fin.ps.weapState[0].weapAnim & 0x3FF) != 1) {
      printf("FAIL: 06_doubletap_sw (legacy) st=%d time=%d anim=%d\n",
             fin.ps.weapState[0].weaponState, fin.ps.weapState[0].weaponTime,
             fin.ps.weapState[0].weapAnim);
      ++errs;
    }

    /* 16: a weapon request during a reload cancels the reload in retail 3.19
     * (states 8..12 pass sub_425EE0's guard) and starts the drop; the legacy
     * switches do not change this. */
    {
      sim_state_t reload_fin, reload_leg, reload_mid;
      errs += run_scenario("16a_reload_begins", W_RIFLE, W_TMP, 0, 9,
                           btn_shot_then_reload, NULL, NULL, NULL, &reload_mid);
      if (reload_mid.ps.weapState[0].weaponState < 8 ||
          reload_mid.ps.weapState[0].weaponState > 12) {
        printf("FAIL: 16a_reload_begins st=%d time=%d\n",
               reload_mid.ps.weapState[0].weaponState,
               reload_mid.ps.weapState[0].weaponTime);
        ++errs;
      }
      errs += run_scenario("16_reload_cancel", W_RIFLE, W_TMP, 0, 10,
                           btn_shot_then_reload, w_reload_switch, NULL, NULL,
                           &reload_fin);
      errs += run_scenario("16_reload_cancel", W_RIFLE, W_TMP, 1, 10,
                           btn_shot_then_reload, w_reload_switch, NULL, NULL,
                           &reload_leg);
      if (reload_fin.ps.weapState[0].weaponState < 3 ||
          reload_fin.ps.weapState[0].weaponState > 5 ||
          memcmp(&reload_fin.ps.weapState[0], &reload_leg.ps.weapState[0],
                 sizeof(reload_fin.ps.weapState[0])) != 0) {
        printf("FAIL: 16_reload_cancel retail st=%d time=%d anim=%d / legacy "
               "st=%d time=%d anim=%d\n",
               reload_fin.ps.weapState[0].weaponState,
               reload_fin.ps.weapState[0].weaponTime,
               reload_fin.ps.weapState[0].weapAnim,
               reload_leg.ps.weapState[0].weaponState,
               reload_leg.ps.weapState[0].weaponTime,
               reload_leg.ps.weapState[0].weapAnim);
        ++errs;
      }
    }
    errs += run_scenario("07_akimbo_hand2", W_AKIMBO, W_TMP, mode, 25,
                         btn_akimbo_both, NULL, NULL, setup_akimbo, NULL);
    errs += run_scenario("08_alt_fire_gl", W_ALT_GL, W_TMP, mode, 25,
                         btn_fire_burst, NULL, NULL, NULL, NULL);
    errs += run_scenario("09_melee", W_RIFLE, W_TMP, mode, 25, btn_melee, NULL,
                         NULL, NULL, NULL);
    errs += run_scenario("10_offhand_frag", W_RIFLE, W_FRAG, mode, 35,
                         btn_offhand, NULL, NULL, NULL, NULL);
    errs += run_scenario("11_throwback", W_RIFLE, W_FRAG, mode, 25, NULL, NULL,
                         NULL, setup_throwback, NULL);
    errs += run_scenario("12_overheat", W_OVERHEAT, W_TMP, mode, 30,
                         btn_fire_burst, NULL, NULL, NULL, NULL);
    errs += run_scenario("13_melee_only", W_MELEE, W_TMP, mode, 25, btn_melee,
                         NULL, NULL, NULL, NULL);

    /* 17..21: one scenario per 3.19 weapon state in the 23..34 range. */
    {
      static const int sprint_want[] = {23, 24, 25, 0};
      static const int nv_want[] = {26, 27, 28, 0};
      static const int reserved29_want[] = {29, 0};
      static const int reserved30_want[] = {30, 0};
      static const int dtp_want[] = {31, 32, 33, 0};
      static const int inspect_want[] = {34, 0};
      errs +=
          check_state_scenario("17_sprint_states", tag, mode, 60, NULL,
                               pmf_sprint_state, NULL, NULL, sprint_want, 4);
      errs += check_state_scenario("18_night_vision", tag, mode, 45, NULL, NULL,
                                   NULL, hook_night_vision, nv_want, 4);
      errs += check_state_scenario("19_reserved_29", tag, mode, 20, NULL, NULL,
                                   setup_reserved29, NULL, reserved29_want, 2);
      errs += check_state_scenario("19b_reserved_30", tag, mode, 20, NULL, NULL,
                                   setup_reserved30, NULL, reserved30_want, 2);
      errs += check_state_scenario("20_dive_to_prone", tag, mode, 60, NULL,
                                   NULL, NULL, hook_dive, dtp_want, 4);
      errs += check_state_scenario("21_inspect", tag, mode, 30, btn_inspect,
                                   NULL, NULL, NULL, inspect_want, 2);
    }

    /* 22: deterministic attack -> reload -> weapon-swap (NAC) timeline parity
     * across legacy=0 (retail 3.19) and legacy=1. Locks state transitions from
     * fire -> reload -> drop -> swap -> raise without touching §2 pm319_reload.c. */
    {
      sim_state_t nac_t8, nac_t10, nac_t25;
      errs += run_scenario("22a_nac_pre_swap", W_RIFLE, W_TMP, mode, 9,
                           btn_shot_then_reload, NULL, NULL, NULL, &nac_t8);
      errs += run_scenario("22b_nac_cancel_drop", W_RIFLE, W_TMP, mode, 10,
                           btn_shot_then_reload, w_reload_switch, NULL, NULL,
                           &nac_t10);
      errs += run_scenario("22c_nac_swap_complete", W_RIFLE, W_TMP, mode, 35,
                           btn_shot_then_reload, w_reload_switch, NULL, NULL,
                           &nac_t25);
      if (nac_t8.ps.weapState[0].weaponState < 8 ||
          nac_t8.ps.weapState[0].weaponState > 12 ||
          nac_t10.ps.weapState[0].weaponState < 3 ||
          nac_t10.ps.weapState[0].weaponState > 5 ||
          nac_t25.ps.weapon != W_TMP) {
        printf("FAIL: 22_reload_nac_timeline (mode=%d) pre_st=%d drop_st=%d final_w=%d\n",
               mode, nac_t8.ps.weapState[0].weaponState,
               nac_t10.ps.weapState[0].weaponState, nac_t25.ps.weapon);
        ++errs;
      }
    }

    /* 23: offhandSlots[0/1/2] -> ps->offHandIndex parity (verified 1:1 against
     * retail 3.19 shard_0001:3091-3127: 0x4000->slot0, 0x8000->slot1, 0x10000->slot2). */
    {
      uint32_t (*off_fns[3])(int) = {btn_offhand_slot0, btn_offhand_slot1,
                                     btn_offhand_slot2};
      static const char *const off_names[3] = {
          "23a_offhand_slot0", "23b_offhand_slot1", "23c_offhand_slot2"};
      int slot;
      for (slot = 0; slot < 3; ++slot) {
        sim_state_t of;
        errs += run_scenario(off_names[slot], W_RIFLE, W_FRAG, mode, 3,
                             off_fns[slot], NULL, NULL,
                             setup_all_offhand_slots, &of);
        if (of.ps.offHandIndex != W_FRAG) {
          printf("FAIL: %s (mode=%d) offHandIndex=%d want=%d\n",
                 off_names[slot], mode, of.ps.offHandIndex, W_FRAG);
          ++errs;
        }
      }
    }
  }

  /* 14: BG_WeaponSwitchQuickClass golden checks */
  g_legacy_anims = 1;
  g_legacy_timings = 1;
  if (BG_WeaponSwitchQuickClass(W_TMP, 1) != 0 ||
      BG_WeaponSwitchQuickClass(W_G18, 1) != 0 ||
      BG_WeaponSwitchQuickClass(W_PP2000, 1) != 0 ||
      BG_WeaponSwitchQuickClass(W_AKIMBO, 1) != 1) {
    printf("FAIL: 14_switch_quick_class (legacy=1) tmp=%d g18=%d pp=%d ak=%d\n",
           BG_WeaponSwitchQuickClass(W_TMP, 1),
           BG_WeaponSwitchQuickClass(W_G18, 1),
           BG_WeaponSwitchQuickClass(W_PP2000, 1),
           BG_WeaponSwitchQuickClass(W_AKIMBO, 1));
    ++errs;
  }
  g_legacy_anims = 0;
  g_legacy_timings = 0;
  if (BG_WeaponSwitchQuickClass(W_TMP, 1) != 1) {
    printf("FAIL: 14_switch_quick_class (legacy=0) golden check failed\n");
    ++errs;
  }

  /* 22: 0x00426BC0 linked/combo fire gate (d197823C, def+3867, slot_w+3867) */
  {
    static const struct {
      const char *label;
      int d197823C;
      int def_3867;
      int slot_w;
      int want_fired;
    } gate_cases[] = {
      { "dvar0_sd_allow", 0, 1, W_LINK_ALLOW, 1 },
      { "dvar0_sd_block", 0, 1, W_LINK_BLOCK, 1 },
      { "dvar0_slot_bad", 0, 1, 1999,         1 },
      { "dvar1_def0",     1, 0, W_LINK_BLOCK, 1 },
      { "dvar1_sd_allow", 1, 1, W_LINK_ALLOW, 1 },
      { "dvar1_sd_block", 1, 1, W_LINK_BLOCK, 0 },
      { "dvar1_slot0",    1, 1, 0,            1 },
      { "dvar1_slot_bad", 1, 1, 1999,         0 },
    };
    size_t k;
    int saved_dvar = g_env.dvars.d197823C;
    g_legacy_anims = 0;
    g_legacy_timings = 0;
    g_legacy_doubletap = 0;
    for (k = 0; k < sizeof(gate_cases) / sizeof(gate_cases[0]); ++k) {
      sim_state_t s;
      int fired;
      init_sim(&s, W_LINKED, W_TMP);
      g_env.dvars.d197823C = gate_cases[k].d197823C;
      pm319_wr_u8(g_synth_defs[W_LINKED - W_RIFLE].raw, 3867,
                  (uint8_t)gate_cases[k].def_3867);
      pm319_wr_i32(g_synth_defs[W_LINKED - W_RIFLE].raw, 3900,
                   gate_cases[k].slot_w);
      if (step_and_compare("22_linked_fire_gate", 1, &s, &s, 1u, W_LINKED,
                           s.ps.pm_flags)) {
        ++errs;
      }
      fired = (s.ps.ammoClip[0].ammo[0] < 30);
      if (fired != gate_cases[k].want_fired) {
        printf("FAIL: 22_linked_fire_gate (%s) fired=%d want=%d clip=%d\n",
               gate_cases[k].label, fired, gate_cases[k].want_fired,
               s.ps.ammoClip[0].ammo[0]);
        ++errs;
      }
    }
    g_env.dvars.d197823C = saved_dvar;
    pm319_wr_u8(g_synth_defs[W_LINKED - W_RIFLE].raw, 3867, 1);
    pm319_wr_i32(g_synth_defs[W_LINKED - W_RIFLE].raw, 3900, W_LINK_ALLOW);
  }

  /* 23: 0x00422CF0 hold-breath clear checks active offHandIndex when weapFlags & 2 */
  {
    sim_state_t s;
    init_sim(&s, W_SCOPED, W_TMP);
    s.ps.offHandIndex = W_OFF_CL11;
    s.ps.weapFlags = 2u;
    s.ps.fWeaponPosFrac = 1.0f;
    if (step_and_compare("23_hold_breath_offhand_cl11", 1, &s, &s, 0x2801u,
                         W_SCOPED, 0x10u)) {
      ++errs;
    }
    if (s.ps.ammoClip[0].ammo[0] >= 30 || (s.ps.weapFlags & 4u) == 0) {
      printf("FAIL: 23_hold_breath_offhand_cl11 clip=%d weapFlags=0x%x\n",
             s.ps.ammoClip[0].ammo[0], s.ps.weapFlags);
      ++errs;
    }

    init_sim(&s, W_SCOPED, W_TMP);
    s.ps.offHandIndex = W_FRAG;
    s.ps.weapFlags = 2u;
    s.ps.fWeaponPosFrac = 1.0f;
    if (step_and_compare("23_hold_breath_offhand_frag", 1, &s, &s, 0x2801u,
                         W_SCOPED, 0x10u)) {
      ++errs;
    }
    if (s.ps.ammoClip[0].ammo[0] >= 30 || (s.ps.weapFlags & 4u) != 0) {
      printf("FAIL: 23_hold_breath_offhand_frag clip=%d weapFlags=0x%x\n",
             s.ps.ammoClip[0].ammo[0], s.ps.weapFlags);
      ++errs;
    }
  }

  /* 24: 0x00426BC0 & 0x00426850 fireType==7 reads offhandSlots[0]/[2], not offHandIndex/weapon2 */
  {
    int saved_dvar = g_env.dvars.d197823C;
    int32_t saved_ft = pm319_def_i32(&g_synth_defs[W_LINKED - W_RIFLE], DEF319_OFF_FIRE_TYPE);
    uint8_t saved_3877 = pm319_def_u8(&g_synth_defs[W_LINK_ALLOW - W_RIFLE], 3877);
    sim_state_t s;

    g_env.dvars.d197823C = 1;
    pm319_wr_i32(g_synth_defs[W_LINKED - W_RIFLE].raw, DEF319_OFF_FIRE_TYPE, 7);
    pm319_wr_u8(g_synth_defs[W_LINKED - W_RIFLE].raw, 3867, 1);
    pm319_wr_u8(g_synth_defs[W_LINK_ALLOW - W_RIFLE].raw, 3877, 1);

    /* Case A: offhandSlots[2] allows, offHandIndex/weapon2 block -> must fire & transfer ammo from offhandSlots[2] */
    init_sim(&s, W_LINKED, W_LINK_ALLOW);
    s.ps.weapRecords[0].extra = 10;
    s.ps.offHandIndex = W_LINK_BLOCK;
    s.ps.weapon2 = W_LINK_BLOCK;
    s.ps.offhandSlots[0] = W_LINK_BLOCK;
    s.ps.offhandSlots[2] = W_LINK_ALLOW;
    s.ps.ammoClip[1].ammo[0] = 5;
    s.ps.ammo[0].count = 0;
    if (step_and_compare("24a_ft7_slot2_allow", 1, &s, &s, 0x100000u, W_LINKED,
                         s.ps.pm_flags)) {
      ++errs;
    }
    if (s.ps.ammoClip[0].ammo[0] >= 30 || (s.ps.weapFlags & 0x100u) == 0 ||
        s.ps.ammoClip[1].ammo[0] != 4 || s.ps.ammo[0].count <= 0) {
      printf("FAIL: 24a_ft7_slot2_allow clip0=%d clip1=%d res0=%d wf=0x%x\n",
             s.ps.ammoClip[0].ammo[0], s.ps.ammoClip[1].ammo[0],
             s.ps.ammo[0].count, s.ps.weapFlags);
      ++errs;
    }

    /* Case B: offhandSlots[2] blocks, weapon2 allows -> must NOT fire */
    init_sim(&s, W_LINKED, W_LINK_ALLOW);
    s.ps.weapRecords[0].extra = 10;
    s.ps.offHandIndex = W_LINK_ALLOW;
    s.ps.weapon2 = W_LINK_ALLOW;
    s.ps.offhandSlots[0] = W_LINK_ALLOW;
    s.ps.offhandSlots[2] = W_LINK_BLOCK;
    if (step_and_compare("24b_ft7_slot2_block", 1, &s, &s, 0x100000u, W_LINKED,
                         s.ps.pm_flags)) {
      ++errs;
    }
    if (s.ps.ammoClip[0].ammo[0] != 30) {
      printf("FAIL: 24b_ft7_slot2_block fired unexpectedly clip0=%d\n",
             s.ps.ammoClip[0].ammo[0]);
      ++errs;
    }

    g_env.dvars.d197823C = saved_dvar;
    pm319_wr_i32(g_synth_defs[W_LINKED - W_RIFLE].raw, DEF319_OFF_FIRE_TYPE, saved_ft);
    pm319_wr_u8(g_synth_defs[W_LINK_ALLOW - W_RIFLE].raw, 3877, saved_3877);
  }

  /* 25: 0x00426BC0 calls 0x00428690 (ps+1432 & 0x20000 && ability 78 == 1.0f) for weapFlags 0x800000 */
  {
    int ab_slot = 0;
    if (pm319_ability_slot(78, &ab_slot)) {
      sim_state_t s;
      init_sim(&s, W_RIFLE, W_TMP);
      pm319_wr_u32(s.ps.raw, 1432, 0x20000u);
      s.ps.abilityMods[ab_slot] = 1.0f;
      if (step_and_compare("25a_sec_trig_mode2_on", 1, &s, &s, 0x80u, W_RIFLE,
                           s.ps.pm_flags)) {
        ++errs;
      }
      if (s.ps.ammoClip[0].ammo[0] >= 30 || (s.ps.weapFlags & 0x800000u) == 0) {
        printf("FAIL: 25a_sec_trig_mode2_on clip=%d wf=0x%x\n",
               s.ps.ammoClip[0].ammo[0], s.ps.weapFlags);
        ++errs;
      }

      init_sim(&s, W_RIFLE, W_TMP);
      pm319_wr_u32(s.ps.raw, 1432, 0x20000u);
      s.ps.abilityMods[ab_slot] = 0.0f;
      if (step_and_compare("25b_sec_trig_mode2_off", 1, &s, &s, 0x81u, W_RIFLE,
                           s.ps.pm_flags)) {
        ++errs;
      }
      if (s.ps.ammoClip[0].ammo[0] >= 30 || (s.ps.weapFlags & 0x800000u) != 0) {
        printf("FAIL: 25b_sec_trig_mode2_off clip=%d wf=0x%x\n",
               s.ps.ammoClip[0].ammo[0], s.ps.weapFlags);
        ++errs;
      }
    }
  }

  /* 26: 0x00423CF0 switch between non-overheat weapons preserves heat/charge fields */
  {
    sim_state_t s;
    init_sim(&s, W_RIFLE, W_TMP);
    pm319_wr_i32(s.ps.raw, 672, 123);
    pm319_wr_i32(s.ps.raw, 676, 2);
    if (step_and_compare("26_switch_heat_latch_unsigned", 1, &s, &s, 0u, W_TMP,
                         s.ps.pm_flags)) {
      ++errs;
    }
    if (pm319_rd_i32(s.ps.raw, 672) != 123 || pm319_rd_i32(s.ps.raw, 676) != 2) {
      printf("FAIL: 26_switch_heat_latch_unsigned h672=%d h676=%d\n",
             pm319_rd_i32(s.ps.raw, 672), pm319_rd_i32(s.ps.raw, 676));
      ++errs;
    }
  }

  /* 27: 0x00425040 pm319_check_for_reload blocks on pm_flags & 0x80000, not other_flags */
  {
    sim_state_t s;
    init_sim(&s, W_RIFLE, W_TMP);
    s.ps.ammoClip[0].ammo[0] = 10;
    s.ps.other_flags = 0x80000u;
    if (step_and_compare("27a_reload_other_flags_80000", 1, &s, &s, 0x10u, W_RIFLE,
                         0u)) {
      ++errs;
    }
    if (s.ps.weapState[0].weaponState < 8 || s.ps.weapState[0].weaponState > 12) {
      printf("FAIL: 27a_reload_other_flags_80000 st=%d (should reload)\n",
             s.ps.weapState[0].weaponState);
      ++errs;
    }

    init_sim(&s, W_RIFLE, W_TMP);
    s.ps.ammoClip[0].ammo[0] = 10;
    s.ps.other_flags = 0u;
    if (step_and_compare("27b_reload_pm_flags_80000", 1, &s, &s, 0x10u, W_RIFLE,
                         0x80000u)) {
      ++errs;
    }
    if (s.ps.weapState[0].weaponState != 0) {
      printf("FAIL: 27b_reload_pm_flags_80000 st=%d (should stay 0)\n",
             s.ps.weapState[0].weaponState);
      ++errs;
    }
  }

  /* 28: M1014 pump reload NAC (non-segmented 250ms & segmented first-phase 550ms/600ms)
   * Verified against iw4mp.c sub_576370 (SetReloadAddAmmoDelay), sub_576580 (BeginReload),
   * sub_576690 (BeginWeaponChange), sub_579B60 (ProcessState), and pm319_reload.c. */
  for (mode = 0; mode <= 1; ++mode) {
    const char *tag = mode ? "legacy=1" : "legacy=0";
    sim_state_t s;
    int t;
    g_legacy_anims = mode;
    g_legacy_timings = mode;
    g_legacy_doubletap = mode;

    /* 28a: non-segmented M1014: weaponDelay=250ms at both bg_legacyAnims=0 and 1.
     * Early swap at t=16 (240ms) enters normal WEAPON_DROPPING; swap at t=17 (256ms)
     * hits delayedAction=1 -> 0ms drop to WEAPON_RAISING, clip=4, needsRechamber=1. */
    init_sim(&s, W_M1014_NONSEG, W_TMP);
    s.ps.ammoClip[0].ammo[0] = 4;
    s.ps.weapRecords[0].flags[3] = 1;
    errs += step_and_compare("28a_m1014_nonseg_reload", 1, &s, &s, 0x10u,
                             W_M1014_NONSEG, 0u);
    if (s.ps.weapState[0].weaponState != 8 || s.ps.weapState[0].weaponDelay != 250) {
      printf("FAIL: 28a_m1014_nonseg_init (%s) st=%d delay=%d\n", tag,
             s.ps.weapState[0].weaponState, s.ps.weapState[0].weaponDelay);
      ++errs;
    }
    for (t = 2; t <= 15; ++t) {
      errs += step_and_compare("28a_m1014_nonseg_wait", t, &s, &s, 0u,
                               W_M1014_NONSEG, 0u);
    }
    {
      sim_state_t early = s;
      early.pm.ps = &early.ps;
      errs += step_and_compare("28a_m1014_nonseg_early240", 16, &early, &early,
                               0u, W_TMP, 0u);
      if (early.ps.weapon != W_M1014_NONSEG ||
          early.ps.weapState[0].weaponState != 3 ||
          early.ps.weapState[0].weaponTime <= 0) {
        printf("FAIL: 28a_m1014_nonseg_early240 (%s) w=%d st=%d time=%d\n", tag,
               early.ps.weapon, early.ps.weapState[0].weaponState,
               early.ps.weapState[0].weaponTime);
        ++errs;
      }
    }
    errs += step_and_compare("28a_m1014_nonseg_tick16", 16, &s, &s, 0u,
                             W_M1014_NONSEG, 0u);
    errs += step_and_compare("28a_m1014_nonseg_nac250", 17, &s, &s, 0u,
                             W_TMP, 0u);
    if (s.ps.weapon != W_TMP || s.ps.weapState[0].weaponState != 1 ||
        s.ps.ammoClip[0].ammo[0] != 4 || s.ps.weapRecords[0].flags[3] != 1) {
      printf("FAIL: 28a_m1014_nonseg_nac250 (%s) w=%d st=%d clip=%d rec3=%d\n",
             tag, s.ps.weapon, s.ps.weapState[0].weaponState,
             s.ps.ammoClip[0].ammo[0], s.ps.weapRecords[0].flags[3]);
      ++errs;
    }

    /* 28b: segmented M1014 first phase (WEAPON_RELOAD_START=10, iReloadStartAddTime=600,
     * iRechamberBoltTime=550). legacy=1 clamps weaponDelay to 550ms (IW4 sub_576370),
     * firing 0ms NAC at t=36 (560ms); legacy=0 keeps 600ms (check_for_rechamber requires
     * state 12 on segmented guns), so t=36 drops normally and t=39 (608ms) fires 0ms NAC. */
    init_sim(&s, W_M1014_SEG, W_TMP);
    s.ps.ammoClip[0].ammo[0] = 4;
    s.ps.weapRecords[0].flags[3] = 1;
    errs += step_and_compare("28b_m1014_seg_reload", 1, &s, &s, 0x10u,
                             W_M1014_SEG, 0u);
    if (s.ps.weapState[0].weaponState != 10 ||
        s.ps.weapState[0].weaponDelay != (mode ? 550 : 600)) {
      printf("FAIL: 28b_m1014_seg_init (%s) st=%d delay=%d\n", tag,
             s.ps.weapState[0].weaponState, s.ps.weapState[0].weaponDelay);
      ++errs;
    }
    for (t = 2; t <= 35; ++t) {
      errs += step_and_compare("28b_m1014_seg_wait", t, &s, &s, 0u,
                               W_M1014_SEG, 0u);
    }
    if (mode) {
      errs += step_and_compare("28b_m1014_seg_nac550", 36, &s, &s, 0u,
                               W_TMP, 0u);
      if (s.ps.weapon != W_TMP || s.ps.weapState[0].weaponState != 1 ||
          s.ps.ammoClip[0].ammo[0] != 4 || s.ps.weapRecords[0].flags[3] != 1) {
        printf("FAIL: 28b_m1014_seg_nac550 (%s) w=%d st=%d clip=%d rec3=%d\n",
               tag, s.ps.weapon, s.ps.weapState[0].weaponState,
               s.ps.ammoClip[0].ammo[0], s.ps.weapRecords[0].flags[3]);
        ++errs;
      }
    } else {
      sim_state_t at550 = s;
      at550.pm.ps = &at550.ps;
      errs += step_and_compare("28b_m1014_seg_550_nodrop", 36, &at550, &at550,
                               0u, W_TMP, 0u);
      if (at550.ps.weapon != W_M1014_SEG ||
          at550.ps.weapState[0].weaponState != 3 ||
          at550.ps.weapState[0].weaponTime <= 0) {
        printf("FAIL: 28b_m1014_seg_550_nodrop (%s) w=%d st=%d time=%d\n", tag,
               at550.ps.weapon, at550.ps.weapState[0].weaponState,
               at550.ps.weapState[0].weaponTime);
        ++errs;
      }
      for (t = 36; t <= 38; ++t) {
        errs += step_and_compare("28b_m1014_seg_wait600", t, &s, &s, 0u,
                                 W_M1014_SEG, 0u);
      }
      errs += step_and_compare("28b_m1014_seg_nac600", 39, &s, &s, 0u,
                               W_TMP, 0u);
      if (s.ps.weapon != W_TMP || s.ps.weapState[0].weaponState != 1 ||
          s.ps.ammoClip[0].ammo[0] != 4 || s.ps.weapRecords[0].flags[3] != 1) {
        printf("FAIL: 28b_m1014_seg_nac600 (%s) w=%d st=%d clip=%d rec3=%d\n",
               tag, s.ps.weapon, s.ps.weapState[0].weaponState,
               s.ps.ammoClip[0].ammo[0], s.ps.weapRecords[0].flags[3]);
        ++errs;
      }
    }
  }

  /* 29: Weapon-swap & delayedAction edge cases verified from iw4mp.c:
   *  - 29a Adelia: delayedAction + PMF_SPRINTING -> 0ms WEAPON_SPRINT_LOOP (24)
   *  - 29b Offhand NAC: delayedAction + CMD_BUTTON_FRAG -> 0ms WEAPON_OFFHAND_PREPARE (17)
   *  - 29c Sprint-swap: PM_BeginWeaponChange skips drop weapAnim while PMF_SPRINTING */
  for (mode = 0; mode <= 1; ++mode) {
    const char *tag = mode ? "legacy=1" : "legacy=0";
    sim_state_t s;
    int t;
    g_legacy_anims = mode;
    g_legacy_timings = mode;
    g_legacy_doubletap = mode;

    /* 29a: Adelia */
    init_sim(&s, W_M1014_NONSEG, W_TMP);
    s.ps.ammoClip[0].ammo[0] = 4;
    errs += step_and_compare("29a_adelia_reload", 1, &s, &s, 0x10u,
                             W_M1014_NONSEG, 0u);
    for (t = 2; t <= 16; ++t) {
      errs += step_and_compare("29a_adelia_wait", t, &s, &s, 0u,
                               W_M1014_NONSEG, 0u);
    }
    errs += step_and_compare("29a_adelia_sprint", 17, &s, &s, 0u,
                             W_M1014_NONSEG, 0x4000u);
    if (s.ps.weapState[0].weaponState != 24 || s.ps.weapState[0].weaponTime != 0 ||
        s.ps.ammoClip[0].ammo[0] != 4) {
      printf("FAIL: 29a_adelia (%s) st=%d time=%d clip=%d\n", tag,
             s.ps.weapState[0].weaponState, s.ps.weapState[0].weaponTime,
             s.ps.ammoClip[0].ammo[0]);
      ++errs;
    }

    /* 29b: Offhand/Equipment NAC */
    {
      int32_t saved_off_cls =
          pm319_def_i32(&g_synth_defs[W_FRAG - W_RIFLE], 1436);
      pm319_wr_i32(g_synth_defs[W_FRAG - W_RIFLE].raw, 1436, 1);
      init_sim(&s, W_M1014_NONSEG, W_TMP);
      s.ps.ammoClip[0].ammo[0] = 4;
      s.ps.ammo[2].ammoIndex = W_FRAG - W_RIFLE + 1;
      s.ps.ammo[2].count = 1;
      s.ps.ammoClip[2].clipIndex = s.ps.ammo[2].ammoIndex;
      s.ps.ammoClip[2].ammo[0] = 1;
      errs += step_and_compare("29b_offhand_nac_reload", 1, &s, &s, 0x10u,
                               W_M1014_NONSEG, 0u);
      for (t = 2; t <= 16; ++t) {
        errs += step_and_compare("29b_offhand_nac_wait", t, &s, &s, 0u,
                                 W_M1014_NONSEG, 0u);
      }
      errs += step_and_compare("29b_offhand_nac_frag", 17, &s, &s, 0x4000u,
                               W_M1014_NONSEG, 0u);
      pm319_wr_i32(g_synth_defs[W_FRAG - W_RIFLE].raw, 1436, saved_off_cls);
      if (s.ps.weapState[0].weaponState != 17 || (s.ps.weapFlags & 2u) == 0 ||
          s.ps.ammoClip[0].ammo[0] != 4) {
        printf("FAIL: 29b_offhand_nac (%s) st=%d wf=0x%x clip=%d\n", tag,
               s.ps.weapState[0].weaponState, s.ps.weapFlags,
               s.ps.ammoClip[0].ammo[0]);
        ++errs;
      }
    }

    /* 29c: Sprint-swap skips drop weapAnim (iw4mp.c sub_576690 / pm319_switch.c) */
    init_sim(&s, W_RIFLE, W_TMP);
    s.ps.weapState[0].weaponState = 24;
    s.ps.weapState[0].weapAnim = 0x1B;
    errs += step_and_compare("29c_sprint_swap", 1, &s, &s, 0u, W_TMP, 0x4000u);
    if ((s.ps.weapState[0].weaponState != 3 && s.ps.weapState[0].weaponState != 4) ||
        (s.ps.weapState[0].weapAnim & 0x3FF) != 0x1B) {
      printf("FAIL: 29c_sprint_swap (%s) st=%d anim=0x%x\n", tag,
             s.ps.weapState[0].weaponState, s.ps.weapState[0].weapAnim);
      ++errs;
    }

    /* 29d: CheyTac -> USP quick drop (state 4, anim 22 with ammo / anim 24 empty, quickDropTime=250) */
    init_sim(&s, W_CHEYTAC, W_USP);
    errs += step_and_compare("29d_cheytac_usp_quick_drop", 1, &s, &s, 0u, W_USP, 0u);
    if (s.ps.weapState[0].weaponState != 4 ||
        (s.ps.weapState[0].weapAnim & 0x3FF) != 22 ||
        s.ps.weapState[0].weaponTime != 250) {
      printf("FAIL: 29d_cheytac_usp_quick_drop (%s) st=%d anim=%d time=%d\n", tag,
             s.ps.weapState[0].weaponState, s.ps.weapState[0].weapAnim & 0x3FF,
             s.ps.weapState[0].weaponTime);
      ++errs;
    }
    init_sim(&s, W_CHEYTAC, W_USP);
    s.ps.ammoClip[0].ammo[0] = 0;
    errs += step_and_compare("29d_cheytac_usp_empty_quick_drop", 1, &s, &s, 0u, W_USP, 0u);
    if (s.ps.weapState[0].weaponState != 4 ||
        (s.ps.weapState[0].weapAnim & 0x3FF) != 24 ||
        s.ps.weapState[0].weaponTime != 250) {
      printf("FAIL: 29d_cheytac_usp_empty_quick_drop (%s) st=%d anim=%d time=%d\n", tag,
             s.ps.weapState[0].weaponState, s.ps.weapState[0].weapAnim & 0x3FF,
             s.ps.weapState[0].weaponTime);
      ++errs;
    }
  }

  /* 15: 10,000 randomized fuzz ticks across real 3.19 weapons + synthetic
   * weapons */
  {
    sim_state_t a, b;
    uint32_t rng = 0x13579BDFu;
    int real_ids[64], n_real = 0;
    for (i = 1; i < W_RIFLE && n_real < 64; ++i) {
      if (g_env.defs[i] &&
          pm319_def_i32(g_env.defs[i], DEF319_OFF_WEAP_TYPE) == 0)
        real_ids[n_real++] = i;
    }
    if (n_real == 0)
      real_ids[n_real++] = W_RIFLE;

    init_sim(&a, real_ids[0], W_TMP);
#ifdef PM319_DIFF_ORACLE
    BG_WeaponEncodeValue(a.ps.raw);
#endif
    b = a;
    b.pm.ps = &b.ps;
    for (i = 1; i <= 10000; ++i) {
      rng = rng * 1664525u + 1013904223u;
      g_legacy_anims = (int)((rng >> 1) & 1u);
      g_legacy_doubletap = (int)((rng >> 2) & 1u);
      uint32_t btn = ((rng >> 4) & 1u) | (((rng >> 5) & 1u) ? 0x800u : 0u) |
                     (((rng >> 6) & 7u) == 0 ? 0x10u : 0u) |
                     (((rng >> 9) & 15u) == 0 ? 4u : 0u);
      uint16_t w = (uint16_t)real_ids[(rng >> 16) % (uint32_t)n_real];
      a.ps.weapons[0] = w;
      b.ps.weapons[0] = w;
      if ((i % 250) == 0) {
        a.ps.ammoClip[0].ammo[0] = 30;
        b.ps.ammoClip[0].ammo[0] = 30;
        a.ps.ammo[0].count = 120;
        b.ps.ammo[0].count = 120;
      }
      if (step_and_compare("15_fuzz", i, &a, &b, btn, w, a.ps.pm_flags)) {
        ++errs;
        break;
      }
    }
  }

  if (errs == 0) {
    printf("PASS: test_codol_319_pmweapon_diff (all scenarios + 10000 fuzz "
           "ticks, 0 diffs)\n");
    return 0;
  }
  printf("FAIL: test_codol_319_pmweapon_diff (%d errors)\n", errs);
  return 1;
}
