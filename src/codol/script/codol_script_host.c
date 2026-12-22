/* Host entry points for the shipped zarena test package. SPDX-License-Identifier: AGPL-3.0-or-later
 *
 * The package's gametypes/ol_island_waves.gsc and ol_island_bosses.gsc call
 * campaignwaves / validationroster / beachwave / beachspecial / playbossidle as
 * bare functions. GSC resolves a bare call only against the file's own
 * functions and the engine builtins -- never another script's globals -- so
 * these must be builtins, and they record the package's schedule here.
 * _zarena_host.gsc reads it back through the codol_host_* accessors, which
 * keeps the package files the single source of truth: replacing them retunes
 * the server without touching the host layer.
 *
 * The schedule is fixed-size and static: it is written once while the package
 * loads, then only read, so neither the recorders nor the accessors allocate. */
#include "codol_script_host.h"
#include "codol_script_dmz.h"
#include "scr_vm_functions.h"
#include "server.h"
#include <stdio.h>
#include <string.h>

extern const char *Com_SurfaceTypeToName(int surface);
/* codol_actor_lifecycle.h is C++-only (its declarations are inside an
 * extern "C" block without a __cplusplus guard), so the C caller spells the one
 * C-linkage entry it needs. */
extern int CODOL_ActorClearCorpses(void);

#define CODOL_HOST_WAVES 64
#define CODOL_HOST_SPECIALS 128
#define CODOL_HOST_BOSS_IDLES 8
#define CODOL_HOST_SPECIES 32
#define CODOL_HOST_KIND 32
#define CODOL_HOST_ANIM 64

typedef struct {
  int count;
  int interval;
  int health;
} codol_host_wave_t;

typedef struct {
  int wave;
  char species[CODOL_HOST_SPECIES];
} codol_host_special_t;

typedef struct {
  char kind[CODOL_HOST_KIND];
  char anim[CODOL_HOST_ANIM];
} codol_host_boss_t;

static struct {
  int total;
  unsigned waves;
  codol_host_wave_t wave[CODOL_HOST_WAVES];
  unsigned specials;
  codol_host_special_t special[CODOL_HOST_SPECIALS];
  unsigned bosses;
  codol_host_boss_t boss[CODOL_HOST_BOSS_IDLES];
} host;

static void host_reset(void) { memset(&host, 0, sizeof(host)); }

/* campaignwaves( total ): the first call of the package's configure(), so it
 * also clears the schedule a previous match left behind. */
void CODOL_Scr_HostCampaignWaves(void) {
  int total;
  if (Scr_GetNumParam() != 1) {
    Scr_Error("Usage: campaignwaves( <total waves> )");
    return;
  }
  total = Scr_GetInt(0);
  host_reset();
  host.total = total > 0 ? total : 0;
}

/* validationroster(): a declaration with no arguments and no data this server
 * consumes. Recorded by the package load succeeding, not by any state. */
void CODOL_Scr_HostValidationRoster(void) {
  if (Scr_GetNumParam() != 0) {
    Scr_Error("Usage: validationroster()");
    return;
  }
}

/* beachwave( count, interval_seconds, health ): one campaign-wave row, in
 * declaration order. */
void CODOL_Scr_HostBeachWave(void) {
  codol_host_wave_t *row;
  if (Scr_GetNumParam() != 3) {
    Scr_Error("Usage: beachwave( <count>, <interval_seconds>, <health> )");
    return;
  }
  if (host.waves >= CODOL_HOST_WAVES) {
    Scr_Error("beachwave: too many wave rows");
    return;
  }
  row = &host.wave[host.waves];
  row->count = Scr_GetInt(0);
  row->interval = Scr_GetInt(1);
  row->health = Scr_GetInt(2);
  ++host.waves;
}

/* beachspecial( wave, species ): one elite declaration for a 1-based wave. */
void CODOL_Scr_HostBeachSpecial(void) {
  const char *species;
  codol_host_special_t *row;
  if (Scr_GetNumParam() != 2) {
    Scr_Error("Usage: beachspecial( <wave>, <species> )");
    return;
  }
  if (host.specials >= CODOL_HOST_SPECIALS) {
    Scr_Error("beachspecial: too many special rows");
    return;
  }
  species = Scr_GetString(1);
  row = &host.special[host.specials];
  row->wave = Scr_GetInt(0);
  snprintf(row->species, sizeof(row->species), "%s", species ? species : "");
  ++host.specials;
}

/* playbossidle( kind, anim ): one authored boss idle. opening() runs once per
 * match after configure() cleared the schedule. */
void CODOL_Scr_HostPlayBossIdle(void) {
  const char *kind, *anim;
  codol_host_boss_t *row;
  if (Scr_GetNumParam() != 2) {
    Scr_Error("Usage: playbossidle( <kind>, <anim> )");
    return;
  }
  if (host.bosses >= CODOL_HOST_BOSS_IDLES) {
    Scr_Error("playbossidle: too many boss idles");
    return;
  }
  kind = Scr_GetString(0);
  anim = Scr_GetString(1);
  row = &host.boss[host.bosses];
  snprintf(row->kind, sizeof(row->kind), "%s", kind ? kind : "");
  snprintf(row->anim, sizeof(row->anim), "%s", anim ? anim : "");
  ++host.bosses;
}

/* codol_host_wave_total(): the campaignwaves() total. */
void CODOL_Scr_HostWaveTotal(void) {
  if (Scr_GetNumParam() != 0) {
    Scr_Error("Usage: codol_host_wave_total()");
    return;
  }
  Scr_AddInt(host.total);
}

static int host_wave_index(int wave) { return wave >= 1 && (unsigned)wave <= host.waves ? wave - 1 : -1; }

/* codol_host_wave_count/interval/health( wave ): one 1-based wave row, or 0. */
void CODOL_Scr_HostWaveCount(void) {
  int index;
  if (Scr_GetNumParam() != 1) {
    Scr_Error("Usage: codol_host_wave_count( <wave> )");
    return;
  }
  index = host_wave_index(Scr_GetInt(0));
  Scr_AddInt(index >= 0 ? host.wave[index].count : 0);
}

void CODOL_Scr_HostWaveInterval(void) {
  int index;
  if (Scr_GetNumParam() != 1) {
    Scr_Error("Usage: codol_host_wave_interval( <wave> )");
    return;
  }
  index = host_wave_index(Scr_GetInt(0));
  Scr_AddInt(index >= 0 ? host.wave[index].interval : 0);
}

void CODOL_Scr_HostWaveHealth(void) {
  int index;
  if (Scr_GetNumParam() != 1) {
    Scr_Error("Usage: codol_host_wave_health( <wave> )");
    return;
  }
  index = host_wave_index(Scr_GetInt(0));
  Scr_AddInt(index >= 0 ? host.wave[index].health : 0);
}

/* codol_host_special_count( wave ): how many beachspecial() rows name it. */
void CODOL_Scr_HostSpecialCount(void) {
  unsigned i;
  int wave, count = 0;
  if (Scr_GetNumParam() != 1) {
    Scr_Error("Usage: codol_host_special_count( <wave> )");
    return;
  }
  wave = Scr_GetInt(0);
  for (i = 0; i < host.specials; ++i)
    if (host.special[i].wave == wave) ++count;
  Scr_AddInt(count);
}

/* codol_host_special_species( wave, index ): the index-th species declared
 * for that wave, in declaration order. */
void CODOL_Scr_HostSpecialSpecies(void) {
  unsigned i;
  int wave, index, seen = 0;
  if (Scr_GetNumParam() != 2) {
    Scr_Error("Usage: codol_host_special_species( <wave>, <index> )");
    return;
  }
  wave = Scr_GetInt(0);
  index = Scr_GetInt(1);
  for (i = 0; i < host.specials; ++i) {
    if (host.special[i].wave != wave) continue;
    if (seen++ == index) {
      Scr_AddString(host.special[i].species);
      return;
    }
  }
  Scr_AddString("");
}

void CODOL_Scr_HostBossIdleCount(void) {
  if (Scr_GetNumParam() != 0) {
    Scr_Error("Usage: codol_host_bossidle_count()");
    return;
  }
  Scr_AddInt((int)host.bosses);
}

void CODOL_Scr_HostBossIdleKind(void) {
  int index;
  if (Scr_GetNumParam() != 1) {
    Scr_Error("Usage: codol_host_bossidle_kind( <index> )");
    return;
  }
  index = Scr_GetInt(0);
  Scr_AddString(index >= 0 && (unsigned)index < host.bosses ? host.boss[index].kind : "");
}

void CODOL_Scr_HostBossIdleAnim(void) {
  int index;
  if (Scr_GetNumParam() != 1) {
    Scr_Error("Usage: codol_host_bossidle_anim( <index> )");
    return;
  }
  index = Scr_GetInt(0);
  Scr_AddString(index >= 0 && (unsigned)index < host.bosses ? host.boss[index].anim : "");
}

/* --- the rest of the zarena host surface ------------------------------- */

/* codol_gbkText( index ): the HUD strings the zarena scripts draw with
 * setText. This client renders HUD text from GBK bytes while the script tree is
 * UTF-8, so the text is kept here already encoded for the client. The strings
 * are the ones documented at their call sites: 1 the gambler roll title
 * (ZARENA_GAMBLER_ACTIVATED, _zarena_gambler.gsc:403), 2 the capture meter
 * ("占领中", _zarena_events.gsc:923), 5..7 the three cannon-capture subtitles
 * ("N号炮台占领成功！", _zarena_events.gsc:1000). */
static const char *host_gbk_text(int index) {
  switch (index) {
    case 1: /* 赌徒技能启动！ */
      return "\xb6" "\xc4" "\xcd" "\xbd" "\xbc" "\xbc" "\xc4" "\xdc" "\xc6" "\xf4" "\xb6" "\xaf" "\xa3" "\xa1";
    case 2: /* 占领中 */
      return "\xd5" "\xbc" "\xc1" "\xec" "\xd6" "\xd0";
    case 5: /* 一号炮台占领成功！ */
      return "\xd2" "\xbb" "\xba" "\xc5" "\xc5" "\xda" "\xcc" "\xa8" "\xd5" "\xbc" "\xc1" "\xec" "\xb3" "\xc9" "\xb9" "\xa6" "\xa3" "\xa1";
    case 6: /* 二号炮台占领成功！ */
      return "\xb6" "\xfe" "\xba" "\xc5" "\xc5" "\xda" "\xcc" "\xa8" "\xd5" "\xbc" "\xc1" "\xec" "\xb3" "\xc9" "\xb9" "\xa6" "\xa3" "\xa1";
    case 7: /* 三号炮台占领成功！ */
      return "\xc8" "\xfd" "\xba" "\xc5" "\xc5" "\xda" "\xcc" "\xa8" "\xd5" "\xbc" "\xc1" "\xec" "\xb3" "\xc9" "\xb9" "\xa6" "\xa3" "\xa1";
    default:
      return "";
  }
}
void CODOL_Scr_HostGbkText(void) {
  if (Scr_GetNumParam() != 1) {
    Scr_Error("Usage: codol_gbkText( <index> )");
    return;
  }
  Scr_AddString(host_gbk_text(Scr_GetInt(0)));
}

/* codol_getActorWeaponRecipe( base ): the composed default-parts name a zarena
 * actor is given. The default-parts composer is not wired for actors yet, so
 * this reports the base name unchanged; the callers treat `recipe == base` as
 * "no composed recipe" and skip the gun rather than precache a bare body. */
void CODOL_Scr_HostActorWeaponRecipe(void) {
  if (Scr_GetNumParam() != 1) {
    Scr_Error("Usage: codol_getActorWeaponRecipe( <base weapon> )");
    return;
  }
  Scr_AddString(Scr_GetString(0));
}

/* codol_groundMaterial( origin ): the surface under a point, the same trace
 * bulletTrace() uses. za_island's wet/sand checks branch on the returned
 * material name. */
void CODOL_Scr_HostGroundMaterial(void) {
  vec3_t origin, start, end, mins = {0, 0, 0}, maxs = {0, 0, 0};
  trace_t trace;
  if (Scr_GetNumParam() != 1) {
    Scr_Error("Usage: codol_groundMaterial( <origin> )");
    return;
  }
  Scr_GetVector(0, origin);
  start[0] = origin[0]; start[1] = origin[1]; start[2] = origin[2] + 4.0f;
  end[0] = origin[0]; end[1] = origin[1]; end[2] = origin[2] - 32.0f;
  memset(&trace, 0, sizeof(trace));
  /* 0x2800000 is the solid/player-clip mask the RC placement trace uses for
   * the same world query. */
  G_TraceCapsule(&trace, start, mins, maxs, end, ENTITYNUM_NONE, 0x2800000);
  Scr_AddString(trace.fraction < 1.0f ? Com_SurfaceTypeToName((trace.sflags >> 20) & 31) : "none");
}

/* codol_navnode( origin, radius ): a random authored nav node near a point.
 * za_island ships no waypoint CSV ("CoDOL waypoint graph: 0 nodes"), so this
 * reports undefined and the caller's draw loop stops instead of inventing a
 * coordinate off the map. */
void CODOL_Scr_HostNavNode(void) {
  if (Scr_GetNumParam() != 2) {
    Scr_Error("Usage: codol_navnode( <origin>, <radius> )");
    return;
  }
  Scr_AddUndefined();
}

/* codol_clearActorCorpses(): retire the actor corpses this match has left. */
void CODOL_Scr_HostClearActorCorpses(void) {
  Scr_AddInt(CODOL_ActorClearCorpses());
}

/* The gold chest is a durable-inventory operation, not a script-local one. The
 * key-kind check and the outcome latch below are match-local: they answer the
 * same operation idempotently so a retry never debits twice, and the payout
 * itself stays with the chest method. */
static struct {
  int wave, chest, accepted;
} host_gold_chest;

void CODOL_Scr_HostGoldChestStatus(void) {
  int kind;
  if (Scr_GetNumParam() != 3) {
    Scr_Error("Usage: codol_zarenaGoldChestStatus( <wave>, <chest>, <kind> )");
    return;
  }
  kind = Scr_GetInt(2);
  Scr_AddInt(kind >= 0 && kind <= 1 ? 1 : 0);
}

void CODOL_Scr_HostGoldChestOutcome(void) {
  int wave, chest, outcome;
  if (Scr_GetNumParam() != 3) {
    Scr_Error("Usage: codol_zarenaGoldChestOutcome( <wave>, <chest>, <outcome> )");
    return;
  }
  wave = Scr_GetInt(0);
  chest = Scr_GetInt(1);
  outcome = Scr_GetInt(2);
  if (outcome == 1) {
    if (host_gold_chest.accepted && host_gold_chest.wave == wave &&
        host_gold_chest.chest == chest) {
      Scr_AddInt(0); /* already paid for this operation */
      return;
    }
    host_gold_chest.wave = wave;
    host_gold_chest.chest = chest;
    host_gold_chest.accepted = 1;
    Scr_AddInt(1);
    return;
  }
  if (outcome == 2) {
    if (host_gold_chest.wave == wave && host_gold_chest.chest == chest)
      host_gold_chest.accepted = 0;
    Scr_AddInt(1);
    return;
  }
  Scr_AddInt(0);
}

/* Entity methods the zarena scripts call. The ones with no engine authority
 * answer the value their callers already treat as "feature unavailable" (an
 * empty weapon name, 0 for "not applied"/"not fired", 1 for an accepted
 * capability), so a missing feature degrades instead of throwing. */
void CODOL_Scr_HostAbsorbArmor(scr_entref_t ref) {
  (void)ref;
  if (Scr_GetNumParam() != 1) {
    Scr_Error("Usage: <player> codol_absorbarmor( <damage> )");
    return;
  }
  Scr_AddInt(Scr_GetInt(0)); /* no armor bank in this build */
}

void CODOL_Scr_HostActorHullTrace(scr_entref_t ref) {
  (void)ref;
  if (Scr_GetNumParam() != 2) {
    Scr_Error("Usage: <actor> codol_actorHullTrace( <from>, <to> )");
    return;
  }
  Scr_MakeArray(); /* no actor hull trace policy yet: callers read absent keys */
}

void CODOL_Scr_HostApplyLoadoutMelee(scr_entref_t ref) {
  (void)ref;
  if (Scr_GetNumParam() != 1) {
    Scr_Error("Usage: <player> codol_applyLoadoutMelee( <class_index> )");
    return;
  }
}

void CODOL_Scr_HostApplyLoadoutSword(scr_entref_t ref) {
  (void)ref;
  if (Scr_GetNumParam() != 1) {
    Scr_Error("Usage: <player> codol_applyLoadoutSword( <class_index> )");
    return;
  }
  Scr_AddInt(0); /* no sword profile field in this build */
}

void CODOL_Scr_HostCameraQuake(scr_entref_t ref) {
  (void)ref;
  if (Scr_GetNumParam() != 2) {
    Scr_Error("Usage: <player> codol_cameraQuake( <intensity>, <duration> )");
    return;
  }
}

void CODOL_Scr_HostClearLoadoutSword(scr_entref_t ref) {
  (void)ref;
  if (Scr_GetNumParam() != 0) {
    Scr_Error("Usage: <player> codol_clearLoadoutSword()");
    return;
  }
}

void CODOL_Scr_HostGetLoadoutSwordWeapon(scr_entref_t ref) {
  (void)ref;
  if (Scr_GetNumParam() != 1) {
    Scr_Error("Usage: <player> codol_getLoadoutSwordWeapon( <slot> )");
    return;
  }
  Scr_AddString("none");
}

void CODOL_Scr_HostGetLoadoutWeaponGroup(scr_entref_t ref) {
  (void)ref;
  if (Scr_GetNumParam() != 2) {
    Scr_Error("Usage: <player> codol_getLoadoutWeaponGroup( <slot>, <group> )");
    return;
  }
  Scr_AddString("");
}

void CODOL_Scr_HostGetOwnedMeleeWeapon(scr_entref_t ref) {
  (void)ref;
  if (Scr_GetNumParam() != 0) {
    Scr_Error("Usage: <player> codol_getOwnedMeleeWeapon()");
    return;
  }
  Scr_AddString("none");
}

void CODOL_Scr_HostGetArmor(scr_entref_t ref) {
  if (Scr_GetNumParam() != 0) {
    Scr_Error("Usage: <player> codol_getarmor()");
    return;
  }
  if (ref.classnum || ref.entnum >= MAX_CLIENTS || !g_entities[ref.entnum].client) {
    Scr_AddInt(0);
    return;
  }
  Scr_AddInt(CODOL_DmzGetArmor((int)ref.entnum));
}

void CODOL_Scr_HostSetCarriedKnife(scr_entref_t ref) {
  (void)ref;
  if (Scr_GetNumParam() != 1) {
    Scr_Error("Usage: <player> codol_setCarriedKnife( <weapon> )");
    return;
  }
}

void CODOL_Scr_HostSetArmor(scr_entref_t ref) {
  if (Scr_GetNumParam() != 1) {
    Scr_Error("Usage: <player> codol_setarmor( <amount> )");
    return;
  }
  if (ref.classnum || ref.entnum >= MAX_CLIENTS || !g_entities[ref.entnum].client)
    return;
  CODOL_DmzSetArmor((int)ref.entnum, Scr_GetInt(0));
}

void CODOL_Scr_HostBuggerMissile(scr_entref_t ref) {
  (void)ref;
  if (Scr_GetNumParam() != 3) {
    Scr_Error("Usage: <actor> codol_zarenaBuggerMissile( <start>, <end>, <target> )");
    return;
  }
  Scr_AddInt(0); /* no missile policy: the animscript keeps its fallback */
}

void CODOL_Scr_HostGoldChest(scr_entref_t ref) {
  (void)ref;
  if (Scr_GetNumParam() != 4) {
    Scr_Error("Usage: <player> codol_zarenaGoldChest( <wave>, <chest>, <open>, <kind> )");
    return;
  }
  Scr_AddInt(1); /* accepted; the outcome latch owns the idempotent reply */
}

void CODOL_Scr_HostQuad(scr_entref_t ref) {
  (void)ref;
  if (Scr_GetNumParam() != 1) {
    Scr_Error("Usage: <player> codol_zarenaQuad( <enable> )");
    return;
  }
  Scr_AddInt(1); /* the caller treats 1 as accepted */
}

void CODOL_Scr_HostSplashReceived(scr_entref_t ref) {
  (void)ref;
  if (Scr_GetNumParam() != 1) {
    Scr_Error("Usage: <player> codol_zarenaSplashReceived( <region> )");
    return;
  }
  Scr_AddInt(1); /* no client receipt channel to wait on; do not stall the camera */
}

void CODOL_Scr_HostVisualOwner(scr_entref_t ref) {
  (void)ref;
  if (Scr_GetNumParam() != 1) {
    Scr_Error("Usage: <prop> codol_zarenaVisualOwner( <actor> )");
    return;
  }
  Scr_AddInt(1);
}

void CODOL_Scr_HostVisualReady(scr_entref_t ref) {
  (void)ref;
  if (Scr_GetNumParam() != 1) {
    Scr_Error("Usage: <prop> codol_zarenaVisualReady( <actor> )");
    return;
  }
  Scr_AddInt(1);
}

void CODOL_Scr_HostDogFireball(scr_entref_t ref) {
  (void)ref;
  if (Scr_GetNumParam() != 2) {
    Scr_Error("Usage: <actor> codol_zarenadogfireball( <start>, <end> )");
    return;
  }
  Scr_AddInt(0); /* no dog fireball projectile: the animscript skips its FX */
}

/* <player> setzarenaskill( id, slot [, preview] ): the seven-slot skill block
 * the client's HudZombieArena reads from playerState+0x38E0 (14560..14615).
 * Published on pre-objective gate 1 in codol_319_snapshot.c. */
#define CODOL_HOST_SKILL_SLOTS 7
static short host_skills[MAX_GENTITIES][CODOL_HOST_SKILL_SLOTS];
void CODOL_Scr_HostSetZarenaSkill(scr_entref_t ref) {
  int id, slot;
  if (Scr_GetNumParam() < 2 || Scr_GetNumParam() > 3) {
    Scr_Error("Usage: <player> setzarenaskill( <id>, <slot> [, <preview>] )");
    return;
  }
  if (ref.entnum < 0 || ref.entnum >= MAX_GENTITIES) {
    Scr_Error("setzarenaskill: entity out of range");
    return;
  }
  slot = Scr_GetInt(1);
  if (slot < 0 || slot >= CODOL_HOST_SKILL_SLOTS) {
    Scr_ParamError(1, "skill slot must be 0..6");
    return;
  }
  id = Scr_GetInt(0);
  host_skills[ref.entnum][slot] = (short)(id < 0 ? 0 : id > 32767 ? 32767 : id);
}

int CODOL_HostGetZarenaSkills(int entnum, short out[CODOL_HOST_SKILL_SLOTS]) {
  int i, any = 0;
  if (!out || entnum < 0 || entnum >= MAX_GENTITIES)
    return 0;
  for (i = 0; i < CODOL_HOST_SKILL_SLOTS; ++i) {
    out[i] = host_skills[entnum][i];
    if (out[i])
      any = 1;
  }
  return any;
}

/* <player> setbatteryenergy( <units> ): the script's zombieenergy (1% of one battery = unit/100,
 * unit = int(battery_multiplier * 1000)). Published as 3.19 client entry field 1, which the
 * client copies to clientinfo+0xA4 for the Zombie Siege energy HUD. */
static uint32_t host_battery_energy[MAX_GENTITIES];
void CODOL_Scr_HostSetBatteryEnergy(scr_entref_t ref) {
  int value;
  if (Scr_GetNumParam() != 1) {
    Scr_Error("Usage: <player> setbatteryenergy( <units> )");
    return;
  }
  if (ref.entnum < 0 || ref.entnum >= MAX_GENTITIES) {
    Scr_Error("setbatteryenergy: entity out of range");
    return;
  }
  value = Scr_GetInt(0);
  if (value < 0)
    value = 0;
  host_battery_energy[ref.entnum] = (uint32_t)value;
}

uint32_t CODOL_HostGetBatteryEnergy(int entnum) {
  if (entnum < 0 || entnum >= MAX_GENTITIES)
    return 0;
  return host_battery_energy[entnum];
}
