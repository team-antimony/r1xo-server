/* codoMP_319: run 3.19's own PM_Weapon (codol_319_pmweapon_gen.c) for a player
 * instead of the retained IW3 weapon code, with codol_319NativeWeapons 1.
 * docs/CODOMP319_WEAPONS.md "Integration design".
 *
 * Each client keeps a 3.19-layout playerState (CODOL_319_PS_SIZE) that owns the
 * weapon state between frames. Per frame: the movement / view fields the 3.19
 * code reads are copied in from the engine's playerState (offset table below,
 * from the exported field tables: 3.19 offset <- engine offset), weapon ids are
 * put in 3.19's numbering, the inventory comes from CODOL_QABuildPlayerArrays
 * (weapons +756, clips +1172, reserves +1052); the 3.19 pmove_t gets the
 * usercmd in 3.19's 44-byte layout. After the run the weapon state, the ADS
 * fraction and the shot count go back to the engine fields the game code and
 * the snapshot read, and each event the 3.19 code queued (ps+264 sequence,
 * {event, parameter} x4 at +268) becomes the engine's event (inverse of
 * codol_319_event_map.inc). SPDX-License-Identifier: AGPL-3.0-or-later */
#include "bg_public.h"
#include "codol_319_anims.h"
#include "codol_319_csmap.h"
#include "codol_319_entities.h"
#include "codol_319_pmweapon.h"
#include "codol_319_weapon_state_map.h"
#include "codol_animation_tables.h"
#include "codol_debug_spec.h"
#include "codol_engine_state.h"
#include "codol_player_arrays.h"
#include "codol_qa_inventory.h"
#include "codol_usercmd.h"
#include "codol_weapon_input.h"
#include "cvar.h"
#include "player.h"
#include "q_shared.h"
#include "qcommon_io.h"
#include "server.h"
#include "sys_main.h"
#include "xassets/weapondef.h"
#include <math.h>

/* PMW_PRINTF_DEFINED: per-event diagnostics, printed only with
 * codol_319TracePmWeapon 1 (they wrote ~4 KB/s to the log of a 5-player match,
 * 2026-11-26) */
static int pmw_trace_flag(void) {
  static const cvar_t *f;
  if (!f)
    f = Cvar_FindVar("codol_319TracePmWeapon");
  return f && f->integer;
}
#define PMW_PRINTF(...)                                                        \
  do {                                                                         \
    if (pmw_trace_flag())                                                      \
      Com_Printf(__VA_ARGS__);                                                 \
  } while (0)
#include "cmd.h"
#include "codol_configstrings.h"
#include "codol_playerstate_ext.h"
#include "codol_weapon_bits.h"
#include "codol_weapon_state.h"
#include "g_shared.h"
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* _g_missile.asm: (parent, start, velocity, weapon, rotate, magic bullet, fuse
 * ms) */
gentity_t *G_FireGrenade(gentity_t *parent, const float *start,
                         const float *dir, int weapon, unsigned char rotate,
                         int magicBullet, int time);
extern void __cdecl BG_SetConditionValue(int client, int condition,
                                         unsigned long long value);
static void fix_engine_anim_type(unsigned w);

/* bg_local.h is C++; the engine function that queues a playerState event */
void __cdecl BG_AddPredictableEventToPlayerstate(int newEvent,
                                                 unsigned int eventParm,
                                                 struct playerState_s *ps);
int __cdecl BG_AnimScriptEvent(struct playerState_s *ps, int event,
                               int isContinue,
                               int force); /* _bg_animation_mp */
int BG_GetNumWeapons(void);
unsigned CODOL_319RequestedWeapon(int client); /* sv_client.c */
unsigned CODOL_319RequestedWeapon2(
    int client); /* sv_client.c: cmd+22, the pair's second weapon */
unsigned
CODOL_319RequestedOffhand(int client); /* sv_client.c: cmd+24, the offhand */

/* 3.19 playerState offset <- engine playerState offset (4 bytes each): the
 * inputs */
static const unsigned short ps_in[][2] = {
    {0, 0},                           /* commandTime */
    {4, 4},                           /* pm_type */
    {8, 24},                          /* pm_time */
    {12, 12},                         /* pm_flags */
    {44, 8},                          /* bobCycle */
    {48, 28},   {52, 32},   {56, 36}, /* origin */
    {60, 40},   {64, 44},   {68, 48}, /* velocity */
    {164, 88},                        /* gravity */
    {176, 96},                        /* speed */
    {192, 112},                       /* groundEntityNum */
    {220, 140},                       /* legsAnim */
    {228, 148},                       /* torsoAnim */
    {260, 176},                       /* eFlags */
    {344, 220},                       /* clientNum */
    {352, 264}, {356, 268},           /* viewangles */
    {364, 276},                       /* viewHeightTarget */
    {368, 280},                       /* viewHeightCurrent */
};
#define PS319_PM_FLAGS 12
#define PS319_OTHER_FLAGS 16
#define PS319_GRENADE_TIME 72
#define PS319_THROWBACK_OWNER 76
#define PS319_EVENT_SEQ 264
#define PS319_EVENTS 268
#define PS319_CURSOR_HINT_ENT 596
#define PS319_MANTLE_FLAGS 696
#define PS319_WEAPSTATE 700
#define PS319_WEAPON 1016
#define PS319_OFFHAND 996
#define PS319_ADS 1028
#define PS319_WEAP_FLAGS                                                       \
  1024 /* bit 0 = queued reload request (consumed by 0x425040) */
#define PS319_WEAPONS 756
#define PS319_RECORDS 816
#define PS319_RESERVES 1052
#define PS319_CLIPS 1172
#define PS319_DUAL_ACTIVE                                                      \
  1048 /* 1 = the held gun is dual-wielded (set by the raise, sub_424470) */

static unsigned char ps319[MAX_CLIENTS][CODOL_319_PS_SIZE];
static void history_record(int client, int command_time,
                           const unsigned char *ps);
static unsigned char pm319[CODOL_319_PM_SIZE], pml319[0x200];
static int started[MAX_CLIENTS];
/* ps+14116: the server time of the player's last respawn. The client's respawn
 * handler (cgame 0x461440) sets it from the respawning snapshot's serverTime;
 * PM_Weapon_CheckForChangeWeapon (0x425EE0) ignores a request for weapon 0
 * (empty hands) until 200 ms after it. It lies past the networked playerState,
 * so nothing else fills it here. */
#define PS319_RESPAWN_TIME 14116
static int respawn_time[MAX_CLIENTS];
static int engine_event_of[256]; /* 3.19 event -> engine BGEvent, -1 none */
/* codol_319AnimEvents 0: the 3.19 weapon events play no third-person body
 * animation (copy_out) */
static int SV_319_ANIM_EVENTS_OFF(void) {
  const cvar_t *v = Cvar_FindVar("bg_weaponAnimEvents");
  const cvar_t *alias = Cvar_FindVar("codol_319AnimEvents");
  /* Registered as CVAR_INT: read integer, never the union's string pointer. */
  int off = v && v->integer == 0;
  /* one-release alias: a value set through the old name still applies */
  if (!off && alias && alias->integer == 0)
    off = 1;
  return off;
}

/* rcon codol_319dumpdef <first> [last]: the server's own 3.19 definitions (the
 * records its PM_Weapon runs on, composed ones included) to
 * codol_319defs_server.bin in the working directory, in r1-mod
 * cx_weapdefidx319's format ("R1WI", count, then u32 index, 64-byte name,
 * 4,124-byte record), to diff against what the client predicts on. */
static void cmd_dumpdef(void) {
  int first = Cmd_Argc() >= 2 ? atoi(Cmd_Argv(1)) : CODOL_319_COMPOSED_FIRST,
      last = Cmd_Argc() >= 3 ? atoi(Cmd_Argv(2)) : first, i;
  unsigned count = 0;
  char name[64];
  FILE *f = fopen("codol_319defs_server.bin", "wb");
  if (!f)
    return;
  fwrite("R1WI", 1, 4, f);
  fwrite(&count, 4, 1, f);
  for (i = first; i <= last && i < 2048; ++i) {
    const unsigned char *def = BG_WeaponDef(i);
    const char *n319 = CODOL_319WeaponName((unsigned)i);
    unsigned u = (unsigned)i;
    if (!def)
      continue;
    memset(name, 0, sizeof(name));
    if (n319)
      strncpy(name, n319, sizeof(name) - 1);
    fwrite(&u, 4, 1, f);
    fwrite(name, 1, sizeof(name), f);
    fwrite(def, 1, 4124, f);
    ++count;
  }
  fseek(f, 4, SEEK_SET);
  fwrite(&count, 4, 1, f);
  fclose(f);
  Com_Printf(CON_CHANNEL_SERVER,
             "codol_319dumpdef: %u definition(s) of %d..%d to "
             "codol_319defs_server.bin\n",
             count, first, last);
}

/* bg_weaponDispatch: 0 = 3.19's own PM_Weapon (retail, the default), 1 = the
 * retained IW3 weapon code. A developer debug switch only; serverinfo keeps
 * telling 3.19 clients that the 3.19 dispatcher is authoritative. */
static int weapon_dispatch_retained(void) {
  static const cvar_t *flag;
  if (!flag)
    flag = Cvar_FindVar("bg_weaponDispatch");
  return flag && flag->integer == 1;
}

/* The 3.19 weapon definitions, once (the files sit next to codol_319TypesPath,
 * like r1-mod_ncs319.tsv).  Called from the weapon mapping as well as the first
 * PM_Weapon: loaded only at the first pmove, a joining player's first snapshots
 * named the held gun by its plain id (no model: empty hands) and the composed
 * id came a second later (live 2026-11-19). */
static void load_anims(void);
void BG_WeaponDefEnsureLoaded(void) {
  static int loaded;
  if (loaded || weapon_dispatch_retained())
    return;
  {
    const cvar_t *types = CODOL_319TypesPathCvar();
    char dir[260] = "";
    const char *slash;
    if (types && types->string[0] &&
        ((slash = strrchr(types->string, 0x5C)) ||
         (slash = strrchr(types->string, '/'))))
      snprintf(dir, sizeof(dir), "%.*s", (int)(slash - types->string + 1),
               types->string);
    loaded = 1;
    BG_WeaponDefLoad(dir);
    load_anims();
    Com_Printf(CON_CHANNEL_SERVER,
               "3.19 PM_Weapon: %u weapon definitions (%u native) from %s\n",
               BG_WeaponDefsLoaded(), BG_WeaponDefsNative(),
               dir[0] ? dir : "(no codol_319TypesPath)");
  }
}

static void build_event_map(void) {
  static int built;
  int e, n;
  if (built)
    return;
  for (e = 0; e < 256; ++e)
    engine_event_of[e] = -1;
  for (e = 0; e < 512; ++e)
    if ((n = CODOL_319EventFromEngine((unsigned)e)) > 0 && n < 256 &&
        engine_event_of[n] < 0)
      engine_event_of[n] = e;
  /* 3.19's server-side variants (EV_SV_FIRE_WEAPON,
   * EV_SV_FIRE_WEAPON_SPECIAL_ONE/TWO ...) are the engine's event of the same
   * name without SV_: the shot the game code fires a bullet for */
  for (n = 1; n < CODOL_319_EVENTS && n < 256; ++n) {
    const char *name = CODOL_319EventName((unsigned)n);
    char plain[64];
    int k;
    if (engine_event_of[n] >= 0 || strncmp(name, "EV_SV_", 6))
      continue;
    snprintf(plain, sizeof(plain), "EV_%s", name + 6);
    if (strstr(plain, "_SPECIAL_"))
      *strstr(plain, "_SPECIAL_") = 0;
    for (k = 1; k < CODOL_319_EVENTS; ++k)
      if (!strcmp(CODOL_319EventName((unsigned)k), plain) &&
          engine_event_of[k] >= 0) {
        engine_event_of[n] = engine_event_of[k];
        break;
      }
    /* A dual-wielded gun's left-hand shot (EV_SV_FIRE_WEAPON_LEFT,
     * ..._LASTSHOT_LEFT): the engine has one hand, so it is the engine's shot
     * of the same name without _LEFT. Unmapped, the left gun fired no bullet on
     * the server (akimbo .44 / TMP, 2026-11-18: 36 left shots -> engine -1). */
    if (engine_event_of[n] < 0) {
      size_t len = strlen(plain);
      if (len > 5 && !strcmp(plain + len - 5, "_LEFT")) {
        plain[len - 5] = 0;
        for (k = 1; k < CODOL_319_EVENTS; ++k)
          if (!strcmp(CODOL_319EventName((unsigned)k), plain) &&
              engine_event_of[k] >= 0) {
            engine_event_of[n] = engine_event_of[k];
            break;
          }
      }
    }
  }
  built = 1;
}

static void put32(unsigned char *p, unsigned off, uint32_t v) {
  memcpy(p + off, &v, 4);
}
static uint32_t get32(const unsigned char *p, unsigned off) {
  uint32_t v;
  memcpy(&v, p + off, 4);
  return v;
}

/* 3.19 names a gun's alternate-fire weapon "altfire" + the gun's name (309
 * csg12sscny_mp -> 142 altfirecsg12sscny_mp); the engine links the two through
 * the gun's altWeaponIndex. Its alt weapon has no 3.19 name of its own, so
 * CODOL_319WeaponForClient gave 0 and 3.19's PM_Weapon looped on "switch to
 * weapon 0" when the Liberty's alt fire was selected (key 3, live 2026-11-17).
 */
static int alt319_of(int id319) {
  static int cache[4096]; /* 0 unknown, -1 none */
  const char *name;
  char alt[96];
  int r;
  if (id319 <= 0)
    return 0;
  if (id319 >= (int)CODOL_319_COMPOSED_FIRST) {
    /* a composed gun's alternate fire is the client's own composition, in the
     * slot after it that CODOL_319ComposedSlot reserved (an empty text) */
    const char *next = CODOL_319ComposedText(
        (unsigned)(id319 + 1 - (int)CODOL_319_COMPOSED_FIRST));
    if (next && !next[0]) {
      BG_WeaponDefEnsure(id319 + 1);
      return id319 + 1;
    }
    return 0;
  }
  if (id319 < 4096 && cache[id319])
    return cache[id319] > 0 ? cache[id319] : 0;
  name = CODOL_319WeaponName((unsigned)id319);
  r = 0;
  if (name && name[0]) {
    snprintf(alt, sizeof(alt), "altfire%s", name);
    r = CODOL_319WeaponId(alt);
  }
  if (id319 < 4096 && BG_WeaponDefsLoaded())
    cache[id319] = r > 0 ? r : -1;
  return r > 0 ? r : 0;
}

/* the plain gun a composed weapon is built on (itself when plain) */
static int plain_of(int id) {
  const char *text;
  char tag[16];
  unsigned base = 0;
  if (id < (int)CODOL_319_COMPOSED_FIRST)
    return id;
  text = CODOL_319ComposedText((unsigned)(id - (int)CODOL_319_COMPOSED_FIRST));
  return text && sscanf(text, "%15s %u", tag, &base) == 2 ? (int)base : 0;
}

/* is b the alternate fire of gun a, in either of the client's namings (the
 * composed slot after a composed gun, or the plain "altfire<name>" of its
 * base)? */
static int is_alt_of(int a, int b) {
  if (a <= 0 || b <= 0)
    return 0;
  return b == alt319_of(a) || b == alt319_of(plain_of(a));
}

static void ensure_listed(unsigned char *ps, int id) {
  unsigned i;
  for (i = 0; i < 15; ++i)
    if ((int)get32(ps, PS319_WEAPONS + 4 * i) == id)
      return;
  for (i = 0; i < 15; ++i)
    if (!get32(ps, PS319_WEAPONS + 4 * i)) {
      put32(ps, PS319_WEAPONS + 4 * i, (uint32_t)id);
      return;
    }
}

/* follow the client: when it asks for the alternate fire of the gun it holds
 * (or for the gun while holding the alternate fire), in whichever naming it
 * uses, the two records link each other and both are in the inventory */
static void pair_alt(unsigned char *ps, int held, int req) {
  int gun, alt;
  if (held <= 0 || req <= 0 || held == req)
    return;
  if (is_alt_of(held, req)) {
    gun = held;
    alt = req;
  } else if (is_alt_of(req, held)) {
    gun = req;
    alt = held;
  } else
    return;
  BG_WeaponDefEnsure(gun);
  BG_WeaponDefEnsure(alt);
  BG_WeaponDefSetAltLink(gun, alt);
  BG_WeaponDefSetAltLink(alt, gun);
  ensure_listed(ps, gun);
  ensure_listed(ps, alt);
}

static int engine_to_319(const playerState_t *eps, int client, unsigned w) {
  int r;
  unsigned p;
  if (!w)
    return 0;
  (void)eps;
  /* CODOL_319WeaponFromEngine also names an alternate fire (cached); no
   * per-frame scan here */
  if ((r = CODOL_319WeaponForClient(client, w)) > 0)
    return r;
  {
    /* say once per engine weapon what could not be mapped (name, and which gun
     * names it as its alt) */
    static unsigned char said[2048];
    if (w < 2048 && !said[w]) {
      const struct WeaponDef *def =
          (int)w < BG_GetNumWeapons() ? BG_GetWeaponDef((int)w) : NULL;
      unsigned owner = 0;
      said[w] = 1;
      for (p = 1; (int)p < BG_GetNumWeapons() && !owner; ++p) {
        const struct WeaponDef *pd = BG_GetWeaponDef((int)p);
        if (pd && pd->altWeaponIndex == w)
          owner = p;
      }
      Com_Printf(CON_CHANNEL_SERVER,
                 "3.19 pmweapon: engine weapon %u '%s' has no 3.19 id (alt of "
                 "engine %u '%s')\n",
                 w, def && def->szInternalName ? def->szInternalName : "?",
                 owner,
                 owner && BG_GetWeaponDef((int)owner)->szInternalName
                     ? BG_GetWeaponDef((int)owner)->szInternalName
                     : "");
    }
  }
  return 0;
}

static void ammo_in(const playerState_t *eps, unsigned char *ps);

static int def_keys(int id, int *ammo_key, int *clip_key);
/* an empty 3.19 clip record: key 0, or -1 as the inventory builder hands empty
 * slots over (the restored alternate fire clip found no 0 slot among -1s and
 * was dropped every frame, live 2026-11-17) */
static int clip_slot_free(const unsigned char *ps, unsigned i) {
  int key = (int)get32(ps, PS319_CLIPS + 12 * i);
  return key == 0 || key == -1;
}
static unsigned long long ci_sum[4], ci_calls;
/* the engine's inventory as it stood right after our write-back last frame, per
 * client (engine_delta's baseline) */
static codol_player_array_updates_t engine_last[MAX_CLIENTS];
static unsigned char engine_last_valid[MAX_CLIENTS];
static int block_find(const unsigned char *ps, unsigned base, unsigned stride,
                      int key) {
  unsigned i;
  for (i = 0; i < 15; ++i)
    if ((int)get32(ps, base + stride * i) == key)
      return (int)i;
  return -1;
}
static int block_free(const unsigned char *ps, unsigned base, unsigned stride) {
  unsigned i;
  for (i = 0; i < 15; ++i) {
    int k = (int)get32(ps, base + stride * i);
    if (k == 0 || k == -1)
      return (int)i;
  }
  return -1;
}
/* A weapon record's dual-wield byte (+1). 3.19 dual-wields a gun only when its
 * record has it AND the definition's akimbo byte (+3820, which a
 * cqc_akimbo<gun> part's override sets) is on (cgame 0x432FE0 / 0x433030;
 * PM_Weapon 0x424400 picks the two-hand path the same way). The block took only
 * byte 0 from the engine, so a class's akimbo .44 Magnum was held single
 * (2026-11-18). On when the engine dual-wields it (flag 2) or the composed
 * record is akimbo. */
#define DEF319_AKIMBO 3820
static unsigned char record_dual(int w, unsigned flags) {
  const unsigned char *def;
  if (flags & 2u)
    return 1;
  if (w <= 0)
    return 0;
  BG_WeaponDefEnsure(w);
  def = BG_WeaponDef(w);
  return def && def[DEF319_AKIMBO] ? 1 : 0;
}
static int arr_has_weapon(const codol_player_array_updates_t *a, int w,
                          unsigned *flags) {
  unsigned i;
  for (i = 0; i < 15; ++i)
    if ((a->weapons_mask & (1u << i)) && a->weapon_index[i] == w) {
      if (flags)
        *flags = a->weapon_flags[i];
      return 1;
    }
  return 0;
}
static int arr_clip(const codol_player_array_updates_t *a, int key, int *h0,
                    int *h1) {
  unsigned i;
  for (i = 0; i < 16; ++i)
    if ((a->clip_mask & (1u << i)) && a->clip_index[i] == key) {
      *h0 = a->clip_ammo[i][0];
      *h1 = a->clip_ammo[i][1];
      return 1;
    }
  return 0;
}
static int arr_reserve(const codol_player_array_updates_t *a, int key, int *n) {
  unsigned i;
  for (i = 0; i < 16; ++i)
    if ((a->reserve_mask & (1u << i)) && a->reserve_type[i] == key) {
      *n = a->reserve_ammo[i];
      return 1;
    }
  return 0;
}
/* apply what the engine changed (now against engine_last) to the 3.19 block; a
 * fresh block takes it all */
/* drop clip and reserve records that no weapon of the block names: the engine's
 * arrays key some records otherwise than 3.19 does (the plain base gun's clip
 * "740:30" next to the composed gun's "1229", reserves keyed by composed guns),
 * and those frozen extras were what the client read: its ammo counter stood
 * still while the server's went down (2026-11-17). A record is kept when a
 * listed weapon, the held one, the offhand or an equipment slot keys it. */
static void prune_records(unsigned char *ps) {
  int clip_keys[24], ammo_keys[24];
  unsigned nc = 0, na = 0, i, k;
  int ids[40], nid = 0;
  for (i = 0; i < 15; ++i) {
    int w = (int)get32(ps, PS319_WEAPONS + 4 * i);
    ids[nid++] = w;
    /* a gun's alternate fire (listed later in the frame) keys its own clip:
     * keep it */
    if (w > 0)
      ids[nid++] = alt319_of(w);
  }
  ids[nid++] = (int)get32(ps, PS319_WEAPON);
  ids[nid++] = (int)get32(ps, PS319_OFFHAND);
  for (i = 0; i < 3; ++i)
    ids[nid++] = (int)get32(ps, 1000 + 4 * i);
  for (i = 0; i < (unsigned)nid; ++i) {
    int ak, ck;
    if (ids[i] <= 0 || !def_keys(ids[i], &ak, &ck))
      continue;
    if (ck > 0 && nc < 24)
      clip_keys[nc++] = ck;
    if (ak > 0 && na < 24)
      ammo_keys[na++] = ak;
  }
  if (!nc && !na)
    return; /* definitions not known yet: leave the records alone */
  for (i = 0; i < 15; ++i) {
    int key = (int)get32(ps, PS319_CLIPS + 12 * i),
        keep = key == 0 || key == -1;
    for (k = 0; !keep && k < nc; ++k)
      if (clip_keys[k] == key)
        keep = 1;
    if (!keep)
      memset(ps + PS319_CLIPS + 12 * i, 0, 12);
    key = (int)get32(ps, PS319_RESERVES + 8 * i);
    keep = key == 0;
    for (k = 0; !keep && k < na; ++k)
      if (ammo_keys[k] == key)
        keep = 1;
    if (!keep)
      memset(ps + PS319_RESERVES + 8 * i, 0, 8);
  }
}
static void engine_delta_apply(int c, unsigned char *ps,
                               const codol_player_array_updates_t *now);
/* the engine's arrays as the block takes them: plain duplicates of composed
 * guns and records no listed weapon keys are left out. Used for both the
 * frame's arrays and the baseline, so a record the filter drops is never read
 * as a removal (comparing filtered against unfiltered made records flicker
 * every frame, 2026-11-17). */
static void filter_arrays(const codol_player_array_updates_t *now,
                          codol_player_array_updates_t *out) {
  codol_player_array_updates_t filtered;
  /* filter what the engine's arrays bring in instead of pruning the block
   * (pruning dropped live records mid-switch: the CheyTac's reserve and the
   * alternate fire's clip vanished, 2026-11-17) */
  int clip_keys[48], ammo_keys[48];
  unsigned nc = 0, na = 0, i, k;
  filtered = *now;
  /* a plain gun listed beside a composed version of itself (740 beside 1232 "*a
   * 740 ..."): the engine's arrays carry both, and the plain one's frozen clip
   * was what the client's HUD read while the gun was held (the counter only
   * moved after a swap, 2026-11-17). Drop the plain duplicate; its clip then
   * has no owner and is not taken in. */
  for (i = 0; i < 15; ++i) {
    unsigned j;
    int w = (filtered.weapons_mask & (1u << i)) ? filtered.weapon_index[i] : 0;
    if (w <= 0 || w >= (int)CODOL_319_COMPOSED_FIRST)
      continue;
    for (j = 0; j < 15; ++j)
      if (j != i && (filtered.weapons_mask & (1u << j)) &&
          filtered.weapon_index[j] >= (int)CODOL_319_COMPOSED_FIRST &&
          plain_of(filtered.weapon_index[j]) == w) {
        filtered.weapons_mask &= (uint16_t)~(1u << i);
        break;
      }
  }
  for (i = 0; i < 15; ++i) {
    int w = (now->weapons_mask & (1u << i)) ? now->weapon_index[i] : 0, ids[2],
        j;
    ids[0] = w;
    ids[1] = w > 0 ? alt319_of(w) : 0;
    for (j = 0; j < 2; ++j) {
      int ak, ck;
      /* a composed gun's record is built on first use: build it now, or its
       * keys are unknown and its records were filtered out (the SMG5 SD's
       * reserve read 0 from spawn until the first swap, 2026-11-17) */
      if (ids[j] > 0)
        BG_WeaponDefEnsure(ids[j]);
      if (ids[j] <= 0 || !def_keys(ids[j], &ak, &ck))
        continue;
      if (ck > 0 && nc < 48)
        clip_keys[nc++] = ck;
      if (ak > 0 && na < 48)
        ammo_keys[na++] = ak;
    }
  }
  if (nc || na) {
    for (i = 0; i < 16; ++i) {
      int keep = 0;
      if (filtered.clip_mask & (1u << i)) {
        for (k = 0; !keep && k < nc; ++k)
          if (clip_keys[k] == filtered.clip_index[i])
            keep = 1;
        if (!keep)
          filtered.clip_mask &= (uint16_t)~(1u << i);
      }
      keep = 0;
      if (filtered.reserve_mask & (1u << i)) {
        for (k = 0; !keep && k < na; ++k)
          if (ammo_keys[k] == filtered.reserve_type[i])
            keep = 1;
        if (!keep)
          filtered.reserve_mask &= (uint16_t)~(1u << i);
      }
    }
  }
  *out = filtered;
}
/* The class melee weapon (swordWpn: nailbat_mp and the swords / axes, 3.19
 * inventoryType 6 at def +1428) is only reachable through the client's own
 * weapnext (3.19 0x594980 via 0x5944F0, key 1): it cycles over weapons of type
 * 0 and 6 but only up to the SECOND such slot in slot order, and weapprev
 * (0x594550, key 2) over type 0 alone. The engine hands the weapons over in
 * engine-index order (CODOL_QABuildPlayerArrays), which put the melee weapon
 * after the secondary, so it could never be selected (live 2026-11-19; the
 * server-side notifyOnPlayerCommand("weapnext") never fired: the 3.19 client
 * does not send weapnext). Moved into the second such slot instead: key 1 then
 * swaps primary and melee weapon, key 2 primary and secondary, as on retail.
 * Slot-indexed in the block: the weapon list and the 12-byte records; clips and
 * reserves are keyed by weapon. */
#define DEF319_INVENTORY_TYPE 1428
static int inventory_type(int w) {
  const unsigned char *def;
  int t;
  if (w <= 0)
    return -1;
  BG_WeaponDefEnsure(w);
  if (!(def = BG_WeaponDef(w)))
    return -1;
  memcpy(&t, def + DEF319_INVENTORY_TYPE, 4);
  return t;
}
static void melee_slot_early(unsigned char *ps) {
  int i, first = -1, second = -1, melee = -1;
  unsigned char rec[12];
  uint32_t w;
  for (i = 0; i < 15; ++i) {
    int t = inventory_type((int)get32(ps, PS319_WEAPONS + 4 * i));
    if (t != 0 && t != 6)
      continue;
    if (first < 0)
      first = i;
    else if (second < 0)
      second = i;
    if (t == 6 && melee < 0)
      melee = i;
  }
  if (melee < 0 || second < 0 || melee == first || melee == second)
    return;
  w = get32(ps, PS319_WEAPONS + 4 * second);
  put32(ps, PS319_WEAPONS + 4 * second, get32(ps, PS319_WEAPONS + 4 * melee));
  put32(ps, PS319_WEAPONS + 4 * melee, w);
  memcpy(rec, ps + PS319_RECORDS + 12 * second, 12);
  memcpy(ps + PS319_RECORDS + 12 * second, ps + PS319_RECORDS + 12 * melee, 12);
  memcpy(ps + PS319_RECORDS + 12 * melee, rec, 12);
}

static void engine_delta(int c, unsigned char *ps,
                         const codol_player_array_updates_t *now) {
  static codol_player_array_updates_t filtered;
  filter_arrays(now, &filtered);
  engine_delta_apply(c, ps, &filtered);
}
static void engine_delta_apply(int c, unsigned char *ps,
                               const codol_player_array_updates_t *now) {
  static const codol_player_array_updates_t none;
  const codol_player_array_updates_t *last =
      c >= 0 && c < MAX_CLIENTS && engine_last_valid[c] ? &engine_last[c]
                                                        : NULL;
  unsigned i;
  int slot;
  if (!last) {
    /* a fresh block (connect, spawn, class change): the engine's whole loadout
     */
    memset(ps + PS319_WEAPONS, 0, 4 * 15);
    memset(ps + PS319_RECORDS, 0, 12 * 15);
    memset(ps + PS319_CLIPS, 0, 12 * 15);
    memset(ps + PS319_RESERVES, 0, 8 * 15);
    last = &none;
  }
  /* weapons: removed, added, raised-before flag changed */
  for (i = 0; i < 15; ++i)
    if (last->weapons_mask & (1u << i)) {
      int w = last->weapon_index[i];
      if (!arr_has_weapon(now, w, NULL) &&
          (slot = block_find(ps, PS319_WEAPONS, 4, w)) >= 0) {
        put32(ps, PS319_WEAPONS + 4 * slot, 0);
        memset(ps + PS319_RECORDS + 12 * slot, 0, 12);
      }
    }
  for (i = 0; i < 15; ++i)
    if (now->weapons_mask & (1u << i)) {
      int w = now->weapon_index[i];
      unsigned f_now = now->weapon_flags[i], f_last = 0;
      int had = arr_has_weapon(last, w, &f_last);
      if ((slot = block_find(ps, PS319_WEAPONS, 4, w)) < 0) {
        if ((slot = block_free(ps, PS319_WEAPONS, 4)) < 0)
          continue;
        put32(ps, PS319_WEAPONS + 4 * slot, (uint32_t)w);
        memset(ps + PS319_RECORDS + 12 * slot, 0, 12);
        ps[PS319_RECORDS + 12 * slot] = (unsigned char)(f_now & 1u);
      } else if (!had || (f_now & 1u) != (f_last & 1u))
        ps[PS319_RECORDS + 12 * slot] = (unsigned char)(f_now & 1u);
      {
        unsigned char dual = record_dual(w, f_now);
        if (ps[PS319_RECORDS + 12 * slot + 1] != dual) {
          ps[PS319_RECORDS + 12 * slot + 1] = dual;
          Com_Printf(CON_CHANNEL_SERVER,
                     "3.19 PM_Weapon: weapon %d %s (engine flags %u)\n", w,
                     dual ? "dual-wielded" : "single", f_now);
        }
      }
    }
  /* melee_slot_early(ps) is no longer applied: the r1-mod client now cycles
   * every slot (legacy_anims.c, cycle cap patch at 0x594B55), so the class
   * melee weapon stays the third slot, after primary and secondary. */
  (void)melee_slot_early;
  /* Clip keys of dual-wielded guns: the engine keeps one magazine (it does not
   * dual-wield a gun only 3.19's akimbo part makes akimbo), so its second count
   * is always 0. Taken as the left magazine, the left gun spawned empty and
   * reloaded at once (2026-11-18). The left count stays the block's; a new
   * record starts it full. */
  int dual_keys[15], ndual = 0;
  for (i = 0; i < 15; ++i) {
    int w = (int)get32(ps, PS319_WEAPONS + 4 * i), ak, ck;
    if (w > 0 && ps[PS319_RECORDS + 12 * i + 1] && def_keys(w, &ak, &ck) &&
        ck > 0)
      dual_keys[ndual++] = ck;
  }
  /* clips and reserves: a key the engine dropped goes, a new or changed count
   * is taken */
  for (i = 0; i < 16; ++i)
    if (last->clip_mask & (1u << i)) {
      int h0, h1, key = last->clip_index[i];
      if (!arr_clip(now, key, &h0, &h1) &&
          (slot = block_find(ps, PS319_CLIPS, 12, key)) >= 0)
        memset(ps + PS319_CLIPS + 12 * slot, 0, 12);
    }
  for (i = 0; i < 16; ++i)
    if (now->clip_mask & (1u << i)) {
      int key = now->clip_index[i], l0 = 0, l1 = 0, h0 = now->clip_ammo[i][0],
          h1 = now->clip_ammo[i][1];
      int changed = !arr_clip(last, key, &l0, &l1) || l0 != h0 || l1 != h1,
          created = 0, dual = 0, d;
      for (d = 0; d < ndual; ++d)
        if (dual_keys[d] == key)
          dual = 1;
      if ((slot = block_find(ps, PS319_CLIPS, 12, key)) < 0) {
        if ((slot = block_free(ps, PS319_CLIPS, 12)) < 0)
          continue;
        put32(ps, PS319_CLIPS + 12 * slot, (uint32_t)key);
        changed = created = 1;
      }
      if (changed) {
        put32(ps, PS319_CLIPS + 12 * slot + 4, (uint32_t)h0);
        if (!dual)
          put32(ps, PS319_CLIPS + 12 * slot + 8, (uint32_t)h1);
        else if (created)
          put32(ps, PS319_CLIPS + 12 * slot + 8, (uint32_t)h0);
      }
    }
  for (i = 0; i < 16; ++i)
    if (last->reserve_mask & (1u << i)) {
      int n, key = last->reserve_type[i];
      if (!arr_reserve(now, key, &n) &&
          (slot = block_find(ps, PS319_RESERVES, 8, key)) >= 0)
        memset(ps + PS319_RESERVES + 8 * slot, 0, 8);
    }
  for (i = 0; i < 16; ++i)
    if (now->reserve_mask & (1u << i)) {
      int key = now->reserve_type[i], ln = 0, n = now->reserve_ammo[i];
      int changed = !arr_reserve(last, key, &ln) || ln != n;
      if ((slot = block_find(ps, PS319_RESERVES, 8, key)) < 0) {
        if ((slot = block_free(ps, PS319_RESERVES, 8)) < 0)
          continue;
        put32(ps, PS319_RESERVES + 8 * slot, (uint32_t)key);
        changed = 1;
      }
      if (changed)
        put32(ps, PS319_RESERVES + 8 * slot + 4, (uint32_t)n);
    }
}
/* after the write-back: what the engine now holds is the next frame's baseline
 */
static unsigned engine_last_weapon[MAX_CLIENTS],
    engine_last_offhand[MAX_CLIENTS];
static void engine_baseline(const playerState_t *eps) {
  int c = eps->clientNum;
  if (c < 0 || c >= MAX_CLIENTS)
    return;
  engine_last_weapon[c] = eps->weapon;
  engine_last_offhand[c] = eps->offHandIndex;
  {
    codol_player_array_updates_t raw;
    memset(&raw, 0, sizeof(raw));
    memset(&engine_last[c], 0, sizeof(engine_last[c]));
    engine_last_valid[c] =
        (unsigned char)(CODOL_QABuildPlayerArrays(eps, &raw) != 0);
    if (engine_last_valid[c])
      filter_arrays(&raw, &engine_last[c]);
  }
}
static void copy_in(struct pmove_t *pm, unsigned char *ps) {
  unsigned long long ct0 = Sys_MicrosecondsLong(), ct1, ct2, ct3;
  const unsigned char *e = (const unsigned char *)pm->ps;
  const playerState_t *eps = pm->ps;
  codol_player_array_updates_t arrays;
  unsigned i;
  int w;
  for (i = 0; i < sizeof(ps_in) / sizeof(ps_in[0]); ++i)
    put32(ps, ps_in[i][0], get32(e, ps_in[i][1]));
  /* the protected value at +16 (otherFlags): plain value, our getter / setter
   */
  put32(ps, PS319_OTHER_FLAGS + 4, (uint32_t)eps->otherFlags);
  BG_WeaponEncodeValue(ps);
  /* cursorHintEntIndex (+596): pm319_check_for_offhand checks == 2047
   * (ENTITYNUM_NONE) for the fast back-to-back offhand shortcut during
   * WEAPON_OFFHAND_END; leaving 0 forced a full quick-drop on every chained
   * throw. */
  put32(ps, PS319_CURSOR_HINT_ENT,
        (eps->cursorHint > 0 && eps->cursorHintEntIndex >= 0 &&
         eps->cursorHintEntIndex < ENTITYNUM_WORLD)
            ? (uint32_t)eps->cursorHintEntIndex
            : 2047u);
  /* mantleState.flags (+696): pm319_switch reads bit 0x10 for quick drop/raise
   * during mantle. */
  put32(ps, PS319_MANTLE_FLAGS, (uint32_t)eps->mantleState.flags);
  /* +usereload: the client sends button 0x20 (3.19 CL_CmdButtons 0x5B1E00, key
   * action 13); the engine's Player_UpdateActivate (after Pmove) uses an entity
   * in reach or else queues a reload in weapFlags bit 0, which only the
   * retained IW3 PM_Weapon read. 3.19's reload check (0x425040) takes the same
   * queued request from ps+1024 bit 0 (and clears it), so hand it over.
   * Player_UpdateActivate clears the engine bit at its next call. */
  if (eps->weapFlags & 1)
    put32(ps, PS319_WEAP_FLAGS, get32(ps, PS319_WEAP_FLAGS) | 1u);
  /* Weapons disabled by script (disableWeapons: engine weapFlags 0x80; a
   * carried sentry, a planted bomb ...). 3.19 keeps the same bit at ps+1024
   * (PM_Weapon_CheckForChangeWeapon 0x425EE0 `*(char *)(ps + 1024) < 0` puts
   * the gun away, the fire paths skip). It never reached the block, so a 3.19
   * player kept the gun out and fired it with the press that places the sentry
   * (2026-11-28). The block's flags go to the client as field 77. */
  {
    uint32_t wf = get32(ps, PS319_WEAP_FLAGS);
    put32(ps, PS319_WEAP_FLAGS,
          (eps->weapFlags & 0x80) ? (wf | 0x80u) : (wf & ~0x80u));
  }
  /* the spread scale is one value: the engine's C1 pmove decays it every frame
   * (update_aim_spread_c1, outside PM_Weapon), 3.19's weapon code adds the shot
   * kick and forces 255 when sprinting. The block kept its own copy with no
   * decay, so it sat at 255 and every shot, aimed or not, used full hip spread
   * (2026-11-17). */
  if (isfinite(eps->aimSpreadScale))
    memcpy(ps + 1032, &eps->aimSpreadScale, 4);
  /* the knife-table row (ps+1012): 3.19's melee start 0x427C20 takes the melee
   * range and the lunge / anim times from it, and the client predicts with the
   * row the snapshot sends (CODOL_ServerMeleeRow), so the server's block must
   * time the knife from the same row */
  put32(ps, 1012, CODOL_ServerMeleeRow(eps->clientNum));
  {
    /* Abilities (perks): the client takes ps+1424.. (6 mask words, bit
     * 0x80000000 >> id) and ps+1448.. (36 value slots,
     * mp/coAbilityModifiersTable.csv column 2) from its own client entry (cgame
     * 0x54C236); the server sends the same state (sv_snapshot.c), so PM_Weapon
     * scales reload / switch / fire / ADS / offhand times by the same perks on
     * both sides. None known: all zero, as the client then has. */
    codol_ps_ext_t ext;
    unsigned k;
    CODOL_PlayerStateExtFetch(&ext, eps);
    memset(ps + 1424, 0, 4 * 6 + 4 * 36);
    if (ext.abilities_known) {
      for (k = 0; k < CODOL_ABILITY_MASK_WORDS && k < 6; ++k)
        put32(ps, 1424 + 4 * k, ext.abilities.masks[k]);
      for (k = 0; k < CODOL_ABILITY_VALUES && k < 36; ++k)
        if (isfinite(ext.abilities.values[k]))
          memcpy(ps + 1448 + 4 * k, &ext.abilities.values[k], 4);
    }
  }
  w = engine_to_319(eps, eps->clientNum, eps->weapon);
  {
    /* The 3.19 block switches weapons itself and is their authority where the
     * engine cannot follow: an engine weapon with no 3.19 id, or the 3.19 block
     * holding the alternate fire of the engine's gun (the engine keeps the gun;
     * 142 altfirecsg12sscny_mp of 309, live 2026-11-17: weapalt could not be
     * turned back). */
    /* Only an engine-side change (spawn, a script's switch, a pickup: the
     * engine's weapon is not what our own write-back left last frame) moves the
     * block's weapon. Taking the engine's every frame undid every switch the
     * engine could not follow (the plain alternate fire 142, a gun held under
     * another number): the client asked for the switch again and again, the
     * server stayed on the old gun (prediction log, 2026-11-17). */
    int held = (int)get32(ps, PS319_WEAPON), c = eps->clientNum;
    int external = c < 0 || c >= MAX_CLIENTS || !engine_last_valid[c] ||
                   eps->weapon != engine_last_weapon[c];
    /* From empty hands (a spawn), the gun is not written in: the command asks
     * for it and 3.19's own weapon change raises it, as the client predicts.
     * Written in, it stood ready at once with no raise while the client drew it
     * from empty hands, and the client's raise restarted on the snapshot
     * (2026-11-17). */
    if (external && (w > 0 || !eps->weapon) &&
        !(w > 0 && held > 0 && is_alt_of(w, held)) && !(held == 0 && w > 0))
      put32(ps, PS319_WEAPON, w > 0 ? (uint32_t)w : 0);
  }
  {
    /* the offhand (equipment selection) likewise: the engine's only when the
     * engine changed it */
    int c = eps->clientNum;
    if (c < 0 || c >= MAX_CLIENTS || !engine_last_valid[c] ||
        eps->offHandIndex != engine_last_offhand[c]) {
      w = eps->offHandIndex
              ? CODOL_319WeaponFromEngine((unsigned)eps->offHandIndex)
              : 0;
      put32(ps, PS319_OFFHAND, w > 0 ? (uint32_t)w : 0);
    }
  }
  {
    /* the equipment per button (lethal +1000 / button 0x4000, tactical +1004 /
     * 0x8000, special +1008 / 0x10000, 3.19 sub_429E10): only read by 3.19's
     * weapon code and never filled in the block, so the server looked for
     * equipment in an empty slot and refused every throw the client predicted
     * (state 16; prediction log, 2026-11-17). The engine's slots, in 3.19
     * numbers, as the snapshot sends them (fields 109..111). */
    unsigned slot, weapon;
    for (slot = 0; slot < 3; ++slot) {
      const struct WeaponDef *odef;
      int id = 0;
      if (CODOL_WeaponStateOffhandSlot(eps, slot, &weapon) && weapon &&
          (int)weapon < BG_GetNumWeapons() &&
          (odef = BG_GetWeaponDef((int)weapon)) &&
          odef->inventoryType == WEAPINVENTORY_OFFHAND && odef->offhandClass)
        id = CODOL_319WeaponFromEngine(weapon);
      put32(ps, 1000 + 4 * slot, id > 0 ? (uint32_t)id : 0u);
    }
  }
  w = (int)get32(ps, PS319_OFFHAND);
  {
    /* each change of a player's offhand: the engine weapon, its name and
     * the 3.19 number the client gets (equipment came out wrong on 3.19,
     * 2026-11-17; logged always, it changes rarely) */
    static unsigned last_offhand[MAX_CLIENTS];
    int c = eps->clientNum;
    if (c >= 0 && c < MAX_CLIENTS &&
        last_offhand[c] != (unsigned)eps->offHandIndex) {
      const struct WeaponDef *od =
          eps->offHandIndex && (int)eps->offHandIndex < BG_GetNumWeapons()
              ? BG_GetWeaponDef((int)eps->offHandIndex)
              : NULL;
      last_offhand[c] = (unsigned)eps->offHandIndex;
      Com_Printf(CON_CHANNEL_SERVER,
                 "3.19 offhand: client %d engine %u '%s' -> 3.19 %d '%s'\n", c,
                 (unsigned)eps->offHandIndex,
                 od && od->szInternalName ? od->szInternalName : "", w,
                 w > 0 && CODOL_319WeaponName((unsigned)w)
                     ? CODOL_319WeaponName((unsigned)w)
                     : "");
    }
  }
  ct1 = Sys_MicrosecondsLong();
  /* inventory in 3.19 ids: the 3.19 block is the authority and keeps its
   * records from frame to frame. Only what the engine changed since our own
   * write-back last frame (a spawn loadout, a script give or take, an ammo
   * pickup) is applied to it, by weapon number and key, not by slot. Rebuilding
   * the block from the engine every frame lost everything the engine has no
   * slot for: an alternate fire clip, the record bytes 3.19 keeps per weapon
   * (the rechamber still pending), and drifted in one field after another
   * (2026-11-17). */
  memset(&arrays, 0, sizeof(arrays));
  if (CODOL_QABuildPlayerArrays(eps, &arrays))
    engine_delta(eps->clientNum, ps, &arrays);
  ct2 = Sys_MicrosecondsLong();
  {
    /* 3.19 lists a gun's alternate fire ("altfire" + its name) as a weapon of
     * its own: without it in the list 3.19's PM_Weapon refused the switch
     * weapalt asks for and raised weapon 0 in a loop */
    unsigned n = 0, k, free_slot, nkeys = 0;
    int guns[15], alt_keys[30], alts[15], nalts = 0;
    for (i = 0; i < 15; ++i) {
      guns[n++] = (int)get32(ps, PS319_WEAPONS + 4 * i);
      if (guns[n - 1] > 0)
        BG_WeaponDefEnsure(guns[n - 1]);
    }
    if ((int)get32(ps, PS319_WEAPON) > 0)
      BG_WeaponDefEnsure((int)get32(ps, PS319_WEAPON));
    for (k = 0; k < n; ++k) {
      int alt = guns[k] > 0 ? alt319_of(guns[k]) : 0, have = 0;
      if (alt <= 0)
        continue;
      if (nalts < 15)
        alts[nalts++] = alt;
      {
        int ak, ck;
        if (def_keys(alt, &ak, &ck)) {
          alt_keys[nkeys++] = ck;
          alt_keys[nkeys++] = ak;
        }
      }
      for (i = 0; i < 15; ++i)
        if ((int)get32(ps, PS319_WEAPONS + 4 * i) == alt)
          have = 1;
      for (free_slot = 0; !have && free_slot < 15; ++free_slot)
        if (!get32(ps, PS319_WEAPONS + 4 * free_slot)) {
          put32(ps, PS319_WEAPONS + 4 * free_slot, (uint32_t)alt);
          ps[PS319_RECORDS + 12 * free_slot] = 0;
          break;
        }
    }
    {
      /* the weapon the 3.19 block holds now: when it is an alternate fire by
       * its plain number (142 altfirecsg12sscny_mp, clip key 309) rather than
       * the composed gun's reserved slot, its keys were in no list above and
       * its clip was dropped every frame: reloaded to 8, gone the next (live
       * 2026-11-17) */
      int held = (int)get32(ps, PS319_WEAPON), hk, hc;
      /* a record the engine supplies this frame is never restored over, so
       * keeping these is safe for any gun */
      if (held > 0 && nkeys + 2 <= 30 && def_keys(held, &hk, &hc)) {
        alt_keys[nkeys++] = hc;
        alt_keys[nkeys++] = hk;
      }
    }
    {
      /* an alternate fire seen for the first time starts with a full clip of
       * its own (the server gives a gun's alternate fire its ammo at spawn);
       * later its record is the 3.19 block's (kept above) */
      int a;
      for (a = 0; a < nalts; ++a) {
        int ak, ck, have_clip = 0;
        const unsigned char *adef = BG_WeaponDef(alts[a]);
        if (!adef || !def_keys(alts[a], &ak, &ck) || ck <= 0)
          continue;
        for (i = 0; i < 15; ++i)
          if ((int)get32(ps, PS319_CLIPS + 12 * i) == ck)
            have_clip = 1;
        for (i = 0; !have_clip && i < 15; ++i)
          if (clip_slot_free(ps, i)) {
            int size;
            memcpy(&size, adef + 3688,
                   4); /* clip size (sub_432E90 reads +3688) */
            put32(ps, PS319_CLIPS + 12 * i, (uint32_t)ck);
            put32(ps, PS319_CLIPS + 12 * i + 4,
                  (uint32_t)(size > 0 && size < 1000 ? size : 0));
            put32(ps, PS319_CLIPS + 12 * i + 8, 0);
            have_clip = 1;
          }
      }
    }
  }
  {
    /* the held gun renumbered under the player: at spawn a class gun is held
     * under its plain number (270 cheytachw_mp) and raising when its composed
     * number (1232, the attachments) goes live; the list above then swaps 270
     * for 1232 but the held weapon only follows engine-side changes, so 3.19's
     * PM_Weapon found its gun gone, dropped to weapon 0 (nothing in the hands)
     * and picked the next gun until the player swapped (live 2026-11-18). The
     * held weapon follows the engine's gun when only its number changed; the
     * weapon state (the raise) is kept. Alternate fires are in the list by now,
     * so a held alternate fire is never taken for gone. */
    int held = (int)get32(ps, PS319_WEAPON),
        now_w = engine_to_319(eps, eps->clientNum, eps->weapon);
    if (held > 0 && now_w > 0 && now_w != held && !is_alt_of(now_w, held) &&
        !is_alt_of(held, now_w) && block_find(ps, PS319_WEAPONS, 4, held) < 0 &&
        block_find(ps, PS319_WEAPONS, 4, now_w) >= 0) {
      PMW_PRINTF(CON_CHANNEL_SERVER,
                 "3.19 pmweapon: client %d held %d renumbered -> %d\n",
                 eps->clientNum, held, now_w);
      put32(ps, PS319_WEAPON, (uint32_t)now_w);
    }
  }
  ct3 = Sys_MicrosecondsLong();
  ammo_in(eps, ps);
  ci_sum[0] += ct1 - ct0;
  ci_sum[1] += ct2 - ct1;
  ci_sum[2] += ct3 - ct2;
  ci_sum[3] += Sys_MicrosecondsLong() - ct3;
  ++ci_calls;
}

/* 3.19 usercmd (44 bytes): serverTime 0, buttons 4, angles 8/12/16, weapon 20,
 * offhand 22, alt weapon 24, forward / right move 26/27, melee charge yaw 28,
 * distance 32 */
static uint32_t filtered_buttons(uint32_t raw) {
  codol_usercmd_t wire, game;
  memset(&wire, 0, sizeof(wire));
  wire.buttons = raw;
  CODOL_FilterUsercmd(&wire, &game);
  return game.buttons;
}

/* raw: the player's own command (3.19 numbering on the wire) or NULL; then the
 * weapons are mapped from the engine */
static void build_cmd(unsigned char *out, const usercmd_t *cmd,
                      const playerState_t *eps, int client, uint32_t buttons,
                      const codol_usercmd_t *raw, int requested) {
  unsigned engine_weapon = cmd->weapon | ((cmd->index_hi & 3u) << 8);
  unsigned engine_offhand =
      cmd->offHandIndex | (((cmd->index_hi >> 2) & 3u) << 8);
  int w;
  uint16_t v;
  memset(out, 0, 44);
  put32(out, 0, (uint32_t)cmd->serverTime);
  put32(out, 4, buttons);
  put32(out, 8, (uint32_t)cmd->angles[0]);
  put32(out, 12, (uint32_t)cmd->angles[1]);
  put32(out, 16, (uint32_t)cmd->angles[2]);
  /* requested: the client's own number for the weapon it asks for; 0 = it asked
   * for empty hands; -1 = no client command (bots), use the engine's. A 0
   * request used to become the engine's weapon, so the server never ran the
   * drop-and-raise the client's own PM_Weapon runs for it after a respawn
   * (prediction log 2026-11-17). */
  int req_w = requested >= 0 ? requested : engine_to_319(eps, client, engine_weapon);
  if (req_w > 0) {
    unsigned srv_alt = CODOL_319ClientAltToServer(client, (unsigned)req_w);
    if (srv_alt)
      req_w = (int)srv_alt;
  }
  v = (uint16_t)(req_w > 0 ? req_w : 0);
  memcpy(out + 20, &v, 2);
  /* +22: the second weapon of the pair (ps+1020), the client's own number when
   * it sent one */
  w = requested >= 0
          ? (int)CODOL_319RequestedWeapon2(client)
          : (engine_offhand ? CODOL_319WeaponFromEngine(engine_offhand) : 0);
  /* If the client requests an alternate-fire weapon (inventoryType == 3, e.g.
   * altfirecsg12sslava_mp) with weapon2 == 0, pm319_begin_weapon_raise clears
   * ps->weapon to 0 and leaves the player stuck with empty hands. Supply the
   * owned parent weapon of the pair as weapon2. */
  if (req_w > 0 && w == 0 && eps) {
    const unsigned char *rdef;
    int32_t inv_type = 0;
    BG_WeaponDefEnsure(req_w);
    rdef = BG_WeaponDef(req_w);
    if (rdef)
      memcpy(&inv_type, rdef + 1428, 4); /* DEF319_OFF_INVENTORY_TYPE */
    if (inv_type == 3) {
      unsigned p;
      int nweap = BG_GetNumWeapons();
      for (p = 1; (int)p < nweap && p < CODOL_WEAPON_SLOTS; ++p) {
        int p319;
        if (!CODOL_WeaponBitsOwned(eps, p))
          continue;
        p319 = CODOL_319WeaponForClient(client, p);
        if (p319 > 0 && alt319_of(p319) == req_w) {
          w = p319;
          break;
        }
      }
    }
  }
  {
    /* the client names the pair's gun plain (309 csg12sscny_mp) while the
     * player holds it composed (1229, with its attachments): switching back
     * from the alternate fire went to 309, which the engine does not hold, and
     * the gun was dropped (live 2026-11-17). Take the composed gun the player
     * owns. */
    int owned = engine_to_319(eps, client, eps->weapon);
    if (w > 0 && owned > 0 && w != owned && plain_of(w) == plain_of(owned))
      w = owned;
  }
  if (w > 0)
    BG_WeaponDefEnsure(w);
  v = (uint16_t)(w > 0 ? w : 0);
  memcpy(out + 22, &v, 2);
  /* +24: the offhand, the client's own number when it sent one */
  (void)raw;
  w = requested >= 0 ? (int)CODOL_319RequestedOffhand(client) : 0;
  if (w > 0) {
    BG_WeaponDefEnsure(w);
    v = (uint16_t)w;
    memcpy(out + 24, &v, 2);
  }
  out[26] = (unsigned char)cmd->forwardmove;
  out[27] = (unsigned char)cmd->rightmove;
  memcpy(out + 28, &cmd->meleeChargeYaw, 4);
  out[32] = cmd->meleeChargeDist;
}

/* The scope sway clock, ps+1384 (playerState field 4, code -70).
 *
 * The 3.19 client draws a scoped gun's sway as sin(clock * 0.0007) / sin(clock
 * * 0.001) (view: 0x4355D0, gun: 0x4339B0) from the counter at cg+0xC82E8.
 * While the snapshot's ADS fraction is not 0, every prediction pass sets that
 * counter to the snapshot's ps+1384 (0x464A35) and then advances it once per
 * replayed command (0x463E40, called from the prediction loop 0x464A90 for
 * every command but the newest). The server never kept ps+1384, so an aiming
 * client was handed the same near-zero value 30 times a second: the counter
 * stayed between 0 and ~200 and the scope did not move at all (read from a live
 * client 2026-11-28: 174 -> 152 over 7.8 s aimed, against +5000 a second at the
 * hip).
 *
 * So the block keeps the clock and advances it for every command it runs, with
 * 0x463E40's own arithmetic: speed (0x433910) = record+3806 ? (f2444 - f2448) *
 * ads + f2448 : f2440 == 0 ? 1 : f2448 scoped (record+2348 != 0) and ads != 0:
 * clock += (int)(holdBreathScale ps+664 * dt * 1000 * speed)   0x435550 always
 * (a weapon in hand):               clock += (int)(dt * 1000 * speed) with dt
 * the command's milliseconds as a float of seconds, both products in x87
 * extended precision and truncated
 * (__ftol2_sse), after the command's own weapon update, as the client replays
 * it. Holding breath (scale 0) halves the rate; it does not stop it. The value
 * itself is arbitrary (only its sine is drawn), so it starts at the command
 * time, which keeps code -70 (server time minus value) in its short form at
 * first. Same idea as the C1 producer codol_sway_phase.c (C1 netfield 4),
 * on 3.19's own record offsets. */
static void sway_clock(unsigned char *ps, int msec, int command_time) {
  int weapon =
      (int)((get32(ps, PS319_WEAP_FLAGS) & 2u) ? get32(ps, PS319_OFFHAND)
                                               : get32(ps, PS319_WEAPON));
  const unsigned char *def;
  int32_t clock = (int32_t)get32(ps, 1384);
  float ads, scale, a, b, hip, speed, dt;
  if (!clock)
    clock = command_time;
  if (weapon > 0 && msec > 0 && (def = BG_WeaponDef(weapon)) != NULL) {
    if (msec > 1000)
      msec = 1000; /* a stall must not fling the clock */
    memcpy(&ads, ps + PS319_ADS, 4);
    memcpy(&scale, ps + 664, 4);
    memcpy(&a, def + 2444, 4);
    memcpy(&b, def + 2448, 4);
    memcpy(&hip, def + 2440, 4);
    if (!isfinite(ads))
      ads = 0.0f;
    if (!isfinite(scale))
      scale = 0.0f;
    speed = def[3806]
                ? (float)(((long double)a - (long double)b) * (long double)ads +
                          (long double)b)
            : hip == 0.0f ? 1.0f
                          : b;
    if (!isfinite(speed))
      speed = 1.0f;
    dt = (float)((double)msec * 0.0010000000474974513);
    if (get32(def, 2348) != 0 && ads != 0.0f)
      clock += (int32_t)((long double)scale * (long double)dt * 1000.0L *
                         (long double)speed);
    clock += (int32_t)((long double)dt * 1000.0L * (long double)speed);
  }
  put32(ps, 1384, (uint32_t)clock);
}

static int trace_on(void) {
  static const cvar_t *flag;
  if (!flag)
    flag = Cvar_FindVar("codol_319TracePmWeapon");
  return flag && flag->integer;
}

/* The held gun's magazine and reserve as the 3.19 code left them, back to the
 * engine's arrays (the snapshot's inventory and the game code read those):
 * the 3.19 records are keyed by 3.19 clip / ammo keys (CODOL_319WeaponKeys),
 * the engine's by the definition's iClipIndex / iAmmoIndex. */

static int find_record(const unsigned char *ps, unsigned base, unsigned stride,
                       int key) {
  unsigned i;
  for (i = 0; i < 15; ++i)
    if ((int)get32(ps, base + stride * i) == key)
      return (int)i;
  return -1;
}

/* the keys the 3.19 code itself uses for a weapon's clip and ammo records: its
 * definition's +0x7F4 / +0x7EC (QA +0x6C0 / +0x6B8; r1-mod_weapon_keys319.tsv
 * leaves most of them -1) */
#define DEF319_CLIP_KEY 0x7F4
#define DEF319_AMMO_KEY 0x7EC
static int def_keys(int id, int *ammo_key, int *clip_key) {
  const unsigned char *def = id > 0 ? BG_WeaponDef(id) : NULL;
  if (!def)
    return 0;
  memcpy(clip_key, def + DEF319_CLIP_KEY, 4);
  memcpy(ammo_key, def + DEF319_AMMO_KEY, 4);
  return *clip_key > 0 || *ammo_key > 0;
}

/* Seed missing clip/reserve records for a single engine weapon into the 3.19
 * block. The block remains authoritative once a record exists (an existing
 * record, even at 0 rounds, is never overwritten). */
static void seed_weapon_ammo(const playerState_t *eps, unsigned char *ps,
                             unsigned engine_w, int id, int skip_clip) {
  const struct WeaponDef *def = engine_w && (int)engine_w < BG_GetNumWeapons()
                                    ? BG_GetWeaponDef((int)engine_w)
                                    : NULL;
  int ammo_key, clip_key, slot, i;
  if (!def || id <= 0)
    return;
  BG_WeaponDefEnsure(id);
  if (!def_keys(id, &ammo_key, &clip_key))
    return;
  if (!skip_clip && clip_key > 0 && def->iClipIndex >= 0 &&
      def->iClipIndex < 128 && find_record(ps, PS319_CLIPS, 12, clip_key) < 0) {
    for (slot = -1, i = 0; i < 15 && slot < 0; ++i)
      if (clip_slot_free(ps, i))
        slot = i;
    if (slot >= 0) {
      int wslot = block_find(ps, PS319_WEAPONS, 4, id);
      uint32_t right = (uint32_t)(eps->ammoclip[def->iClipIndex] < 0
                                      ? 0
                                      : eps->ammoclip[def->iClipIndex]);
      put32(ps, PS319_CLIPS + 12 * slot, (uint32_t)clip_key);
      put32(ps, PS319_CLIPS + 12 * slot + 4, right);
      /* a dual-wielded gun's left magazine: the engine has none (see
       * engine_delta_apply), it starts full too */
      put32(ps, PS319_CLIPS + 12 * slot + 8,
            wslot >= 0 && ps[PS319_RECORDS + 12 * wslot + 1] ? right : 0u);
    }
  }
  if (ammo_key > 0 && def->iAmmoIndex >= 0 && def->iAmmoIndex < 128 &&
      find_record(ps, PS319_RESERVES, 8, ammo_key) < 0) {
    for (slot = -1, i = 0; i < 15 && slot < 0; ++i)
      if (get32(ps, PS319_RESERVES + 8 * i) == 0)
        slot = i;
    if (slot >= 0) {
      put32(ps, PS319_RESERVES + 8 * slot, (uint32_t)ammo_key);
      put32(ps, PS319_RESERVES + 8 * slot + 4,
            (uint32_t)(eps->ammo[def->iAmmoIndex] < 0
                           ? 0
                           : eps->ammo[def->iAmmoIndex]));
    }
  }
}

/* Make sure every owned weapon's clip and reserve records exist upfront under
 * its 3.19 definition keys (matching IW4 G_InitializeAmmo: primary, secondary,
 * alt-modes and offhands are all populated at spawn, never lazily on first
 * swap). */
static void ammo_in(const playerState_t *eps, unsigned char *ps) {
  int held_id = (int)get32(ps, PS319_WEAPON);
  int held_eng_319 =
      eps->weapon ? engine_to_319(eps, eps->clientNum, eps->weapon) : 0;
  /* holding the alternate fire of the engine's gun: the engine has no clip of
   * its own for it (its clip is the gun's), so the alternate fire keeps its
   * clip in the 3.19 block alone; the reserve is shared (same ammo key).
   * Copying the gun's clip over it made it reload from empty again after every
   * reload (live 2026-11-17). */
  const int alt_held = is_alt_of(held_eng_319, held_id);
  unsigned w;
  int num_weapons = BG_GetNumWeapons();
  if (eps->weapon && held_id > 0)
    seed_weapon_ammo(eps, ps, eps->weapon, held_id, alt_held);
  for (w = 1; (int)w < num_weapons && w < CODOL_WEAPON_SLOTS; ++w) {
    int wid;
    if (w == eps->weapon || !CODOL_WeaponBitsOwned(eps, w))
      continue;
    wid = engine_to_319(eps, eps->clientNum, w);
    if (wid <= 0)
      continue;
    seed_weapon_ammo(eps, ps, w, wid, 0);
  }
}

static void ammo_out(struct pmove_t *pm, const unsigned char *ps) {
  playerState_t *eps = pm->ps;
  const struct WeaponDef *def =
      eps->weapon && (int)eps->weapon < BG_GetNumWeapons()
          ? BG_GetWeaponDef((int)eps->weapon)
          : NULL;
  int id = (int)get32(ps, PS319_WEAPON), ammo_key = 0, clip_key = 0, slot;
  const int alt_held = is_alt_of(
      engine_to_319(eps, eps->clientNum, eps->weapon), id); /* see ammo_in */
  if (def && def_keys(id, &ammo_key, &clip_key)) {
    if (!alt_held && def->iClipIndex >= 0 && def->iClipIndex < 128 &&
        (slot = find_record(ps, PS319_CLIPS, 12, clip_key)) >= 0) {
      int cval = (int)get32(ps, PS319_CLIPS + 12 * slot + 4);
      eps->ammoclip[def->iClipIndex] = cval;
      /* Keep any sibling engine weapon sharing the same 3.19 clip_key (e.g.
       * Freedom csg12ssstar_mp + altfirecsg12ssstar_mp, where 3.19 raw[3866]
       * shares the clip but the engine registered distinct iClipIndex slots) in
       * lockstep so CODOL_QABuildPlayerArrays and GSC GetWeaponAmmoClip never
       * see a stale count. */
      if (clip_key > 0) {
        unsigned sw;
        int nweap = BG_GetNumWeapons();
        for (sw = 1; (int)sw < nweap && sw < CODOL_WEAPON_SLOTS; ++sw) {
          const struct WeaponDef *sd;
          int sak = 0, sck = 0, sid;
          if (sw == eps->weapon || !CODOL_WeaponBitsOwned(eps, sw))
            continue;
          sd = BG_GetWeaponDef((int)sw);
          if (!sd || sd->iClipIndex < 0 || sd->iClipIndex >= 128 ||
              sd->iClipIndex == def->iClipIndex)
            continue;
          sid = engine_to_319(eps, eps->clientNum, sw);
          if (sid > 0 && def_keys(sid, &sak, &sck) && sck == clip_key)
            eps->ammoclip[sd->iClipIndex] = cval;
        }
      }
    }
    if (def->iAmmoIndex >= 0 && def->iAmmoIndex < 128 &&
        (slot = find_record(ps, PS319_RESERVES, 8, ammo_key)) >= 0)
      eps->ammo[def->iAmmoIndex] =
          (int)get32(ps, PS319_RESERVES + 8 * slot + 4);
  }
  {
    /* Equipment counts back to the engine. 3.19's PM_Weapon takes a thrown or
     * planted item off its own records; the engine's PM_Weapon no longer runs
     * and its throw (CODOL_UseOffHand) takes no ammo, so the engine kept the
     * full count. A recoverable item (throwing knife, tomahawk) then found the
     * player full: Touch_Item's BG_GetMaxPickupableAmmo / Add_Ammo added
     * nothing and the block, which only takes engine changes, stayed at the
     * thrown count (2026-11-26). Written here, before engine_baseline, so this
     * is no delta next frame and a pickup's Add_Ammo is. */
    int ids[4], n, k;
    ids[0] = (int)get32(ps, PS319_OFFHAND);
    for (n = 0; n < 3; ++n)
      ids[n + 1] = (int)get32(ps, 1000 + 4 * n);
    for (n = 0; n < 4; ++n) {
      unsigned w2;
      const struct WeaponDef *od;
      int dup = 0;
      if (ids[n] <= 0 || !def_keys(ids[n], &ammo_key, &clip_key))
        continue;
      for (k = 0; k < n; ++k)
        if (ids[k] == ids[n])
          dup = 1;
      if (dup)
        continue;
      for (w2 = 1; (int)w2 < BG_GetNumWeapons(); ++w2)
        if (CODOL_WeaponBitsOwned(eps, w2) &&
            CODOL_319WeaponFromEngine(w2) == ids[n])
          break;
      if ((int)w2 >= BG_GetNumWeapons() || w2 == eps->weapon ||
          !(od = BG_GetWeaponDef((int)w2)) ||
          od->inventoryType != WEAPINVENTORY_OFFHAND)
        continue;
      if (clip_key > 0 && od->iClipIndex >= 0 && od->iClipIndex < 128 &&
          (slot = find_record(ps, PS319_CLIPS, 12, clip_key)) >= 0)
        eps->ammoclip[od->iClipIndex] =
            (int)get32(ps, PS319_CLIPS + 12 * slot + 4);
      if (ammo_key > 0 && od->iAmmoIndex >= 0 && od->iAmmoIndex < 128 &&
          (slot = find_record(ps, PS319_RESERVES, 8, ammo_key)) >= 0)
        eps->ammo[od->iAmmoIndex] =
            (int)get32(ps, PS319_RESERVES + 8 * slot + 4);
    }
  }
}

/* the engine weapon that fires a gun's alternate fire: the gun's altWeaponIndex
 * when its engine definition has one, else (a composed gun's engine definition
 * carries no alt link) the engine weapon of its plain alternate fire by name
 * (altfirecsg12ssblk_mp), registered on first use; the gun itself when neither
 * exists */
static int engine_alt_weapon(int c, unsigned w) {
  const struct WeaponDef *def = BG_GetWeaponDef((int)w);
  int alt_plain, idx;
  const char *alt_name;
  if (def && def->altWeaponIndex)
    return (int)def->altWeaponIndex;
  alt_plain = alt319_of(plain_of(CODOL_319WeaponForClient(c, w)));
  if (alt_plain <= 0)
    alt_plain = alt319_of(plain_of(CODOL_319WeaponFromEngine(w)));
  alt_name = alt_plain > 0 ? CODOL_319WeaponName((unsigned)alt_plain) : NULL;
  idx = alt_name ? G_GetWeaponIndexForName(alt_name) : 0;
  return idx > 0 ? idx : (int)w;
}

/* The engine-facing hand bundle (codol_ps_hand_t) is what GSC, bots and the
 * snapshot producers read through CODOL_WeaponStateHand / IsDualWielding /
 * ClipAmmo. On the retained path codol_weapon_state.c publishes it; on the
 * 3.19 path nothing did, so hand 1 and dual-wield read as zero. Publish the
 * minimum mapped fields from the 3.19 block: hand 1's phase/timers/shot count,
 * the dual flag, and the held gun's second magazine (the only magazine a
 * per-hand query can ask for while the gun is held). */
static void publish_native_hand(playerState_t *eps, const unsigned char *ps) {
  codol_ps_hand_t *h = CODOL_PlayerStateHandMutable(eps);
  int32_t v, st;
  int i;
  if (!h)
    return;
  h->known = 1;
  h->dual_wield = (unsigned char)(get32(ps, PS319_DUAL_ACTIVE) == 1);
  h->second_barrel =
      0; /* owned by the 3.19 block; snapshot reads it from there */
  h->fresh_pull = 0;
  st = (int32_t)get32(ps, PS319_WEAPSTATE + 28 + 16);
  h->state = (unsigned char)(BG_WeaponStateToEngine(st, 0) & 0x3f);
  h->animation = (uint16_t)(get32(ps, PS319_WEAPSTATE + 28) & 0x7ff);
  v = (int32_t)get32(ps, PS319_WEAPSTATE + 28 + 4);
  h->time = (int16_t)(v > 32767 ? 32767 : v < -32768 ? -32768 : v);
  v = (int32_t)get32(ps, PS319_WEAPSTATE + 28 + 8);
  h->delay = (int16_t)(v > 32767 ? 32767 : v < -32768 ? -32768 : v);
  v = (int32_t)get32(ps, PS319_WEAPSTATE + 28 + 12);
  h->restrict_time = (int16_t)(v > 32767 ? 32767 : v < -32768 ? -32768 : v);
  h->shot_count = (unsigned char)(get32(ps, PS319_WEAPSTATE + 28 + 24) & 7u);
  h->weapon = (uint16_t)(eps->weapon < 65536u ? eps->weapon : 0u);
  h->primary_weapon = h->weapon;
  h->shot_hand = h->shot_last = h->shot_known = 0;
  for (i = 0; i < CODOL_PS_HAND_CLIPS; ++i) {
    h->clip_index[i] = -1;
    h->magazine[i] = 0;
  }
  if (eps->weapon && (int)eps->weapon < BG_GetNumWeapons()) {
    const struct WeaponDef *def = BG_GetWeaponDef((int)eps->weapon);
    int ammo_key = 0, clip_key = 0, slot;
    int held = (int)get32(ps, PS319_WEAPON);
    if (def && def->iClipIndex >= 0 && def->iClipIndex < 128 &&
        def_keys(held, &ammo_key, &clip_key) && clip_key > 0 &&
        (slot = find_record(ps, PS319_CLIPS, 12, clip_key)) >= 0) {
      h->clip_index[0] = (signed char)def->iClipIndex;
      h->magazine[0] = (int16_t)get32(ps, PS319_CLIPS + 12 * slot + 8);
    }
  }
}

static void copy_out(struct pmove_t *pm, unsigned char *ps,
                     unsigned event_seq_before) {
  playerState_t *eps = pm->ps;
  unsigned seq = get32(ps, PS319_EVENT_SEQ) & 0xFFu, s;
  int clear_grenade_time = 0;
  if (trace_on()) {
    static uint32_t last[MAX_CLIENTS][3];
    int c = eps->clientNum;
    uint32_t now[3] = {get32(ps, PS319_WEAPON), get32(ps, PS319_WEAPSTATE + 16),
                       (uint32_t)pm->cmd.buttons};
    if (c >= 0 && c < MAX_CLIENTS && memcmp(last[c], now, sizeof(now))) {
      memcpy(last[c], now, sizeof(now));
      PMW_PRINTF(CON_CHANNEL_SERVER,
                 "3.19 pmweapon: client %d weapon %u state %u time %d buttons "
                 "0x%x clip0 %d ammo-weapons %u\n",
                 c, now[0], now[1], (int)get32(ps, PS319_WEAPSTATE + 4), now[2],
                 (int)get32(ps, PS319_CLIPS + 4), get32(ps, PS319_WEAPONS));
    }
    for (s = event_seq_before; s != seq; s = (s + 1) & 0xFFu) {
      unsigned slot = s & 3u, ev = get32(ps, PS319_EVENTS + 8 * slot);
      PMW_PRINTF(CON_CHANNEL_SERVER,
                 "3.19 pmweapon: client %d event %u %s param %u -> engine %d\n",
                 c, ev, CODOL_319EventName(ev),
                 get32(ps, PS319_EVENTS + 8 * slot + 4),
                 ev < 256 ? engine_event_of[ev] : -1);
    }
  }
  {
    /* The held weapon: the 3.19 code switches it (ps+1016) itself; without this
     * copy_in put the engine's old weapon back every frame and a swap restarted
     * forever (309 -> 270 -> 309 ..., live 2026-11-17). */
    int now = (int)get32(ps, PS319_WEAPON), engine = -1;
    unsigned w;
    int c = eps->clientNum;
    /* 0 also stands for "no 3.19 equivalent" (copy_in), so it never takes the
     * engine's weapon away */
    if (now <= 0)
      engine = -1;
    else if (eps->weapon && engine_to_319(eps, c, eps->weapon) == now)
      engine = (int)eps->weapon;
    /* holding the alternate fire of the engine's gun: the engine's alt weapon
     * of that gun, no search. Kept on the gun itself, every Liberty alt shot
     * went out as engine 116 csg12ssblk_mp, the shotgun's shells (shot log,
     * 2026-11-17); the search's alt branch below never ran because this one
     * matched first. */
    else if (eps->weapon && is_alt_of(engine_to_319(eps, c, eps->weapon), now))
      engine = engine_alt_weapon(c, eps->weapon);
    else {
      /* the search over every weapon is remembered per player for the same
       * (3.19 weapon, engine weapon) pair, misses too: run on every command it
       * cost ~0.5 s a server frame while a composed CheyTac was held
       * (sv_frametimes "loop" 490 ms mean, ~1 frame a second, live 2026-11-17)
       */
      static int memo_now[MAX_CLIENTS], memo_held[MAX_CLIENTS],
          memo_engine[MAX_CLIENTS];
      if (c >= 0 && c < MAX_CLIENTS && memo_now[c] == now &&
          memo_held[c] == (int)eps->weapon &&
          (memo_engine[c] < 0 || memo_engine[c] == memo_held[c] ||
           CODOL_WeaponBitsOwned(eps, (unsigned)memo_engine[c]))) {
        engine = memo_engine[c];
        goto searched;
      }
      for (w = 1; (int)w < BG_GetNumWeapons() && engine < 0; ++w) {
        const struct WeaponDef *def;
        if (!CODOL_WeaponBitsOwned(eps, w))
          continue;
        if (CODOL_319WeaponForClient(c, w) == now)
          engine = (int)w;
        /* the gun's alternate fire: its own number for this player (composed:
         * the reserved slot after the gun) names it; the engine holds the
         * engine's alt weapon when it has one, else the gun itself */
        else if (alt319_of(CODOL_319WeaponForClient(c, w)) == now)
          /* composed: the engine's alternate-fire weapon too, so the engine
           * fires the alt's own projectile, range and damage; kept on the gun,
           * the Liberty's slug went out as the shotgun's pellets (2026-11-17).
           * copy_in keeps the reserved alt slot over the gun it belongs to. */
          engine = engine_alt_weapon(c, w);
        else if (alt319_of(CODOL_319WeaponFromEngine(w)) == now)
          engine = (def = BG_GetWeaponDef((int)w)) && def->altWeaponIndex
                       ? (int)def->altWeaponIndex
                       : (int)w;
      }
      if (c >= 0 && c < MAX_CLIENTS) {
        memo_now[c] = now;
        memo_held[c] = (int)eps->weapon;
        memo_engine[c] = engine;
      }
    }
  searched:
    if (engine >= 0 && (unsigned)engine != eps->weapon) {
      if (trace_on())
        PMW_PRINTF(
            CON_CHANNEL_SERVER,
            "3.19 pmweapon: client %d held weapon %u -> engine %d (3.19 %d)\n",
            c, eps->weapon, engine, now);
      eps->weapon = (unsigned)engine;
    }
  }
  eps->weaponTime = (int)get32(ps, PS319_WEAPSTATE + 4);
  eps->weaponDelay = (int)get32(ps, PS319_WEAPSTATE + 8);
  eps->weaponRestrictKickTime = (int)get32(ps, PS319_WEAPSTATE + 12);
  eps->weaponstate = BG_WeaponStateToEngine(
      (int)get32(ps, PS319_WEAPSTATE + 16), eps->weaponstate);
  eps->weaponShotCount = get32(ps, PS319_WEAPSTATE + 24);
  eps->weapAnim = (int)get32(ps, PS319_WEAPSTATE);
  publish_native_hand(eps, ps);
  /* Sync cooked fuse time to engine playerState so HandleClientEvent ->
   * G_FireGrenade uses the real remaining fuse. In stock IW4/CoDOL,
   * G_FireGrenade then zeroes ps.grenadeTimeLeft; because ps319 is a separate
   * buffer, leaving ps319+72 > 0 after a throw caused pm319_begin_weapon_change
   * to skip the drop anim (0 ms fast swap) on the next weapon switch. Clear
   * ps319+72 below once the throw/fire event emits or offhand mode ends. */
  eps->grenadeTimeLeft = (int)get32(ps, PS319_GRENADE_TIME);
  memcpy(&eps->fWeaponPosFrac, ps + PS319_ADS, 4);
  /* 3.19's spread scale (0..255, field 6) back to the engine: ClientEndFrame
   * turns it into currentAimSpreadScale, which FireWeapon blends ADS and hip
   * spread with. The engine's PM_Weapon no longer runs, so its own value went
   * stale and aimed shots fired with near-hip spread (Liberty slug like a
   * no-scope, 2026-11-17). */
  {
    float spread;
    memcpy(&spread, ps + 1032, 4);
    if (isfinite(spread))
      eps->aimSpreadScale = spread;
  }
  /* events the 3.19 code queued this frame, back to the engine (fire, reload,
   * ...) */
  for (s = event_seq_before; s != seq; s = (s + 1) & 0xFFu) {
    unsigned slot = s & 3u, ev = get32(ps, PS319_EVENTS + 8 * slot),
             parm = get32(ps, PS319_EVENTS + 8 * slot + 4);
    int engine = ev < 256 ? engine_event_of[ev] : -1;
    if (engine > 0 && ev == 137) {
      /* EV_GRENADE_SUICIDE (a cooked grenade held past its fuse) names the
       * grenade in 3.19 numbers too; the engine's handler kills the player with
       * that weapon and Scr_PlayerKilled read the name of engine weapon 391 &
       * 0xff, which has no definition: server crash on a cooked fragtech
       * (2026-11-25 15:17, exe+0x1b25f1 BG_WeaponName). The owned engine weapon
       * of that 3.19 number, else the engine's offhand; never a raw id. */
      unsigned w2, found = 0;
      for (w2 = 1; parm && (int)w2 < BG_GetNumWeapons(); ++w2)
        if (CODOL_WeaponBitsOwned(eps, w2) &&
            CODOL_319WeaponFromEngine(w2) == (int)parm) {
          found = w2;
          break;
        }
      if (!found && eps->offHandIndex &&
          (int)eps->offHandIndex < BG_GetNumWeapons() &&
          BG_GetWeaponDef((int)eps->offHandIndex))
        found = (unsigned)eps->offHandIndex;
      if (!found || found > 0xFFu)
        continue;
      parm = found;
      {
        /* The engine's handler only kills the player (MOD_SUICIDE); nothing
         * went off (2026-11-25). Drop the grenade at the player's chest with no
         * fuse left, as a throw does (Weapon_Throw_Grenade -> G_FireGrenade):
         * it explodes next frame and hurts whoever stands near. */
        static const float still[3] = {0.0f, 0.0f, 0.0f};
        const struct WeaponDef *gd = BG_GetWeaponDef((int)found);
        if (gd && gd->weapType == WEAPTYPE_GRENADE && eps->clientNum >= 0 &&
            eps->clientNum < MAX_CLIENTS) {
          float at[3];
          at[0] = eps->origin[0];
          at[1] = eps->origin[1];
          at[2] = eps->origin[2] + 32.0f;
          eps->grenadeTimeLeft = 0;
          G_FireGrenade(&g_entities[eps->clientNum], at, still, (int)found, 0,
                        0, 1);
        }
      }
    }
    if (engine > 0 && (ev == 72 || ev == 73 || ev == 74 || ev == 36)) {
      /* EV_PREP_OFFHAND / EV_USE_OFFHAND / EV_SWITCH_OFFHAND name the offhand
       * weapon in 3.19 numbers: the engine's handler takes its own weapon
       * index, and the raw 3.19 number crashed HandleClientEvent on a bot's
       * first throw (SIGSEGV 2026-11-17 16:05). The owned engine weapon of
       * that 3.19 number, else none. EV_PULLBACK_WEAPON (36) names the held
       * weapon the same way: a held grenade-type weapon (a care-package marker,
       * 3.19's Missile Drone) sent its raw 3.19 number's low byte to
       * HandleClientEvent, whose grenade_pullback notify read the name of a
       * weapon that does not exist and crashed the server on the throw
       * (2026-11-20). */
      unsigned w2, found = 0;
      for (w2 = 1; parm && (int)w2 < BG_GetNumWeapons(); ++w2)
        if (CODOL_WeaponBitsOwned(eps, w2) &&
            CODOL_319WeaponFromEngine(w2) == (int)parm) {
          found = w2;
          break;
        }
      if (!found)
        continue;
      parm = found;
    }
    if (engine > 0 && ev == 54 && trace_on())
      /* each shot the engine fires: its weapon and the ADS fraction it reads
       * (exactly 1.0 = ADS spread, else hip spread; the Liberty's slug fired
       * like a no-scope while aimed, 2026-11-17) */
      PMW_PRINTF(CON_CHANNEL_SERVER,
                 "3.19 pmweapon: client %d shot: engine weapon %u ads %.4f "
                 "(3.19 block %.4f) spread %.1f\n",
                 eps->clientNum, eps->weapon, eps->fWeaponPosFrac,
                 *(const float *)(ps + PS319_ADS), eps->aimSpreadScale);
    if (ev == 73 || ev == 137) {
      clear_grenade_time = 1;
    } else if (ev == 54 || ev == 55) {
      const struct WeaponDef *hd =
          eps->weapon && (int)eps->weapon < BG_GetNumWeapons()
              ? BG_GetWeaponDef((int)eps->weapon)
              : NULL;
      if (hd && hd->weapType == WEAPTYPE_GRENADE)
        clear_grenade_time = 1;
    }
    if (engine > 0)
      BG_AddPredictableEventToPlayerstate(engine, parm & 0xFFu, eps);
    {
      /* Third-person body animations: the engine's PM_Weapon played them
       * (BG_AnimScriptEvent: fire 2, reload 10, drop 6, raise 7, melee 0x11)
       * and no longer runs, and the ported 3.19 calls have no playeranim
       * script, so other players never threw, fired or reloaded with their body
       * (2026-11-18). The engine plays them on its playerState, whose torso /
       * legs go out to everyone. A throw is the fire event with the offhand as
       * the weapon (the script picks the grenade animation by the weapon's
       * class). */
      int anim = -1, force = 1;
      unsigned keep = eps->weapon;
      switch (ev) {
      case 54:
      case 55:
      case 56:
      case 57:
      case 58:
      case 59: { /* EV_SV_FIRE_WEAPON.. */
        /* codol_319FireAnims: 1 (default) every shot plays the script's fire
         * torso animation, 0 none, 2 all but pistols (playerAnimType 2) and
         * snipers (6). The "bend" seen on 2026-11-25 was the player state's QA
         * animation numbers (fixed in sv_snapshot.c), not these clips; 2 / 0
         * stay for comparison. */
        static const cvar_t *fa;
        const struct WeaponDef *fd = BG_GetWeaponDef((int)eps->weapon);
        int mode = 1;
        if (!fa)
          fa = Cvar_FindVar("codol_319FireAnims");
        if (fa && fa->string && fa->string[0])
          mode = fa->integer;
        if (mode == 1 || (mode == 2 && !(fd && (fd->playerAnimType == 2 ||
                                                fd->playerAnimType == 6))))
          anim = 2;
        break;
      }
      case 25:
      case 26:
      case 27:
        anim = 10;
        break; /* EV_RELOAD.. */
      case 33:
        anim = 6;
        break; /* EV_PUTAWAY_WEAPON */
      case 31:
      case 32:
        anim = 7;
        force = 0;
        break;   /* EV_(FIRST_)RAISE_WEAPON */
      case 61: { /* EV_FIRE_MELEE */
        /* 3.19's melee start (0x427C20) plays knife_melee (18) when the held
         * definition has +40 set (every gun checked), meleeattack (17)
         * otherwise. knife_melee's clips (pt_melee_pistol_1, ...) carry anim
         * flag 0x100, which the client's 0x4081D0 needs before it hangs the
         * knife-table row's world knife on the hand (0x53F440 / 0x4534A0);
         * meleeattack's gun bash has none, so no one ever saw the knife. */
        const unsigned char *hd319 = BG_WeaponDef((int)get32(ps, PS319_WEAPON));
        int knife = 0;
        if (hd319)
          memcpy(&knife, hd319 + 40, 4);
        anim = knife ? 18 : 0x11;
        break;
      }
      case 73:
        if (engine > 0 && parm) {
          anim = 2;
          eps->weapon = parm;
        }
        break; /* EV_USE_OFFHAND: throw */
      default:
        break;
      }
      if (anim >= 0 && !SV_319_ANIM_EVENTS_OFF()) {
        /* The script picks the animation by the playerAnimType / weaponclass
         * conditions (0 / 1) and, for a shot, the ADS one (7, weapon_position).
         * BG_AnimUpdatePlayerStateConditions set 0 / 1 from the engine's held
         * gun earlier in the frame, and 7 was set only by the engine's own
         * PM_UpdateAimDownSightFlag, which no longer runs on a 3.19 server. A
         * throw (the offhand swapped into eps->weapon) therefore matched no
         * rule (torso "root"), and a shot read a stale ADS state
         * (codol_319TraceTorso, 2026-11-25). Set all three from the weapon of
         * this event, and the held gun's back after a throw. */
        const struct WeaponDef *od, *hd;
        fix_engine_anim_type(
            (unsigned)
                eps->weapon); /* a raise is the new weapon's first event */
        if (keep)
          fix_engine_anim_type((unsigned)keep);
        od = BG_GetWeaponDef((int)eps->weapon);
        hd = eps->weapon != keep && keep ? BG_GetWeaponDef((int)keep) : NULL;
        if (od && od->playerAnimType >= 0 && od->playerAnimType < 64 &&
            (int)od->weapClass >= 0 && (int)od->weapClass < 64) {
          BG_SetConditionValue(eps->clientNum, 0,
                               UINT64_C(1) << od->playerAnimType);
          BG_SetConditionValue(eps->clientNum, 1,
                               UINT64_C(1) << (int)od->weapClass);
        }
        BG_SetConditionValue(eps->clientNum, 7,
                             (get32(ps, PS319_PM_FLAGS) & 0x10u) ? 1u : 0u);
        BG_AnimScriptEvent(eps, anim, 0, force);
        if (hd && hd->playerAnimType >= 0 && hd->playerAnimType < 64 &&
            (int)hd->weapClass >= 0 && (int)hd->weapClass < 64) {
          BG_SetConditionValue(eps->clientNum, 0,
                               UINT64_C(1) << hd->playerAnimType);
          BG_SetConditionValue(eps->clientNum, 1,
                               UINT64_C(1) << (int)hd->weapClass);
        }
      }
      if (anim >= 0) {
        /* codol_319TraceTorso 1: the body animation each weapon event chose
         * (third-person checks, 2026-11-25) */
        static const cvar_t *tt;
        if (!tt)
          tt = Cvar_FindVar("codol_319TraceTorso");
        if (tt && tt->integer) {
          const struct WeaponDef *wd = BG_GetWeaponDef((int)eps->weapon);
          unsigned ti = (unsigned)eps->torsoAnim & 0x3FFu,
                   li = (unsigned)eps->legsAnim & 0x3FFu;
          Com_Printf(
              CON_CHANNEL_SERVER,
              "3.19 animevent: client %d ev %u anim %d weapon %u %s type %d "
              "pm_flags 0x%x ads %d torso %s -> %u legs %s -> %u\n",
              eps->clientNum, ev, anim, (unsigned)eps->weapon,
              wd && wd->szInternalName ? wd->szInternalName : "-",
              wd ? wd->playerAnimType : -1, (unsigned)eps->pm_flags,
              (int)(eps->fWeaponPosFrac * 100.0f),
              ti < CODOL_AnimationCount
                  ? (const char *)&CODOL_AnimationRecords[0x60 * ti]
                  : "?",
              CODOL_319PlayerAnim(ti) & 0x3FFu,
              li < CODOL_AnimationCount
                  ? (const char *)&CODOL_AnimationRecords[0x60 * li]
                  : "?",
              CODOL_319PlayerAnim(li) & 0x3FFu);
        }
      }
      eps->weapon = keep;
    }
  }
  if (!clear_grenade_time && (int)get32(ps, PS319_GRENADE_TIME) > 0 &&
      (get32(ps, PS319_WEAP_FLAGS) & 2u) == 0) {
    const struct WeaponDef *hd =
        eps->weapon && (int)eps->weapon < BG_GetNumWeapons()
            ? BG_GetWeaponDef((int)eps->weapon)
            : NULL;
    if (!hd || hd->weapType != WEAPTYPE_GRENADE)
      clear_grenade_time = 1;
  }
  if (clear_grenade_time)
    put32(ps, PS319_GRENADE_TIME, 0u);
  {
    /* the offhand the 3.19 block selected, back to the engine (which spawns the
     * thrown or planted item): the owned engine weapon whose 3.19 number it is;
     * never written back before, so equipment stayed on the engine's first pick
     */
    int off = (int)get32(ps, PS319_OFFHAND);
    unsigned w2;
    if (off > 0 && (eps->offHandIndex == 0 ||
                    CODOL_319WeaponFromEngine(eps->offHandIndex) != off))
      for (w2 = 1; (int)w2 < BG_GetNumWeapons(); ++w2)
        if (CODOL_WeaponBitsOwned(eps, w2) &&
            CODOL_319WeaponFromEngine(w2) == off) {
          eps->offHandIndex = w2;
          break;
        }
  }
  /* the ADS bit 3.19's own PM_UpdateAimDownSightFlag set this run (glue, before
   * PM_Weapon), back to the engine: the snapshot and the engine's movement read
   * pm_flags */
  eps->pm_flags =
      (eps->pm_flags & ~0x10) | (int)(get32(ps, PS319_PM_FLAGS) & 0x10u);
  /* pm_flags 0x200 (prone-move lock): 3.19's weapon actions set it whenever
   * they act prone (switch 0x423CF0, raise 0x424290, fire 0x426320, sprint
   * 0x427290, melee 0x427C20, ...); the movement code holds locomotion while it
   * is set and clears it once the hands are idle. Only the ADS bit came back,
   * so the server let a prone player crawl while firing or aiming and the
   * client, locked, was pulled along (client 0x211 / server 0x11 for the whole
   * prone ADS, 2026-11-25). Set here; the engine's C1 prone filter clears it by
   * the same rule. */
  eps->pm_flags |= (int)(get32(ps, PS319_PM_FLAGS) & 0x200u);
  {
    /* every shot a real player's 3.19 PM_Weapon fired this command, with the
     * command's time: lined up with the client's r1-mod_wlog.tsv, it shows on
     * which command client and server fire (SMG "fires too fast" on the client
     * = prediction corrections, 2026-11-18). Cheap enough to stay on: ~15 lines
     * a second while firing. */
    unsigned s2;
    if (eps->clientNum >= 0 && eps->clientNum < MAX_CLIENTS &&
        svs.clients[eps->clientNum].netchan.remoteAddress.type != NA_BOT)
      for (s2 = event_seq_before; s2 != (get32(ps, PS319_EVENT_SEQ) & 0xFFu);
           s2 = (s2 + 1) & 0xFFu) {
        unsigned ev = get32(ps, PS319_EVENTS + 8 * (s2 & 3u));
        if (ev == 54 || ev == 55)
          Com_Printf(
              CON_CHANNEL_SERVER,
              "3.19 shot: client %d cmd %d msec %d weapon %u time %d delay %d "
              "shots %u state %u\n",
              eps->clientNum, pm->cmd.serverTime,
              pm->cmd.serverTime - pm->oldcmd.serverTime,
              get32(ps, PS319_WEAPON), (int)get32(ps, PS319_WEAPSTATE + 4),
              (int)get32(ps, PS319_WEAPSTATE + 8),
              get32(ps, PS319_WEAPSTATE + 24), get32(ps, PS319_WEAPSTATE + 16));
      }
  }
  ammo_out(pm, ps);
  {
    /* "raised before" (bit 0 of a 3.19 weapon record) back to the engine's
     * weaponold bits, which copy_in reads it from and the snapshot sends:
     * nothing on the 3.19 path set them, so every draw was a first draw (the
     * CheyTac's long bolt-check pull-out, ~1.3 s, on every swap while the
     * client showed it ready, 2026-11-17) */
    unsigned w, i;
    for (w = 1; w < CODOL_WEAPON_SLOTS; ++w) {
      int id;
      if (!CODOL_WeaponBitsOwned(eps, w) || CODOL_WeaponBitsOldTest(eps, w))
        continue;
      id = CODOL_319WeaponForClient(eps->clientNum, w);
      if (id <= 0)
        continue;
      for (i = 0; i < 15; ++i)
        if ((int)get32(ps, PS319_WEAPONS + 4 * i) == id &&
            (ps[PS319_RECORDS + 12 * i] & 1u)) {
          CODOL_WeaponBitsOldSet(eps, w, 1);
          break;
        }
    }
  }
  if (trace_on()) {
    /* the held gun's ammo as the 3.19 code left it and as the engine now has
     * it, whenever either changes */
    static int last[MAX_CLIENTS][4];
    const struct WeaponDef *def =
        eps->weapon && (int)eps->weapon < BG_GetNumWeapons()
            ? BG_GetWeaponDef((int)eps->weapon)
            : NULL;
    int c = eps->clientNum, id = (int)get32(ps, PS319_WEAPON), ak = 0, ck = 0,
        slot, now[4] = {-1, -1, -1, -1};
    if (def && def_keys(id, &ak, &ck)) {
      if ((slot = find_record(ps, PS319_CLIPS, 12, ck)) >= 0)
        now[0] = (int)get32(ps, PS319_CLIPS + 12 * slot + 4);
      if ((slot = find_record(ps, PS319_RESERVES, 8, ak)) >= 0)
        now[1] = (int)get32(ps, PS319_RESERVES + 8 * slot + 4);
      if (def->iClipIndex >= 0 && def->iClipIndex < 128)
        now[2] = eps->ammoclip[def->iClipIndex];
      if (def->iAmmoIndex >= 0 && def->iAmmoIndex < 128)
        now[3] = eps->ammo[def->iAmmoIndex];
    }
    if (c >= 0 && c < MAX_CLIENTS && memcmp(last[c], now, sizeof(now))) {
      memcpy(last[c], now, sizeof(now));
      PMW_PRINTF(CON_CHANNEL_SERVER,
                 "3.19 pmweapon: client %d ammo weapon %d keys %d/%d: 3.19 "
                 "clip %d reserve %d -> engine clip %d reserve %d\n",
                 c, id, ck, ak, now[0], now[1], now[2], now[3]);
      {
        /* every clip and reserve record the 3.19 block holds (the alt fire's
         * clip vanished frame to frame, live 2026-11-17) */
        char line[512];
        size_t n = 0;
        unsigned r;
        for (r = 0; r < 15 && n < sizeof(line) - 32; ++r)
          if (get32(ps, PS319_CLIPS + 12 * r))
            n += (size_t)snprintf(line + n, sizeof(line) - n, " c%u=%d:%d", r,
                                  (int)get32(ps, PS319_CLIPS + 12 * r),
                                  (int)get32(ps, PS319_CLIPS + 12 * r + 4));
        for (r = 0; r < 15 && n < sizeof(line) - 32; ++r)
          if (get32(ps, PS319_RESERVES + 8 * r))
            n += (size_t)snprintf(line + n, sizeof(line) - n, " r%u=%d:%d", r,
                                  (int)get32(ps, PS319_RESERVES + 8 * r),
                                  (int)get32(ps, PS319_RESERVES + 8 * r + 4));
        line[n] = 0;
        PMW_PRINTF(CON_CHANNEL_SERVER, "3.19 pmweapon: client %d records%s\n",
                   c, line);
      }
    }
  }
}

/* The player animation table (dword_827F734): 3.19's 104-byte records in 3.19's
 * own order (names from codol_319AnimsPath, r1-mod cx_anims319), count at
 * +0x1A000; each record's 32 bytes after the name (+64 initial lerp, +68 move
 * speed, +72 duration, +76 name hash, +80 flags ...) from the server's record
 * of the same animation (CODOL_AnimationRecords, stride 0x60, the same IW
 * layout for those fields). */
#include "codol_319_anims.h"
#include "codol_animation_tables.h"
#include "v461_tables.h"
static void load_anims(void) {
  unsigned char *table = BG_WeaponAnimTable();
  unsigned count = 0, i;
  memset(table, 0, 0x1A000 + 4);
  if (V461_TablesIsLoaded() || V461_TablesBuild()) {
    unsigned n = V461_TablesPlayerAnimCount();
    for (i = 0; i < n && i < 1024; ++i) {
      const char *nm = V461_TablesPlayerAnimName(i);
      if (nm)
        strncpy((char *)table + 104 * i, nm, 63);
    }
    count = n <= 1024 ? n : 1024;
  } else {
    const cvar_t *path = Cvar_FindVar("codol_319AnimsPath");
    char line[256];
    FILE *f = path && path->string[0] ? fopen(path->string, "rb") : NULL;
    while (f && fgets(line, sizeof(line), f)) {
      char *tab, *end;
      long index = strtol(line, &tab, 10);
      if (*tab != '\t' || index < 0 || index >= 1024)
        continue;
      if ((end = strpbrk(tab + 1, "\r\n")))
        *end = 0;
      strncpy((char *)table + 104 * index, tab + 1, 63);
      if ((unsigned)index + 1 > count)
        count = (unsigned)index + 1;
    }
    if (f)
      fclose(f);
  }
  for (i = 1; i < CODOL_AnimationCount && i < CODOL_ANIM_RECORD_COUNT; ++i) {
    const char *name = (const char *)&CODOL_AnimationRecords[0x60 * i];
    unsigned k = name[0] ? CODOL_319PlayerAnimByName(name) : 0;
    if (k && k < count)
      memcpy(table + 104 * k + 64, &CODOL_AnimationRecords[0x60 * i + 64], 32);
  }
  memcpy(table + 0x1A000, &count, 4);
  Com_Printf(CON_CHANNEL_SERVER, "3.19 PM_Weapon: %u player animations\n",
             count);
}

/* 3.19's mp/playeranimtypes.txt inserted katana_dual at 28 and added types QA's
 * list (the server's playeranim script) does not have; a definition built
 * from 3.19 data carries 3.19's number (axezom_mp 38), so the QA script read 31
 * knife as staff, 28 katana_dual as kingpin and matched nothing for 37 and up
 * (raise "root", a gun's melee for an axe; 2026-11-25). The engine definition's
 * playerAnimType is set once per weapon, by name, from the 3.19 record (+1412);
 * a type QA lacks takes the type 3.19's own script groups it with. */
static const char *const types319[] = {"none",
                                       "other",
                                       "pistol",
                                       "smg",
                                       "autorifle",
                                       "mg",
                                       "sniper",
                                       "rocketlauncher",
                                       "explosive",
                                       "grenade",
                                       "turret",
                                       "c4",
                                       "m203",
                                       "hold",
                                       "briefcase",
                                       "riotshield",
                                       "laptop",
                                       "throwingknife",
                                       "remotecontrol",
                                       "ballisticknife",
                                       "crossbow",
                                       "zm_key",
                                       "zm_adrenaline",
                                       "zm_battery",
                                       "zm_blocker",
                                       "zm_teleporter",
                                       "radio",
                                       "katana",
                                       "katana_dual",
                                       "kingpin",
                                       "hatchet",
                                       "knife",
                                       "staff",
                                       "clash_knife",
                                       "clash_sword",
                                       "clash_staff",
                                       "clash_katana_dual",
                                       "bow",
                                       "axe",
                                       "adrenaline",
                                       "martyrdom_bomb",
                                       "energybat",
                                       "fists",
                                       "soap",
                                       "script",
                                       "handcuffs"};
/* QA 3.3.3.3's mp/playeranimtypes.txt */
static const char *const typesqa[] = {
    "none",          "other",          "pistol",
    "smg",           "autorifle",      "mg",
    "sniper",        "rocketlauncher", "explosive",
    "grenade",       "turret",         "c4",
    "m203",          "hold",           "briefcase",
    "riotshield",    "laptop",         "throwingknife",
    "remotecontrol", "ballisticknife", "crossbow",
    "zm_key",        "zm_adrenaline",  "zm_battery",
    "zm_blocker",    "zm_teleporter",  "radio",
    "katana",        "kingpin",        "hatchet",
    "knife",         "staff",          "clash_knife",
    "clash_sword",   "clash_staff"};
extern const char *g_playerAnimTypeNames[];
extern int g_playerAnimTypeNamesCount;
static int qa_anim_type(const char *name) {
  static const char *const nearest_type[][2] = {
      {"katana_dual", "katana"}, {"clash_katana_dual", "katana"},
      {"axe", "knife"},          {"fists", "knife"},
      {"energybat", "katana"},   {"bow", "crossbow"},
      {"adrenaline", "hold"},    {"martyrdom_bomb", "grenade"},
      {"soap", "grenade"},       {"script", "other"},
      {"handcuffs", "other"}};
  int pass, i;
  for (pass = 0; pass < 2; ++pass) {
    for (i = 0; i < g_playerAnimTypeNamesCount && i < 64; ++i)
      if (g_playerAnimTypeNames[i] &&
          !Q_stricmp(g_playerAnimTypeNames[i], name))
        return i;
    for (i = 0; i < (int)(sizeof(nearest_type) / sizeof(nearest_type[0])); ++i)
      if (!Q_stricmp(nearest_type[i][0], name)) {
        name = nearest_type[i][1];
        break;
      }
    if (i == (int)(sizeof(nearest_type) / sizeof(nearest_type[0])))
      break;
  }
  return -1;
}
static void fix_engine_anim_type(unsigned w) {
  static unsigned char done[4096];
  struct WeaponDef *d;
  const unsigned char *r;
  const char *name;
  int id, t, q;
  if (!w || w >= 4096 || done[w] || (int)w >= BG_GetNumWeapons())
    return;
  done[w] = 1;
  d = BG_GetWeaponDef((int)w);
  id = CODOL_319WeaponFromEngine(w);
  r = id > 0 ? BG_WeaponDef(id) : NULL;
  if (!d)
    return;
  if (r) {
    memcpy(&t, r + 1412, 4);
    if (t < 0 || t >= (int)(sizeof(types319) / sizeof(types319[0])))
      return;
    name = types319[t];
  } else {
    /* a weapon from the QA zones only: its type is QA's index; that matters
     * once the server runs 3.19's own list (codol_319PlayerAnimDir), which
     * inserts katana_dual at 28 */
    if (g_playerAnimTypeNamesCount <=
            (int)(sizeof(typesqa) / sizeof(typesqa[0])) ||
        d->playerAnimType < 28 ||
        d->playerAnimType >= (int)(sizeof(typesqa) / sizeof(typesqa[0])))
      return;
    name = typesqa[d->playerAnimType];
  }
  q = qa_anim_type(name);
  if (q < 0 || q == d->playerAnimType)
    return;
  Com_Printf(CON_CHANNEL_SERVER, "3.19 anim type: %s %d (%s) -> %d\n",
             d->szInternalName ? d->szInternalName : "?", d->playerAnimType,
             name, q);
  d->playerAnimType = q;
}

/* codol_319TraceAds 1: the glue's per-command ADS line around reloads */
int CODOL_319TraceAdsOn(void) {
  static const cvar_t *ta;
  if (!ta)
    ta = Cvar_FindVar("bg_weaponTraceAds");
  {
    int level = ta ? ta->integer : 0;
    /* one-release alias: a value set through the old name still applies */
    if (!level) {
      const cvar_t *alias = Cvar_FindVar("codol_319TraceAds");
      if (alias)
        level = alias->integer;
    }
    return level;
  }
}
void CODOL_319TraceAdsLine(const char *fmt, ...) {
  char line[512];
  va_list ap;
  va_start(ap, fmt);
  vsnprintf(line, sizeof line, fmt, ap);
  va_end(ap);
  Com_Printf(CON_CHANNEL_SERVER, "%s", line);
}

/* 1 when the 3.19 code ran this frame (the caller skips the retained
 * PM_Weapon), 0 to keep the retained path */
int BG_WeaponFrame(struct pmove_t *pm, struct pml_t *pml) {
  {
    static int registered;
    if (!registered) {
      registered = 1;
      Cmd_AddCommand("bg_weaponDumpDefs", cmd_dumpdef);
      Cmd_AddCommand("codol_319dumpdef", cmd_dumpdef); /* one-release alias */
      Cmd_AddCommand("codol_weaptimings", BG_WeaponLegacyTimingsStatus);
    }
  }
  unsigned long long prof_t0, prof_t1, prof_t2, prof_t3;
  unsigned char *ps;
  int client;
  unsigned seq_before;
  if (weapon_dispatch_retained() || !pm || !pm->ps)
    return 0;
  BG_WeaponLegacyTimingsUpdate(); /* bg_legacyTimings (codol_319_iw4_timings.c)
                                   */
  client = pm->ps->clientNum;
  if (client < 0 || client >= MAX_CLIENTS)
    return 0;
#ifdef CODOL_DEBUG_BUILD
  CODOL_SPEC_CHECK(SPEC_PMOVE, pm->cmd.serverTime >= pm->oldcmd.serverTime,
                   "non-monotonic usercmd serverTime client=%d cmd=%d old=%d",
                   client, pm->cmd.serverTime, pm->oldcmd.serverTime);
  CODOL_SPEC_CHECK(SPEC_WEAPON,
                   pm->ps->weaponTime >= 0 && pm->ps->weaponTime <= 60000,
                   "out-of-range weaponTime=%d client=%d weapon=%u",
                   pm->ps->weaponTime, client, (unsigned)pm->ps->weapon);
  CODOL_SPEC_CHECK(SPEC_WEAPON,
                   pm->ps->weaponDelay >= 0 && pm->ps->weaponDelay <= 60000,
                   "out-of-range weaponDelay=%d client=%d weapon=%u",
                   pm->ps->weaponDelay, client, (unsigned)pm->ps->weapon);
#endif
  build_event_map();
  BG_WeaponDefEnsureLoaded(); /* the definitions, once (also called from
                                      the snapshot builder, before the first
                                      player acts) */
  ps = ps319[client];
  if (!started[client]) {
    memset(ps, 0, CODOL_319_PS_SIZE);
    started[client] = 1;
    engine_last_valid[client] = 0;
    put32(ps, PS319_THROWBACK_OWNER, 2047u);
    put32(ps, PS319_CURSOR_HINT_ENT, 2047u);
    put32(ps, PS319_RESPAWN_TIME, (uint32_t)respawn_time[client]);
  }
  prof_t0 = Sys_MicrosecondsLong();
  copy_in(pm, ps);
  fix_engine_anim_type(pm->ps->weapon);
  fix_engine_anim_type((unsigned)pm->ps->offHandIndex);
  {
    /* ps+1048: 3.19's raise (sub_424470) sets it when the held gun's record has
     * the dual byte and its definition the akimbo byte; it swaps the hands'
     * fire buttons (sub_426150: dual, left gun 0x1 and right gun 0x100000). The
     * record's dual byte is set after the raise here (engine_delta_apply), so
     * it stayed 0 on the server while the client had 1: every click fired one
     * gun on each side (left click "both guns", 2026-11-18). */
    int held = (int)get32(ps, PS319_WEAPON),
        slot = held > 0 ? block_find(ps, PS319_WEAPONS, 4, held) : -1;
    const unsigned char *hdef = held > 0 ? BG_WeaponDef(held) : NULL;
    put32(ps, PS319_DUAL_ACTIVE,
          slot >= 0 && ps[PS319_RECORDS + 12 * slot + 1] && hdef &&
                  hdef[DEF319_AKIMBO]
              ? 1u
              : 0u);
  }
  prof_t1 = Sys_MicrosecondsLong();
  memset(pm319, 0, sizeof(pm319));
  *(unsigned char **)(pm319 + CODOL_319_PM_PS) = ps;
  {
    /* The engine command's buttons are CODOL_ToEngineUsercmd's reduced IW3 word
     * (masked 0xff3f): 3.19's own bits above it (ADS trigger, offhands,
     * actions) would never reach its PM_Weapon. Use the client's own command
     * word, filtered the way PmoveSingle does (CODOL_FilterUsercmd), whenever
     * the executed input carries one. */
    static codol_usercmd_t last_raw[MAX_CLIENTS];
    static unsigned char last_raw_valid[MAX_CLIENTS];
    codol_weapon_input_t in;
    memset(&in, 0, sizeof(in));
    const codol_usercmd_t *raw = NULL, *raw_before = NULL;
    uint32_t now = (uint32_t)pm->cmd.buttons,
             before = (uint32_t)pm->oldcmd.buttons;
    if (CODOL_ExecutedWeaponInput((unsigned)client, &in) &&
        (in.kind == CODOL_INPUT_NETWORK ||
         (in.kind == CODOL_INPUT_BOT && in.raw_valid))) {
      now = filtered_buttons(in.raw_buttons);
      before = in.previous_raw_valid ? filtered_buttons(in.previous_raw_buttons)
                                     : 0u;
      /* weapon / offhand come from the engine command (SV_UserMove rewrote the
       * raw fields to C1 wire ids before staging: read as 3.19 ids, 309 arrived
       * as 128 and every swap stuck, live 2026-11-17); the raw command still
       * gives the alternate-fire field */
      if (in.kind == CODOL_INPUT_NETWORK && in.raw_valid) {
        raw = &in.raw;
        if (last_raw_valid[client])
          raw_before = &last_raw[client];
      }
    }
    {
      static int last_requested[MAX_CLIENTS];
      int req = in.kind == CODOL_INPUT_NETWORK
                    ? (int)CODOL_319RequestedWeapon(client)
                    : 0;
      if (req > 0)
        BG_WeaponDefEnsure(req);
      pair_alt(ps, (int)get32(ps, PS319_WEAPON), req);
      {
        /* the pair's second weapon (cmd+22) must be in the inventory too, or
         * 0x424470 drops it and a type-3 alternate fire becomes weapon 0: the
         * client may name the gun plain (309) while the inventory holds its
         * composed id */
        int req2 = in.kind == CODOL_INPUT_NETWORK
                       ? (int)CODOL_319RequestedWeapon2(client)
                       : 0;
        int held = (int)get32(ps, PS319_WEAPON);
        {
          /* the plain name of the composed gun the player holds: the composed
           * one (see build_cmd) */
          int owned = engine_to_319(pm->ps, client, pm->ps->weapon);
          if (req2 > 0 && owned > 0 && req2 != owned &&
              plain_of(req2) == plain_of(owned))
            req2 = owned;
        }
        if (req2 > 0 && (plain_of(req2) == plain_of(held) ||
                         plain_of(req2) == plain_of(req) ||
                         is_alt_of(req2, held) || is_alt_of(held, req2) ||
                         is_alt_of(req2, req) || is_alt_of(req, req2))) {
          BG_WeaponDefEnsure(req2);
          ensure_listed(ps, req2);
        }
        if (trace_on() && req > 0) {
          static int last_pair[MAX_CLIENTS][3];
          if (last_pair[client][0] != held || last_pair[client][1] != req ||
              last_pair[client][2] != req2) {
            last_pair[client][0] = held;
            last_pair[client][1] = req;
            last_pair[client][2] = req2;
            PMW_PRINTF(
                CON_CHANNEL_SERVER,
                "3.19 pmweapon: client %d holds %d asks %d / second %d\n",
                client, held, req, req2);
          }
        }
      }
      {
        /* a network client's request goes in as it is, 0 included; -1 (bots)
         * takes the engine's weapon. last_requested keeps it + 1 so its
         * zero-initialised state means "none yet" (-1). */
        /* bots arrive as network input too but never send 3.19 weapon numbers:
         * their 0 is "none", not a request for empty hands (they dropped their
         * guns mid-melee with it, 2026-11-17 20:11) */
        int real_client =
            client < MAX_CLIENTS &&
            svs.clients[client].netchan.remoteAddress.type != NA_BOT;
        int req_cmd = in.kind == CODOL_INPUT_NETWORK && real_client ? req : -1;
        build_cmd(pm319 + CODOL_319_PM_CMD, &pm->cmd, pm->ps, client, now, raw,
                  req_cmd);
        build_cmd(pm319 + CODOL_319_PM_OLDCMD, &pm->oldcmd, pm->ps, client,
                  before, raw_before ? raw_before : NULL,
                  last_requested[client] - 1);
        last_requested[client] = req_cmd + 1;
      }
    }
    if (raw) {
      last_raw[client] = *raw;
      last_raw_valid[client] = 1;
    } else
      last_raw_valid[client] = 0;
  }
  pm319[CODOL_319_PM_HANDLER] = (unsigned char)pm->handler;
  memset(pml319, 0, sizeof(pml319));
  memcpy(pml319, pml,
         sizeof(*pml) < sizeof(pml319) ? sizeof(*pml) : sizeof(pml319));
  BG_WeaponSetTime(pm->cmd.serverTime);
  {
    static cvar_t *gt, *mn;
    if (!gt)
      gt = Cvar_FindVar("g_gametype");
    if (!mn)
      mn = Cvar_FindVar("mapname");
    BG_WeaponSetGameMode(gt ? gt->string : "", mn ? mn->string : "");
  }
  seq_before = get32(ps, PS319_EVENT_SEQ) & 0xFFu;
  prof_t2 = Sys_MicrosecondsLong();
  if (!BG_WeaponExecute(pm319, pml319)) {
    static int last;
    if (pm->cmd.serverTime - last > 2000) {
      last = pm->cmd.serverTime;
      Com_Printf(CON_CHANNEL_SERVER, "3.19 PM_Weapon client %d: %s\n", client,
                 BG_WeaponError());
    }
    return 0;
  }
  prof_t3 = Sys_MicrosecondsLong();
  sway_clock(ps, (int)get32(pml319, 40), pm->cmd.serverTime);
  copy_out(pm, ps, seq_before);
  engine_baseline(pm->ps); /* the engine after our write-back: next frame's
                              delta baseline */
  history_record(client, pm->ps->commandTime, ps);
  {
    /* hold-breath trace (codol_319TraceBreath 1; 2 = bots too): once a second
     * per player, the values 3.19's hold-breath update 0x422D90 keeps in the
     * block - scale ps+664 (the client's scope sway speed), timer ps+668,
     * weapFlags ps+1024 (4 = holding), the ADS fraction - with the inputs it
     * reads (button 0x2000, the ability words) and the engine's own C1 values
     * beside them. */
    static const cvar_t *bt;
    static int last_breath[MAX_CLIENTS];
    if (!bt)
      bt = Cvar_RegisterInt("codol_319TraceBreath",
#ifdef CODOL_DEBUG_BUILD
                            1,
#else
                            0,
#endif
                            0, 2, 0,
                            "Print each player's 3.19 hold-breath state once a "
                            "second (2: bots too)");
    if (bt && bt->integer && client < MAX_CLIENTS &&
        (bt->integer > 1 ||
         svs.clients[client].netchan.remoteAddress.type != NA_BOT) &&
        (pm->cmd.serverTime - last_breath[client] >= 1000 ||
         pm->cmd.serverTime < last_breath[client])) {
      float scale, ads, v7, v19;
      const playerState_t *e = pm->ps;
      last_breath[client] = pm->cmd.serverTime;
      memcpy(&scale, ps + 664, 4);
      memcpy(&ads, ps + PS319_ADS, 4);
      memcpy(&v7, ps + 1448 + 4 * 7, 4);
      memcpy(&v19, ps + 1448 + 4 * 19, 4);
      {
        /* the held gun's record: +2348 the scope mode (0 none, 1 sniper scope,
         * 3 no sway), +2436 the aimed idle amount; a composed gun by its text
         */
        int w = (int)get32(ps, PS319_WEAPON), overlay = -1;
        float idle = 0.0f;
        const unsigned char *def = w > 0 ? BG_WeaponDef(w) : NULL;
        const char *nm =
            w >= CODOL_319_COMPOSED_FIRST
                ? CODOL_319ComposedText(
                      (unsigned)(w - CODOL_319_COMPOSED_FIRST))
                : (w > 0 ? CODOL_319WeaponName((unsigned)w) : NULL);
        if (def) {
          memcpy(&overlay, def + 2348, 4);
          memcpy(&idle, def + 2436, 4);
        }
        Com_Printf(CON_CHANNEL_SERVER,
                   "3.19 breath: client %d w319 %d (%s) scope %d idle %.1f "
                   "scale %.3f timer %d flags 0x%x ads %.2f "
                   "buttons 0x%x abilities 0x%08x value7 %.2f value19 %.2f "
                   "msec %d | engine scale %.3f timer %d weapFlags 0x%x\n",
                   client, w, nm ? nm : "-", overlay, idle, scale,
                   (int)get32(ps, 668), get32(ps, PS319_WEAP_FLAGS), ads,
                   get32(pm319 + CODOL_319_PM_CMD, 4), get32(ps, 1424), v7, v19,
                   (int)get32(pml319, 40), e->holdBreathScale,
                   e->holdBreathTimer, (unsigned)e->weapFlags);
      }
    }
  }
  {
    /* movement trace (codol_319TraceMove 1): a human's engine movement state
     * every 300 ms, to tell where a walk direction comes from (weapon, pm_flags
     * 0x4000 sprint / 0x10000 lunge, inputs, yaw vs velocity) */
    static const cvar_t *mv;
    static int last_move[MAX_CLIENTS];
    if (!mv)
      mv = Cvar_FindVar("codol_319TraceMove");
    if (mv && mv->integer && client < MAX_CLIENTS &&
        svs.clients[client].netchan.remoteAddress.type != NA_BOT &&
        (pm->cmd.serverTime - last_move[client] >= 300 ||
         pm->cmd.serverTime < last_move[client])) {
      const playerState_t *e = pm->ps;
      float speed = sqrtf(e->velocity[0] * e->velocity[0] +
                          e->velocity[1] * e->velocity[1]);
      last_move[client] = pm->cmd.serverTime;
      Com_Printf(
          CON_CHANNEL_SERVER,
          "3.19 move: client %d w319 %d engine %d pm_flags 0x%x fwd %d right "
          "%d "
          "yaw %.1f vel %.0f at %.1f deg delta %.1f buttons 0x%x speedScale "
          "%.2f\n",
          client, (int)get32(ps, PS319_WEAPON), e->weapon, e->pm_flags,
          pm->cmd.forwardmove, pm->cmd.rightmove, e->viewangles[1], speed,
          speed > 1.0f ? atan2f(e->velocity[1], e->velocity[0]) * 57.2958f
                       : 0.0f,
          speed > 1.0f
              ? remainderf(atan2f(e->velocity[1], e->velocity[0]) * 57.2958f -
                               e->viewangles[1],
                           360.0f)
              : 0.0f,
          (unsigned)pm->cmd.buttons, e->moveSpeedScaleMultiplier);
    }
  }
  {
    /* where a frame of the bridge goes, every 10 s (the server ran ~8 frames a
     * second with a 3.19 player, 2026-11-17): copy in, command build, 3.19
     * PM_Weapon, copy out, per client kind */
    static unsigned long long sum[2][4], calls[2], last_report;
    unsigned long long t4 = Sys_MicrosecondsLong(), now_us = t4;
    int human = client < MAX_CLIENTS &&
                svs.clients[client].netchan.remoteAddress.type != NA_BOT;
    sum[human][0] += prof_t1 - prof_t0;
    sum[human][1] += prof_t2 - prof_t1;
    sum[human][2] += prof_t3 - prof_t2;
    sum[human][3] += t4 - prof_t3;
    ++calls[human];
    if (!last_report)
      last_report = now_us;
    if (now_us - last_report >= 10000000ull) {
      int k;
      for (k = 0; k < 2; ++k)
        if (calls[k])
          Com_Printf(CON_CHANNEL_SERVER,
                     "3.19 bridge time (%s, 10 s): %llu calls, us per call: "
                     "copy in %llu, cmd %llu, "
                     "PM_Weapon %llu, copy out %llu\n",
                     k ? "humans" : "bots", calls[k], sum[k][0] / calls[k],
                     sum[k][1] / calls[k], sum[k][2] / calls[k],
                     sum[k][3] / calls[k]);
      if (ci_calls)
        Com_Printf(CON_CHANNEL_SERVER,
                   "3.19 copy in parts, us per call: fields+weapon %llu, "
                   "arrays %llu, alts %llu, ammo %llu\n",
                   ci_sum[0] / ci_calls, ci_sum[1] / ci_calls,
                   ci_sum[2] / ci_calls, ci_sum[3] / ci_calls);
      memset(ci_sum, 0, sizeof(ci_sum));
      ci_calls = 0;
      memset(sum, 0, sizeof(sum));
      memset(calls, 0, sizeof(calls));
      last_report = now_us;
    }
  }
  return 1;
}

/* Killcam: the server archives engine playerStates (SV_ArchiveSnapshot) but
 * the 3.19 block is live only, so a killcam showed the killer's CURRENT gun,
 * animation, state and ammo over the replayed movement (2026-11-18 audit). Each
 * client keeps the weapon part of its block (the snapshot reads offsets < 1792:
 * fields up to +1732, inventory +756..+1400) about every 20 ms of command time,
 * ~10 s; BG_WeaponStateAt finds the copy for an archived frame.
 * Allocated on a client's first native frame. */
#define HISTORY_BYTES 1792
#define HISTORY_SLOTS 512
#define HISTORY_STEP_MS 20
typedef struct {
  int time[HISTORY_SLOTS];
  unsigned char block[HISTORY_SLOTS][HISTORY_BYTES];
  unsigned head, count;
} history_t;
static history_t *history[MAX_CLIENTS];
static void history_record(int client, int command_time,
                           const unsigned char *ps) {
  history_t *h;
  unsigned last;
  if (client < 0 || client >= MAX_CLIENTS)
    return;
  if (!history[client] && !(history[client] = calloc(1, sizeof(history_t))))
    return;
  h = history[client];
  last = (h->head + HISTORY_SLOTS - 1) % HISTORY_SLOTS;
  if (h->count && command_time - h->time[last] < HISTORY_STEP_MS &&
      command_time >= h->time[last]) {
    memcpy(h->block[last], ps,
           HISTORY_BYTES); /* keep the newest state of this step */
    return;
  }
  if (h->count && command_time < h->time[last])
    h->count = 0; /* time went back (map restart): start over */
  h->time[h->head] = command_time;
  memcpy(h->block[h->head], ps, HISTORY_BYTES);
  h->head = (h->head + 1) % HISTORY_SLOTS;
  if (h->count < HISTORY_SLOTS)
    ++h->count;
}
const unsigned char *BG_WeaponStateAt(int client, int command_time) {
  const history_t *h;
  unsigned k, best = HISTORY_SLOTS, oldest = HISTORY_SLOTS;
  if (weapon_dispatch_retained() || client < 0 || client >= MAX_CLIENTS ||
      !(h = history[client]) || !h->count)
    return NULL;
  for (k = 0; k < h->count; ++k) {
    unsigned i =
        (h->head + HISTORY_SLOTS - 1 - k) % HISTORY_SLOTS; /* newest first */
    oldest = i;
    if (h->time[i] <= command_time) {
      best = i;
      break;
    }
  }
  /* older than the history: its oldest state, never the live one */
  return h->block[best < HISTORY_SLOTS ? best : oldest];
}

/* the client's 3.19 weapon block, for the snapshot writer (NULL when the native
 * path is off or not started) */
const unsigned char *BG_WeaponState(int client) {
  if (weapon_dispatch_retained() || client < 0 || client >= MAX_CLIENTS ||
      !started[client])
    return NULL;
  return ps319[client];
}

void BG_WeaponReset(int client) {
  if (client >= 0 && client < MAX_CLIENTS) {
    started[client] = 0;
    engine_last_valid[client] = 0;
    /* the server time of this spawn: the snapshot that carries it has this
     * serverTime (svs.time), which is what the client's respawn handler stores
     * at ps+14116 (see PS319_RESPAWN_TIME) */
    respawn_time[client] = svs.time;
  }
}
