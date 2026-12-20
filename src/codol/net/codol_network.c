/* SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_network.h"
#include "cmd.h"
#include "codol_admission.h"
#include "codol_atomic_file.h"
#include "codol_build_profile.h"
#include "codol_crypto.h"
#include "codol_debug_spec.h"
#include "codol_handshake.h"
#include "codol_paths.h"
#include "qcommon.h"
#include "qcommon_io.h"
#include "server.h"
#include "sys_main.h"
#include <stdio.h>
#include <string.h>
#define PEERS 64
#define DATAGRAM 65507
/* The debug build is the bug-reporting build: weapon/player traces start on so
 * a report leaves the state transitions in qconsole.log without anyone having
 * to reproduce it under a debugger. They stay cvars and can be turned off. */
#ifdef CODOL_DEBUG_BUILD
#define CODOL_TRACE_DEFAULT 1
#define CODOL_TRACE_VERBOSE_DEFAULT 2
#else
#define CODOL_TRACE_DEFAULT 0
#define CODOL_TRACE_VERBOSE_DEFAULT 0
#endif
#pragma pack(push, 8)
typedef struct {
  netadr_t address;
  codol_handshake_t handshake;
  uint32_t touched;
  uint32_t send_reserved;
  int used;
  int rejected; /* DATA records no key opened since the handshake */
} peer_t;
#pragma pack(pop)
static peer_t peers[PEERS];
static cvar_t *key_path, *session_id, *match_key_cvar, *join_password;
static char configured_path[1024], configured_id[17];
static int sessions_loaded;
static uint32_t sessions_saved_at;
static int session_write_warned;
/* C1 1.1.1.13 interoperability key used by alpha0022/dtls_crypto.py.  C1 has
 * intermittently derived a different DATA key from otherwise valid randomized
 * COOKIE_ACK public keys: the tag and live-observed lobby security key match,
 * but every record MAC fails from counter 1.  The reference scalar has been
 * exercised by the Python server and keeps ECDH_X reproducible across native
 * restarts, which also makes cached-association recovery deterministic. */
static const byte reference_private_key[28] = {
    1,  2,  3,  4,  5,  6,  7,  8,  9,  10, 11, 12, 13, 14,
    15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28};
static void erase(void *ptr, size_t n) {
  volatile byte *p = ptr;
  while (n--)
    *p++ = 0;
}
static int save_sessions(void);
void CODOL_NetworkReset(void) {
  save_sessions();
  erase(peers, sizeof(peers));
  sessions_loaded = 0;
}
void CODOL_NetworkInit(void) {
  char key_default[MAX_OSPATH];
  CODOL_SpecInit();
  key_path = Cvar_RegisterString(
      "codol_securityKeyPath",
      CODOL_DefaultSecurityKeyPath(key_default, sizeof(key_default)), 0,
      "Native bdDTLS session-key file (exactly 16 "
      "bytes); empty enables plaintext diagnostics");
  session_id = Cvar_RegisterString(
      "codol_securityId", "4600000000000000", 0,
      "Trusted lobby bdDTLS security ID as 16 hexadecimal digits");
  match_key_cvar = Cvar_RegisterString(
      "r1_matchKey", "auto", 0,
      "Session key this server hands to joining players (getmatchkey): auto = "
      "random per run, "
      "32 hex digits = that key, off = only codol_securityKeyPath");
  join_password =
      Cvar_RegisterString("r1_joinPassword", "", 0,
                          "Password a player's backend must send with "
                          "getmatchkey; empty = anyone may join");
  {
    const cvar_t *profile = Cvar_RegisterString(
        "codol_buildProfile", "3.19.26.22", 0,
        "Active modern CoDOL build profile (default 3.19.26.22)");
    if (profile && profile->string && profile->string[0])
      CODOL_SelectBuildProfile(profile->string);
  }
  CODOL_DtlsSetQa(
      Cvar_RegisterBool("codol_dtlsQa",
                        CODOL_ActiveBuildProfile()->dtls_modern ? qtrue
                                                                : qfalse,
                        0,
                        "1 = modern CoDOL bdDTLS DATA records (SHA1 key, "
                        "AES-128-CTR; default on 3.19); 0 = legacy 1.1.1.13")
          ->boolean);
  Cvar_RegisterBool("codol_qaGamestateProbe", qtrue, 0,
                    "1 = modern CoDOL gamestate path (default on 3.19); "
                    "0 = legacy 1.1.1.13");
  Cvar_RegisterBool("codol_qaSnapshotProbe", qtrue, 0,
                    "1 = modern CoDOL snapshot path (default on 3.19); "
                    "0 = legacy 1.1.1.13");
  Cvar_RegisterInt("codol_qaChatMode", 1, 0, 2, 0,
                   "Chat lines to QA clients: 0 dropped, 1 as game messages "
                   "(drawn by the QA HUD), 2 as V/W chat lines");
  Cvar_RegisterInt("codol_qaDeltaEntities",
                   CODOL_ActiveBuildProfile()->dtls_modern ? 1 : 0, 0, 2, 0,
                   "QA snapshots: 1 sends the entity list as a delta from the "
                   "client's last acknowledged snapshot, 2 also traces every "
                   "field to qa_delta_trace.log; 0 whole every time");
  /* Read by name on every snapshot, entity or move; registered so they exist (0
   * = their behaviour when unset) and the readers can keep the pointer instead
   * of a lookup each time. */
  Cvar_RegisterInt("codol_qaNoBrushModels", 0, 0, 1, 0,
                   "QA snapshots: 1 leaves brush-model entities out");
  Cvar_RegisterInt("codol_qaHud", 1, 0, 2, 0,
                   "QA HUD elements: 0 none, 1 all, 2 material elements only");
  Cvar_RegisterInt("codol_qaEntityTypes", 1, 0, 255, 0,
                   "QA snapshots: 1 sends entity types the client knows");
  Cvar_RegisterInt("codol_qaDumpMore", 0, 0, 0x7fffffff, 0,
                   "With codol_qaDumpSnapshots: dump this many more messages");
  Cvar_RegisterInt(
      "codol_qaResendGamestate", 1, 0, 0x7fffffff, 0,
      "Resend the gamestate when a CoDOL client reports its map "
      "load finished; required to complete a map change (0 = off)");
  Cvar_RegisterInt("codol_traceUsercmdBase", 0, 0, 2, 0,
                   "Trace usercmds: 1 per command, 2 also per pmove substep");
  Cvar_RegisterInt("codol_qaKillcamState", 0, 0, 1, 0,
                   "Killcam visual state: 1 sends deltaTime and killCamEntity so "
                   "the client enters its killcam HUD/card/fullscreen postprocess "
                   "(the fullscreen material currently renders as a foggy wash "
                   "that lingers after respawn); 0 keeps the archived killcam "
                   "camera without that visual lifecycle");
  Cvar_RegisterString("codol_qaTypesPath", "", 0,
                      "Exact initialized QA csTypes file (7058 bytes), "
                      "required by QA gamestate probe");
  Cvar_RegisterString(
      "codol_qaConstChecksum", "2426699851", 0,
      "Explicit decimal QA constant checksum; empty means unset");
  Cvar_RegisterString("codol_qaComposeWeapons", "all", 0,
                      "Composed weapons to publish ('all' or space-separated ids)");
  Cvar_RegisterString("codol_qaDefaultArms", "fja_redsnake_ss_f_vmchar", 0,
                      "Fallback first-person arms model name");
  Cvar_RegisterString("codol_qaAppearance", "1 0 0 1 1 71 54 1 0 0 0 0 0 0", 0,
                      "Fallback player/bot appearance slot vector");
  Cvar_RegisterString("codol_qaConfigstringsPath", "", 0,
                      "QA map configstring bank, one 'index<TAB>value' line "
                      "per non-empty slot. "
                      "Replaces the four-slot gamestate probe; a bad bank "
                      "fails the gamestate closed");
  Cvar_RegisterString(
      "codol_qaNcsPath", "", 0,
      "QA net-const configstrings (index<TAB>category<TAB>name) dumped from a "
      "running QA client; "
      "drives the C1 -> QA configstring translation");
  {
    extern void SV_319DumpModels_f(void);
    Cmd_AddCommand("codol_319models", SV_319DumpModels_f);
  }
  {
    extern void SV_319DumpActors_f(void);
    Cmd_AddCommand("codol_319actors", SV_319DumpActors_f);
  }
  {
    extern void SV_319DumpScriptModels_f(void);
    Cmd_AddCommand("codol_scriptmodels", SV_319DumpScriptModels_f);
  }
  Cvar_RegisterInt(
      "codol_319TraceActors", 0, 0, 1, 0,
      "3.19 clients: 1 logs how many actor compositions each snapshot carries");
  Cvar_RegisterString(
      "codol_319CategoryTables", "", 0,
      "directory of per-map 3.19 table sets for coop / zm matches "
      "(<dir>/<map>/r1-mod_cstypes319.bin and the "
      "r1-mod_*319 files beside it, tools/r319/gen_ncs319_category.py); empty "
      "keeps codol_319TypesPath");
  Cvar_RegisterString(
      "codol_319Arms", "fja_redsnake_ss_f_vmchar", 0,
      "3.19 clients: the first-person arms model (a jacket *_vmchar); a name "
      "3.19 does not hold is sent in model slot 1023");
  Cvar_RegisterInt("codol_319WeaponAnims", 1, 0, 1, 0,
                   "3.19 clients: 0 leaves the weapon timing and animation "
                   "player-state fields out (the client predicts them)");
  Cvar_RegisterInt("codol_319TraceAnims", CODOL_TRACE_DEFAULT, 0, 1, 0,
                   "3.19 clients: 1 logs the weapon animation slots sent");
  Cvar_RegisterInt("codol_319TraceCorpses", 0, 0, 1, 0,
                   "3.19 clients: 1 logs the fields of every dead actor entity "
                   "(design aid for sending corpses)");
  Cvar_RegisterInt(
      "codol_319ActorAnims", 1, 0, 1, 0,
      "3.19 clients: 1 sends the actor (zombie) animation commands (verified "
      "against retail 3.19 oracle_319); 0 disables");
  Cvar_RegisterInt("codol_319TracePmWeapon", CODOL_TRACE_DEFAULT, 0, 1, 0,
                   "1 logs each change of a client's 3.19 weapon / state / "
                   "buttons and every event 3.19's PM_Weapon queues");
  Cvar_RegisterInt("codol_319TraceTorso", CODOL_TRACE_DEFAULT, 0, 1, 0,
                   "1 logs the body (torso/legs) animation chosen for each "
                   "3.19 weapon event and entity-update change");
  Cvar_RegisterInt(
      "bg_weaponDispatch", 0, 0, 1, 0,
      "Weapon dispatcher: 0 = 3.19's own PM_Weapon (retail, default), 1 = the "
      "retained IW3 weapon code (developer debug)");
  Cvar_RegisterInt("bg_weaponTraceAds", CODOL_TRACE_VERBOSE_DEFAULT, 0, 2, 0,
                   "3.19 weapon dispatcher: 1 logs ADS/reload transitions, 2 "
                   "also the per-100-command spread trace");
  Cvar_RegisterInt("bg_weaponAnimEvents", 1, 0, 1, 0,
                   "3.19 weapon dispatcher: 0 plays no third-person body "
                   "animation for the 3.19 weapon events");
  Cvar_RegisterString(
      "bg_weaponDefPath", "", 0,
      "the 3.19 client's net-const configstring types (r1-mod_cstypes319.bin); "
      "the r1-mod_*319 weapon files are read beside it");
  /* Hidden one-release aliases for the vendor-prefixed glue names. */
  Cvar_RegisterInt("codol_319TraceAds", CODOL_TRACE_VERBOSE_DEFAULT, 0, 2, 0,
                   "alias of bg_weaponTraceAds");
  Cvar_RegisterInt("codol_319AnimEvents", 1, 0, 1, 0,
                   "alias of bg_weaponAnimEvents");
  Cvar_RegisterString("codol_319TypesPath", "", 0, "alias of bg_weaponDefPath");
  Cvar_RegisterString(
      "codol_319AnimsPath", "", 0,
      "the 3.19 client's player-animation names (index<TAB>name, r1-mod "
      "cx_anims319 -> r1-mod_player_anims319.tsv); "
      "player legs / torso animations are sent by name in 3.19's numbering");
  Cvar_RegisterInt("codol_319EntityPlainWeapons", 0, 0, 1, 0,
                   "1 sends other players' held gun as its plain base gun (no "
                   "attachments), for testing");
  Cvar_RegisterInt(
      "codol_319EntityWeapon104", 0, 0, 1, 0,
      "1 sends a player's / corpse's held gun in 3.19 entity field +104 too");
  Cvar_RegisterInt("codol_319KillcamKillerEntity", 0, 0, 1, 0,
                   "3.19 killcams: 1 = send the killer's own entity (body "
                   "hidden): its events are the killcam's gunfire sounds");
  Cvar_RegisterInt("codol_319WorldGunLink", 1, 0, 1, 0,
                   "3.19 third-person guns: 1 = link the hand gun to its "
                   "player's hand tag (default), "
                   "0 = send it unlinked at the server's hand position (lags "
                   "behind the body at snapshot rate)");
  Cvar_RegisterInt("codol_319TraceMove", CODOL_TRACE_DEFAULT, 0, 1, 0,
                   "1 logs a human player's engine movement state every 300 ms "
                   "(weapon, pm_flags, inputs, yaw vs velocity)");
  Cvar_RegisterString(
      "codol_319CharsPath", "", 0,
      "3.19 operators' customization lists (r1-mod cx_chars319 -> "
      "r1-mod_chars319.tsv): players are sent with the "
      "items their selected character wears, not the operator's default parts");
  Cvar_RegisterString(
      "codol_319TablesPath", "", 0,
      "folder of the 3.19 client's string tables (r1-mod cx_tables319 dump, "
      "mp/x.csv saved as mp_x.csv); the tables "
      "named in codol_319Tables are read from there before the mounted zones");
  Cvar_RegisterString(
      "codol_319Tables",
      "mp/coAbilityModifiersTable.csv mp/coPerkStatsTable.csv "
      "mp/coKillstreakStatsTable.csv mp/coKnifeStatsTable.csv "
      "mp/camoTable.csv mp/coChestRigs.csv mp/coWeapModels/at4_mp.csv "
      "mp/factionTable.csv",
      0,
      "string tables taken from codol_319TablesPath (space separated): 3.19's "
      "perks and ability ids differ from QA's");
  Cvar_RegisterString(
      "codol_missileSteering", "1", 0,
      "1 in a build whose guided missiles steer (weapon steering acceleration "
      "and ignition delay converted, speed held at "
      "the projectile speed); scripts that need a homing projectile, the "
      "Missile Drone, register only when it is set");
  Cvar_RegisterString("codol_qaDumpSnapshots", "", 0,
                      "Write the first QA snapshot messages (hex, pre-netchan) "
                      "to this file for offline decoding");
  Cvar_RegisterString("codol_qaWeaponKeysPath", "", 0,
                      "QA client weapon pool indices (index, name, ammoIdx, "
                      "clipIdx, ...) from tools/dump_client_weapon_keys.py");
  Cvar_RegisterString("codol_qaGunBasesPath", "", 0,
                      "QA weapon ids the client assembles as composed guns "
                      "(id<TAB>name per line); "
                      "with codol_qaComposeWeapons all, every one is "
                      "published, loaded on this server or not");
  Cvar_RegisterString("codol_qaPartsPath", "", 0,
                      "QA client weapon part table (index<TAB>name, name = "
                      "attachment + base): held guns are "
                      "published with the parts of their server attachments");
  Cvar_RegisterString("codol_qaWeaponAliasPath", "", 0,
                      "QA stand-ins for C1 guns the QA client has no "
                      "definition of (c1name<TAB>qaname); "
                      "built-in: fal->ff58, deserteaglegold->degold, "
                      "coltanaconda->magnumncm, barrett->as50");
  Cvar_RegisterString("codol_qaStandInPath", "", 0,
                      "C1 guns the server plays for QA weapons it has no row "
                      "for (qaname<TAB>c1name, written by r1-mod's "
                      "cx_skin319 files): a QA client's 3.19 gun is played as "
                      "its stand-in and shown as itself");
  Cvar_RegisterString(
      "codol_qaClassLayoutPath", "", 0,
      "QA playerdata class layout "
      "(field<TAB>class<TAB>index<TAB>offset<TAB>size, from "
      "tools/dump_qa_class_layout.py): with codol_qaMarketplacePath, QA "
      "players spawn with their own classes");
  Cvar_RegisterString("codol_qaMarketplacePath", "", 0,
                      "QA client mp/coMarketplaceItems.csv (id,name,type,...): "
                      "translates QA class item ids to C1 ids by name");
  Cvar_RegisterString("codol_qaOperatorsPath", "", 0,
                      "QA operator outfits (operator<TAB>gender<TAB>11 part "
                      "names, from r1-mod tools/data/gen_qa_operators.py): "
                      "QA players wear the operator their playerdata selects, "
                      "bots one of the first 14");
  Cvar_RegisterBool("codol_qaSharedBotLook", qfalse, 0,
                    "1: bots wear codol_qaAppearance instead of the operators "
                    "of codol_qaOperatorsPath");
  Cvar_RegisterString("codol_qaBotOperators", "", 0,
                      "operators the bots wear, space-separated (cha_soap "
                      "cha_ghost ...): bot slot n wears entry n % count; "
                      "empty: the first 14 marketplace operators by slot");
  Cvar_RegisterString(
      "codol_qaSplashTablePath", "", 0,
      "QA client mp/splashTable.csv (from tools/dump_stringtable.py): "
      "ShowHudSplash rows (medals, killstreaks) "
      "in QA numbering");
  Cvar_RegisterString(
      "codol_qaWeaponPartsPath", "", 0,
      "QA client weapon part tables (weapon<TAB>item<TAB>tag<TAB>model, from "
      "mp/coweapitems/*.csv): "
      "composed guns take each gun's own default pieces");
  Cvar_RegisterString("codol_qaWeaponTimesPath", "", 0,
                      "QA client weapon timings (id<TAB>name<TAB>fire, fire "
                      "delay, rechamber, bolt, drop, raise, "
                      "alt drop, quick drop, quick raise, first raise, empty "
                      "raise, empty drop): loaded guns take them");
  Cvar_RegisterString("codol_qaWorldGunLink", "0", 0,
                      "QA third-person guns: 1 = send the hand gun's link to "
                      "its player (QA then hides it), "
                      "0 = send it unlinked at the server's hand position");
  Cvar_RegisterString("codol_qaWorldGunParts", "1", 0,
                      "QA third-person guns: 1 = hand model carries the held "
                      "gun's parts, 0 = the per-base "
                      "composed gun only (diagnostic)");
  Cvar_RegisterString(
      "codol_qaReplicatedPath", "", 0,
      "QA client replicated dvar names (slot<TAB>name<TAB>default, CS 24+slot "
      "/ 344+slot): a C1 "
      "replicated dvar's value is sent only to the QA slot of the same name");
  Cvar_RegisterString(
      "codol_qaMapCenter", "", 0,
      "QA map center as 'x y z' (configstring 16); required before any "
      "ET_GENERAL "
      "entity is published, because the client decodes QA origins against it");
  Cvar_RegisterBool("codol_qaUsermoveProbe", qtrue, 0,
                    "1 = modern CoDOL clc-move decoder (default on 3.19); "
                    "0 = legacy 1.1.1.13");
  CODOL_AdmissionInit();
}
static int hex(unsigned char c) {
  if (c >= '0' && c <= '9')
    return c - '0';
  if (c >= 'a' && c <= 'f')
    return c - 'a' + 10;
  if (c >= 'A' && c <= 'F')
    return c - 'A' + 10;
  return -1;
}
/* The match key (r1_matchKey): one session key the server holds itself and
 * hands to every player's backend on request (getmatchkey), so a player on
 * another machine can join. Each association still derives its own DATA key
 * from its ECDH exchange; this is only the lobby security key those derivations
 * take as input. Ported from the hosting line (afdaa37) on 2026-11-18. */
static int hex_decode(byte *out, const char *in, size_t n);
static void hex_encode(char *out, const byte *in, size_t n);
static byte match_key[16];
static int match_key_state; /* 1 ready, 0 off, -1 invalid r1_matchKey */
static char match_key_source[40];
static int match_key_get(byte out[16]) {
  const char *value = match_key_cvar ? match_key_cvar->string : "off";
  if (strcmp(value, match_key_source)) {
    Q_strncpyz(match_key_source, value, sizeof(match_key_source));
    erase(match_key, sizeof(match_key));
    if (!*value || !Q_stricmp(value, "off"))
      match_key_state = 0;
    else if (!Q_stricmp(value, "auto"))
      match_key_state = Sys_RandomBytes(match_key, 16) ? 1 : -1;
    else
      match_key_state =
          strlen(value) == 32 && hex_decode(match_key, value, 16) ? 1 : -1;
    if (match_key_state < 0)
      Com_PrintWarning(
          CON_CHANNEL_NETWORK,
          "r1_matchKey must be auto, off or 32 hex digits; no match key\n");
  }
  if (match_key_state != 1)
    return 0;
  if (out)
    memcpy(out, match_key, 16);
  return 1;
}
static int configuration(byte id[8]) {
  size_t i;
  if (!key_path || !session_id)
    return 0;
  if (strcmp(configured_path, key_path->string) ||
      strcmp(configured_id, session_id->string)) {
    CODOL_NetworkReset();
    if (strlen(key_path->string) >= sizeof(configured_path) ||
        strlen(session_id->string) != 16)
      return -1;
    strcpy(configured_path, key_path->string);
    strcpy(configured_id, session_id->string);
  }
  if (!*configured_path && !match_key_get(NULL))
    return 0;
  for (i = 0; i < 8; ++i) {
    int a = hex(configured_id[2 * i]), b = hex(configured_id[2 * i + 1]);
    if (a < 0 || b < 0)
      return -1;
    id[i] = (a << 4) | b;
  }
  return 1;
}
static int read_key(byte out[16]) {
  byte data[17];
  size_t n;
  FILE *file;
  int ok;
  if (!*configured_path || !(file = fopen(configured_path, "rb")))
    return 0;
  n = fread(data, 1, sizeof(data), file);
  ok = n == 16 && !ferror(file);
  fclose(file);
  if (ok)
    memcpy(out, data, 16);
  erase(data, sizeof(data));
  return ok;
}
/* Every session key this source may hold: the lobby's admission roster (this
 * IP's entries first), then -- unless admission is required -- the single
 * securitykey.bin the lobby rewrites on each createSession. The roster keeps a
 * seat's recent keys, not only its newest (C1 dials with the first key its
 * bdSecurityKeyMap registered since its last game; see dw_game_admission.py),
 * so there is room for several seats' histories behind one address. */
#define CANDIDATES 64
static peer_t *find(netadr_t *address, uint32_t now, int allocate);
static size_t candidate_keys(const netadr_t *from, byte keys[CANDIDATES][16]) {
  size_t count = CODOL_AdmissionCandidates(from->ip, keys, CANDIDATES - 2);
  if (!CODOL_AdmissionRequired()) {
    int source;
    /* the lobby's securitykey.bin (local dev loop), then the key this server
     * hands out */
    for (source = 0; source < 2; ++source) {
      size_t i;
      if (!(source ? match_key_get(keys[count]) : read_key(keys[count])))
        continue;
      for (i = 0; i < count && memcmp(keys[i], keys[count], 16); ++i)
        ;
      if (i == count)
        ++count;
    }
  }
  return count;
}
int CODOL_NetworkRemoteQuery(const void *data, int len) {
  static const char *const allowed[] = {"getmatchkey", "getinfo", "getstatus",
                                        "rcon"};
  const byte *p = data;
  size_t i;
  if (!p || len < 5 || p[0] != 0xff || p[1] != 0xff || p[2] != 0xff ||
      p[3] != 0xff)
    return 0;
  for (i = 0; i < sizeof(allowed) / sizeof(*allowed); ++i) {
    size_t n = strlen(allowed[i]);
    if ((size_t)len - 4 >= n &&
        !Q_stricmpn((const char *)p + 4, allowed[i], (int)n) &&
        ((size_t)len - 4 == n || p[4 + n] == ' ' || p[4 + n] == '\n' ||
         p[4 + n] == '\0'))
      return 1;
  }
  return 0;
}
int CODOL_NetworkMatchKey(const char *password, char key_hex[33],
                          char id_hex[17]) {
  byte key[16];
  const char *expected = join_password ? join_password->string : "";
  if (!key_hex || !id_hex || !session_id || strlen(session_id->string) != 16)
    return -1;
  if (*expected && (!password || strcmp(password, expected)))
    return 0;
  if (CODOL_AdmissionRequired() || !match_key_get(key))
    return -1;
  hex_encode(key_hex, key, 16);
  erase(key, sizeof(key));
  Q_strncpyz(id_hex, session_id->string, 17);
  return 1;
}
int CODOL_NetworkAdmission(const netadr_t *from, codol_admission_entry_t *out) {
  peer_t *p;
  if (!from || !out || from->type != NA_IP)
    return 0;
  p = find((netadr_t *)from, Sys_Milliseconds(), 0);
  if (!p || !p->handshake.established || !p->handshake.data.active)
    return 0;
  return CODOL_AdmissionIdentify(from->ip, p->handshake.data.shared_x,
                                 p->handshake.data.key, out);
}
static int random_bytes(void *unused, unsigned char *out, size_t n) {
  (void)unused;
  return n <= 65535 && Sys_RandomBytes(out, (int)n) ? 0 : -1;
}
static int same(const netadr_t *a, const netadr_t *b) {
  return a->type == NA_IP && b->type == NA_IP && a->port == b->port &&
         !memcmp(a->ip, b->ip, 4);
}
static peer_t *find(netadr_t *address, uint32_t now, int allocate) {
  peer_t *free_slot = NULL, *oldest_idle = NULL;
  uint32_t oldest_age = 120000u;
  unsigned i;
  for (i = 0; i < PEERS; ++i) {
    peer_t *p = &peers[i];
    uint32_t age = (uint32_t)(now - p->touched);
    /* C1 can reuse its established association after a long lobby idle.
     * Only incomplete handshakes expire automatically; established peers
     * are recycled when a valid new INIT needs a full pool's idle slot. */
    if (p->used && !p->handshake.established && age > 10000u)
      erase(p, sizeof(*p));
    if (p->used && same(&p->address, address))
      return p;
    if (!p->used && !free_slot)
      free_slot = p;
    if (allocate && p->used && p->handshake.established && age > oldest_age) {
      oldest_idle = p;
      oldest_age = age;
    }
  }
  return allocate ? (free_slot ? free_slot : oldest_idle) : NULL;
}
static void drop_previous(netadr_t *address) {
  int i;
  if (!sv_maxclients)
    return;
  for (i = 0; i < sv_maxclients->integer; ++i)
    if (svs.clients[i].state >= CS_CONNECTED &&
        same(&svs.clients[i].netchan.remoteAddress, address))
      SV_DropClientNoNotify(&svs.clients[i], "EXE_DISCONNECTED");
}
/* Association persistence across server restarts. C1 caches its bdDTLS
 * association with the host (NAT traversal is cached, the association is
 * reused forever), so a restarted server that lost the state can never
 * decrypt the client again and the client dies of cl_timeout at every
 * attempt. alpha0022 game-server.py persists the same state
 * (session_resume.json / ecdh_x_cache.json): the shared X (only obtainable
 * from the client's COOKIE_ECHO), the derived key, both tags, and the record
 * counters. The send counter resumes with a margin (the client only requires
 * strictly newer records); the receive counter must be exact. Entries expire
 * after fifteen minutes, as the reference's CODOL_RESUME_TTL does. */
/* Sealed game traffic sent (bytes on the wire without UDP/IP headers, and
 * packets), for sv_frametimes. */
unsigned long long codol_net_bytes_out, codol_net_packets_out;
#define SESSION_FILE "codol_sessions.txt"
#define SESSION_TTL 900
/* Send counters are reserved this far ahead of use. At 256 a client at 60
 * packets a second used its range up every 4 s, and each time the session file
 * was rewritten inside the send path, before the packet went out. The periodic
 * save (every 5 s on receive) reserves again long before 4096 records are used,
 * so the send path now only saves for a client that has sent nothing to us for
 * over a minute. */
#define SESSION_SEND_MARGIN 4096u
static void hex_encode(char *out, const byte *in, size_t n) {
  static const char digits[] = "0123456789abcdef";
  size_t i;
  for (i = 0; i < n; ++i) {
    out[2 * i] = digits[in[i] >> 4];
    out[2 * i + 1] = digits[in[i] & 15];
  }
  out[2 * n] = 0;
}
static int hex_decode(byte *out, const char *in, size_t n) {
  size_t i;
  for (i = 0; i < n; ++i) {
    int a = hex((unsigned char)in[2 * i]),
        b = hex((unsigned char)in[2 * i + 1]);
    if (a < 0 || b < 0)
      return 0;
    out[i] = (byte)((a << 4) | b);
  }
  return 1;
}
static uint32_t next_reservation(uint32_t send_next) {
  return send_next > UINT32_MAX - SESSION_SEND_MARGIN
             ? UINT32_MAX
             : send_next + SESSION_SEND_MARGIN;
}
static int save_sessions(void) {
  char text[PEERS * 200], *at = text;
  uint32_t reserved[PEERS] = {0};
  unsigned i;
  int count = 0, length;
  time_t now = Com_GetRealtime();
  for (i = 0; i < PEERS; ++i) {
    const peer_t *p = &peers[i];
    char x[57], key[49];
    if (!p->used || !p->handshake.established || !p->handshake.data.active ||
        p->address.type != NA_IP)
      continue;
    reserved[i] = next_reservation(p->handshake.data.send_next);
    hex_encode(x, p->handshake.data.shared_x, 28);
    hex_encode(key, p->handshake.data.key, 24);
    at += sprintf(at, "%u.%u.%u.%u %u %s %s %u %u %u %u %u %ld\n",
                  p->address.ip[0], p->address.ip[1], p->address.ip[2],
                  p->address.ip[3], (unsigned)BigShort(p->address.port), x, key,
                  (unsigned)p->handshake.data.local_tag,
                  (unsigned)p->handshake.data.peer_tag, reserved[i],
                  p->handshake.data.receive_high,
                  p->handshake.data.receive_window, (long)now);
    ++count;
  }
  /* Before the saved file has been read (the startup configuration reset)
   * there is nothing to record, and writing would discard it. */
  if (!count && !sessions_loaded)
    return 1;
  length = (int)(at - text);
  if (!CODOL_AtomicWriteHomeFile(SESSION_FILE, text, (size_t)length)) {
    if (!session_write_warned) {
      session_write_warned = 1;
      Com_PrintWarning(CON_CHANNEL_NETWORK,
                       "bdDTLS: could not save session counter reservations; "
                       "gameplay sends paused\n");
    }
    return 0;
  }
  session_write_warned = 0;
  for (i = 0; i < PEERS; ++i)
    if (reserved[i])
      peers[i].send_reserved = reserved[i];
  sessions_saved_at = Sys_Milliseconds();
  if (com_developer && com_developer->integer)
    Com_DPrintf(CON_CHANNEL_NETWORK, "bdDTLS: saved %d association(s) to %s\n",
                count, SESSION_FILE);
  return 1;
}
static void load_sessions(void) {
  fileHandle_t file;
  long length;
  char *text, *line;
  int restored = 0;
  time_t now = Com_GetRealtime();
  uint32_t ms = Sys_Milliseconds();
  sessions_loaded = 1;
  length = FS_SV_FOpenFileRead(SESSION_FILE, &file);
  /* An empty file still returns an open handle; leaving it open kept
   * Windows from replacing the file, so every save failed and gameplay
   * sends stayed paused ("waiting for connection"). */
  if (length <= 0 || !file) {
    if (file)
      FS_FCloseFile(file);
    return;
  }
  text = malloc((size_t)length + 1);
  if (!text) {
    FS_FCloseFile(file);
    return;
  }
  if (FS_Read(text, (int)length, file) != length) {
    free(text);
    FS_FCloseFile(file);
    return;
  }
  FS_FCloseFile(file);
  text[length] = 0;
  for (line = strtok(text, "\r\n"); line; line = strtok(NULL, "\r\n")) {
    unsigned ip[4], port, local_tag, peer_tag, send_next, receive_high,
        receive_window;
    long saved;
    char x[57], key[49];
    peer_t *p;
    netadr_t address;
    if (sscanf(line, "%u.%u.%u.%u %u %56s %48s %u %u %u %u %u %ld", &ip[0],
               &ip[1], &ip[2], &ip[3], &port, x, key, &local_tag, &peer_tag,
               &send_next, &receive_high, &receive_window, &saved) != 13)
      continue;
    if (strlen(x) != 56 || strlen(key) != 48 || now - saved > SESSION_TTL ||
        ip[0] > 255 || ip[1] > 255 || ip[2] > 255 || ip[3] > 255 ||
        port > 65535)
      continue;
    memset(&address, 0, sizeof(address));
    address.type = NA_IP;
    address.ip[0] = (byte)ip[0];
    address.ip[1] = (byte)ip[1];
    address.ip[2] = (byte)ip[2];
    address.ip[3] = (byte)ip[3];
    address.port = BigShort((unsigned short)port);
    p = find(&address, ms, 1);
    if (!p)
      continue;
    erase(p, sizeof(*p));
    if (!hex_decode(p->handshake.data.shared_x, x, 28) ||
        !hex_decode(p->handshake.data.key, key, 24)) {
      erase(p, sizeof(*p));
      continue;
    }
    p->handshake.data.local_tag = (uint16_t)local_tag;
    p->handshake.data.peer_tag = (uint16_t)peer_tag;
    /* Old files contain an actual counter; new files contain a reserved
     * high-water mark. Skipping another block is safe for both formats. */
    p->handshake.data.send_next = next_reservation(send_next);
    p->handshake.data.receive_high = receive_high;
    p->handshake.data.receive_window = receive_window;
    p->handshake.data.active = 1;
    p->handshake.data.received = 1;
    p->handshake.established = 1;
    p->used = 1;
    p->address = address;
    p->touched = ms;
    ++restored;
    if (com_developer && com_developer->integer)
      Com_DPrintf(CON_CHANNEL_NETWORK,
                  "bdDTLS: restored association with %u.%u.%u.%u:%u (send "
                  "counter %u, receive counter %u)\n",
                  ip[0], ip[1], ip[2], ip[3], port, p->handshake.data.send_next,
                  receive_high);
  }
  free(text);
  if (restored && com_developer && com_developer->integer)
    Com_DPrintf(CON_CHANNEL_NETWORK,
                "bdDTLS: %d association(s) resumed from %s\n", restored,
                SESSION_FILE);
}
void CODOL_NetworkSaveSessions(void) { save_sessions(); }
int CODOL_NetworkAuthenticated(netadr_t *address) {
  byte id[8];
  peer_t *p;
  if (configuration(id) != 1 || !address || address->type != NA_IP)
    return 0;
  p = find(address, Sys_Milliseconds(), 0);
  return p && p->handshake.established && p->handshake.data.received;
}
int CODOL_NetworkSend(netadr_t *to, const void *data, int n) {
  byte id[8], wire[DATAGRAM];
  size_t size;
  peer_t *p;
  int mode = configuration(id);
  /* Return-value contract with NET_SendPacket:
   *   >=0 -> we OWN this send (sealed record; the value is the send result)
   *   -1  -> NOT ours; NET_SendPacket falls through to plaintext
   * Sys_SendPacket.
   *
   * The C1 bdDTLS association only ever carries the netchan gameplay stream to
   * a client we have completed a handshake with. Connectionless OOB traffic
   * (0xffffffff getinfo/getstatus/rcon "print"/challenge replies, bdNAT, a
   * bdQoS probe answer) is plaintext by definition and is addressed to senders
   * that have NO association -- the lobby's rcon dispatch from an ephemeral
   * 127.0.0.1 port, or a status/QoS probe. Sealing is impossible for those, so
   * they are not ours: hand them back to the plaintext path.
   *
   * Previously every un-associated destination returned 0 ("handled, drop"),
   * which silently swallowed EVERY OOB reply: the server executed an rcon
   * "status"/"getinfo" but the reply datagram never left the process and any
   * request/reply probe to the game port timed out. Falling through is safe --
   * a real gameplay client always has an established peer and still seals
   * below; an un-associated destination could not have received an encrypted
   * packet anyway, so at worst a datagram the client discards is emitted in
   * place of one that was already being lost. */
  if (mode <= 0 || !to || to->type != NA_IP || n < 0)
    return -1;
  p = find(to, Sys_Milliseconds(), 0);
  if (!p || !p->handshake.established)
    return -1;
  /* Persist a future counter before using any value from that range.
   * A process restart then resumes above every record this process sent,
   * independent of its packet rate between periodic session saves. */
  if (p->handshake.data.send_next >= p->send_reserved &&
      (!save_sessions() || p->handshake.data.send_next >= p->send_reserved))
    return 0;
  size = CODOL_AssociationSeal(&p->handshake.data, wire, sizeof(wire), data,
                               (size_t)n);
  if (size) {
    codol_net_bytes_out += (unsigned long long)size;
    ++codol_net_packets_out;
  }
  /* Only receive activity extends lifetime. Failed sends consume counters. */
  return size && Sys_SendPacket((int)size, wire, to);
}
int CODOL_NetworkReceive(netadr_t *from, const void *raw, int n) {
  const byte *packet = raw;
  byte id[8], security[16] = {0}, private_key[28] = {0}, tag_bytes[2];
  byte keys[CANDIDATES][16];
  byte response[114], plain[DATAGRAM], folded[189];
  uint16_t tag;
  uint32_t now;
  peer_t *p;
  int mode, result;
  size_t size;
  msg_t msg;
  int trace;
  /* bdQoSProbe request (C1 bdQoSProbe::sendRequest 0xa547a0): plaintext,
   * 18 bytes on the game socket: type 0x28, u64 client time, u32 probe id,
   * 4 bytes of secId, u8 last-retry flag. C1's QoSProbe_start (0x4dd2a0)
   * probes the connected server every 90 s; without an answer
   * bdQoSProbe::pump (0xa56568) logs "QoS failed to Public Addr", and
   * while the probe is pending bdNetImpl::receiveAll runs the shared socket
   * through bdConnectionStore::receiveAll (0xb0fe38), which can parse a
   * game datagram as bdPacket chunks ("unknown chunk type"). The answer is
   * C1's own bdQoSReplyPacket (deserialize 0xa5e7c0, reply type 0x29):
   * u8 type, u32 id, u64 time (both echoed), u8 enabled, u32 dataSize,
   * u32 0, f32 processing time, u8 hasData - 27 bytes with no data. C1
   * reports the round trip only to its Tencent TLOG (0x4dd900); nothing
   * gates play. No association is involved. */
  if (from && from->type == NA_IP && packet && n == 18 && packet[0] == 0x28) {
    /* Unauthenticated and plaintext, so it must not become a reflector:
     * one reply per address per 500 ms (C1 retries about once a second,
     * every 90 s) and at most 50 per second overall. */
    static uint32_t qos_addr[64], qos_addr_ms[64], qos_window_ms,
        qos_window_count;
    uint32_t now = (uint32_t)Sys_Milliseconds(), key;
    unsigned slot;
    byte reply[27] = {0x29};
    memcpy(&key, from->ip, 4);
    key ^= (uint32_t)from->port << 16;
    slot = (key ^ (key >> 11) ^ (key >> 22)) & 63;
    if (now - qos_window_ms >= 1000) {
      qos_window_ms = now;
      qos_window_count = 0;
    }
    if (qos_window_count >= 50 ||
        (qos_addr[slot] == key && now - qos_addr_ms[slot] < 500))
      return 1;
    qos_window_count++;
    qos_addr[slot] = key;
    qos_addr_ms[slot] = now;
    memcpy(reply + 1, packet + 9, 4);
    memcpy(reply + 5, packet + 1, 8);
    reply[13] = 1;
    Sys_SendPacket((int)sizeof(reply), reply, from);
    if (com_developer && com_developer->integer)
      Com_DPrintf(CON_CHANNEL_NETWORK, "bdQoS: probe from %s -> reply\n",
                  NET_AdrToString(from));
    return 1;
  }
  mode = configuration(id);
  if (!mode)
    return 0;
  trace = com_developer && com_developer->integer;
  if (mode < 0) {
    if (trace)
      Com_DPrintf(CON_CHANNEL_NETWORK,
                  "bdDTLS: invalid codol_securityKeyPath/codol_securityId "
                  "configuration; packet dropped\n");
    return 1;
  }
  if (!from || from->type != NA_IP || !packet || n < 2 || n > DATAGRAM)
    return 1;
  /* bdNATTravClient INTRO REQ (type 13, 29 bytes: type, version 02 00, u32 id,
   * 10-byte MAC, two 6-byte addresses). C1's bdNATTravClient::receiveFrom
   * (0xa60560) waits for type 12 ("Received NAT Trav reply") before it
   * starts the bdDTLS INIT; otherwise the address fails with EXE_HOSTUNREACH.
   * The MAC is keyed with a client-local random key (init 0xa61400), so the
   * reply is the request echoed with the type flipped, which the client
   * verifies against its own inputs. No association is involved. */
  if (packet[0] == 13 && packet[1] == 2 && packet[2] == 0 && n == 29) {
    byte reply[29];
    memcpy(reply, packet, sizeof(reply));
    reply[0] = 12;
    Sys_SendPacket((int)sizeof(reply), reply, from);
    if (trace)
      Com_DPrintf(CON_CHANNEL_NETWORK,
                  "bdDTLS: NAT-traversal INTRO REQ from %s -> reply\n",
                  NET_AdrToString(from));
    return 1;
  }
  /* CoD Online 3.19.26.22 COOKIE_ECHO: 219 bytes, the QA/C1 189-byte message
   * with the client's bdCommonAddr at 44 grown from 37 bytes (6 address slots)
   * to 67 (11 slots, the size its StartGame reader also insists on). The
   * address is not checked here, so the message is folded to the 189-byte form:
   * the first 37 address bytes stay, and the security ID and public key (111,
   * 119) move back to 81 and 89. Found 2026-11-16 with a 3.19 client joining
   * through the lobby's StartGame: INTRO and INIT matched, COOKIE_ECHO was
   * dropped by size. */
  if (packet[0] == 3 && packet[1] == 2 && n == 219) {
    memcpy(folded, packet, 81);
    memcpy(folded + 81, packet + 111, 108);
    packet = folded;
    n = 189;
    if (trace)
      Com_DPrintf(
          CON_CHANNEL_NETWORK,
          "bdDTLS: 219-byte (3.19) COOKIE_ECHO from %s folded to 189 bytes\n",
          NET_AdrToString(from));
  }
  now = Sys_Milliseconds();
  if (!sessions_loaded)
    load_sessions();
  p = find(from, now, packet[0] == 1 && packet[1] == 2 && n == 16);
  if (!p) {
    /* codoMP_319: a 3.19 client that holds no bdDTLS association with this
     * server (r1-mod direct connect, or a lobby start whose handshake did not
     * reach it) plays in plaintext netchan; its packets were dropped here and
     * it timed out after connecting. Not ours: the plaintext path reads them
     * (sends to it already fall back to plaintext in CODOL_NetworkSend). */
    return 0;
    if (trace)
      Com_DPrintf(
          CON_CHANNEL_NETWORK,
          "bdDTLS: %s has no association slot (type %u, %d bytes); dropped\n",
          NET_AdrToString(from), packet[0], n);
    return 1;
  }
  if (packet[0] == 1 && packet[1] == 2 && n == 16) {
    int replacing;
    codol_handshake_t staged = {0};
    if (memcmp(packet + 8, id, 8)) {
      if (trace)
        Com_DPrintf(
            CON_CHANNEL_NETWORK,
            "bdDTLS: INIT from %s carries security ID "
            "%02x%02x%02x%02x%02x%02x%02x%02x, configured %s; dropped\n",
            NET_AdrToString(from), packet[8], packet[9], packet[10], packet[11],
            packet[12], packet[13], packet[14], packet[15], configured_id);
      goto done;
    }
    if (!candidate_keys(from, keys)) {
      if (trace)
        Com_DPrintf(
            CON_CHANNEL_NETWORK,
            "bdDTLS: INIT from %s but no session key is available (%s); "
            "dropped\n",
            NET_AdrToString(from),
            CODOL_AdmissionRequired()
                ? "no lobby admission"
                : "admission roster empty and session key file unreadable");
      goto done;
    }
    memcpy(private_key, reference_private_key, sizeof(private_key));
    if (random_bytes(NULL, tag_bytes, 2))
      goto done;
    tag = (uint16_t)(tag_bytes[0] | (unsigned)tag_bytes[1] << 8);
    if (!tag)
      tag = 1;
    replacing = p->used && !same(&p->address, from);
    result = CODOL_HandshakeInit(replacing ? &staged : &p->handshake, response,
                                 packet, n, id, from->ip, BigShort(from->port),
                                 tag, private_key, random_bytes, NULL);
    if (result && replacing) {
      erase(p, sizeof(*p));
      p->handshake = staged;
    }
    erase(&staged, sizeof(staged));
    if (trace)
      Com_DPrintf(CON_CHANNEL_NETWORK, "bdDTLS: INIT from %s -> %s\n",
                  NET_AdrToString(from),
                  result == 1 ? "INIT_ACK (new)"
                  : result    ? "INIT_ACK (retransmit)"
                              : "rejected");
    if (result) {
      if (result == 1) {
        drop_previous(from);
        p->rejected = 0;
      }
      p->used = 1;
      p->address = *from;
      p->touched = now;
      Sys_SendPacket(38, response, from);
    }
  } else if (packet[0] == 3 && packet[1] == 2 && n == 189) {
    if (!p->used || !candidate_keys(from, keys)) {
      if (trace)
        Com_DPrintf(
            CON_CHANNEL_NETWORK, "bdDTLS: COOKIE_ECHO from %s %s; dropped\n",
            NET_AdrToString(from),
            p->used ? "with unreadable session key" : "without a pending INIT");
      goto done;
    }
    result = CODOL_HandshakeCookie(&p->handshake, response, packet, n, keys[0],
                                   random_bytes, NULL);
    if (trace)
      Com_DPrintf(CON_CHANNEL_NETWORK, "bdDTLS: COOKIE_ECHO from %s -> %s\n",
                  NET_AdrToString(from),
                  result ? "COOKIE_ACK, association established" : "rejected");
    if (result) {
      p->touched = now;
      Sys_SendPacket(114, response, from);
      save_sessions();
    }
  } else if (packet[0] == 6 && packet[1] == 2 && p->used &&
             p->handshake.established) {
    size_t have = candidate_keys(from, keys), k = 0;
    int have_key = have != 0, opened;
    const char *reason = NULL;
    /* A failed open leaves the association untouched, so each candidate may
     * be tried in turn; the one that authenticates becomes its key. */
    do
      opened = CODOL_AssociationOpenDetailed(&p->handshake.data, plain,
                                             sizeof(plain), &size, packet, n,
                                             have ? keys[k] : NULL, &reason);
    while (!opened && ++k < have);
    if (opened) {
      p->touched = now;
      p->address = *from;
      if ((uint32_t)(now - sessions_saved_at) > 5000u)
        save_sessions();
      if (CODOL_DtlsQa() && size >= 4 && plain[0] != 0xff) {
        /* QA diagnostic: the first netchan (non-OOB) records, to pin the QA
         * header layout. */
        static int shown;
        if (shown < 12) {
          char hexbuf[2 * 64 + 1];
          size_t i, keep = size < 64 ? size : 64;
          for (i = 0; i < keep; ++i)
            snprintf(hexbuf + 2 * i, 3, "%02x", plain[i]);
          Com_Printf(CON_CHANNEL_SERVER,
                     "QA netchan record %d (%u bytes): %s\n", ++shown,
                     (unsigned)size, hexbuf);
        }
      }
      if (size >= 4) {
        MSG_InitReadOnly(&msg, plain, (int)size);
        SV_PacketEvent(from, &msg);
      }
    } else {
      /* Said once per association even without developer: a client whose
       * records no roster key opens sits on "awaiting connection" until
       * EXE_ERR_SERVER_TIMEOUT and is otherwise invisible in the log. */
      if (!p->handshake.data.received && ++p->rejected == 10)
        Com_Printf(
            CON_CHANNEL_NETWORK,
            "CoDOL: %s: no admission key opens its records (%s); "
            "its client dials with a key the lobby roster does not hold\n",
            NET_AdrToString(from), reason ? reason : "?");
      if (trace)
        Com_DPrintf(CON_CHANNEL_NETWORK,
                    "bdDTLS: DATA from %s rejected: %s (%d bytes, tag=%u "
                    "expected=%u, counter=%u%s)\n",
                    NET_AdrToString(from), reason, n,
                    (unsigned)packet[2] | (unsigned)packet[3] << 8,
                    p->handshake.data.local_tag,
                    (unsigned)packet[4] | (unsigned)packet[5] << 8,
                    have_key ? "" : ", no session key");
    }
  } else if (trace) {
    Com_DPrintf(CON_CHANNEL_NETWORK,
                "bdDTLS: %s sent type %u/%u (%d bytes) %s; dropped\n",
                NET_AdrToString(from), packet[0], packet[1], n,
                packet[0] == 6
                    ? "before its association was established"
                    : "which is neither a handshake nor a DATA record");
  }
done:
  erase(security, sizeof(security));
  erase(private_key, sizeof(private_key));
  erase(keys, sizeof(keys));
  return 1;
}
