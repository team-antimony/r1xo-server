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
#include "cmd.h"
#include "codol_319_anims.h"
#include "codol_319_csmap.h"
#include "codol_319_entities.h"
#include "codol_319_pmweapon.h"
#include "codol_319_weapon_state_map.h"
#include "codol_animation_tables.h"
#include "codol_configstrings.h"
#include "codol_debug_spec.h"
#include "codol_engine_state.h"
#include "codol_player_arrays.h"
#include "codol_playerstate_ext.h"
#include "codol_qa_inventory.h"
#include "codol_usercmd.h"
#include "codol_sv_weapons.h"
#include "codol_weapon_bits.h"
#include "codol_weapon_input.h"
#include "codol_weapon_state.h"
#include "cscr_stringlist.h"
#include "cvar.h"
#include "g_shared.h"
#include "player.h"
#include "pmweapon/pm319_types.h"
#include "q_shared.h"
#include "qcommon_io.h"
#include "scr_vm.h"
#include "server.h"
#include "sys_main.h"
#include "v461_tables.h"
#include "xassets/weapondef.h"
#include <math.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* Verify typed pm319_types.h layouts against bridge/public constants */
_Static_assert(sizeof(pm319_ps_t) == CODOL_319_PS_SIZE,
               "pm319_ps_t must match CODOL_319_PS_SIZE");
_Static_assert(sizeof(pm319_pmove_t) == CODOL_319_PM_SIZE,
               "pm319_pmove_t must match CODOL_319_PM_SIZE");
_Static_assert(offsetof(pm319_pmove_t, ps) == CODOL_319_PM_PS, "pm ps offset");
_Static_assert(offsetof(pm319_pmove_t, cmd) == CODOL_319_PM_CMD,
               "pm cmd offset");
_Static_assert(offsetof(pm319_pmove_t, oldcmd) == CODOL_319_PM_OLDCMD,
               "pm oldcmd offset");
_Static_assert(offsetof(pm319_pmove_t, handler) == CODOL_319_PM_HANDLER,
               "pm handler offset");
_Static_assert(offsetof(pm319_ps_t, abilityMods) == 1448,
               "ps ability values offset");

/* Additional 3.19 playerState & WeaponDef offsets not yet named in pm319_types.h */
enum {
  PS319_OFF_HOLD_BREATH_TIMER = 668,
  PS319_OFF_ABILITY_MASKS = 1424,
  PS319_OFF_ABILITY_VALUES = 1448,
  DEF319_OFF_KNIFE_MELEE = 40,
  DEF319_OFF_PLAYER_ANIM_TYPE = 1412,
  DEF319_OFF_IDLE_AMOUNT = 2436,
  DEF319_OFF_SWAY_HIP = 2440,
  DEF319_OFF_SWAY_A = 2444,
  DEF319_OFF_SWAY_B = 2448,
  DEF319_OFF_CLIP_SIZE = 3688,
  /* the keys the 3.19 code itself uses for a weapon's clip and ammo records:
   * its definition's +0x7F4 / +0x7EC (QA +0x6C0 / +0x6B8;
   * r1-mod_weapon_keys319.tsv leaves most of them -1) */
  DEF319_CLIP_KEY = 0x7F4,
  DEF319_AMMO_KEY = 0x7EC
};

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

/* _g_missile.asm: (parent, start, velocity, weapon, rotate, magic bullet, fuse
 * ms) */
gentity_t *G_FireGrenade(gentity_t *parent, const float *start,
                         const float *dir, int weapon, unsigned char rotate,
                         int magicBullet, int time);
extern void __cdecl BG_SetConditionValue(int client, int condition,
                                         unsigned long long value);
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

static void fix_engine_anim_type(unsigned w);
static void load_anims(void);
static void history_record(int client, int command_time,
                           const unsigned char *ps);
static void ammo_in(const playerState_t *eps, pm319_ps_t *ps);
static int def_keys(int id, int *ammo_key, int *clip_key);

/* 3.19 playerState offset <- engine playerState offset (4 bytes each): the
 * inputs */
typedef struct {
  unsigned short dst;
  unsigned short src;
} ps_field_copy_t;

static const ps_field_copy_t ps_in[] = {
    {0, 0},     /* commandTime */
    {4, 4},     /* pm_type */
    {8, 24},    /* pm_time */
    {12, 12},   /* pm_flags */
    {44, 8},    /* bobCycle */
    {48, 28},   {52, 32},   {56, 36}, /* origin */
    {60, 40},   {64, 44},   {68, 48}, /* velocity */
    {164, 88},  /* gravity */
    {176, 96},  /* speed */
    {192, 112}, /* groundEntityNum */
    {208, 128}, /* jumpTime (Dtp_IsSliding: < 0 while sliding) */
    {220, 140}, /* legsAnim */
    {228, 148}, /* torsoAnim */
    {260, 176}, /* eFlags */
    {344, 220}, /* clientNum */
    {352, 264}, {356, 268}, /* viewangles */
    {364, 276}, /* viewHeightTarget */
    {368, 280}, /* viewHeightCurrent */
};

static pm319_ps_t ps319[MAX_CLIENTS];
static pm319_pmove_t pm319;
static pm319_pml_t pml319;
static int started[MAX_CLIENTS];
/* ps+14116: the server time of the player's last respawn. The client's respawn
 * handler (cgame 0x461440) sets it from the respawning snapshot's serverTime;
 * PM_Weapon_CheckForChangeWeapon (0x425EE0) ignores a request for weapon 0
 * (empty hands) until 200 ms after it. It lies past the networked playerState,
 * so nothing else fills it here. */
static int respawn_time[MAX_CLIENTS];
static int engine_event_of[256]; /* 3.19 event -> engine BGEvent, -1 none */
static unsigned long long ci_sum[4], ci_calls;
/* the engine's inventory as it stood right after our write-back last frame, per
 * client (engine_delta's baseline) */
static codol_player_array_updates_t engine_last[MAX_CLIENTS];
static unsigned char engine_last_valid[MAX_CLIENTS];
static unsigned engine_last_weapon[MAX_CLIENTS];
static unsigned engine_last_offhand[MAX_CLIENTS];
static unsigned char spawn_await_ack[MAX_CLIENTS];
static int spawn_reliable_seq[MAX_CLIENTS];

/* ---- Small typed helpers over pm319_ps_t and engine state ---- */

static inline int is_human_client(int client) {
  return client >= 0 && client < MAX_CLIENTS &&
         svs.clients[client].netchan.remoteAddress.type != NA_BOT;
}

static inline const struct WeaponDef *engine_weapdef(unsigned w) {
  return w && (int)w < BG_GetNumWeapons() ? BG_GetWeaponDef((int)w) : NULL;
}

static inline int16_t clamp_i16(int32_t v) {
  return (int16_t)(v > 32767 ? 32767 : v < -32768 ? -32768 : v);
}

static inline int ps_find_weapon(const pm319_ps_t *ps, int id) {
  for (int i = 0; i < PM319_MAX_SLOTS; ++i)
    if (ps->weapons[i] == id)
      return i;
  return -1;
}

static inline int ps_find_free_weapon(const pm319_ps_t *ps) {
  for (int i = 0; i < PM319_MAX_SLOTS; ++i)
    if (ps->weapons[i] == 0 || ps->weapons[i] == -1)
      return i;
  return -1;
}

/* an empty 3.19 clip record: key 0, or -1 as the inventory builder hands empty
 * slots over (the restored alternate fire clip found no 0 slot among -1s and
 * was dropped every frame, live 2026-11-17) */
static inline int ps_clip_slot_free(const pm319_ps_t *ps, int i) {
  int key = ps->ammoClip[i].clipIndex;
  return key == 0 || key == -1;
}

static inline int ps_find_clip(const pm319_ps_t *ps, int key) {
  for (int i = 0; i < PM319_MAX_SLOTS; ++i)
    if (ps->ammoClip[i].clipIndex == key)
      return i;
  return -1;
}

static inline int ps_find_free_clip(const pm319_ps_t *ps) {
  for (int i = 0; i < PM319_MAX_SLOTS; ++i)
    if (ps_clip_slot_free(ps, i))
      return i;
  return -1;
}

static inline int ps_find_ammo(const pm319_ps_t *ps, int key) {
  for (int i = 0; i < PM319_MAX_SLOTS; ++i)
    if (ps->ammo[i].ammoIndex == key)
      return i;
  return -1;
}

static inline int ps_find_free_ammo(const pm319_ps_t *ps) {
  for (int i = 0; i < PM319_MAX_SLOTS; ++i)
    if (ps->ammo[i].ammoIndex == 0 || ps->ammo[i].ammoIndex == -1)
      return i;
  return -1;
}

static unsigned find_owned_engine_weapon(const playerState_t *eps, int id319) {
  int nweap = BG_GetNumWeapons();
  if (id319 <= 0)
    return 0;
  for (unsigned w = 1; (int)w < nweap; ++w)
    if (CODOL_WeaponBitsOwned(eps, w) &&
        CODOL_319WeaponFromEngine(w) == id319)
      return w;
  return 0;
}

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
  int first = Cmd_Argc() >= 2 ? atoi(Cmd_Argv(1)) : CODOL_319_COMPOSED_FIRST;
  int last = Cmd_Argc() >= 3 ? atoi(Cmd_Argv(2)) : first;
  unsigned count = 0;
  char name[64];
  FILE *f = fopen("codol_319defs_server.bin", "wb");
  if (!f)
    return;
  fwrite("R1WI", 1, 4, f);
  fwrite(&count, 4, 1, f);
  for (int i = first; i <= last && i < PM319_MAX_WEAPONS; ++i) {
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
    fwrite(def, 1, PM319_WEAPDEF_SIZE, f);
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

/* The 3.19 weapon definitions, once (the files sit next to codol_319TypesPath,
 * like r1-mod_ncs319.tsv).  Called from the weapon mapping as well as the first
 * PM_Weapon: loaded only at the first pmove, a joining player's first snapshots
 * named the held gun by its plain id (no model: empty hands) and the composed
 * id came a second later (live 2026-11-19). */
void BG_WeaponDefEnsureLoaded(void) {
  static int loaded;
  const cvar_t *types;
  char dir[260] = "";
  const char *slash;
  if (loaded)
    return;
  types = CODOL_319TypesPathCvar();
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

static int find_mapped_event_by_name(const char *name) {
  for (int k = 1; k < CODOL_319_EVENTS; ++k)
    if (!strcmp(CODOL_319EventName((unsigned)k), name) &&
        engine_event_of[k] >= 0)
      return engine_event_of[k];
  return -1;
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
    char *special;
    if (engine_event_of[n] >= 0 || strncmp(name, "EV_SV_", 6))
      continue;
    snprintf(plain, sizeof(plain), "EV_%s", name + 6);
    if ((special = strstr(plain, "_SPECIAL_")) != NULL)
      *special = 0;
    engine_event_of[n] = find_mapped_event_by_name(plain);
    /* A dual-wielded gun's left-hand shot (EV_SV_FIRE_WEAPON_LEFT,
     * ..._LASTSHOT_LEFT): the engine has one hand, so it is the engine's shot
     * of the same name without _LEFT. Unmapped, the left gun fired no bullet on
     * the server (akimbo .44 / TMP, 2026-11-18: 36 left shots -> engine -1). */
    if (engine_event_of[n] < 0) {
      size_t len = strlen(plain);
      if (len > 5 && !strcmp(plain + len - 5, "_LEFT")) {
        plain[len - 5] = 0;
        engine_event_of[n] = find_mapped_event_by_name(plain);
      }
    }
  }
  built = 1;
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
  r = 0;
  {
    const unsigned char *def = BG_WeaponDef(id319);
    if (def && pm319_rd_i32(def, DEF319_OFF_INVENTORY_TYPE) != 3) {
      int alt_idx = pm319_rd_i32(def, DEF319_OFF_ALT_WEAPON_INDEX);
      if (alt_idx > 0 && alt_idx != id319 &&
          alt_idx < (int)CODOL_319_COMPOSED_FIRST)
        r = alt_idx;
    }
  }
  if (r <= 0) {
    name = CODOL_319WeaponName((unsigned)id319);
    if (name && name[0]) {
      snprintf(alt, sizeof(alt), "altfire%s", name);
      r = CODOL_319WeaponId(alt);
    }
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

static int same_plain(int a, int b) {
  int pa = plain_of(a);
  return pa > 0 && pa == plain_of(b);
}

/* is b the alternate fire of gun a, in either of the client's namings (the
 * composed slot after a composed gun, or the plain "altfire<name>" of its
 * base)? */
static int is_alt_of(int a, int b) {
  if (a <= 0 || b <= 0)
    return 0;
  return b == alt319_of(a) || b == alt319_of(plain_of(a));
}

static void ensure_listed(pm319_ps_t *ps, int id) {
  if (ps_find_weapon(ps, id) >= 0)
    return;
  for (int i = 0; i < PM319_MAX_SLOTS; ++i)
    if (!ps->weapons[i]) {
      ps->weapons[i] = id;
      return;
    }
}

/* follow the client: when it asks for the alternate fire of the gun it holds
 * (or for the gun while holding the alternate fire), in whichever naming it
 * uses, the two records link each other and both are in the inventory */
static void pair_alt(pm319_ps_t *ps, int held, int req) {
  int gun, alt;
  if (held <= 0 || req <= 0 || held == req || ps_find_weapon(ps, held) < 0)
    return;
  if (is_alt_of(held, req)) {
    gun = held;
    alt = req;
  } else if (is_alt_of(req, held)) {
    gun = req;
    alt = held;
  } else {
    return;
  }
  BG_WeaponDefEnsure(gun);
  BG_WeaponDefEnsure(alt);
  BG_WeaponDefSetAltLink(gun, alt);
  BG_WeaponDefSetAltLink(alt, gun);
  ensure_listed(ps, gun);
  ensure_listed(ps, alt);
}

static int engine_to_319(const playerState_t *eps, int client, unsigned w) {
  static unsigned char said[2048];
  int r;
  (void)eps;
  if (!w)
    return 0;
  /* CODOL_319WeaponFromEngine also names an alternate fire (cached); no
   * per-frame scan here */
  if ((r = CODOL_319WeaponForClient(client, w)) > 0)
    return r;
  /* say once per engine weapon what could not be mapped (name, and which gun
   * names it as its alt) */
  if (w < 2048 && !said[w]) {
    const struct WeaponDef *def = engine_weapdef(w);
    unsigned owner = 0;
    int nweap = BG_GetNumWeapons();
    said[w] = 1;
    for (unsigned p = 1; (int)p < nweap && !owner; ++p) {
      const struct WeaponDef *pd = BG_GetWeaponDef((int)p);
      if (pd && pd->altWeaponIndex == w)
        owner = p;
    }
    Com_Printf(CON_CHANNEL_SERVER,
               "3.19 pmweapon: engine weapon %u '%s' has no 3.19 id (alt of "
               "engine %u '%s')\n",
               w, def && def->szInternalName ? def->szInternalName : "?", owner,
               owner && BG_GetWeaponDef((int)owner)->szInternalName
                   ? BG_GetWeaponDef((int)owner)->szInternalName
                   : "");
  }
  return 0;
}

/* A weapon record's dual-wield byte (+1). 3.19 dual-wields a gun only when its
 * record has it AND the definition's akimbo byte (+3820, which a
 * cqc_akimbo<gun> part's override sets) is on (cgame 0x432FE0 / 0x433030;
 * PM_Weapon 0x424400 picks the two-hand path the same way). The block took only
 * byte 0 from the engine, so a class's akimbo .44 Magnum was held single
 * (2026-11-18). On when the engine dual-wields it (flag 2) or the composed
 * record is akimbo. */
static unsigned char record_dual(int w, unsigned flags) {
  const unsigned char *def;
  if (flags & 2u)
    return 1;
  if (w <= 0)
    return 0;
  BG_WeaponDefEnsure(w);
  def = BG_WeaponDef(w);
  return def && def[DEF319_OFF_AKIMBO] ? 1 : 0;
}

static int arr_has_weapon(const codol_player_array_updates_t *a, int w,
                          unsigned *flags) {
  for (unsigned i = 0; i < PM319_MAX_SLOTS; ++i)
    if ((a->weapons_mask & (1u << i)) && a->weapon_index[i] == w) {
      if (flags)
        *flags = a->weapon_flags[i];
      return 1;
    }
  return 0;
}

static int arr_clip(const codol_player_array_updates_t *a, int key, int *h0,
                    int *h1) {
  for (unsigned i = 0; i < 16; ++i)
    if ((a->clip_mask & (1u << i)) && a->clip_index[i] == key) {
      *h0 = a->clip_ammo[i][0];
      *h1 = a->clip_ammo[i][1];
      return 1;
    }
  return 0;
}

static int arr_reserve(const codol_player_array_updates_t *a, int key, int *n) {
  for (unsigned i = 0; i < 16; ++i)
    if ((a->reserve_mask & (1u << i)) && a->reserve_type[i] == key) {
      *n = a->reserve_ammo[i];
      return 1;
    }
  return 0;
}

static int int_in_list(const int *list, unsigned count, int val) {
  for (unsigned k = 0; k < count; ++k)
    if (list[k] == val)
      return 1;
  return 0;
}

/* the engine's arrays as the block takes them: plain duplicates of composed
 * guns and records no listed weapon keys are left out. Used for both the
 * frame's arrays and the baseline, so a record the filter drops is never read
 * as a removal (comparing filtered against unfiltered made records flicker
 * every frame, 2026-11-17). */
static void filter_arrays(const codol_player_array_updates_t *now,
                          codol_player_array_updates_t *out) {
  /* filter what the engine's arrays bring in instead of pruning the block
   * (pruning dropped live records mid-switch: the CheyTac's reserve and the
   * alternate fire's clip vanished, 2026-11-17) */
  codol_player_array_updates_t filtered = *now;
  int clip_keys[48], ammo_keys[48];
  unsigned nc = 0, na = 0;
  /* a plain gun listed beside a composed version of itself (740 beside 1232 "*a
   * 740 ..."): the engine's arrays carry both, and the plain one's frozen clip
   * was what the client's HUD read while the gun was held (the counter only
   * moved after a swap, 2026-11-17). Drop the plain duplicate; its clip then
   * has no owner and is not taken in. */
  for (unsigned i = 0; i < PM319_MAX_SLOTS; ++i) {
    int w = (filtered.weapons_mask & (1u << i)) ? filtered.weapon_index[i] : 0;
    if (w <= 0 || w >= (int)CODOL_319_COMPOSED_FIRST)
      continue;
    for (unsigned j = 0; j < PM319_MAX_SLOTS; ++j)
      if (j != i && (filtered.weapons_mask & (1u << j)) &&
          filtered.weapon_index[j] >= (int)CODOL_319_COMPOSED_FIRST &&
          plain_of(filtered.weapon_index[j]) == w) {
        filtered.weapons_mask &= (uint16_t)~(1u << i);
        break;
      }
  }
  for (unsigned i = 0; i < PM319_MAX_SLOTS; ++i) {
    int w = (now->weapons_mask & (1u << i)) ? now->weapon_index[i] : 0;
    int ids[2] = {w, w > 0 ? alt319_of(w) : 0};
    for (int j = 0; j < 2; ++j) {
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
    for (unsigned i = 0; i < 16; ++i) {
      if ((filtered.clip_mask & (1u << i)) &&
          !int_in_list(clip_keys, nc, filtered.clip_index[i]))
        filtered.clip_mask &= (uint16_t)~(1u << i);
      if ((filtered.reserve_mask & (1u << i)) &&
          !int_in_list(ammo_keys, na, filtered.reserve_type[i]))
        filtered.reserve_mask &= (uint16_t)~(1u << i);
    }
  }
  *out = filtered;
}

static int inventory_type(int w) {
  const unsigned char *def;
  if (w <= 0)
    return -1;
  BG_WeaponDefEnsure(w);
  if (!(def = BG_WeaponDef(w)))
    return -1;
  return pm319_rd_i32(def, DEF319_OFF_INVENTORY_TYPE);
}

static void delta_apply_weapons(pm319_ps_t *ps,
                                const codol_player_array_updates_t *last,
                                const codol_player_array_updates_t *now) {
  /* weapons: removed, added, raised-before flag changed */
  for (unsigned i = 0; i < PM319_MAX_SLOTS; ++i) {
    if (!(last->weapons_mask & (1u << i)))
      continue;
    int w = last->weapon_index[i];
    int slot = ps_find_weapon(ps, w);
    if (!arr_has_weapon(now, w, NULL) && slot >= 0) {
      ps->weapons[slot] = 0;
      memset(&ps->weapRecords[slot], 0, sizeof(ps->weapRecords[slot]));
    }
  }
  for (unsigned i = 0; i < PM319_MAX_SLOTS; ++i) {
    if (!(now->weapons_mask & (1u << i)))
      continue;
    int w = now->weapon_index[i];
    unsigned f_now = now->weapon_flags[i], f_last = 0;
    int had = arr_has_weapon(last, w, &f_last);
    int slot = ps_find_weapon(ps, w);
    unsigned char dual;
    if (slot < 0) {
      if ((slot = ps_find_free_weapon(ps)) < 0)
        continue;
      ps->weapons[slot] = w;
      memset(&ps->weapRecords[slot], 0, sizeof(ps->weapRecords[slot]));
      ps->weapRecords[slot].flags[0] = (uint8_t)(f_now & 1u);
    } else if (!had || (f_now & 1u) != (f_last & 1u)) {
      ps->weapRecords[slot].flags[0] = (uint8_t)(f_now & 1u);
    }
    dual = record_dual(w, f_now);
    if (ps->weapRecords[slot].flags[1] != dual) {
      ps->weapRecords[slot].flags[1] = dual;
      Com_Printf(CON_CHANNEL_SERVER,
                 "3.19 PM_Weapon: weapon %d %s (engine flags %u)\n", w,
                 dual ? "dual-wielded" : "single", f_now);
    }
  }
}

static void delta_apply_clips(pm319_ps_t *ps,
                              const codol_player_array_updates_t *last,
                              const codol_player_array_updates_t *now) {
  /* Clip keys of dual-wielded guns: the engine keeps one magazine (it does not
   * dual-wield a gun only 3.19's akimbo part makes akimbo), so its second count
   * is always 0. Taken as the left magazine, the left gun spawned empty and
   * reloaded at once (2026-11-18). The left count stays the block's; a new
   * record starts it full. */
  int dual_keys[PM319_MAX_SLOTS];
  unsigned ndual = 0;
  for (int i = 0; i < PM319_MAX_SLOTS; ++i) {
    int w = ps->weapons[i], ak, ck;
    if (w > 0 && ps->weapRecords[i].flags[1] && def_keys(w, &ak, &ck) && ck > 0)
      dual_keys[ndual++] = ck;
  }
  for (unsigned i = 0; i < 16; ++i) {
    if (!(last->clip_mask & (1u << i)))
      continue;
    int h0, h1, key = last->clip_index[i];
    int slot = ps_find_clip(ps, key);
    if (!arr_clip(now, key, &h0, &h1) && slot >= 0)
      memset(&ps->ammoClip[slot], 0, sizeof(ps->ammoClip[slot]));
  }
  for (unsigned i = 0; i < 16; ++i) {
    if (!(now->clip_mask & (1u << i)))
      continue;
    int key = now->clip_index[i], l0 = 0, l1 = 0;
    int h0 = now->clip_ammo[i][0], h1 = now->clip_ammo[i][1];
    int changed = !arr_clip(last, key, &l0, &l1) || l0 != h0 || l1 != h1;
    int created = 0;
    int dual = int_in_list(dual_keys, ndual, key);
    int slot = ps_find_clip(ps, key);
    if (slot < 0) {
      if ((slot = ps_find_free_clip(ps)) < 0)
        continue;
      ps->ammoClip[slot].clipIndex = key;
      changed = created = 1;
    }
    if (changed) {
      ps->ammoClip[slot].ammo[0] = h0;
      if (!dual)
        ps->ammoClip[slot].ammo[1] = h1;
      else if (created)
        ps->ammoClip[slot].ammo[1] = h0;
    }
  }
}

static void delta_apply_reserves(pm319_ps_t *ps,
                                 const codol_player_array_updates_t *last,
                                 const codol_player_array_updates_t *now) {
  for (unsigned i = 0; i < 16; ++i) {
    if (!(last->reserve_mask & (1u << i)))
      continue;
    int n, key = last->reserve_type[i];
    int slot = ps_find_ammo(ps, key);
    if (!arr_reserve(now, key, &n) && slot >= 0)
      memset(&ps->ammo[slot], 0, sizeof(ps->ammo[slot]));
  }
  for (unsigned i = 0; i < 16; ++i) {
    if (!(now->reserve_mask & (1u << i)))
      continue;
    int key = now->reserve_type[i], ln = 0, n = now->reserve_ammo[i];
    int changed = !arr_reserve(last, key, &ln) || ln != n;
    int slot = ps_find_ammo(ps, key);
    if (slot < 0) {
      if ((slot = ps_find_free_ammo(ps)) < 0)
        continue;
      ps->ammo[slot].ammoIndex = key;
      changed = 1;
    }
    if (changed)
      ps->ammo[slot].count = n;
  }
}

/* apply what the engine changed (now against engine_last) to the 3.19 block; a
 * fresh block takes it all */
static void engine_delta(int c, pm319_ps_t *ps,
                         const codol_player_array_updates_t *now) {
  static const codol_player_array_updates_t none;
  static codol_player_array_updates_t filtered;
  const codol_player_array_updates_t *last =
      c >= 0 && c < MAX_CLIENTS && engine_last_valid[c] ? &engine_last[c]
                                                        : NULL;
  filter_arrays(now, &filtered);
  if (!last) {
    /* a fresh block (connect, spawn, class change): the engine's whole loadout
     */
    memset(ps->weapons, 0, sizeof(ps->weapons));
    memset(ps->weapRecords, 0, sizeof(ps->weapRecords));
    memset(ps->ammoClip, 0, sizeof(ps->ammoClip));
    memset(ps->ammo, 0, sizeof(ps->ammo));
    last = &none;
  }
  delta_apply_weapons(ps, last, &filtered);
  /* clips and reserves: a key the engine dropped goes, a new or changed count
   * is taken */
  delta_apply_clips(ps, last, &filtered);
  delta_apply_reserves(ps, last, &filtered);
}

/* after the write-back: what the engine now holds is the next frame's baseline
 */
static void engine_baseline(const playerState_t *eps) {
  int c = eps->clientNum;
  codol_player_array_updates_t raw;
  if (c < 0 || c >= MAX_CLIENTS)
    return;
  engine_last_weapon[c] = eps->weapon;
  engine_last_offhand[c] = eps->offHandIndex;
  memset(&raw, 0, sizeof(raw));
  memset(&engine_last[c], 0, sizeof(engine_last[c]));
  engine_last_valid[c] =
      (unsigned char)(CODOL_QABuildPlayerArrays(eps, &raw) != 0);
  if (engine_last_valid[c])
    filter_arrays(&raw, &engine_last[c]);
}

/* ---- copy_in decomposed into single-responsibility helpers ---- */

static void copy_in_scalars(const playerState_t *eps, pm319_ps_t *ps) {
  const unsigned char *e = (const unsigned char *)eps;
  for (unsigned i = 0; i < sizeof(ps_in) / sizeof(ps_in[0]); ++i)
    pm319_wr_u32(ps->raw, ps_in[i].dst, pm319_rd_u32(e, ps_in[i].src));
  /* the protected value at +16 (otherFlags): plain value, our getter / setter
   */
  ps->other_flags = (uint32_t)eps->otherFlags;
  BG_WeaponEncodeValue(ps->raw);
  /* cursorHintEntIndex (+596): pm319_check_for_offhand checks == 2047
   * (ENTITYNUM_NONE) for the fast back-to-back offhand shortcut during
   * WEAPON_OFFHAND_END; leaving 0 forced a full quick-drop on every chained
   * throw. */
  ps->cursorHintEntIndex =
      (eps->cursorHint > 0 && eps->cursorHintEntIndex >= 0 &&
       eps->cursorHintEntIndex < ENTITYNUM_WORLD)
          ? eps->cursorHintEntIndex
          : 2047;
  /* Throwback grenade fields (+80 throwBackGrenadeTimeLeft, +84 throwBackWeapon,
   * +76 throwBackGrenadeOwner): pm319_check_for_offhand (pm319_fire.c:841) and
   * the 3.19 client (fields 117/118/57) read these to enable G-key throwback on
   * live ground frag grenades, preserve remaining fuse, and skip consuming the
   * player's own grenade ammo. */
  {
    codol_ps_ext_t tb_ext;
    int tb_time = 0, tb_weap = 0;
    CODOL_PlayerStateExtFetch(&tb_ext, eps);
    if (eps->throwBackGrenadeTimeLeft > 0 && tb_ext.throwback_weapon > 0 &&
        ps->cursorHintEntIndex != 2047) {
      int w319 = CODOL_319WeaponFromEngine(tb_ext.throwback_weapon);
      if (w319 > 0) {
        tb_time = eps->throwBackGrenadeTimeLeft;
        tb_weap = w319;
      }
    }
    pm319_wr_i32(ps->raw, 80, tb_time);
    pm319_wr_i32(ps->raw, 84, tb_weap);
    if (eps->throwBackGrenadeOwner >= 0 &&
        eps->throwBackGrenadeOwner < ENTITYNUM_WORLD &&
        (ps->weapFlags & 2u) != 0)
      ps->throwbackGrenadeOwner = eps->throwBackGrenadeOwner;
  }
  /* mantleState.flags (+696): pm319_switch reads bit 0x10 for quick drop/raise
   * during mantle. */
  ps->mantleFlags = (uint32_t)eps->mantleState.flags;
  /* +usereload: the client sends button 0x20 (3.19 CL_CmdButtons 0x5B1E00, key
   * action 13); the engine's Player_UpdateActivate (after Pmove) uses an entity
   * in reach or else queues a reload in weapFlags bit 0, which only the
   * retained IW3 PM_Weapon read. 3.19's reload check (0x425040) takes the same
   * queued request from ps+1024 bit 0 (and clears it), so hand it over.
   * Player_UpdateActivate clears the engine bit at its next call. */
  if (eps->weapFlags & 1)
    ps->weapFlags |= 1u;
  /* Weapons disabled by script (disableWeapons: engine weapFlags 0x80; a
   * carried sentry, a planted bomb ...). 3.19 keeps the same bit at ps+1024
   * (PM_Weapon_CheckForChangeWeapon 0x425EE0 `*(char *)(ps + 1024) < 0` puts
   * the gun away, the fire paths skip). It never reached the block, so a 3.19
   * player kept the gun out and fired it with the press that places the sentry
   * (2026-11-28). The block's flags go to the client as field 77. */
  ps->weapFlags = (eps->weapFlags & 0x80) ? (ps->weapFlags | 0x80u)
                                          : (ps->weapFlags & ~0x80u);
  /* the spread scale is one value: the engine's C1 pmove decays it every frame
   * (update_aim_spread_c1, outside PM_Weapon), 3.19's weapon code adds the shot
   * kick and forces 255 when sprinting. The block kept its own copy with no
   * decay, so it sat at 255 and every shot, aimed or not, used full hip spread
   * (2026-11-17). */
  if (isfinite(eps->aimSpreadScale))
    ps->aimSpreadScale = eps->aimSpreadScale;
  /* the knife-table row (ps+1012): 3.19's melee start 0x427C20 takes the melee
   * range and the lunge / anim times from it, and the client predicts with the
   * row the snapshot sends (CODOL_ServerMeleeRow), so the server's block must
   * time the knife from the same row */
  ps->offhandSlots[3] = (int32_t)CODOL_ServerMeleeRow(eps->clientNum);
}

static void copy_in_abilities(const playerState_t *eps, pm319_ps_t *ps) {
  /* Abilities (perks): the client takes ps+1424.. (6 mask words, bit
   * 0x80000000 >> id) and ps+1448.. (36 value slots,
   * mp/coAbilityModifiersTable.csv column 2) from its own client entry (cgame
   * 0x54C236); the server sends the same state (sv_snapshot.c), so PM_Weapon
   * scales reload / switch / fire / ADS / offhand times by the same perks on
   * both sides. None known: all zero, as the client then has. */
  codol_ps_ext_t ext;
  CODOL_PlayerStateExtFetch(&ext, eps);
  memset(ps->raw + PS319_OFF_ABILITY_MASKS, 0, 4 * 6 + 4 * 36);
  if (!ext.abilities_known)
    return;
  for (unsigned k = 0; k < CODOL_ABILITY_MASK_WORDS && k < 6; ++k)
    pm319_wr_u32(ps->raw, PS319_OFF_ABILITY_MASKS + 4 * k,
                 ext.abilities.masks[k]);
  for (unsigned k = 0; k < CODOL_ABILITY_VALUES && k < 36; ++k)
    if (isfinite(ext.abilities.values[k]))
      pm319_wr_f32(ps->raw, PS319_OFF_ABILITY_VALUES + 4 * k,
                   ext.abilities.values[k]);
}

static void copy_in_weapons_and_offhands(const playerState_t *eps,
                                         pm319_ps_t *ps) {
  static unsigned last_offhand[MAX_CLIENTS];
  int c = eps->clientNum;
  int w = engine_to_319(eps, c, eps->weapon);
  int held = ps->weapon;
  int valid_client = c >= 0 && c < MAX_CLIENTS && engine_last_valid[c];
  /* The 3.19 block switches weapons itself and is their authority where the
   * engine cannot follow: an engine weapon with no 3.19 id, or the 3.19 block
   * holding the alternate fire of the engine's gun (the engine keeps the gun;
   * 142 altfirecsg12sscny_mp of 309, live 2026-11-17: weapalt could not be
   * turned back).
   * Only an engine-side change (spawn, a script's switch, a pickup: the
   * engine's weapon is not what our own write-back left last frame) moves the
   * block's weapon. Taking the engine's every frame undid every switch the
   * engine could not follow (the plain alternate fire 142, a gun held under
   * another number): the client asked for the switch again and again, the
   * server stayed on the old gun (prediction log, 2026-11-17).
   * From empty hands (a spawn), the gun is not written in: the command asks
   * for it and 3.19's own weapon change raises it, as the client predicts.
   * Written in, it stood ready at once with no raise while the client drew it
   * from empty hands, and the client's raise restarted on the snapshot
   * (2026-11-17). */
  int external_weap = !valid_client || eps->weapon != engine_last_weapon[c];
  if (external_weap && (w > 0 || !eps->weapon) &&
      !(w > 0 && held > 0 && is_alt_of(w, held)) && !(held == 0 && w > 0))
    ps->weapon = w > 0 ? w : 0;

  /* the offhand (equipment selection) likewise: the engine's only when the
   * engine changed it */
  if (!valid_client || eps->offHandIndex != engine_last_offhand[c]) {
    int off = eps->offHandIndex
                  ? CODOL_319WeaponFromEngine((unsigned)eps->offHandIndex)
                  : 0;
    ps->offHandIndex = off > 0 ? off : 0;
  }

  /* the equipment per button (lethal +1000 / button 0x4000, tactical +1004 /
   * 0x8000, special +1008 / 0x10000, 3.19 sub_429E10): only read by 3.19's
   * weapon code and never filled in the block, so the server looked for
   * equipment in an empty slot and refused every throw the client predicted
   * (state 16; prediction log, 2026-11-17). The engine's slots, in 3.19
   * numbers, as the snapshot sends them (fields 109..111). */
  for (unsigned slot = 0; slot < 3; ++slot) {
    unsigned weapon;
    const struct WeaponDef *odef;
    int id = 0;
    if (CODOL_WeaponStateOffhandSlot(eps, slot, &weapon) &&
        (odef = engine_weapdef(weapon)) != NULL &&
        odef->inventoryType == WEAPINVENTORY_OFFHAND && odef->offhandClass)
      id = CODOL_319WeaponFromEngine(weapon);
    ps->offhandSlots[slot] = id > 0 ? id : 0;
  }

  /* each change of a player's offhand: the engine weapon, its name and
   * the 3.19 number the client gets (equipment came out wrong on 3.19,
   * 2026-11-17; logged always, it changes rarely) */
  if (c >= 0 && c < MAX_CLIENTS &&
      last_offhand[c] != (unsigned)eps->offHandIndex) {
    const struct WeaponDef *od = engine_weapdef((unsigned)eps->offHandIndex);
    int off319 = ps->offHandIndex;
    last_offhand[c] = (unsigned)eps->offHandIndex;
    Com_DPrintf(CON_CHANNEL_SERVER,
                "3.19 offhand: client %d engine %u '%s' -> 3.19 %d '%s'\n", c,
                (unsigned)eps->offHandIndex,
                od && od->szInternalName ? od->szInternalName : "", off319,
                off319 > 0 && CODOL_319WeaponName((unsigned)off319)
                    ? CODOL_319WeaponName((unsigned)off319)
                    : "");
  }
}

static void sync_alt_weapons_and_clips(pm319_ps_t *ps) {
  /* 3.19 lists a gun's alternate fire ("altfire" + its name) as a weapon of
   * its own: without it in the list 3.19's PM_Weapon refused the switch
   * weapalt asks for and raised weapon 0 in a loop */
  int guns[PM319_MAX_SLOTS], alts[PM319_MAX_SLOTS];
  int active_clips[48], active_ammos[48];
  int nalts = 0, nclips = 0, nammos = 0;
  for (int i = 0; i < PM319_MAX_SLOTS; ++i) {
    guns[i] = ps->weapons[i];
    if (guns[i] > 0)
      BG_WeaponDefEnsure(guns[i]);
  }
  if (ps->weapon > 0)
    BG_WeaponDefEnsure(ps->weapon);
  for (int k = 0; k < PM319_MAX_SLOTS; ++k) {
    int alt;
    if (guns[k] <= 0 || inventory_type(guns[k]) == 3)
      continue;
    alt = alt319_of(guns[k]);
    if (alt <= 0)
      continue;
    if (nalts < PM319_MAX_SLOTS)
      alts[nalts++] = alt;
    if (ps_find_weapon(ps, alt) < 0) {
      for (int free_slot = 0; free_slot < PM319_MAX_SLOTS; ++free_slot)
        if (!ps->weapons[free_slot]) {
          ps->weapons[free_slot] = alt;
          ps->weapRecords[free_slot].flags[0] = 0;
          break;
        }
    }
  }
  /* Prune orphaned WEAPINVENTORY_ALTMODE entries left behind when their parent
   * weapon is removed (e.g. takeAllWeapons or class switch). */
  for (int k = 0; k < PM319_MAX_SLOTS; ++k) {
    int w = ps->weapons[k];
    int owned = 0;
    if (w <= 0 || inventory_type(w) != 3)
      continue;
    if (int_in_list(alts, nalts, w)) {
      owned = 1;
    } else {
      for (int g = 0; g < PM319_MAX_SLOTS; ++g)
        if (guns[g] > 0 && inventory_type(guns[g]) != 3 && is_alt_of(guns[g], w)) {
          owned = 1;
          break;
        }
    }
    if (!owned) {
      ps->weapons[k] = 0;
      memset(&ps->weapRecords[k], 0, sizeof(ps->weapRecords[k]));
      if (ps->weapon == w)
        ps->weapon = 0;
      if (ps->weapon2 == w)
        ps->weapon2 = 0;
    }
  }
  /* an alternate fire seen for the first time starts with a full clip of
   * its own (the server gives a gun's alternate fire its ammo at spawn);
   * later its record is the 3.19 block's (preserved by engine_delta) */
  for (int a = 0; a < nalts; ++a) {
    int ak, ck, slot;
    const unsigned char *adef = BG_WeaponDef(alts[a]);
    if (!adef || !def_keys(alts[a], &ak, &ck) || ck <= 0)
      continue;
    if (ps_find_clip(ps, ck) < 0 && (slot = ps_find_free_clip(ps)) >= 0) {
      /* clip size (sub_432E90 reads +3688) */
      int size = pm319_rd_i32(adef, DEF319_OFF_CLIP_SIZE);
      ps->ammoClip[slot].clipIndex = ck;
      ps->ammoClip[slot].ammo[0] = (size > 0 && size < 1000) ? size : 0;
      ps->ammoClip[slot].ammo[1] = 0;
    }
    /* Underbarrel alt-fire weapons (gl_*_mp, shotgun_*_mp) also carry their own
     * reserve ammo pool (start_magazines at +0x7E0, max_magazines at +0x7F8):
     * seed reserve ammo once when the alt weapon first appears. */
    if (ak > 0 && ps_find_ammo(ps, ak) < 0 && (slot = ps_find_free_ammo(ps)) >= 0) {
      int clip = pm319_rd_i32(adef, DEF319_OFF_CLIP_SIZE);
      int start_mags = pm319_rd_i32(adef, 0x7E0);
      int reserve = (clip > 0 && clip < 1000 && start_mags > 0 && start_mags < 100)
                        ? start_mags * clip
                        : 0;
      if (reserve > 0) {
        ps->ammo[slot].ammoIndex = ak;
        ps->ammo[slot].count = reserve;
      }
    }
  }
  /* Collect clip/ammo keys referenced by any remaining weapon or offhand slot,
   * and clear synthetic alt clips/reserves left behind after a class switch. */
  {
    int refs[PM319_MAX_SLOTS + 5];
    int nrefs = 0;
    for (int k = 0; k < PM319_MAX_SLOTS; ++k)
      if (ps->weapons[k] > 0 && nrefs < (int)(sizeof(refs) / sizeof(refs[0])))
        refs[nrefs++] = ps->weapons[k];
    if (ps->weapon > 0 && nrefs < (int)(sizeof(refs) / sizeof(refs[0])))
      refs[nrefs++] = ps->weapon;
    if (ps->offHandIndex > 0 && nrefs < (int)(sizeof(refs) / sizeof(refs[0])))
      refs[nrefs++] = ps->offHandIndex;
    for (int s = 0; s < 3; ++s)
      if (ps->offhandSlots[s] > 0 && nrefs < (int)(sizeof(refs) / sizeof(refs[0])))
        refs[nrefs++] = ps->offhandSlots[s];
    for (int r = 0; r < nrefs; ++r) {
      int ak, ck;
      BG_WeaponDefEnsure(refs[r]);
      if (!def_keys(refs[r], &ak, &ck))
        continue;
      if (ck > 0 && nclips < 48 && !int_in_list(active_clips, nclips, ck))
        active_clips[nclips++] = ck;
      if (ak > 0 && nammos < 48 && !int_in_list(active_ammos, nammos, ak))
        active_ammos[nammos++] = ak;
    }
    for (int s = 0; s < PM319_MAX_SLOTS; ++s) {
      int ck = ps->ammoClip[s].clipIndex;
      int ak = ps->ammo[s].ammoIndex;
      if (ck > 0 && !int_in_list(active_clips, nclips, ck))
        memset(&ps->ammoClip[s], 0, sizeof(ps->ammoClip[s]));
      if (ak > 0 && !int_in_list(active_ammos, nammos, ak))
        memset(&ps->ammo[s], 0, sizeof(ps->ammo[s]));
    }
  }
}

static void reconcile_renumbered_held(const playerState_t *eps,
                                      pm319_ps_t *ps) {
  /* the held gun renumbered under the player: at spawn a class gun is held
   * under its plain number (270 cheytachw_mp) and raising when its composed
   * number (1232, the attachments) goes live; the list above then swaps 270
   * for 1232 but the held weapon only follows engine-side changes, so 3.19's
   * PM_Weapon found its gun gone, dropped to weapon 0 (nothing in the hands)
   * and picked the next gun until the player swapped (live 2026-11-18). The
   * held weapon follows the engine's gun when only its number changed; the
   * weapon state (the raise) is kept. Alternate fires are in the list by now,
   * so a held alternate fire is never taken for gone. */
  int held = ps->weapon;
  int now_w = engine_to_319(eps, eps->clientNum, eps->weapon);
  if (held > 0 && now_w > 0 && now_w != held && !is_alt_of(now_w, held) &&
      !is_alt_of(held, now_w) && ps_find_weapon(ps, held) < 0 &&
      ps_find_weapon(ps, now_w) >= 0) {
    PMW_PRINTF(CON_CHANNEL_SERVER,
               "3.19 pmweapon: client %d held %d renumbered -> %d\n",
               eps->clientNum, held, now_w);
    ps->weapon = now_w;
  }
}

static void copy_in(struct pmove_t *pm, pm319_ps_t *ps) {
  unsigned long long ct0 = Sys_MicrosecondsLong(), ct1, ct2, ct3;
  const playerState_t *eps = pm->ps;
  codol_player_array_updates_t arrays;
  copy_in_scalars(eps, ps);
  copy_in_abilities(eps, ps);
  copy_in_weapons_and_offhands(eps, ps);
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
  sync_alt_weapons_and_clips(ps);
  reconcile_renumbered_held(eps, ps);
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

static int resolve_alt_parent(const playerState_t *eps, int client, int req_w) {
  int nweap = BG_GetNumWeapons();
  for (unsigned p = 1; (int)p < nweap && p < CODOL_WEAPON_SLOTS; ++p) {
    int p319;
    if (!CODOL_WeaponBitsOwned(eps, p))
      continue;
    p319 = CODOL_319WeaponForClient(client, p);
    if (p319 > 0 && alt319_of(p319) == req_w)
      return p319;
  }
  return 0;
}

/* raw: the player's own command (3.19 numbering on the wire) or NULL; then the
 * weapons are mapped from the engine */
static void build_cmd(pm319_usercmd_t *out, const usercmd_t *cmd,
                      const playerState_t *eps, int client, uint32_t buttons,
                      const codol_usercmd_t *raw, int requested) {
  unsigned engine_weapon = cmd->weapon | ((cmd->index_hi & 3u) << 8);
  unsigned engine_offhand =
      cmd->offHandIndex | (((cmd->index_hi >> 2) & 3u) << 8);
  int req_w, w, owned;
  (void)raw;
  memset(out, 0, sizeof(*out));
  out->serverTime = cmd->serverTime;
  out->buttons = buttons;
  out->angles[0] = cmd->angles[0];
  out->angles[1] = cmd->angles[1];
  out->angles[2] = cmd->angles[2];
  /* requested: the client's own number for the weapon it asks for; 0 = it asked
   * for empty hands; -1 = no client command (bots), use the engine's. A 0
   * request used to become the engine's weapon, so the server never ran the
   * drop-and-raise the client's own PM_Weapon runs for it after a respawn
   * (prediction log 2026-11-17). */
  /* On respawn, in-flight usercmds from before death / killcam still carry the
   * previous life's cmd.weapon (e.g. secondary or alt-fire) until the client
   * acknowledges the spawn weapon-select command ("a <primary>"). Hold the
   * spawn weapon until that reliable command is acked so the player does not
   * swap to their old weapon and then back to primary. */
  if (client >= 0 && client < MAX_CLIENTS && spawn_await_ack[client]) {
    if (!is_human_client(client) ||
        (respawn_time[client] > 0 && svs.time - respawn_time[client] > 1500)) {
      spawn_await_ack[client] = 0;
    } else {
      if (spawn_await_ack[client] == 1) {
        spawn_reliable_seq[client] = svs.clients[client].reliableSequence;
        spawn_await_ack[client] = 2;
      }
      if (svs.clients[client].reliableAcknowledge >= spawn_reliable_seq[client] &&
          cmd->serverTime > respawn_time[client]) {
        spawn_await_ack[client] = 0;
      } else if (eps && eps->weapon) {
        requested = -1;
        engine_weapon = eps->weapon;
      }
    }
  }
  req_w = requested >= 0 ? requested : engine_to_319(eps, client, engine_weapon);
  if (req_w > 0) {
    unsigned srv_alt = CODOL_319ClientAltToServer(client, (unsigned)req_w);
    if (srv_alt)
      req_w = (int)srv_alt;
  }
  out->weapon = (uint16_t)(req_w > 0 ? req_w : 0);
  /* +22: the second weapon of the pair (ps+1020), the client's own number when
   * it sent one */
  w = requested >= 0
          ? (int)CODOL_319RequestedWeapon2(client)
          : (engine_offhand ? CODOL_319WeaponFromEngine(engine_offhand) : 0);
  /* If the client requests an alternate-fire weapon (inventoryType == 3, e.g.
   * altfirecsg12sslava_mp) with weapon2 == 0, pm319_begin_weapon_raise clears
   * ps->weapon to 0 and leaves the player stuck with empty hands. Supply the
   * owned parent weapon of the pair as weapon2. */
  if (req_w > 0 && w == 0 && eps && inventory_type(req_w) == 3)
    w = resolve_alt_parent(eps, client, req_w);
  /* the client names the pair's gun plain (309 csg12sscny_mp) while the
   * player holds it composed (1229, with its attachments): switching back
   * from the alternate fire went to 309, which the engine does not hold, and
   * the gun was dropped (live 2026-11-17). Take the composed gun the player
   * owns. */
  owned = engine_to_319(eps, client, eps->weapon);
  if (owned > 0 && inventory_type(owned) == 3) {
    int parent_owned = resolve_alt_parent(eps, client, owned);
    if (parent_owned > 0)
      owned = parent_owned;
  }
  if (w > 0 && owned > 0 && w != owned && same_plain(w, owned))
    w = owned;
  if (w > 0)
    BG_WeaponDefEnsure(w);
  out->weapon2 = (uint16_t)(w > 0 ? w : 0);
  /* +24: the offhand, the client's own number when it sent one */
  w = requested >= 0 ? (int)CODOL_319RequestedOffhand(client) : 0;
  if (w > 0) {
    BG_WeaponDefEnsure(w);
    out->offHandIndex = (uint16_t)w;
  }
  out->forwardmove = (int8_t)cmd->forwardmove;
  out->rightmove = (int8_t)cmd->rightmove;
  out->meleeChargeYaw = cmd->meleeChargeYaw;
  out->meleeChargeDist = cmd->meleeChargeDist;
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
static void sway_clock(pm319_ps_t *ps, int msec, int command_time) {
  int weapon = (ps->weapFlags & 2u) ? ps->offHandIndex : ps->weapon;
  const unsigned char *def;
  int32_t clock = ps->swayClock;
  if (!clock)
    clock = command_time;
  if (weapon > 0 && msec > 0 && (def = BG_WeaponDef(weapon)) != NULL) {
    float ads = isfinite(ps->fWeaponPosFrac) ? ps->fWeaponPosFrac : 0.0f;
    float scale = isfinite(ps->holdBreathScale) ? ps->holdBreathScale : 0.0f;
    float a = pm319_rd_f32(def, DEF319_OFF_SWAY_A);
    float b = pm319_rd_f32(def, DEF319_OFF_SWAY_B);
    float hip = pm319_rd_f32(def, DEF319_OFF_SWAY_HIP);
    float speed, dt;
    if (msec > 1000)
      msec = 1000; /* a stall must not fling the clock */
    speed = def[DEF319_OFF_ADS_FIRE]
                ? (float)(((long double)a - (long double)b) * (long double)ads +
                          (long double)b)
            : hip == 0.0f ? 1.0f
                          : b;
    if (!isfinite(speed))
      speed = 1.0f;
    dt = (float)((double)msec * 0.0010000000474974513);
    if (pm319_rd_u32(def, DEF319_OFF_ADS_ZOOM_MODE) != 0 && ads != 0.0f)
      clock += (int32_t)((long double)scale * (long double)dt * 1000.0L *
                         (long double)speed);
    clock += (int32_t)((long double)dt * 1000.0L * (long double)speed);
  }
  ps->swayClock = clock;
}

static int def_keys(int id, int *ammo_key, int *clip_key) {
  const unsigned char *def = id > 0 ? BG_WeaponDef(id) : NULL;
  if (!def)
    return 0;
  *clip_key = pm319_rd_i32(def, DEF319_CLIP_KEY);
  *ammo_key = pm319_rd_i32(def, DEF319_AMMO_KEY);
  return *clip_key > 0 || *ammo_key > 0;
}

/* ---- Ammo sync (in & out) ---- */

/* Seed missing clip/reserve records for a single engine weapon into the 3.19
 * block. The block remains authoritative once a record exists (an existing
 * record, even at 0 rounds, is never overwritten). */
static void seed_weapon_ammo(const playerState_t *eps, pm319_ps_t *ps,
                             unsigned engine_w, int id, int skip_clip) {
  const struct WeaponDef *def = engine_weapdef(engine_w);
  int ammo_key, clip_key, slot;
  if (!def || id <= 0)
    return;
  BG_WeaponDefEnsure(id);
  if (!def_keys(id, &ammo_key, &clip_key))
    return;
  if (!skip_clip && clip_key > 0 && def->iClipIndex >= 0 &&
      def->iClipIndex < 128 && ps_find_clip(ps, clip_key) < 0 &&
      (slot = ps_find_free_clip(ps)) >= 0) {
    int wslot = ps_find_weapon(ps, id);
    int32_t right =
        eps->ammoclip[def->iClipIndex] < 0 ? 0 : eps->ammoclip[def->iClipIndex];
    /* Extended Mags / Drum Mag: G_InitializeAmmo seeds eps->ammoclip from the
     * plain base WeaponDef->iClipSize. When the composed 3.19 WeaponDef has a
     * different clip size (+0xE68) and the engine clip is still at its base
     * full-mag spawn value, seed the composed clip size so spawn matches the
     * equipped magazine attachment immediately. */
    if (id >= (int)CODOL_319_COMPOSED_FIRST && def->iClipSize > 0 &&
        right == def->iClipSize) {
      const unsigned char *wdef319 = BG_WeaponDef(id);
      if (wdef319) {
        int32_t clip319 = pm319_rd_i32(wdef319, DEF319_OFF_CLIP_SIZE);
        if (clip319 > 0 && clip319 < 1000)
          right = clip319;
      }
    }
    ps->ammoClip[slot].clipIndex = clip_key;
    ps->ammoClip[slot].ammo[0] = right;
    /* a dual-wielded gun's left magazine: the engine has none (see
     * delta_apply_clips), it starts full too */
    ps->ammoClip[slot].ammo[1] =
        (wslot >= 0 && ps->weapRecords[wslot].flags[1]) ? right : 0;
  }
  if (ammo_key > 0 && def->iAmmoIndex >= 0 && def->iAmmoIndex < 128 &&
      ps_find_ammo(ps, ammo_key) < 0) {
    for (slot = 0; slot < PM319_MAX_SLOTS; ++slot)
      if (ps->ammo[slot].ammoIndex == 0)
        break;
    if (slot < PM319_MAX_SLOTS) {
      int32_t reserve =
          eps->ammo[def->iAmmoIndex] < 0 ? 0 : eps->ammo[def->iAmmoIndex];
      if (id >= (int)CODOL_319_COMPOSED_FIRST && def->iStartAmmo > 0 &&
          reserve == def->iStartAmmo) {
        const unsigned char *wdef319 = BG_WeaponDef(id);
        if (wdef319) {
          int32_t clip319 = pm319_rd_i32(wdef319, DEF319_OFF_CLIP_SIZE);
          int32_t start319 = pm319_rd_i32(wdef319, 0x7E0);
          int32_t res319 = (wdef319[0xF19] && clip319 > 0 && clip319 < 1000 &&
                            start319 > 0 && start319 < 100)
                               ? start319 * clip319
                               : start319;
          if (res319 > reserve && res319 <= 4095)
            reserve = res319;
        }
      }
      ps->ammo[slot].ammoIndex = ammo_key;
      ps->ammo[slot].count = reserve;
    }
  }
}

/* Make sure every owned weapon's clip and reserve records exist upfront under
 * its 3.19 definition keys (matching IW4 G_InitializeAmmo: primary, secondary,
 * alt-modes and offhands are all populated at spawn, never lazily on first
 * swap). */
static void ammo_in(const playerState_t *eps, pm319_ps_t *ps) {
  int held_id = ps->weapon;
  int held_eng_319 =
      eps->weapon ? engine_to_319(eps, eps->clientNum, eps->weapon) : 0;
  /* holding the alternate fire of the engine's gun: the engine has no clip of
   * its own for it (its clip is the gun's), so the alternate fire keeps its
   * clip in the 3.19 block alone; the reserve is shared (same ammo key).
   * Copying the gun's clip over it made it reload from empty again after every
   * reload (live 2026-11-17). */
  const int alt_held = is_alt_of(held_eng_319, held_id);
  int num_weapons = BG_GetNumWeapons();
  if (eps->weapon && held_id > 0)
    seed_weapon_ammo(eps, ps, eps->weapon, held_id, alt_held);
  for (unsigned w = 1; (int)w < num_weapons && w < CODOL_WEAPON_SLOTS; ++w) {
    int wid;
    if (w == eps->weapon || !CODOL_WeaponBitsOwned(eps, w))
      continue;
    wid = engine_to_319(eps, eps->clientNum, w);
    if (wid > 0)
      seed_weapon_ammo(eps, ps, w, wid, 0);
  }
}

static void sync_sibling_clips(playerState_t *eps, int clip_key,
                               int primary_clip_index, int cval) {
  /* Keep any sibling engine weapon sharing the same 3.19 clip_key (e.g.
   * Freedom csg12ssstar_mp + altfirecsg12ssstar_mp, where 3.19 raw[3866]
   * shares the clip but the engine registered distinct iClipIndex slots) in
   * lockstep so CODOL_QABuildPlayerArrays and GSC GetWeaponAmmoClip never
   * see a stale count. */
  int nweap = BG_GetNumWeapons();
  for (unsigned sw = 1; (int)sw < nweap && sw < CODOL_WEAPON_SLOTS; ++sw) {
    const struct WeaponDef *sd;
    int sak = 0, sck = 0, sid;
    if (sw == eps->weapon || !CODOL_WeaponBitsOwned(eps, sw))
      continue;
    sd = BG_GetWeaponDef((int)sw);
    if (!sd || sd->iClipIndex < 0 || sd->iClipIndex >= 128 ||
        sd->iClipIndex == primary_clip_index)
      continue;
    sid = engine_to_319(eps, eps->clientNum, sw);
    if (sid > 0 && def_keys(sid, &sak, &sck) && sck == clip_key)
      eps->ammoclip[sd->iClipIndex] = cval;
  }
}

static void ammo_out_offhands(playerState_t *eps, const pm319_ps_t *ps) {
  /* Equipment counts back to the engine. 3.19's PM_Weapon takes a thrown or
   * planted item off its own records; the engine's PM_Weapon no longer runs
   * and its throw (CODOL_UseOffHand) takes no ammo, so the engine kept the
   * full count. A recoverable item (throwing knife, tomahawk) then found the
   * player full: Touch_Item's BG_GetMaxPickupableAmmo / Add_Ammo added
   * nothing and the block, which only takes engine changes, stayed at the
   * thrown count (2026-11-26). Written here, before engine_baseline, so this
   * is no delta next frame and a pickup's Add_Ammo is. */
  int ids[4] = {ps->offHandIndex, ps->offhandSlots[0], ps->offhandSlots[1],
                ps->offhandSlots[2]};
  for (int n = 0; n < 4; ++n) {
    int ammo_key = 0, clip_key = 0, slot;
    unsigned w2;
    const struct WeaponDef *od;
    if (ids[n] <= 0 || int_in_list(ids, (unsigned)n, ids[n]) ||
        !def_keys(ids[n], &ammo_key, &clip_key))
      continue;
    w2 = find_owned_engine_weapon(eps, ids[n]);
    if (!w2 || w2 == eps->weapon || !(od = engine_weapdef(w2)) ||
        od->inventoryType != WEAPINVENTORY_OFFHAND)
      continue;
    if (clip_key > 0 && od->iClipIndex >= 0 && od->iClipIndex < 128 &&
        (slot = ps_find_clip(ps, clip_key)) >= 0)
      eps->ammoclip[od->iClipIndex] = ps->ammoClip[slot].ammo[0];
    if (ammo_key > 0 && od->iAmmoIndex >= 0 && od->iAmmoIndex < 128 &&
        (slot = ps_find_ammo(ps, ammo_key)) >= 0)
      eps->ammo[od->iAmmoIndex] = ps->ammo[slot].count;
  }
}

/* The held gun's magazine and reserve as the 3.19 code left them, back to the
 * engine's arrays (the snapshot's inventory and the game code read those):
 * the 3.19 records are keyed by 3.19 clip / ammo keys (CODOL_319WeaponKeys),
 * the engine's by the definition's iClipIndex / iAmmoIndex. */
static void ammo_out(struct pmove_t *pm, const pm319_ps_t *ps) {
  playerState_t *eps = pm->ps;
  const struct WeaponDef *def = engine_weapdef(eps->weapon);
  int id = ps->weapon, ammo_key = 0, clip_key = 0, slot;
  const int alt_held = is_alt_of(
      engine_to_319(eps, eps->clientNum, eps->weapon), id); /* see ammo_in */
  if (def && def_keys(id, &ammo_key, &clip_key)) {
    if (!alt_held && def->iClipIndex >= 0 && def->iClipIndex < 128 &&
        (slot = ps_find_clip(ps, clip_key)) >= 0) {
      int cval = ps->ammoClip[slot].ammo[0];
      eps->ammoclip[def->iClipIndex] = cval;
      if (clip_key > 0)
        sync_sibling_clips(eps, clip_key, def->iClipIndex, cval);
    }
    if (def->iAmmoIndex >= 0 && def->iAmmoIndex < 128 &&
        (slot = ps_find_ammo(ps, ammo_key)) >= 0)
      eps->ammo[def->iAmmoIndex] = ps->ammo[slot].count;
  }
  ammo_out_offhands(eps, ps);
}

/* the engine weapon that fires a gun's alternate fire: the gun's altWeaponIndex
 * when its engine definition has one, else (a composed gun's engine definition
 * carries no alt link) the engine weapon of its plain alternate fire by name
 * (altfirecsg12ssblk_mp), registered on first use; the gun itself when neither
 * exists */
static int engine_alt_weapon(int c, unsigned w) {
  const struct WeaponDef *def = BG_GetWeaponDef((int)w);
  int w319, alt_plain, idx;
  const char *alt_name = NULL;
  if (def && def->altWeaponIndex)
    return (int)def->altWeaponIndex;
  w319 = CODOL_319WeaponForClient(c, w);
  if (w319 >= (int)CODOL_319_COMPOSED_FIRST) {
    const char *text =
        CODOL_319ComposedText((unsigned)(w319 - (int)CODOL_319_COMPOSED_FIRST));
    alt_name = CODOL_319ComposedAltName(text);
  }
  if (!alt_name || !alt_name[0]) {
    alt_plain = alt319_of(plain_of(w319));
    if (alt_plain <= 0)
      alt_plain = alt319_of(plain_of(CODOL_319WeaponFromEngine(w)));
    alt_name = alt_plain > 0 ? CODOL_319WeaponName((unsigned)alt_plain) : NULL;
  }
  if (!alt_name || !alt_name[0])
    return (int)w;
  idx = G_GetWeaponIndexForName(alt_name);
  if (idx <= 0) {
    unsigned slot = 0;
    if (CODOL_PublishStockWeapon(alt_name, &slot) == 1)
      idx = G_GetWeaponIndexForName(alt_name);
  }
  return idx > 0 ? idx : (int)w;
}

/* The engine-facing hand bundle (codol_ps_hand_t) is what GSC, bots and the
 * snapshot producers read through CODOL_WeaponStateHand / IsDualWielding /
 * ClipAmmo. On the retained path codol_weapon_state.c publishes it; on the
 * 3.19 path nothing did, so hand 1 and dual-wield read as zero. Publish the
 * minimum mapped fields from the 3.19 block: hand 1's phase/timers/shot count,
 * the dual flag, and the held gun's second magazine (the only magazine a
 * per-hand query can ask for while the gun is held). */
static void publish_native_hand(playerState_t *eps, const pm319_ps_t *ps) {
  codol_ps_hand_t *h = CODOL_PlayerStateHandMutable(eps);
  const pm319_weapstate_t *h1 = &ps->weapState[1];
  const struct WeaponDef *def = engine_weapdef(eps->weapon);
  int ammo_key = 0, clip_key = 0, slot;
  if (!h)
    return;
  h->known = 1;
  h->dual_wield = (unsigned char)(ps->dualActive == 1);
  h->second_barrel =
      0; /* owned by the 3.19 block; snapshot reads it from there */
  h->fresh_pull = 0;
  h->state = (unsigned char)(BG_WeaponStateToEngine(h1->weaponState, 0) & 0x3f);
  h->animation = (uint16_t)((uint32_t)h1->weapAnim & 0x7ffu);
  h->time = clamp_i16(h1->weaponTime);
  h->delay = clamp_i16(h1->weaponDelay);
  h->restrict_time = clamp_i16(h1->weaponRestrictKickTime);
  h->shot_count = (unsigned char)((uint32_t)h1->weaponShotCount & 7u);
  h->weapon = (uint16_t)(eps->weapon < 65536u ? eps->weapon : 0u);
  h->primary_weapon = h->weapon;
  h->shot_hand = h->shot_last = h->shot_known = 0;
  for (int i = 0; i < CODOL_PS_HAND_CLIPS; ++i) {
    h->clip_index[i] = -1;
    h->magazine[i] = 0;
  }
  if (def && def->iClipIndex >= 0 && def->iClipIndex < 128 &&
      def_keys(ps->weapon, &ammo_key, &clip_key) && clip_key > 0 &&
      (slot = ps_find_clip(ps, clip_key)) >= 0) {
    h->clip_index[0] = (signed char)def->iClipIndex;
    h->magazine[0] = (int16_t)ps->ammoClip[slot].ammo[1];
  }
}

/* ---- copy_out decomposed into single-responsibility helpers ---- */

static void trace_copy_out_state(const struct pmove_t *pm, const pm319_ps_t *ps,
                                 unsigned event_seq_before) {
  static uint32_t last[MAX_CLIENTS][3];
  int c = pm->ps->clientNum;
  unsigned seq = ps->eventSequence & 0xFFu;
  uint32_t now[3] = {(uint32_t)ps->weapon, (uint32_t)ps->weapState[0].weaponState,
                     (uint32_t)pm->cmd.buttons};
  if (!pmw_trace_flag())
    return;
  if (c >= 0 && c < MAX_CLIENTS && memcmp(last[c], now, sizeof(now))) {
    memcpy(last[c], now, sizeof(now));
    PMW_PRINTF(CON_CHANNEL_SERVER,
               "3.19 pmweapon: client %d weapon %u state %u time %d buttons "
               "0x%x clip0 %d ammo-weapons %u\n",
               c, now[0], now[1], ps->weapState[0].weaponTime, now[2],
               ps->ammoClip[0].ammo[0], (uint32_t)ps->weapons[0]);
  }
  for (unsigned s = event_seq_before; s != seq; s = (s + 1) & 0xFFu) {
    const pm319_event_t *e = &ps->events[s & 3u];
    unsigned ev = (unsigned)e->event;
    PMW_PRINTF(CON_CHANNEL_SERVER,
               "3.19 pmweapon: client %d event %u %s param %u -> engine %d\n", c,
               ev, CODOL_319EventName(ev), e->parm,
               ev < 256 ? engine_event_of[ev] : -1);
  }
}

static int resolve_engine_weapon_out(const playerState_t *eps, int now) {
  /* the search over every weapon is remembered per player for the same
   * (3.19 weapon, engine weapon) pair, misses too: run on every command it
   * cost ~0.5 s a server frame while a composed CheyTac was held
   * (sv_frametimes "loop" 490 ms mean, ~1 frame a second, live 2026-11-17) */
  static int memo_now[MAX_CLIENTS], memo_held[MAX_CLIENTS],
      memo_engine[MAX_CLIENTS];
  int c = eps->clientNum;
  int engine = -1;
  int nweap;
  /* 0 also stands for "no 3.19 equivalent" (copy_in), so it never takes the
   * engine's weapon away */
  if (now <= 0)
    return -1;
  if (eps->weapon && engine_to_319(eps, c, eps->weapon) == now)
    return (int)eps->weapon;
  /* holding the alternate fire of the engine's gun: the engine's alt weapon
   * of that gun, no search. Kept on the gun itself, every Liberty alt shot
   * went out as engine 116 csg12ssblk_mp, the shotgun's shells (shot log,
   * 2026-11-17); the search's alt branch below never ran because this one
   * matched first. */
  if (eps->weapon && is_alt_of(engine_to_319(eps, c, eps->weapon), now))
    return engine_alt_weapon(c, eps->weapon);
  if (c >= 0 && c < MAX_CLIENTS && memo_now[c] == now &&
      memo_held[c] == (int)eps->weapon &&
      (memo_engine[c] < 0 || memo_engine[c] == memo_held[c] ||
       CODOL_WeaponBitsOwned(eps, (unsigned)memo_engine[c])))
    return memo_engine[c];
  nweap = BG_GetNumWeapons();
  for (unsigned w = 1; (int)w < nweap && engine < 0; ++w) {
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
  return engine;
}

static int handle_grenade_suicide_event(playerState_t *eps, unsigned *parm) {
  /* EV_GRENADE_SUICIDE (a cooked grenade held past its fuse) names the
   * grenade in 3.19 numbers too; the engine's handler kills the player with
   * that weapon and Scr_PlayerKilled read the name of engine weapon 391 &
   * 0xff, which has no definition: server crash on a cooked fragtech
   * (2026-11-25 15:17, exe+0x1b25f1 BG_WeaponName). The owned engine weapon
   * of that 3.19 number, else the engine's offhand; never a raw id. */
  unsigned found = find_owned_engine_weapon(eps, (int)*parm);
  const struct WeaponDef *gd;
  if (!found && engine_weapdef((unsigned)eps->offHandIndex))
    found = (unsigned)eps->offHandIndex;
  if (!found || found > 0xFFu)
    return 0;
  *parm = found;
  /* The engine's handler only kills the player (MOD_SUICIDE); nothing
   * went off (2026-11-25). Drop the grenade at the player's chest with no
   * fuse left, as a throw does (Weapon_Throw_Grenade -> G_FireGrenade):
   * it explodes next frame and hurts whoever stands near. */
  gd = BG_GetWeaponDef((int)found);
  if (gd && gd->weapType == WEAPTYPE_GRENADE && eps->clientNum >= 0 &&
      eps->clientNum < MAX_CLIENTS) {
    static const float still[3] = {0.0f, 0.0f, 0.0f};
    float at[3] = {eps->origin[0], eps->origin[1], eps->origin[2] + 32.0f};
    eps->grenadeTimeLeft = 0;
    G_FireGrenade(&g_entities[eps->clientNum], at, still, (int)found, 0, 0, 1);
  }
  return 1;
}

static void set_anim_conditions(int client, const struct WeaponDef *d) {
  if (d && d->playerAnimType >= 0 && d->playerAnimType < 64 &&
      (int)d->weapClass >= 0 && (int)d->weapClass < 64) {
    BG_SetConditionValue(client, 0, UINT64_C(1) << d->playerAnimType);
    BG_SetConditionValue(client, 1, UINT64_C(1) << (int)d->weapClass);
  }
}

static int select_body_anim_event(playerState_t *eps, const pm319_ps_t *ps,
                                  unsigned ev, int engine, unsigned parm,
                                  int *force) {
  *force = 1;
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
      return 2;
    return -1;
  }
  case 25:
  case 26:
  case 27:
    return 10; /* EV_RELOAD.. */
  case 33:
    return 6; /* EV_PUTAWAY_WEAPON */
  case 31:
  case 32:
    *force = 0;
    return 7; /* EV_(FIRST_)RAISE_WEAPON */
  case 61: {  /* EV_FIRE_MELEE */
    /* 3.19's melee start (0x427C20) plays knife_melee (18) when the held
     * definition has +40 set (every gun checked), meleeattack (17)
     * otherwise. knife_melee's clips (pt_melee_pistol_1, ...) carry anim
     * flag 0x100, which the client's 0x4081D0 needs before it hangs the
     * knife-table row's world knife on the hand (0x53F440 / 0x4534A0);
     * meleeattack's gun bash has none, so no one ever saw the knife. */
    const unsigned char *hd319 = BG_WeaponDef(ps->weapon);
    int knife = hd319 ? pm319_rd_i32(hd319, DEF319_OFF_KNIFE_MELEE) : 0;
    return knife ? 18 : 0x11;
  }
  case 73:
    if (engine > 0 && parm) {
      eps->weapon = parm;
      return 2;
    }
    return -1; /* EV_USE_OFFHAND: throw */
  default:
    return -1;
  }
}

static void play_body_anim_event(playerState_t *eps, const pm319_ps_t *ps,
                                 unsigned ev, int engine, unsigned parm) {
  /* Third-person body animations: the engine's PM_Weapon played them
   * (BG_AnimScriptEvent: fire 2, reload 10, drop 6, raise 7, melee 0x11)
   * and no longer runs, and the ported 3.19 calls have no playeranim
   * script, so other players never threw, fired or reloaded with their body
   * (2026-11-18). The engine plays them on its playerState, whose torso /
   * legs go out to everyone. A throw is the fire event with the offhand as
   * the weapon (the script picks the grenade animation by the weapon's
   * class). */
  unsigned keep = eps->weapon;
  int force = 1;
  int anim = select_body_anim_event(eps, ps, ev, engine, parm, &force);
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
        (unsigned)eps->weapon); /* a raise is the new weapon's first event */
    if (keep)
      fix_engine_anim_type(keep);
    od = BG_GetWeaponDef((int)eps->weapon);
    hd = eps->weapon != keep && keep ? BG_GetWeaponDef((int)keep) : NULL;
    set_anim_conditions(eps->clientNum, od);
    BG_SetConditionValue(eps->clientNum, 7, (ps->pm_flags & 0x10u) ? 1u : 0u);
    BG_AnimScriptEvent(eps, anim, 0, force);
    set_anim_conditions(eps->clientNum, hd);
  }
  if (anim >= 0) {
    /* codol_319TraceTorso 1: the body animation each weapon event chose
     * (third-person checks, 2026-11-25) */
    static const cvar_t *tt;
    if (!tt)
      tt = Cvar_FindVar("codol_319TraceTorso");
    if (tt && tt->integer) {
      const struct WeaponDef *wd = BG_GetWeaponDef((int)eps->weapon);
      unsigned ti = (unsigned)eps->torsoAnim & 0x3FFu;
      unsigned li = (unsigned)eps->legsAnim & 0x3FFu;
      Com_Printf(CON_CHANNEL_SERVER,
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

static void copy_out_events(playerState_t *eps, pm319_ps_t *ps,
                            unsigned event_seq_before) {
  unsigned seq = ps->eventSequence & 0xFFu;
  int clear_grenade_time = 0;
  /* events the 3.19 code queued this frame, back to the engine (fire, reload,
   * ...) */
  for (unsigned s = event_seq_before; s != seq; s = (s + 1) & 0xFFu) {
    const pm319_event_t *e = &ps->events[s & 3u];
    unsigned ev = (unsigned)e->event;
    unsigned parm = e->parm;
    int engine = ev < 256 ? engine_event_of[ev] : -1;
    if (engine > 0 && ev == 137) {
      if (!handle_grenade_suicide_event(eps, &parm))
        continue;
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
      unsigned found = find_owned_engine_weapon(eps, (int)parm);
      if (!found && (ev == 72 || ev == 73 || ev == 74)) {
        int tb = CODOL_319WeaponToEngineOwned(eps, parm);
        if (tb > 0)
          found = (unsigned)tb;
      }
      if (!found)
        continue;
      parm = found;
    }
    if (engine > 0 && ev == 54 && pmw_trace_flag())
      /* each shot the engine fires: its weapon and the ADS fraction it reads
       * (exactly 1.0 = ADS spread, else hip spread; the Liberty's slug fired
       * like a no-scope while aimed, 2026-11-17) */
      PMW_PRINTF(CON_CHANNEL_SERVER,
                 "3.19 pmweapon: client %d shot: engine weapon %u ads %.4f "
                 "(3.19 block %.4f) spread %.1f\n",
                 eps->clientNum, eps->weapon, eps->fWeaponPosFrac,
                 ps->fWeaponPosFrac, eps->aimSpreadScale);
    if (ev == 73 || ev == 137) {
      clear_grenade_time = 1;
    } else if (ev == 54 || ev == 55) {
      const struct WeaponDef *hd = engine_weapdef(eps->weapon);
      if (hd && hd->weapType == WEAPTYPE_GRENADE)
        clear_grenade_time = 1;
    }
    if (ev == 35 && eps->clientNum >= 0 && eps->clientNum < MAX_CLIENTS &&
        g_entities[eps->clientNum].r.inuse &&
        g_entities[eps->clientNum].client) {
      /* 3.19 EV_CHANGE_WEAPON_START (pm319_begin_weapon_change): QA's engine
       * has no matching BGEvent, so raise GSC "weapon_switch_started" directly
       * with the target engine weapon name so laptop killstreak cancels and
       * weapon-switch waiters fire immediately when the drop begins. */
      unsigned target = find_owned_engine_weapon(eps, (int)parm);
      if (!target && parm) {
        int owned = CODOL_319WeaponToEngineOwned(eps, parm);
        if (owned > 0)
          target = (unsigned)owned;
      }
      const struct WeaponDef *td = engine_weapdef(target);
      const char *tname =
          (td && td->szInternalName && td->szInternalName[0])
              ? td->szInternalName
              : "none";
      unsigned notify = SL_GetString("weapon_switch_started", 0);
      if (notify) {
        Scr_AddString(tname);
        Scr_Notify(&g_entities[eps->clientNum], (unsigned short)notify, 1);
        SL_RemoveRefToString(notify);
      }
    }
    if (engine > 0)
      BG_AddPredictableEventToPlayerstate(engine, parm & 0xFFu, eps);
    play_body_anim_event(eps, ps, ev, engine, parm);
  }
  if (!clear_grenade_time && ps->throwbackGrenadeTimeLeft > 0 &&
      (ps->weapFlags & 2u) == 0) {
    const struct WeaponDef *hd = engine_weapdef(eps->weapon);
    if (!hd || hd->weapType != WEAPTYPE_GRENADE)
      clear_grenade_time = 1;
  }
  if (clear_grenade_time) {
    ps->throwbackGrenadeTimeLeft = 0;
    ps->throwbackGrenadeOwner = 2047;
    eps->throwBackGrenadeOwner = ENTITYNUM_NONE;
  }
}

static void copy_out_raised_flags(playerState_t *eps, const pm319_ps_t *ps) {
  /* "raised before" (bit 0 of a 3.19 weapon record) back to the engine's
   * weaponold bits, which copy_in reads it from and the snapshot sends:
   * nothing on the 3.19 path set them, so every draw was a first draw (the
   * CheyTac's long bolt-check pull-out, ~1.3 s, on every swap while the
   * client showed it ready, 2026-11-17) */
  for (unsigned w = 1; w < CODOL_WEAPON_SLOTS; ++w) {
    int id, slot;
    if (!CODOL_WeaponBitsOwned(eps, w) || CODOL_WeaponBitsOldTest(eps, w))
      continue;
    id = CODOL_319WeaponForClient(eps->clientNum, w);
    if (id > 0 && (slot = ps_find_weapon(ps, id)) >= 0 &&
        (ps->weapRecords[slot].flags[0] & 1u))
      CODOL_WeaponBitsOldSet(eps, w, 1);
  }
}

static void trace_copy_out_shots(const struct pmove_t *pm, const pm319_ps_t *ps,
                                 unsigned event_seq_before) {
  /* every shot a real player's 3.19 PM_Weapon fired this command, with the
   * command's time: lined up with the client's r1-mod_wlog.tsv, it shows on
   * which command client and server fire (SMG "fires too fast" on the client
   * = prediction corrections, 2026-11-18). Cheap enough to stay on: ~15 lines
   * a second while firing. */
  const playerState_t *eps = pm->ps;
  unsigned seq = ps->eventSequence & 0xFFu;
  if (!is_human_client(eps->clientNum))
    return;
  for (unsigned s2 = event_seq_before; s2 != seq; s2 = (s2 + 1) & 0xFFu) {
    unsigned ev = (unsigned)ps->events[s2 & 3u].event;
    if (ev == 54 || ev == 55)
      Com_DPrintf(CON_CHANNEL_SERVER,
                  "3.19 shot: client %d cmd %d msec %d weapon %u time %d delay "
                  "%d shots %u state %u\n",
                  eps->clientNum, pm->cmd.serverTime,
                  pm->cmd.serverTime - pm->oldcmd.serverTime,
                  (uint32_t)ps->weapon, ps->weapState[0].weaponTime,
                  ps->weapState[0].weaponDelay,
                  (uint32_t)ps->weapState[0].weaponShotCount,
                  (uint32_t)ps->weapState[0].weaponState);
  }
}

static void trace_copy_out_ammo(const playerState_t *eps,
                                const pm319_ps_t *ps) {
  /* the held gun's ammo as the 3.19 code left it and as the engine now has
   * it, whenever either changes */
  static int last[MAX_CLIENTS][4];
  const struct WeaponDef *def;
  int c = eps->clientNum, id = ps->weapon, ak = 0, ck = 0, slot;
  int now[4] = {-1, -1, -1, -1};
  if (!pmw_trace_flag() || c < 0 || c >= MAX_CLIENTS)
    return;
  def = engine_weapdef(eps->weapon);
  if (def && def_keys(id, &ak, &ck)) {
    if ((slot = ps_find_clip(ps, ck)) >= 0)
      now[0] = ps->ammoClip[slot].ammo[0];
    if ((slot = ps_find_ammo(ps, ak)) >= 0)
      now[1] = ps->ammo[slot].count;
    if (def->iClipIndex >= 0 && def->iClipIndex < 128)
      now[2] = eps->ammoclip[def->iClipIndex];
    if (def->iAmmoIndex >= 0 && def->iAmmoIndex < 128)
      now[3] = eps->ammo[def->iAmmoIndex];
  }
  if (!memcmp(last[c], now, sizeof(now)))
    return;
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
    for (unsigned r = 0; r < PM319_MAX_SLOTS && n < sizeof(line) - 32; ++r)
      if (ps->ammoClip[r].clipIndex)
        n += (size_t)snprintf(line + n, sizeof(line) - n, " c%u=%d:%d", r,
                              ps->ammoClip[r].clipIndex,
                              ps->ammoClip[r].ammo[0]);
    for (unsigned r = 0; r < PM319_MAX_SLOTS && n < sizeof(line) - 32; ++r)
      if (ps->ammo[r].ammoIndex)
        n += (size_t)snprintf(line + n, sizeof(line) - n, " r%u=%d:%d", r,
                              ps->ammo[r].ammoIndex, ps->ammo[r].count);
    line[n] = 0;
    PMW_PRINTF(CON_CHANNEL_SERVER, "3.19 pmweapon: client %d records%s\n", c,
               line);
  }
}

static void copy_out(struct pmove_t *pm, pm319_ps_t *ps,
                     unsigned event_seq_before) {
  playerState_t *eps = pm->ps;
  int engine;
  trace_copy_out_state(pm, ps, event_seq_before);
  /* The held weapon: the 3.19 code switches it (ps+1016) itself; without this
   * copy_in put the engine's old weapon back every frame and a swap restarted
   * forever (309 -> 270 -> 309 ..., live 2026-11-17). */
  engine = resolve_engine_weapon_out(eps, ps->weapon);
  if (engine >= 0 && (unsigned)engine != eps->weapon) {
    PMW_PRINTF(CON_CHANNEL_SERVER,
               "3.19 pmweapon: client %d held weapon %u -> engine %d (3.19 "
               "%d)\n",
               eps->clientNum, eps->weapon, engine, ps->weapon);
    eps->weapon = (unsigned)engine;
  }
  eps->weaponTime = ps->weapState[0].weaponTime;
  eps->weaponDelay = ps->weapState[0].weaponDelay;
  eps->weaponRestrictKickTime = ps->weapState[0].weaponRestrictKickTime;
  eps->weaponstate =
      BG_WeaponStateToEngine(ps->weapState[0].weaponState, eps->weaponstate);
  eps->weaponShotCount = (uint32_t)ps->weapState[0].weaponShotCount;
  eps->weapAnim = ps->weapState[0].weapAnim;
  publish_native_hand(eps, ps);
  /* Sync cooked fuse time to engine playerState so HandleClientEvent ->
   * G_FireGrenade uses the real remaining fuse. In stock IW4/CoDOL,
   * G_FireGrenade then zeroes ps.grenadeTimeLeft; because ps319 is a separate
   * buffer, leaving ps319+72 > 0 after a throw caused pm319_begin_weapon_change
   * to skip the drop anim (0 ms fast swap) on the next weapon switch. Clear
   * ps319+72 below once the throw/fire event emits or offhand mode ends. */
  eps->grenadeTimeLeft = ps->throwbackGrenadeTimeLeft;
  eps->fWeaponPosFrac = ps->fWeaponPosFrac;
  /* 3.19's spread scale (0..255, field 6) back to the engine: ClientEndFrame
   * turns it into currentAimSpreadScale, which FireWeapon blends ADS and hip
   * spread with. The engine's PM_Weapon no longer runs, so its own value went
   * stale and aimed shots fired with near-hip spread (Liberty slug like a
   * no-scope, 2026-11-17). */
  if (isfinite(ps->aimSpreadScale))
    eps->aimSpreadScale = ps->aimSpreadScale;
  copy_out_events(eps, ps, event_seq_before);
  /* the offhand the 3.19 block selected, back to the engine (which spawns the
   * thrown or planted item): the owned engine weapon whose 3.19 number it is;
   * never written back before, so equipment stayed on the engine's first pick
   */
  if (ps->offHandIndex > 0 &&
      (eps->offHandIndex == 0 ||
       CODOL_319WeaponFromEngine(eps->offHandIndex) != ps->offHandIndex)) {
    unsigned w2 = find_owned_engine_weapon(eps, ps->offHandIndex);
    if (!w2 && (ps->weapFlags & 2u) != 0) {
      int tb = CODOL_319WeaponToEngineOwned(eps, (unsigned)ps->offHandIndex);
      if (tb > 0)
        w2 = (unsigned)tb;
    }
    if (w2)
      eps->offHandIndex = w2;
  }
  /* the ADS bit 3.19's own PM_UpdateAimDownSightFlag set this run (glue, before
   * PM_Weapon), back to the engine: the snapshot and the engine's movement read
   * pm_flags */
  eps->pm_flags = (eps->pm_flags & ~0x10) | (int)(ps->pm_flags & 0x10u);
  /* pm_flags 0x200 (prone-move lock): 3.19's weapon actions set it whenever
   * they act prone (switch 0x423CF0, raise 0x424290, fire 0x426320, sprint
   * 0x427290, melee 0x427C20, ...); the movement code holds locomotion while it
   * is set and clears it once the hands are idle. Only the ADS bit came back,
   * so the server let a prone player crawl while firing or aiming and the
   * client, locked, was pulled along (client 0x211 / server 0x11 for the whole
   * prone ADS, 2026-11-25). Set here; the engine's C1 prone filter clears it by
   * the same rule. */
  eps->pm_flags |= (int)(ps->pm_flags & 0x200u);
  /* pm_flags 0x10000 (knife lunge) with its yaw and distance: 3.19's melee
   * start sets or clears them from the command, and the engine's movement runs
   * the lunge from them on the next command (PM_MeleeChargeUpdate, which picks
   * the speed while meleeChargeTime is 0). They never came back, so the client
   * played the lunge and the server left the player where he stood. Only a
   * change is copied: a lunge under way belongs to the movement code. */
  if (((unsigned)eps->pm_flags ^ ps->pm_flags) & 0x10000u) {
    eps->pm_flags =
        (eps->pm_flags & ~0x10000) | (int)(ps->pm_flags & 0x10000u);
    eps->meleeChargeYaw = ps->meleeChargeYaw;
    eps->meleeChargeDist = ps->meleeChargeDist;
    eps->meleeChargeTime = 0;
  }
  trace_copy_out_shots(pm, ps, event_seq_before);
  ammo_out(pm, ps);
  copy_out_raised_flags(eps, ps);
  trace_copy_out_ammo(eps, ps);
}

/* The player animation table (dword_827F734): 3.19's 104-byte records in 3.19's
 * own order (names from codol_319AnimsPath, r1-mod cx_anims319), count at
 * +0x1A000; each record's 32 bytes after the name (+64 initial lerp, +68 move
 * speed, +72 duration, +76 name hash, +80 flags ...) from the server's record
 * of the same animation (CODOL_AnimationRecords, stride 0x60, the same IW
 * layout for those fields). */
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
  pm319_wr_u32(table, 0x1A000, count);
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
static const char *const types319[] = {
    "none",          "other",          "pistol",
    "smg",           "autorifle",      "mg",
    "sniper",        "rocketlauncher", "explosive",
    "grenade",       "turret",         "c4",
    "m203",          "hold",           "briefcase",
    "riotshield",    "laptop",         "throwingknife",
    "remotecontrol", "ballisticknife", "crossbow",
    "zm_key",        "zm_adrenaline",  "zm_battery",
    "zm_blocker",    "zm_teleporter",  "radio",
    "katana",        "katana_dual",    "kingpin",
    "hatchet",       "knife",          "staff",
    "clash_knife",   "clash_sword",    "clash_staff",
    "clash_katana_dual", "bow",        "axe",
    "adrenaline",    "martyrdom_bomb", "energybat",
    "fists",         "soap",           "script",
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
  const int n_nearest = (int)(sizeof(nearest_type) / sizeof(nearest_type[0]));
  for (int pass = 0; pass < 2; ++pass) {
    int i;
    for (i = 0; i < g_playerAnimTypeNamesCount && i < 64; ++i)
      if (g_playerAnimTypeNames[i] &&
          !Q_stricmp(g_playerAnimTypeNames[i], name))
        return i;
    for (i = 0; i < n_nearest; ++i)
      if (!Q_stricmp(nearest_type[i][0], name)) {
        name = nearest_type[i][1];
        break;
      }
    if (i == n_nearest)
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
    t = pm319_rd_i32(r, DEF319_OFF_PLAYER_ANIM_TYPE);
    if (t < 0 || t >= (int)(sizeof(types319) / sizeof(types319[0])))
      return;
    name = types319[t];
  } else {
    /* a weapon from the QA zones only: its type is QA's index; that matters
     * once the server runs 3.19's own list (codol_319PlayerAnimDir), which
     * inserts katana_dual at 28 */
    int nqa = (int)(sizeof(typesqa) / sizeof(typesqa[0]));
    if (g_playerAnimTypeNamesCount <= nqa || d->playerAnimType < 28 ||
        d->playerAnimType >= nqa)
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
  int level;
  if (!ta)
    ta = Cvar_FindVar("bg_weaponTraceAds");
  level = ta ? ta->integer : 0;
  /* one-release alias: a value set through the old name still applies */
  if (!level) {
    const cvar_t *alias = Cvar_FindVar("codol_319TraceAds");
    if (alias)
      level = alias->integer;
  }
  return level;
}

void CODOL_319TraceAdsLine(const char *fmt, ...) {
  char line[512];
  va_list ap;
  va_start(ap, fmt);
  vsnprintf(line, sizeof line, fmt, ap);
  va_end(ap);
  Com_Printf(CON_CHANNEL_SERVER, "%s", line);
}

/* ---- BG_WeaponFrame decomposed into single-responsibility helpers ---- */

static void register_bridge_commands(void) {
  static int registered;
  if (registered)
    return;
  registered = 1;
  Cmd_AddCommand("bg_weaponDumpDefs", cmd_dumpdef);
  Cmd_AddCommand("codol_319dumpdef", cmd_dumpdef); /* one-release alias */
  Cmd_AddCommand("codol_weaptimings", BG_WeaponLegacyTimingsStatus);
}

static void init_client_ps319(int client, pm319_ps_t *ps) {
  memset(ps, 0, sizeof(*ps));
  started[client] = 1;
  engine_last_valid[client] = 0;
  ps->throwbackGrenadeOwner = 2047;
  ps->cursorHintEntIndex = 2047;
  ps->respawnTime = respawn_time[client];
}

static void update_dual_active(pm319_ps_t *ps) {
  /* ps+1048: 3.19's raise (sub_424470) sets it when the held gun's record has
   * the dual byte and its definition the akimbo byte; it swaps the hands'
   * fire buttons (sub_426150: dual, left gun 0x1 and right gun 0x100000). The
   * record's dual byte is set after the raise here (engine_delta_apply), so
   * it stayed 0 on the server while the client had 1: every click fired one
   * gun on each side (left click "both guns", 2026-11-18). */
  int held = ps->weapon;
  int slot = held > 0 ? ps_find_weapon(ps, held) : -1;
  const unsigned char *hdef = held > 0 ? BG_WeaponDef(held) : NULL;
  ps->dualActive = (slot >= 0 && ps->weapRecords[slot].flags[1] && hdef &&
                    hdef[DEF319_OFF_AKIMBO])
                       ? 1
                       : 0;
}

static void prepare_pm319_cmds(struct pmove_t *pm, int client, pm319_ps_t *ps) {
  /* The engine command's buttons are CODOL_ToEngineUsercmd's reduced IW3 word
   * (masked 0xff3f): 3.19's own bits above it (ADS trigger, offhands,
   * actions) would never reach its PM_Weapon. Use the client's own command
   * word, filtered the way PmoveSingle does (CODOL_FilterUsercmd), whenever
   * the executed input carries one. */
  static codol_usercmd_t last_raw[MAX_CLIENTS];
  static unsigned char last_raw_valid[MAX_CLIENTS];
  static int last_requested[MAX_CLIENTS];
  static int last_pair[MAX_CLIENTS][3];
  codol_weapon_input_t in;
  const codol_usercmd_t *raw = NULL, *raw_before = NULL;
  uint32_t now = (uint32_t)pm->cmd.buttons;
  uint32_t before = (uint32_t)pm->oldcmd.buttons;
  int req, req2, held, owned, req_cmd;

  memset(&in, 0, sizeof(in));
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

  req = in.kind == CODOL_INPUT_NETWORK ? (int)CODOL_319RequestedWeapon(client)
                                       : 0;
  if (req > 0) {
    unsigned srv_alt = CODOL_319ClientAltToServer(client, (unsigned)req);
    if (srv_alt)
      req = (int)srv_alt;
    BG_WeaponDefEnsure(req);
  }
  pair_alt(ps, ps->weapon, req);

  /* the pair's second weapon (cmd+22) must be in the inventory too, or
   * 0x424470 drops it and a type-3 alternate fire becomes weapon 0: the
   * client may name the gun plain (309) while the inventory holds its
   * composed id */
  req2 = in.kind == CODOL_INPUT_NETWORK ? (int)CODOL_319RequestedWeapon2(client)
                                        : 0;
  if (req2 > 0) {
    unsigned srv_alt2 = CODOL_319ClientAltToServer(client, (unsigned)req2);
    if (srv_alt2)
      req2 = (int)srv_alt2;
  }
  held = ps->weapon;
  /* the plain name of the composed gun the player holds: the composed
   * one (see build_cmd) */
  owned = engine_to_319(pm->ps, client, pm->ps->weapon);
  if (owned > 0 && inventory_type(owned) == 3) {
    int parent_owned = resolve_alt_parent(pm->ps, client, owned);
    if (parent_owned > 0)
      owned = parent_owned;
  }
  if (req2 > 0 && owned > 0 && req2 != owned && same_plain(req2, owned))
    req2 = owned;
  {
    int held_ok = held > 0 && ps_find_weapon(ps, held) >= 0;
    int req_ok = req > 0 && (ps_find_weapon(ps, req) >= 0 ||
                             CODOL_319WeaponToEngineOwned(pm->ps, (unsigned)req) > 0);
    if (req2 > 0 &&
        ((held_ok && (same_plain(req2, held) || is_alt_of(req2, held) ||
                      is_alt_of(held, req2))) ||
         (req_ok && (same_plain(req2, req) || is_alt_of(req2, req) ||
                     is_alt_of(req, req2))))) {
      BG_WeaponDefEnsure(req2);
      ensure_listed(ps, req2);
    }
  }
  if (pmw_trace_flag() && req > 0 &&
      (last_pair[client][0] != held || last_pair[client][1] != req ||
       last_pair[client][2] != req2)) {
    last_pair[client][0] = held;
    last_pair[client][1] = req;
    last_pair[client][2] = req2;
    PMW_PRINTF(CON_CHANNEL_SERVER,
               "3.19 pmweapon: client %d holds %d asks %d / second %d\n",
               client, held, req, req2);
  }

  /* a network client's request goes in as it is, 0 included; -1 (bots)
   * takes the engine's weapon. last_requested keeps it + 1 so its
   * zero-initialised state means "none yet" (-1).
   * bots arrive as network input too but never send 3.19 weapon numbers:
   * their 0 is "none", not a request for empty hands (they dropped their
   * guns mid-melee with it, 2026-11-17 20:11) */
  req_cmd = (in.kind == CODOL_INPUT_NETWORK && is_human_client(client)) ? req
                                                                        : -1;
  build_cmd(&pm319.cmd, &pm->cmd, pm->ps, client, now, raw, req_cmd);
  build_cmd(&pm319.oldcmd, &pm->oldcmd, pm->ps, client, before, raw_before,
            last_requested[client] - 1);
  last_requested[client] = req_cmd + 1;

  if (raw) {
    last_raw[client] = *raw;
    last_raw_valid[client] = 1;
  } else {
    last_raw_valid[client] = 0;
  }
}

static void trace_hold_breath(const struct pmove_t *pm, int client,
                              const pm319_ps_t *ps) {
  /* hold-breath trace (codol_319TraceBreath 1; 2 = bots too): once a second
   * per player, the values 3.19's hold-breath update 0x422D90 keeps in the
   * block - scale ps+664 (the client's scope sway speed), timer ps+668,
   * weapFlags ps+1024 (4 = holding), the ADS fraction - with the inputs it
   * reads (button 0x2000, the ability words) and the engine's own C1 values
   * beside them. */
  static const cvar_t *bt;
  static int last_breath[MAX_CLIENTS];
  const playerState_t *e = pm->ps;
  int w, overlay = -1;
  float idle = 0.0f;
  const unsigned char *def;
  const char *nm;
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
  if (!bt || !bt->integer || client >= MAX_CLIENTS ||
      (bt->integer <= 1 && !is_human_client(client)) ||
      (pm->cmd.serverTime - last_breath[client] < 1000 &&
       pm->cmd.serverTime >= last_breath[client]))
    return;
  last_breath[client] = pm->cmd.serverTime;
  /* the held gun's record: +2348 the scope mode (0 none, 1 sniper scope,
   * 3 no sway), +2436 the aimed idle amount; a composed gun by its text */
  w = ps->weapon;
  def = w > 0 ? BG_WeaponDef(w) : NULL;
  nm = w >= CODOL_319_COMPOSED_FIRST
           ? CODOL_319ComposedText((unsigned)(w - CODOL_319_COMPOSED_FIRST))
           : (w > 0 ? CODOL_319WeaponName((unsigned)w) : NULL);
  if (def) {
    overlay = pm319_rd_i32(def, DEF319_OFF_ADS_ZOOM_MODE);
    idle = pm319_rd_f32(def, DEF319_OFF_IDLE_AMOUNT);
  }
  Com_Printf(CON_CHANNEL_SERVER,
             "3.19 breath: client %d w319 %d (%s) scope %d idle %.1f "
             "scale %.3f timer %d flags 0x%x ads %.2f "
             "buttons 0x%x abilities 0x%08x value7 %.2f value19 %.2f "
             "msec %d | engine scale %.3f timer %d weapFlags 0x%x\n",
             client, w, nm ? nm : "-", overlay, idle, ps->holdBreathScale,
             pm319_rd_i32(ps->raw, PS319_OFF_HOLD_BREATH_TIMER), ps->weapFlags,
             ps->fWeaponPosFrac, pm319.cmd.buttons,
             pm319_rd_u32(ps->raw, PS319_OFF_ABILITY_MASKS),
             pm319_rd_f32(ps->raw, PS319_OFF_ABILITY_VALUES + 4 * 7),
             pm319_rd_f32(ps->raw, PS319_OFF_ABILITY_VALUES + 4 * 19),
             pml319.msec, e->holdBreathScale, e->holdBreathTimer,
             (unsigned)e->weapFlags);
}

static void trace_movement(const struct pmove_t *pm, int client,
                           const pm319_ps_t *ps) {
  /* movement trace (codol_319TraceMove 1): a human's engine movement state
   * every 300 ms, to tell where a walk direction comes from (weapon, pm_flags
   * 0x4000 sprint / 0x10000 lunge, inputs, yaw vs velocity) */
  static const cvar_t *mv;
  static int last_move[MAX_CLIENTS];
  const playerState_t *e = pm->ps;
  float speed, heading;
  if (!mv)
    mv = Cvar_FindVar("codol_319TraceMove");
  if (!mv || !mv->integer || !is_human_client(client) ||
      (pm->cmd.serverTime - last_move[client] < 300 &&
       pm->cmd.serverTime >= last_move[client]))
    return;
  last_move[client] = pm->cmd.serverTime;
  speed = sqrtf(e->velocity[0] * e->velocity[0] +
                e->velocity[1] * e->velocity[1]);
  heading = speed > 1.0f ? atan2f(e->velocity[1], e->velocity[0]) * 57.2958f
                         : 0.0f;
  Com_Printf(CON_CHANNEL_SERVER,
             "3.19 move: client %d w319 %d engine %d pm_flags 0x%x fwd %d "
             "right %d yaw %.1f vel %.0f at %.1f deg delta %.1f buttons 0x%x "
             "speedScale %.2f\n",
             client, ps->weapon, e->weapon, e->pm_flags, pm->cmd.forwardmove,
             pm->cmd.rightmove, e->viewangles[1], speed, heading,
             speed > 1.0f ? remainderf(heading - e->viewangles[1], 360.0f)
                          : 0.0f,
             (unsigned)pm->cmd.buttons, e->moveSpeedScaleMultiplier);
}

static void record_bridge_profile(int client, unsigned long long t0,
                                  unsigned long long t1, unsigned long long t2,
                                  unsigned long long t3) {
  /* where a frame of the bridge goes, every 10 s (the server ran ~8 frames a
   * second with a 3.19 player, 2026-11-17): copy in, command build, 3.19
   * PM_Weapon, copy out, per client kind */
  static unsigned long long sum[2][4], calls[2], last_report;
  unsigned long long t4 = Sys_MicrosecondsLong();
  int human = is_human_client(client);
  sum[human][0] += t1 - t0;
  sum[human][1] += t2 - t1;
  sum[human][2] += t3 - t2;
  sum[human][3] += t4 - t3;
  ++calls[human];
  if (!last_report)
    last_report = t4;
  if (t4 - last_report < 10000000ull)
    return;
  for (int k = 0; k < 2; ++k)
    if (calls[k])
      Com_Printf(CON_CHANNEL_SERVER,
                 "3.19 bridge time (%s, 10 s): %llu calls, us per call: "
                 "copy in %llu, cmd %llu, PM_Weapon %llu, copy out %llu\n",
                 k ? "humans" : "bots", calls[k], sum[k][0] / calls[k],
                 sum[k][1] / calls[k], sum[k][2] / calls[k],
                 sum[k][3] / calls[k]);
  if (ci_calls)
    Com_Printf(CON_CHANNEL_SERVER,
               "3.19 copy in parts, us per call: fields+weapon %llu, "
               "arrays %llu, alts %llu, ammo %llu\n",
               ci_sum[0] / ci_calls, ci_sum[1] / ci_calls, ci_sum[2] / ci_calls,
               ci_sum[3] / ci_calls);
  memset(ci_sum, 0, sizeof(ci_sum));
  ci_calls = 0;
  memset(sum, 0, sizeof(sum));
  memset(calls, 0, sizeof(calls));
  last_report = t4;
}

/* 1 when the 3.19 code ran this frame (the caller skips the retained
 * PM_Weapon), 0 to keep the retained path */
int BG_WeaponFrame(struct pmove_t *pm, struct pml_t *pml) {
  static cvar_t *gt, *mn;
  unsigned long long prof_t0, prof_t1, prof_t2, prof_t3;
  pm319_ps_t *ps;
  int client;
  unsigned seq_before;

  register_bridge_commands();
  if (!pm || !pm->ps)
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
                               * the snapshot builder, before the first
                               * player acts) */
  ps = &ps319[client];
  if (!started[client])
    init_client_ps319(client, ps);

  prof_t0 = Sys_MicrosecondsLong();
  copy_in(pm, ps);
  fix_engine_anim_type(pm->ps->weapon);
  fix_engine_anim_type((unsigned)pm->ps->offHandIndex);
  update_dual_active(ps);

  prof_t1 = Sys_MicrosecondsLong();
  memset(&pm319, 0, sizeof(pm319));
  pm319.ps = ps;
  prepare_pm319_cmds(pm, client, ps);
  pm319.handler = (uint8_t)pm->handler;
  memset(&pml319, 0, sizeof(pml319));
  memcpy(&pml319, pml,
         sizeof(*pml) < sizeof(pml319) ? sizeof(*pml) : sizeof(pml319));
  BG_WeaponSetTime(pm->cmd.serverTime);
  if (!gt)
    gt = Cvar_FindVar("g_gametype");
  if (!mn)
    mn = Cvar_FindVar("mapname");
  BG_WeaponSetGameMode(gt ? gt->string : "", mn ? mn->string : "");

  seq_before = ps->eventSequence & 0xFFu;
  prof_t2 = Sys_MicrosecondsLong();
  if (!BG_WeaponExecute(&pm319, &pml319)) {
    static int last;
    if (pm->cmd.serverTime - last > 2000) {
      last = pm->cmd.serverTime;
      Com_Printf(CON_CHANNEL_SERVER, "3.19 PM_Weapon client %d: %s\n", client,
                 BG_WeaponError());
    }
    return 0;
  }
  prof_t3 = Sys_MicrosecondsLong();
  sway_clock(ps, pml319.msec, pm->cmd.serverTime);
  copy_out(pm, ps, seq_before);
  engine_baseline(pm->ps); /* the engine after our write-back: next frame's
                            * delta baseline */
  history_record(client, pm->ps->commandTime, ps->raw);
  trace_hold_breath(pm, client, ps);
  trace_movement(pm, client, ps);
  record_bridge_profile(client, prof_t0, prof_t1, prof_t2, prof_t3);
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
  unsigned best = HISTORY_SLOTS, oldest = HISTORY_SLOTS;
  if (client < 0 || client >= MAX_CLIENTS ||
      !(h = history[client]) || !h->count)
    return NULL;
  for (unsigned k = 0; k < h->count; ++k) {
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
  if (client < 0 || client >= MAX_CLIENTS ||
      !started[client])
    return NULL;
  return ps319[client].raw;
}

void BG_WeaponReset(int client) {
  if (client >= 0 && client < MAX_CLIENTS) {
    started[client] = 0;
    engine_last_valid[client] = 0;
    spawn_await_ack[client] = is_human_client(client) ? 1 : 0;
    spawn_reliable_seq[client] = 0;
    /* the server time of this spawn: the snapshot that carries it has this
     * serverTime (svs.time), which is what the client's respawn handler stores
     * at ps+14116 (see PS319_RESPAWN_TIME) */
    respawn_time[client] = svs.time;
  }
}
