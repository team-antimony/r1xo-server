/*
===========================================================================
    Copyright (C) 2010-2013  Ninja and TheKelm
    Copyright (C) 1999-2005 Id Software, Inc.

    This file is part of IW4OL source code, a fork of CoD4x.

    IW4OL source code is free software: you can redistribute it and/or modify
    it under the terms of the GNU Affero General Public License as
    published by the Free Software Foundation, either version 3 of the
    License, or (at your option) any later version.

    IW4OL source code is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
    GNU Affero General Public License for more details.

    You should have received a copy of the GNU Affero General Public License
    along with this program.  If not, see <http://www.gnu.org/licenses/>
===========================================================================
*/

#include "cmd.h"
#include "g_public.h"
#include "g_sv_shared.h"
#include "hl2rcon.h"
#include "huffman.h"
#include "misc.h"
#include "msg.h"
#include "net_game_conf.h"
#include "plugin_handler.h"
#include "punkbuster.h"
#include "q_platform.h"
#include "q_shared.h"
#include "qcommon.h"
#include "qcommon_io.h"
#include "qcommon_mem.h"
#include "scr_vm.h"
#include "sec_crypto.h"
#include "server.h"
#include "sv_auth.h"
#include "sys_main.h"
#include "sys_thread.h"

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

#include "sapi.h"
#include "xac_helper.h"

/* DEBUG build only: a debug server is slower than release and the client's
 * preload/level table is built after its zone loader reports the last step.
 * Sending the first gamestate during the loader made the client's net-const
 * table read a stale slot (181 sound_dogstep_run_default ... 1136) and the
 * connection stayed at EXE_AWAITINGHOST. Hold the first send for a short
 * grace; the step-6 handler sends it, or the tick/next reliable packet after
 * the deadline does. Release keeps its original timing. */
static int codol_debug_hold_gamestate_until[MAX_CLIENTS];

void SV_CodolDebugHoldGamestate(client_t *cl, int ms) {
#ifdef CODOL_DEBUG_BUILD
  int slot = cl - svs.clients;
  if (slot >= 0 && slot < MAX_CLIENTS)
    codol_debug_hold_gamestate_until[slot] = ms > 0 ? svs.time + ms : 0;
#else
  (void)cl;
  (void)ms;
#endif
}

void SV_CodolDebugGamestateTick(client_t *cl) {
#ifdef CODOL_DEBUG_BUILD
  int slot = cl - svs.clients;
  if (slot < 0 || slot >= MAX_CLIENTS)
    return;
  if (cl->state < CS_CONNECTED || cl->state == CS_ZOMBIE || cl->gamestateSent)
    return;
  if (!codol_debug_hold_gamestate_until[slot] ||
      svs.time < codol_debug_hold_gamestate_until[slot])
    return;
  codol_debug_hold_gamestate_until[slot] = 0;
  SV_SendClientGameState(cl);
#else
  (void)cl;
#endif
}

#include <limits.h>
#include <stdarg.h>
#include <stdint.h>
#include <string.h>
#ifdef CODOL_SERVER
#include "codol_game.h"
#include "dobj.h"
#ifdef CODOL_SERVER
#include "codol_script_startup_extra.h"
#endif
#include "codol_319_csmap.h"
#include "codol_assets.h"
#include "codol_client_command.h"
#include "codol_connect.h"
#include "codol_crypto.h"
#include "codol_profile_push.h"
#include "codol_pure.h"
#include "codol_qa_csmap.h"
#include "codol_qa_inventory.h"
#include "codol_qa_loadout.h"
#include "codol_script_notify.h"
#include "codol_script_profile_vm.h"
#include "codol_stats.h"
void CODOL_DiveResetClient(unsigned client);
#ifdef CODOL_SERVER
/* src/codol/player/codol_pmove_c1.c -- raw predecessor for the first oldcmd */
void CODOL_PmoveC1NoteWireCommand(unsigned client,
                                  const codol_usercmd_t *command);
#endif
void CODOL_ResetClientOriginPolicy(unsigned slot);
/* src/codol/player/codol_pmove_trace.c -- prediction-divergence decomposition
 */
void CODOL_PmoveTraceResetClient(unsigned client);
/* src/codol/snapshot/codol_snapshot_pacing.c -- usercmd consumption pacing */
void CODOL_PacingPacket(unsigned client, int cmdCount);
void CODOL_PacingExecuted(unsigned client, int commandTime);
void CODOL_PacingResetClient(unsigned client);
void CODOL_ResetScoreboardSkillWarning(unsigned client);
void CODOL_SaveClientProgressIfAttached(unsigned client);
void CODOL_MatchReportClientDropped(unsigned client);
int CODOL_MatchReportHumansConnected(void);
int CODOL_WriteMatchReport(const char *reason);
#include "codol_matchdata.h"
#include "codol_network.h"
#include "codol_profile.h"
#include "codol_qa_gamestate.h"
#include "codol_qa_usermove.h"
#include "codol_sv_state.h"
#include "codol_sv_weapons.h"
#include "codol_weapon_input.h"
#include "codol_weapon_state.h"
#include <math.h>
#endif

#ifdef CODOL_SERVER
/* Opt in with `set codol_traceClientReliable 1`. Never print arguments:
 * userinfo, chat and authentication data can pass through this path. */
static qboolean SV_CodolClientReliableTraceEnabled(void) {
  /* `set` creates a string cvar; reading its boolean union member would
   * mistake a pointer for the value and fail to turn the trace back off. */
  return Cvar_VariableIntegerValue("codol_traceClientReliable") != 0;
}

static void SV_CodolTraceClientCommand(client_t *cl, int sequence,
                                       const char *command) {
  static int window[MAX_CLIENTS], emitted[MAX_CLIENTS], omitted[MAX_CLIENTS];
  static int lastSequence[MAX_CLIENTS], lastPrevious[MAX_CLIENTS];
  static char lastVerb[MAX_CLIENTS][17];
  int slot = (int)(cl - svs.clients), now = svs.time,
      previous = cl->lastClientCommand;
  char verb[17];
  unsigned i = 0;
  const char *status;

  if (!SV_CodolClientReliableTraceEnabled() ||
      cl->netchan.remoteAddress.type == NA_BOT || slot < 0 ||
      slot >= MAX_CLIENTS)
    return;
  while (command && command[i] && command[i] > ' ' && i < sizeof(verb) - 1) {
    unsigned char c = (unsigned char)command[i];
    verb[i] = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
                      (c >= '0' && c <= '9') || c == '_'
                  ? (char)c
                  : '?';
    ++i;
  }
  verb[i] = '\0';
  if (!i)
    Q_strncpyz(verb, "?", sizeof(verb));
  /* An arbitrary forwarded console line may begin with a credential or
   * token. Only expose recognized protocol verbs; group everything else. */
  if (strcmp(verb, "n") && strcmp(verb, "s") && strcmp(verb, "cp") &&
      strcmp(verb, "mr") && strcmp(verb, "team") && strcmp(verb, "userinfo") &&
      strcmp(verb, "say") && strcmp(verb, "say_team") && strcmp(verb, "score"))
    Q_strncpyz(verb, "other", sizeof(verb));
  if (now < window[slot] || now - window[slot] >= 1000) {
    if (omitted[slot])
      Com_Printf(CON_CHANNEL_SERVER,
                 "CoDOL client reliable rx slot %d: %d lines suppressed "
                 "through seq %d prev %d verb %s\n",
                 slot, omitted[slot], lastSequence[slot], lastPrevious[slot],
                 lastVerb[slot]);
    window[slot] = now;
    emitted[slot] = omitted[slot] = 0;
  }
  status = sequence <= previous       ? "duplicate"
           : sequence != previous + 1 ? "gap"
                                      : "next";
  if (emitted[slot] < 8) {
    Com_Printf(
        CON_CHANNEL_SERVER,
        "CoDOL client reliable rx slot %d: seq %d prev %d verb %s status %s\n",
        slot, sequence, previous, verb, status);
    ++emitted[slot];
  } else {
    ++omitted[slot];
    lastSequence[slot] = sequence;
    lastPrevious[slot] = previous;
    Q_strncpyz(lastVerb[slot], verb, sizeof(lastVerb[slot]));
  }
}

static void SV_CodolTraceStaleServerId(client_t *cl, int receivedId) {
  static int last[MAX_CLIENTS];
  int slot = (int)(cl - svs.clients), now = svs.time;
  if (!SV_CodolClientReliableTraceEnabled() ||
      cl->netchan.remoteAddress.type == NA_BOT || slot < 0 ||
      slot >= MAX_CLIENTS)
    return;
  if (now >= last[slot] && now - last[slot] < 1000)
    return;
  last[slot] = now;
  Com_Printf(
      CON_CHANNEL_SERVER,
      "CoDOL client reliable stale drop slot %d: clientServerId %d serverId %d "
      "state %d rxLast %d messageAck %d gamestatePacket %d\n",
      slot, receivedId & 0xff, sv_serverid->integer & 0xff, cl->state,
      cl->lastClientCommand, cl->messageAcknowledge, cl->gamestateMessageNum);
}

void SV_CodolTraceAckPublication(client_t *cl, const char *kind, int packet,
                                 int wireAck, qboolean transmitted,
                                 qboolean recovered) {
  static int window[MAX_CLIENTS], emitted[MAX_CLIENTS], omitted[MAX_CLIENTS];
  static int lastPacket[MAX_CLIENTS], lastAck[MAX_CLIENTS],
      lastAccepted[MAX_CLIENTS], lastRecovered[MAX_CLIENTS];
  int slot = (int)(cl - svs.clients), now = svs.time;

  if (!SV_CodolClientReliableTraceEnabled() ||
      cl->netchan.remoteAddress.type == NA_BOT || slot < 0 ||
      slot >= MAX_CLIENTS)
    return;
  if (now < window[slot] || now - window[slot] >= 1000) {
    if (omitted[slot])
      Com_Printf(CON_CHANNEL_SERVER,
                 "CoDOL client reliable tx slot %d: %d lines suppressed "
                 "through packet %d wireAck %d txAccepted %d recovered %d\n",
                 slot, omitted[slot], lastPacket[slot], lastAck[slot],
                 lastAccepted[slot], lastRecovered[slot]);
    window[slot] = now;
    emitted[slot] = omitted[slot] = 0;
  }
  if (emitted[slot] < 8) {
    Com_Printf(CON_CHANNEL_SERVER,
               "CoDOL client reliable tx slot %d: %s packet %d wireAck %d "
               "rxLast %d txAccepted %d recovered %d\n",
               slot, kind, packet, wireAck, cl->lastClientCommand,
               transmitted ? 1 : 0, recovered ? 1 : 0);
    ++emitted[slot];
  } else {
    ++omitted[slot];
    lastPacket[slot] = packet;
    lastAck[slot] = wireAck;
    lastAccepted[slot] = transmitted ? 1 : 0;
    lastRecovered[slot] = recovered ? 1 : 0;
  }
}
#endif

#ifdef _LAGDEBUG
#ifdef _WIN32

#define backtrace(buffer, size) 0
#define backtrace_symbols(buffer, size) 0

#else
#include <execinfo.h>
#endif /* ifdef _WIN32 */

#endif /* ifdef _LAGDEBUG */

static void SV_CloseDownload(client_t *cl);

/*
=================
SV_GetChallenge

A "getchallenge" OOB command has been received
Returns a challenge number that can be used
in a subsequent connectResponse command.
We do this to prevent denial of service attacks that
flood the server with invalid connection IPs.  With a
challenge, they must give a valid IP address.

If we are authorizing, a challenge request will cause a packet
to be sent to the authorize server.

When an authorizeip is returned, a challenge response will be
sent to that ip.

ioquake3: we added a possibility for clients to add a challenge
to their packets, to make it more difficult for malicious servers
to hi-jack client connections.
Also, the auth stuff is completely disabled for com_standalone games
as well as IPv6 connections, since there is no way to use the
v4-only auth server for these new types of connections.
=================
*/
/* the xuid the client in slot cl connected with equals xuid; also true when
 * either is unknown (the old rule) */
static qboolean SV_SameConnectXuid(client_t *cl, const char *xuid) {
  char have[32];
  if (!xuid || !xuid[0])
    return qtrue;
  Q_strncpyz(have, Info_ValueForKey(cl->userinfo, "xuid"), sizeof(have));
  if (!have[0])
    return qtrue;
  return Q_stricmp(have, xuid) == 0 ? qtrue : qfalse;
}

__optimize3 __regparm1 void SV_GetChallenge(netadr_t *from) {
#ifndef CODOL_SERVER
  int clientChallenge;
#endif
  int challenge;

#ifndef CODOL_SERVER
  if (from->type == NA_IP && svs.authorizeAddress.type != NA_DOWN) {
    /* This part is required to keep the server registered on the masterserver
     */
    // look up the authorize server's IP
    if (svs.authorizeAddress.type == NA_BAD) {
      Com_Printf(CON_CHANNEL_SERVER, "Resolving %s\n", AUTHORIZE_SERVER_NAME);
      if (NET_StringToAdr(AUTHORIZE_SERVER_NAME, &svs.authorizeAddress,
                          NA_IP)) {
        svs.authorizeAddress.port = BigShort(PORT_AUTHORIZE);
        Com_Printf(CON_CHANNEL_SERVER, "%s resolved to %s\n",
                   AUTHORIZE_SERVER_NAME,
                   NET_AdrToString(&svs.authorizeAddress));
      } else {
        svs.authorizeAddress.type = NA_DOWN;
      }
    }
    if (svs.authorizeAddress.type == NA_IP && from->type == NA_IP &&
        NET_CompareBaseAdr(from, &svs.authorizeAddress)) {
      from->port = BigShort(PORT_AUTHORIZE);
      challenge = NET_CookieHash(from);
      NET_OutOfBandPrint(NS_SERVER, from, "getIpAuthorize %i %s \"\" 0",
                         challenge, NET_AdrToStringShort(from));
      return;
    }
  }
#endif
  challenge = NET_CookieHash(from);
#ifdef CODOL_SERVER
  {
    byte response[64];
    size_t size =
        CODOL_WriteChallengeResponse(response, sizeof(response), challenge);
    if (size)
      NET_SendPacket(NS_SERVER, (int)size, response, from);
  }
#else
  clientChallenge = atoi(SV_Cmd_Argv(1));
  NET_OutOfBandPrint(NS_SERVER, from, "challengeResponse %d %d 0 xproto 18",
                     challenge, clientChallenge);
#endif
}

/*
==================
SV_DirectConnect

A "connect" OOB command has been received
==================
*/

__optimize3 __regparm1 void SV_DirectConnect(netadr_t *from) {
  char connect_xuid[32];
  char userinfo[MAX_INFO_STRING];
  //	int			reconnectTime;

  int j;
  int i, n;
  client_t *cl, *newcl;
  int count;
  char nick[33];
  char ip_str[128];
  int clientNum;
  int version;
  unsigned int qport;
  int challenge;
  char *password;
  char denied[MAX_STRING_CHARS];
  const char *denied2;
  qboolean canreserved;
  qboolean validpassword;
#ifdef CODOL_SERVER
  byte codol_response[640];
  uint64_t codol_connect_uid;
  size_t codol_response_size = CODOL_WriteConnectResponse(
      codol_response, sizeof(codol_response), sv_mapname->string,
      sv_g_gametype->string, sv_maxclients->integer);
  if (!codol_response_size) {
    Com_PrintError(
        CON_CHANNEL_SERVER,
        "Cannot connect client: invalid CoDOL session description\n");
    return;
  }
#endif

#ifdef CODOL_SERVER
  if (!CODOL_ReadConnectUserinfo(userinfo, sizeof(userinfo), SV_Cmd_Argv(1),
                                 SV_Cmd_Argv(2)))
    return;
  if (!CODOL_ReadConnectXuid(SV_Cmd_Argv(1), &codol_connect_uid))
    return;
  {
    /* Lobby admission: the bdDTLS association this connect arrived on was
     * keyed by exactly one admitted client's own bdSecurityKey, so the
     * roster entry it matches says who this is. The claimed xuid must be
     * that account, and the name is the lobby-verified gamertag. */
    codol_admission_entry_t admission, member;
    int admitted = CODOL_NetworkAdmission(from, &admission);
    /* A party member arrives on its host's association (the READY press
     * fans the host's StartGame record, key included, out to the room):
     * the key names the host's seat, the member is the account the lobby
     * admitted from this address. */
    if (admitted && admission.uid && admission.uid != codol_connect_uid &&
        CODOL_AdmissionMember(from->ip, codol_connect_uid, &member)) {
      Com_Printf(
          CON_CHANNEL_SERVER,
          "CoDOL admission: %s joins %s's session as %s (xuid %016llx)\n",
          NET_AdrToString(from),
          admission.gamertag[0] ? admission.gamertag : "?",
          member.gamertag[0] ? member.gamertag : "?",
          (unsigned long long)codol_connect_uid);
      admission = member;
    }
    if (admitted && admission.uid && admission.uid != codol_connect_uid) {
      Com_Printf(CON_CHANNEL_SERVER,
                 "CoDOL admission: %s claims xuid %016llx but was admitted as "
                 "%016llx (%s); refused\n",
                 NET_AdrToString(from), (unsigned long long)codol_connect_uid,
                 (unsigned long long)admission.uid, admission.gamertag);
      NET_OutOfBandPrint(NS_SERVER, from, "error\nEXE_ERR_NOT_AUTHORIZED\n");
      return;
    }
    if (!admitted && CODOL_AdmissionRequired()) {
      Com_Printf(CON_CHANNEL_SERVER,
                 "CoDOL admission: %s (xuid %016llx) has no lobby admission; "
                 "refused\n",
                 NET_AdrToString(from), (unsigned long long)codol_connect_uid);
      NET_OutOfBandPrint(NS_SERVER, from, "error\nEXE_ERR_NOT_AUTHORIZED\n");
      return;
    }
    if (admitted) {
      if (admission.gamertag[0])
        Info_SetValueForKey(userinfo, "name", admission.gamertag);
      Com_Printf(CON_CHANNEL_SERVER,
                 "CoDOL admission: %s admitted as %s (xuid %016llx)\n",
                 NET_AdrToString(from),
                 admission.gamertag[0] ? admission.gamertag : "?",
                 (unsigned long long)codol_connect_uid);
    }
  }
#else
  Q_strncpyz(userinfo, SV_Cmd_Argv(1), sizeof(userinfo));
#endif
  challenge = atoi(Info_ValueForKey(userinfo, "challenge"));
  qport = atoi(Info_ValueForKey(userinfo, "qport"));
  /* who is connecting: a same-address, same-qport connect is a reconnect only
   * for the same player (below) */
  Q_strncpyz(connect_xuid, Info_ValueForKey(userinfo, "xuid"),
             sizeof(connect_xuid));

  if (challenge != NET_CookieHash(from)) {
    NET_OutOfBandPrint(NS_SERVER, from,
                       "error\nNo or bad challenge for address.\n");
    return;
  }

#ifdef CODOL_SERVER
  /* The authenticated reference capture sends an opaque signed value in
   * numeric key 2490, not a textual protocol field. This is our internal
   * codec selection, not a claim to have decoded that client value. */
  version = CODOL_PROTOCOL;
#else
  version = atoi(Info_ValueForKey(userinfo, "protocol"));
#endif

#ifdef DEVRELEASE
  char *xversion;

  xversion = Info_ValueForKey(userinfo, "xver");
  if (Q_stricmp(xversion, Sys_GetCommonVersionString()) && version > 7) {
    NET_OutOfBandPrint(NS_SERVER, from,
                       "error\nBad subversion. Server expects subversion %s "
                       "but client is %s\n",
                       Sys_GetCommonVersionString(), xversion);
    return;
  }

#endif

  newcl = NULL;

  // quick reject
  for (n = 0, cl = svs.clients; n < sv_maxclients->integer; n++, cl++) {

    /* Two 3.19 clients behind one address (two players at one home behind NAT,
     * or two clients on one PC) send the same qport, so "same address + same
     * qport" dropped the player already in the match ("dropped: silent",
     * 2026-11-26). Same port is still a reconnect; same qport only when the
     * xuid matches too (or one side has none, as before). */
    if (NET_CompareBaseAdr(from, &cl->netchan.remoteAddress) &&
        (from->port == cl->netchan.remoteAddress.port ||
         (cl->netchan.qport == qport &&
          SV_SameConnectXuid(cl, connect_xuid)))) {

      /*
      reconnectTime = (svs.time - cl->lastConnectTime);
      if (reconnectTime < (sv_reconnectlimit->integer * 1000)) {
              Com_Printf(CON_CHANNEL_SERVER,"%s -> reconnect rejected : too
      soon\n", NET_AdrToString (from)); NET_OutOfBandPrint( NS_SERVER, from,
      "print\nReconnect limit in effect... (%i)\n", (sv_reconnectlimit->integer
      - (reconnectTime / 1000))); return;

      }else{
              */
      if (cl->state == CS_CONNECTED) {
        Com_DPrintf(CON_CHANNEL_SERVER,
                    "Rejected connection from %s. DoS attack detected by "
                    "emulating client 1.8\n",
                    NET_AdrToString(&cl->netchan.remoteAddress));
        return;
      }

      SV_DropClient(cl, "silent");
      newcl = cl;
      Com_Printf(CON_CHANNEL_SERVER, "reconnected: %s\n",
                 NET_AdrToString(from));
      cl->lastConnectTime = svs.time;
      break;
      /*			}*/
    } else if (NET_CompareBaseAdr(from, &cl->netchan.remoteAddress) &&
               (cl->state == CS_CONNECTED || cl->state == CS_ZOMBIE)) {
      NET_OutOfBandPrint(
          NS_SERVER, from,
          "error\nConnection refused:\nAn uncompleted connection from %s has "
          "been detected\nPlease try again later\n",
          NET_AdrToString(&cl->netchan.remoteAddress));
      Com_DPrintf(
          CON_CHANNEL_SERVER,
          "Rejected connection from %s. This is a Fake-Player-DoS protection\n",
          NET_AdrToString(&cl->netchan.remoteAddress));
      return;
    }
  }

  // force the IP key/value pair so the game can filter based on ip
  Com_sprintf(ip_str, sizeof(ip_str), "%s", NET_AdrToConnectionString(from));
  Info_SetValueForKey(userinfo, "ip", ip_str);

#ifdef CODOL_SERVER
  /* QA 3.3.3.3 sends the name base64-encoded ("YUNsaWVudA==" = "aClient") */
  if (CODOL_DtlsQa()) {
    char decoded[64];
    if (CODOL_QADecodeBase64Name(Info_ValueForKey(userinfo, "name"), decoded,
                                 sizeof(decoded)))
      Info_SetValueForKey(userinfo, "name", decoded);
  }
#endif
  /* sv_allowColoredNames 1 (default) keeps ^1..^9, ^: and ^< (a name's ^;) in
   * names (ClientCleanName drops every other '^' sequence, ';' and control
   * characters); 0 strips colours */
  ClientCleanName(Info_ValueForKey(userinfo, "name"), nick, 33,
                  Cvar_VariableIntegerValue("sv_allowColoredNames") ? qtrue
                                                                    : qfalse);
  Info_SetValueForKey(userinfo, "name", nick);

  denied[0] = '\0';

  SV_PlayerBannedByip(from, denied, sizeof(denied));
  if (denied[0]) {
    NET_OutOfBandPrint(NS_SERVER, from, "error\n%s\n", denied);
    Com_Printf(CON_CHANNEL_SERVER,
               "Rejecting a connection from a banned network address: %s\n",
               NET_AdrToString(from));
    return;
  }

  if (version != sv_protocol->integer) {

#ifdef IW4OL_UPDATE
    if (version <= 7) {
      Com_Printf(CON_CHANNEL_SERVER,
                 "Have to fix up old client which reports version %d\n",
                 version);
    } else {
#endif
      if (version < 9) {
        NET_OutOfBandPrint(NS_SERVER, from,
                           "error\nThis server requires protocol version: %d\n"
                           "Please install the required client update\n",
                           sv_protocol->integer);
      } else {
#ifdef BETA_RELEASE
        NET_OutOfBandPrint(NS_SERVER, from,
                           "error\nThis server requires protocol version: %d\n"
                           "This is a beta server. Sorry, but you can not "
                           "connect to it with a release build of IW4OL.\n",
                           sv_protocol->integer);
#else
      if (version >= 21) {
        NET_OutOfBandPrint(NS_SERVER, from,
                           "error\nThis server requires protocol version: %d\n"
                           "Please restart CoD4 and see on the main-menu if a "
                           "new update is available\n"
                           "{OOBErrorParser protocolmismatch IW4OL" Q3_VERSION
                           " %d}",
                           sv_protocol->integer, sv_protocol->integer);
      } else {
        NET_OutOfBandPrint(NS_SERVER, from,
                           "error\nThis server requires protocol version: %d\n"
                           "To update to protocol version 21 please look in "
                           "the ingame server browser for an updating-server\n"
                           "or install the new client update manually\n"
                           "Note: Ingame autoupdate will not work",
                           sv_protocol->integer);
      }
#endif
      }
      Com_Printf(CON_CHANNEL_SERVER, "rejected connect from version %i\n",
                 version);
      return;

#ifdef IW4OL_UPDATE
    }
#endif
  }

  // find a client slot:
  // if "sv_privateClients" is set > 0, then that number
  // of client slots will be reserved for connections that
  // have "password" set to the value of "sv_privatePassword"
  // Info requests will report the maxclients as if the private
  // slots didn't exist, to prevent people from trying to connect
  // to a full server.
  // This is to allow us to reserve a couple slots here on our
  // servers so we can play without having to kick people.

  // Get new slot for client
  //  check for privateClient password
  password = Info_ValueForKey(userinfo, "password");
  if (!newcl) {
    if (!strcmp(password, sv_privatePassword->string)) {
      canreserved = qtrue;
    } else {
      canreserved = qfalse;
    }

    PHandler_Event(PLUGINS_ONPLAYERWANTRESERVEDSLOT, from, "", userinfo, 0,
                   &canreserved);
    if (canreserved == qtrue) {
      for (j = 0; j < sv_privateClients->integer; j++) {
        cl = &svs.clients[j];
        if (cl->state == CS_FREE) {
          newcl = cl;
          break;
        }
      }
    }
  }

  if (*sv_password->string && !Q_strncmp(sv_password->string, password, 32)) {
    validpassword = qtrue;
  } else {
    validpassword = qfalse;
  }

  if (*sv_password->string && !validpassword) {
    if (!sv_steamgroup ||
        !sv_steamgroup
             ->string[0]) // If server is in a Steamgroup we have to let him in
                          // and see later if he is a member of steam group
    {
      NET_OutOfBandPrint(
          NS_SERVER, from,
          "error\nThis server has set a join-password\n^1Invalid Password\n");
      Com_Printf(CON_CHANNEL_SERVER,
                 "Connection rejected from %s - Invalid Password\n",
                 NET_AdrToString(from));
      return;
    }
  }
  // Process queue
  for (i = 0; i < 10; i++) { // Purge all older players from queue
    if (svs.connectqueue[i].lasttime + 21 < Com_GetRealtime()) {
      svs.connectqueue[i].lasttime = 0;
      svs.connectqueue[i].firsttime = 0;
      svs.connectqueue[i].challengeslot = 0;
      svs.connectqueue[i].attempts = 0;
    }
  }
  for (i = 0; i < 10;
       i++) { // Move waiting players up in queue if there is a purged slot
    if (svs.connectqueue[i].lasttime != 0) {
      if (svs.connectqueue[i + 1].challengeslot ==
          svs.connectqueue[i].challengeslot) {
        svs.connectqueue[i + 1].lasttime = 0;
        svs.connectqueue[i + 1].firsttime = 0;
        svs.connectqueue[i + 1].challengeslot = 0;
        svs.connectqueue[i + 1].attempts = 0;
      }
    } else {
      memmove(&svs.connectqueue[i], &svs.connectqueue[i + 1],
              (9 - i) * sizeof(connectqueue_t));
    }
  }
  for (i = 0; i < 10; i++) { // Find highest slot or the one which is already
                             // assigned to this player
    if (svs.connectqueue[i].firsttime == 0 ||
        svs.connectqueue[i].challengeslot == challenge) {
      break;
    }
  }

  if (i == 0 && !newcl) {
    for (j = sv_privateClients->integer; j < sv_maxclients->integer; j++) {
      cl = &svs.clients[j];
      if (cl->state == CS_FREE) {
        newcl = cl;
        svs.connectqueue[0].lasttime = 0;
        svs.connectqueue[0].firsttime = 0;
        svs.connectqueue[0].challengeslot = 0;
        svs.connectqueue[0].attempts = 0;
        break;
      }
    }
  }

  if (!newcl) {
    if (i == 10) {
      NET_OutOfBandPrint(
          NS_SERVER, from,
          "error\nServer is full. More than 10 players are in queue.\n");
      return;
    } else {
      NET_OutOfBandPrint(NS_SERVER, from,
                         "print\nServer is full. %i players wait before you.\n",
                         i);
    }
    if (svs.connectqueue[i].attempts > 30) {
      NET_OutOfBandPrint(NS_SERVER, from,
                         "error\nServer is full. %i players wait before you.\n",
                         i);
      svs.connectqueue[i].attempts = 0;
    } else if (svs.connectqueue[i].attempts > 15 && i > 1) {
      NET_OutOfBandPrint(NS_SERVER, from,
                         "error\nServer is full. %i players wait before you.\n",
                         i);
      svs.connectqueue[i].attempts = 0;
    } else if (svs.connectqueue[i].attempts > 5 && i > 3) {
      NET_OutOfBandPrint(NS_SERVER, from,
                         "error\nServer is full. %i players wait before you.\n",
                         i);
      svs.connectqueue[i].attempts = 0;
    }
    if (svs.connectqueue[i].firsttime == 0) {
      svs.connectqueue[i].firsttime = Com_GetRealtime();
    }
    svs.connectqueue[i].attempts++;
    svs.connectqueue[i].lasttime = Com_GetRealtime();
    svs.connectqueue[i].challengeslot = challenge;

    return;
  }

  int bckbegintime;

  if (n < sv_maxclients->integer && newcl->lastPacketTime + 10000 > svs.time) {
    bckbegintime = newcl->updateBeginTime;
  } else {
    bckbegintime = 0;
  }

#ifdef IW4OL_UPDATE
  if (version <= 7 && newcl->challenge == challenge && newcl->state &&
      newcl->updateconnOK) {
    Com_Memset(newcl, 0x00, sizeof(client_t));
    newcl->updateconnOK = qtrue;

  } else {
#endif
    Com_Memset(newcl, 0x00, sizeof(client_t));

#ifdef IW4OL_UPDATE
  }
#endif

  newcl->updateBeginTime = bckbegintime;
#ifdef CODOL_SERVER
  CODOL_ResetClientInput((unsigned)(newcl - svs.clients));
  CODOL_PlayerLinkResetClient((int)(newcl - svs.clients));
  CODOL_ClearPlayerCommandNotifications((unsigned)(newcl - svs.clients));
  CODOL_ResetClientStats((unsigned)(newcl - svs.clients));
  /* Progression lives in the IW4-only root store, which is about to be
   * forgotten; write it out while the uid is still attached. */
  CODOL_SaveClientProgressIfAttached((unsigned)(newcl - svs.clients));
  /* Whoever held this slot may never have been dropped. Freeze their match
   * row while their session profile is still readable, so the report keeps
   * what they earned even when a different account takes the slot. */
  CODOL_MatchReportClientDropped((unsigned)(newcl - svs.clients));
  CODOL_DetachClientSecureProfile((unsigned)(newcl - svs.clients));
  /* A fresh connect reads the lobby's file, never a previous map's carry. */
  CODOL_DropCarriedSecureProfile((unsigned)(newcl - svs.clients));
  CODOL_SetClientConnectIdentity((unsigned)(newcl - svs.clients), 0);
  CODOL_ScriptProfileForgetLegacy((unsigned)(newcl - svs.clients));
  CODOL_DiveResetClient((unsigned)(newcl - svs.clients));
  CODOL_PmoveTraceResetClient((unsigned)(newcl - svs.clients));
  CODOL_PacingResetClient((unsigned)(newcl - svs.clients));
  CODOL_ResetClientOriginPolicy((unsigned)(newcl - svs.clients));
  CODOL_ResetScoreboardSkillWarning((unsigned)(newcl - svs.clients));
  CODOL_SetClientConnectIdentity((unsigned)(newcl - svs.clients),
                                 codol_connect_uid);
  CODOL_AutoBindClientSecureProfile((unsigned)(newcl - svs.clients), userinfo);
  CODOL_ResetClientSnapshotHistory((unsigned)(newcl - svs.clients));
#endif

  newcl->power = 0;             // Sets the default power for the client
  newcl->challenge = challenge; // save the challenge
                                // (build a new connection
                                // accept the new client
  // this is the only place a client_t is ever initialized)

  clientNum = newcl - svs.clients;

  denied[0] = '\0';

  // save the userinfo
  Q_strncpyz(newcl->userinfo, userinfo, sizeof(newcl->userinfo));

  PHandler_Event(PLUGINS_ONPLAYERCONNECT, clientNum, from, "", userinfo, 0,
                 denied, sizeof(denied));

  if (denied[0]) {
    NET_OutOfBandPrint(NS_SERVER, from, "error\n%s", denied);
    Com_Printf(CON_CHANNEL_SERVER, "Rejecting a connection from a ? player\n");

    svs.connectqueue[i].lasttime = 0;
    svs.connectqueue[i].firsttime = 0;
    svs.connectqueue[i].challengeslot = 0;
    svs.connectqueue[i].attempts = 0;
    return;
  }

  newcl->voicePacketCount = 0;
  newcl->sendVoice = 1;
  newcl->gentity = SV_GentityNum(clientNum);
  newcl->scriptId = Scr_AllocArray();
  newcl->protocol = version;

#ifdef IW4OL_UPDATE
  if (newcl->protocol != sv_protocol->integer) {
    newcl->needupdate = qtrue;
  } else {
    newcl->needupdate = qfalse;
  }

  if (!newcl->needupdate) {
#endif
    // get the game a chance to reject this connection or modify the userinfo
    denied2 = ClientConnect(clientNum, newcl->scriptId);

    if (denied2) {
      NET_OutOfBandPrint(NS_SERVER, from, "error\n%s\n", denied2);
      Com_Printf(CON_CHANNEL_SERVER, "Game rejected a connection: %s\n",
                 denied2);
      SV_FreeClientScriptId(newcl);
      return;
    }

#ifdef IW4OL_UPDATE
  }
#endif

  // save the address
  // init the netchan queue
  Netchan_Setup(NS_SERVER, &newcl->netchan, *from, qport, newcl->unsentBuffer,
                sizeof(newcl->unsentBuffer), newcl->fragmentBuffer,
                sizeof(newcl->fragmentBuffer));

#ifdef IW4OL_UPDATE

  if (!newcl->needupdate) {

#endif

#ifndef CODOL_SERVER
    if (SV_SetupReliableMessageProtocol(newcl) == qfalse) {
      NET_OutOfBandPrint(NS_SERVER, from, "error\nServer is out of memory\n");
      Com_Printf(CON_CHANNEL_SERVER,
                 "Server is out of memory. Refused to accept client %s\n",
                 nick);
      SV_FreeClientScriptId(newcl);
      return;
    }

#endif
    Com_Printf(CON_CHANNEL_SERVER,
               "Going from CS_FREE to CS_CONNECTED for %s num %i from: %s\n",
               nick, clientNum, NET_AdrToConnectionString(from));
#ifdef CODOL_SERVER
    CODOL_ClearSentToLobby(clientNum); /* a new player in this slot is not the
                                          one the last match sent away */
#endif

#ifdef IW4OL_UPDATE
  }
#endif

  newcl->state = CS_CONNECTED;
  newcl->nextSnapshotTime = svs.time;
  newcl->lastPacketTime = svs.time;
  newcl->lastConnectTime = svs.time;
  SV_CodolDebugHoldGamestate(newcl, 0);

  Q_strncpyz(newcl->xversion, Info_ValueForKey(userinfo, "xver"),
             sizeof(newcl->xversion));

#ifdef IW4OL_UPDATE
  if (newcl->needupdate) {
    newcl->state = CS_ZOMBIE;
    Com_Printf(CON_CHANNEL_SERVER,
               "Going from CS_FREE to CS_ZOMBIE for %s num %i from: %s\n", nick,
               clientNum, NET_AdrToConnectionString(from));
    newcl->nextSnapshotTime = 0x7fffffff;

  } else {
    Q_strncpyz(newcl->name, nick, sizeof(newcl->name));
    SV_UserinfoChanged(newcl);
  }

  if (!newcl->updateconnOK && newcl->needupdate) {
    if (newcl->updateBeginTime == 0) {
      newcl->updateBeginTime = svs.time;
    }
    if (svs.time - newcl->updateBeginTime > 18000) {
      NET_OutOfBandPrint(NS_SERVER, from, "error\n%s\n",
                         "Can not connect to server because the update backend "
                         "is unavailable\nTo join this server you have to "
                         "install the required update manually.");
      Com_Printf(CON_CHANNEL_SERVER,
                 "Rejected client %s because updatebackend is unavailable\n",
                 nick);
      SV_FreeClientScriptId(newcl);
      Com_Memset(newcl, 0, sizeof(client_t));
      return;
    }
    SV_ConnectWithUpdateProxy(newcl);
    return;
  }

#else
  Q_strncpyz(newcl->name, nick, sizeof(newcl->name));
  SV_UserinfoChanged(newcl);

#endif

#ifdef CODOL_SERVER
  NET_SendPacket(NS_SERVER, (int)codol_response_size, codol_response, from);
#else
#ifdef IW4OL_UPDATE

  // send the connect packet to the client
  if (sv_modStats->boolean && !newcl->needupdate) {

#else

  if (sv_modStats->boolean) {

#endif

    NET_OutOfBandPrint(NS_SERVER, from, "connectResponse %s",
                       fs_gameDirVar->string);
  } else {
    NET_OutOfBandPrint(NS_SERVER, from, "connectResponse");
  }
#endif
  // when we receive the first packet from the client, we will
  // notice that it is from a different serverid and that the
  // gamestate message was not just sent, forcing a retransmit
  newcl->gamestateMessageNum = -1; // newcl->gamestateMessageNum = -1;
  newcl->hasValidPassword = validpassword;

  // if this was the first client on the server, or the last client
  // the server can hold, send a heartbeat to the master.
  for (j = 0, cl = svs.clients, count = 0; j < sv_maxclients->integer;
       j++, cl++) {
    if (cl->state >= CS_CONNECTED) {
      count++;
    }
  }
  if (count == 1 || count == sv_maxclients->integer) {
    SV_Heartbeat_f();
  }
}

#ifdef IW4OL_UPDATE

#ifdef CODOL_SERVER
/* per client, the weapon its latest command asked for in 3.19's own numbering
 * (codoMP_319) */
unsigned codol_319_requested_weapon[MAX_CLIENTS],
    codol_319_requested_weapon2[MAX_CLIENTS],
    codol_319_requested_offhand[MAX_CLIENTS];
/* the last command received from each client, its weapon fields as sent (the
 * next packet's delta base) */
static uint16_t codol_319_last_weapon[MAX_CLIENTS],
    codol_319_last_offhand[MAX_CLIENTS], codol_319_last_alt[MAX_CLIENTS];
static unsigned char codol_319_last_valid[MAX_CLIENTS];
/* the whole last command: 3.19 encodes a packet's first command against its own
 * last command, every field, not only the weapons. Angles taken from the live
 * playerState instead read stale on every first command whose angle bits said
 * "unchanged": the server's yaw alternated between two values and walking went
 * sideways (Liberty alt fire, trace 2026-11-18). */
static codol_usercmd_t codol_319_last_cmd[MAX_CLIENTS];
static int
    codol_319_last_gamestate[MAX_CLIENTS]; /* valid only within the gamestate it
                                              was received in */
/* the decoded packet's commands, in order: the 3.19 weapon fields of command i
 * (see the execution loop) */
static unsigned codol_319_cmd_weapon[64], codol_319_cmd_weapon2[64],
    codol_319_cmd_offhand[64];
unsigned CODOL_319RequestedOffhand(int client) {
  return client >= 0 && client < MAX_CLIENTS
             ? codol_319_requested_offhand[client]
             : 0;
}
unsigned CODOL_319RequestedWeapon(int client) {
  return client >= 0 && client < MAX_CLIENTS
             ? codol_319_requested_weapon[client]
             : 0;
}
unsigned CODOL_319RequestedWeapon2(int client) {
  return client >= 0 && client < MAX_CLIENTS
             ? codol_319_requested_weapon2[client]
             : 0;
}
#endif

__optimize3 __regparm2 void SV_ReceiveStats(netadr_t *from, msg_t *msg) {

  unsigned short qport;
  client_t *cl;
  byte var_02;

  qport = MSG_ReadShort(msg);
  // find which client the message is from
  cl = SV_ReadPackets(from, qport);
  if (cl == NULL) {
    Com_DPrintf(CON_CHANNEL_SERVER,
                "SV_ReceiveStats: Received statspacket from disconnected "
                "remote client: %s qport: %d\n",
                NET_AdrToString(from), qport);
    return;
  }

#ifdef CODOL_SERVER
  {
    int index = MSG_ReadByte(msg);
    byte reply[64];
    size_t size;
    unsigned clientnum = (unsigned)(cl - svs.clients);
    if (CODOL_DtlsQa()) {
      /* QA has no qport: "stats" is followed by the piece number (byte), the
       * size of the whole zlib stream (short) and the piece (0x6D81A0), so the
       * qport and index read above are those three bytes. The client resends
       * the pieces the reply's mask names until it reads "statResponse 0"
       * (0x6D7E10). */
      unsigned piece = qport & 0xff,
               total = (unsigned)(qport >> 8) | (unsigned)index << 8;
      uint32_t missing = 0;
      /* codoMP_319: a 3.19 client that joined without a bdDTLS association
       * (r1-mod direct connect, or a lobby start the server holds no session
       * key for) talks plaintext from the address the connect admitted
       * (SV_ReadPackets matched it); its upload was dropped here and it timed
       * out at CS_CONNECTED. Accept it from that address. */
      if (msg->overflowed || index < 0 || msg->readcount > msg->cursize)
        return;
      if (!CODOL_ClientStatsMissing(clientnum)) {
        /* already stored: just repeat the acknowledgement */
      } else if ((missing = CODOL_ClientStatsAcceptQa(
                      clientnum, piece, total, msg->data + msg->readcount,
                      msg->cursize - msg->readcount))) {
        Com_DPrintf(CON_CHANNEL_SERVER,
                    "QA stats upload: client %u piece %u of a %u-byte stream, "
                    "missing 0x%x\n",
                    clientnum, piece, total, missing);
      } else {
        Com_Printf(CON_CHANNEL_SERVER,
                   "QA stats upload: client %u sent its %u-byte profile in %u "
                   "piece(s)\n",
                   clientnum, total,
                   (total + CODOL_QA_STATS_PIECE - 1) / CODOL_QA_STATS_PIECE);
        {
          /* The C1 gametype scripts read the public profile through C1's
           * mp/playerdata.def, which the QA/3.19 upload does not match; serve
           * them the lobby's C1 profile (codol_profilePath/mpdata) or a
           * synthesized schema-valid default when no seed file is present. */
          static uint8_t standin[CODOL_STATS_SIZE];
          const cvar_t *dir = Cvar_FindVar("codol_profilePath");
          int status = (dir && dir->string[0])
                           ? CODOL_ReadPublicProfile(dir->string, standin,
                                                     sizeof(standin))
                           : 0;
          int synthesized = 0;
          if (status == 0) {
            codol_structured_schema_t schema = {0};
            if (CODOL_LoadMountedStructuredSchema("mp/playerdata.def",
                                                  &schema) == 1 &&
                CODOL_SynthesizeDefaultProfile(&schema, standin,
                                               sizeof(standin))) {
              status = 1;
              synthesized = 1;
            }
            CODOL_FreeStructuredSchema(&schema);
          }
          if (status == 1)
            CODOL_ClientStatsSetQaStandIn(clientnum, standin);
          Com_Printf(
              CON_CHANNEL_SERVER,
              "QA public profile stand-in for client %d: %s\n", clientnum,
              status == 1   ? (synthesized ? "synthesized default" : "loaded")
              : status == 0 ? "no mpdata and schema unavailable"
                            : "unreadable or invalid");
        }
        /* the class guns, named before this client's gamestate: usable at its
         * first spawn */
        CODOL_319PrecomposeClientClasses(clientnum);
      }
      cl->lastPacketTime = svs.time;
      size = CODOL_WriteStatsResponse(reply, sizeof(reply), missing);
      if (size)
        NET_SendPacket(NS_SERVER, (int)size, reply, from);
      return;
    }
    if (!CODOL_NetworkAuthenticated(from) || msg->overflowed || index < 0 ||
        msg->readcount > msg->cursize ||
        !CODOL_AcceptClientStats(clientnum, (unsigned)index,
                                 msg->data + msg->readcount,
                                 msg->cursize - msg->readcount))
      return;
    cl->lastPacketTime = svs.time;
    size = CODOL_WriteStatsResponse(reply, sizeof(reply),
                                    CODOL_ClientStatsMissing(clientnum));
    if (size)
      NET_SendPacket(NS_SERVER, (int)size, reply, from);
  }
#else
  cl->receivedstats = 0x7F;
  var_02 = cl->receivedstats;
  var_02 = ~var_02;
  var_02 = var_02 & 127;
  cl->lastPacketTime = svs.time;

  NET_OutOfBandPrint(NS_SERVER, from, "statResponse %i", var_02);
#endif
}

#endif

/*
client->receivedstats reset by SV_SpawnServer
*/
void SV_ReceiveStats_f(client_t *cl, msg_t *msg) {
  int type, size, i, k;
  byte statsbuf[sizeof(cl->stats)];
  type = MSG_ReadByte(msg);
  if (type == 0) {
    cl->receivedstats = 1;
    return;
  }
  if (type != 1 && type != 2) {
    return;
  }
  size = MSG_ReadLong(msg);
  if (size != sizeof(cl->stats)) {
    SV_DropClient(cl, "Received stats data of invalid length");
  }
  if (cl->receivedstats == 1) {
    return; // Double requests due to map_rotate?
    // SV_DropClient(cl, "Received stats although it was not requested from
    // client");
  }
  MSG_ReadData(msg, statsbuf, sizeof(statsbuf));
  if (type != 2) {
    return;
    memcpy(&cl->stats, statsbuf, sizeof(cl->stats));
  } else {
    // Decrypt stats.
    /* For OVH Hosting's buggy firewalls making us mad!!!
    Need to CBC encrypt stats to fool it */
    symmetric_key skey;

    uint8_t key[16];
    uint32_t *ikey = (uint32_t *)key;
    ikey[0] = cl->challenge;
    ikey[1] = cl->challenge;
    ikey[2] = cl->challenge;
    ikey[3] = cl->challenge;

    uint8_t plaintext[16];
    uint8_t ciphertext[16];
    uint8_t iv[16] = {0x4f, 0x11, 0x62, 0xeb, 0x44, 0x61, 0x99, 0x66,
                      0xa4, 0xcf, 0x41, 0x73, 0x99, 0x12, 0x55, 0xb9};
    memcpy(ciphertext, iv, sizeof(ciphertext));

    rijndael_setup(key, 16, 0, &skey);
    for (i = 0; i < sizeof(cl->stats) / 16; ++i) {
      memcpy(ciphertext, statsbuf + 16 * i, sizeof(ciphertext));
      rijndael_ecb_decrypt(ciphertext, plaintext, &skey);

      for (k = 0; k < 16; ++k) // Cipher Block Chaining Mode
      {
        plaintext[k] ^= iv[k];
      }
      memcpy(iv, ciphertext, sizeof(iv));
      memcpy(((uint8_t *)&cl->stats) + 16 * i, plaintext, sizeof(plaintext));
    }
    rijndael_done(&skey);
  }
  Com_DPrintf(CON_CHANNEL_SERVER, "Received packet %i of stats data\n", 0);
  cl->receivedstats = 1;
}

qboolean SV_RequestStats(client_t *client) {
  msg_t msg;
  byte data[1024];
  if ((signed char)client->receivedstats == -1) {
    return qfalse;
  }
  if (client->receivedstats == 1) {
    return qtrue;
  }
  MSG_Init(&msg, data, sizeof(data));
  MSG_WriteLong(&msg, 0);
  MSG_WriteLong(&msg, clc_statscommands);
  MSG_WriteByte(&msg, 0);
  SV_SendReliableServerCommand(client, &msg);
  client->receivedstats = -1;
  return qfalse;
}

/*
=================
SV_UserinfoChanged

Pull specific info from a newly changed userinfo string
into a more C friendly form.
=================
*/
void SV_UserinfoChanged(client_t *cl) {
  char *val;
  char ip[128];
  int i;
  int len;
#ifdef CODOL_SERVER
  if (CODOL_DtlsQa()) {
    char decoded[64];
    if (CODOL_QADecodeBase64Name(Info_ValueForKey(cl->userinfo, "name"),
                                 decoded, sizeof(decoded)))
      Info_SetValueForKey(cl->userinfo, "name", decoded);
  }
#endif

  /*
          if(cl->state == CS_CONNECTED)
          {

                  // name for C code
                  Q_strncpyz( cl->name, Info_ValueForKey (cl->userinfo, "name"),
     sizeof(cl->name) ); if(!Q_isprintstring(cl->name) || strstr(cl->name,"&&")
     || strstr(cl->name,"///")){ Com_sprintf(cl->name, 16, "CID_%i", cl -
     svs.clients); cl->usernamechanged = UN_NEEDUID; Info_SetValueForKey(
     cl->userinfo, "name", cl->name); }else{ cl->usernamechanged =
     UN_VERIFYNAME;
                  }
                  Q_strncpyz(cl->shortname, cl->name, sizeof(cl->shortname));

          }else{
  */
  /*
          }
  */
  // rate command
  // if the client is on the same subnet as the server and we aren't running an
  // internet public server, assume they don't need a rate choke
  if (Sys_IsLANAddress(&cl->netchan.remoteAddress)) {
    cl->rate = 1048576; // lans should not rate limit
  } else {
    val = Info_ValueForKey(cl->userinfo, "rate");
#ifdef CODOL_SERVER
    /* C1 ships "rate 5000" (dial-up era). With a dozen players a
     * snapshot outgrows 5000 B/s, SV_RateMsec skips most of them and
     * remote players rubber-band (VPS 2026-09-27: Scar and Gunoftruth at
     * 5000; LAN clients are never limited, so local play hid it). Floor
     * internet clients at 25000 and give a client that names no rate
     * the server's sv_maxRate. */
    i = strlen(val) ? atoi(val) : sv_maxRate->integer;
    if (i < 25000) {
      i = 25000;
    }
    if (sv_maxRate->integer > 0 && i > sv_maxRate->integer) {
      i = sv_maxRate->integer;
    }
    cl->rate = i;
#else
    if (strlen(val)) {
      i = atoi(val);
      cl->rate = i;
      if (cl->rate < 2500) {
        cl->rate = 2500;
      } else if (cl->rate >= 25000) {
        cl->rate = sv_maxRate->integer;
      }
    } else {
      cl->rate = 5000;
    }
#endif
  }
  // snaps command
  val = Info_ValueForKey(cl->userinfo, "snaps");

  i = sv_fps->integer;

  if (strlen(val)) {
    i = atoi(val);

    if (i < 10)
      i = 10;
    else if (i > sv_fps->integer)
      i = sv_fps->integer;
  }

  cl->snapshotMsec = 1000 / i;

  val = Info_ValueForKey(cl->userinfo, "cl_voice");
  cl->sendVoice = atoi(val);

  // TTimo
  // maintain the IP information
  // the banning code relies on this being consistently present
  if (NET_IsLocalAddress(cl->netchan.remoteAddress))
    Q_strncpyz(ip, "localhost", sizeof(ip));
  else
    Com_sprintf(ip, sizeof(ip), "%s",
                NET_AdrToConnectionString(&cl->netchan.remoteAddress));

  val = Info_ValueForKey(cl->userinfo, "ip");

  if (val[0])
    len = strlen(ip) - strlen(val) + strlen(cl->userinfo);
  else
    len = strlen(ip) + 4 + strlen(cl->userinfo);

  if (len >= MAX_INFO_STRING)
    SV_DropClient(cl, "userinfo string length exceeded");
  else
    Info_SetValueForKey(cl->userinfo, "ip", ip);

  cl->wwwDownload = qfalse;
  if (Info_ValueForKey(cl->userinfo, "cl_wwwDownload"))
    cl->wwwDownload = qtrue;

  PHandler_Event(PLUGINS_ONCLIENTUSERINFOCHANGED, cl);
}

void SV_GetUsername(int clientNum, char *name, int maxlen) {
  if (clientNum < 0 || clientNum >= sv_maxclients->integer) {
    name[0] = '\0';
  } else {
    Q_strncpyz(name, svs.clients[clientNum].name, maxlen);
  }
}

/*
==================
SV_UpdateUserinfo_f
==================
*//*
static void SV_UpdateUserinfo_f( client_t *cl ) {
	Q_strncpyz( cl->userinfo, Cmd_Argv(1), sizeof(cl->userinfo) );

	SV_UserinfoChanged( cl );
	// call prog code to allow overrides
	VM_Call( gvm, GAME_CLIENT_USERINFO_CHANGED, cl - &svs.clients );
}*/

/*
=====================
SV_DropClient

Called when the player is totally leaving the server, either willingly
or unwillingly.  This is NOT called if the entire server is quiting
or crashing -- SV_FinalMessage() will handle that
=====================
*/

void SV_CloseAllClientHandles(client_t *drop) {
  if (drop->demorecording) {
    SV_StopRecord(drop);
  }

  SV_NotifySApiDisconnect(drop);
  SV_DisconnectXAC(drop);
  SV_CloseDownload(drop);
  SV_FreeClient(drop);
  SV_DisconnectReliableMessageProtocol(drop);
}

__cdecl void SV_DropClientInternal(client_t *drop, const char *reason,
                                   qboolean notifyOthers) {
  int i;
  int clientnum;
  char var_01[2];
  const char *dropreason;
  char clientName[64];
  char ssti[128];
  char psti[128];

  if (drop->state <= CS_ZOMBIE) {
    return; // already dropped
  }
#ifdef IW4OL_UPDATE
  if (drop->needupdate) {
    drop->state = CS_ZOMBIE;
    return;
  }
#endif

  Q_strncpyz(clientName, drop->name, sizeof(clientName));

  clientnum = drop - svs.clients;
#ifdef CODOL_SERVER
  CODOL_ResetClientInput(clientnum);
  CODOL_PlayerLinkResetClient((int)clientnum);
  CODOL_ClearPlayerCommandNotifications(clientnum);
  CODOL_ResetClientStats(clientnum);
  /* Progression lives in the IW4-only root store, which is about to be
   * forgotten; write it out while the uid is still attached. */
  CODOL_SaveClientProgressIfAttached(clientnum);
  /* The match report's XP delta is read out of the session secure profile,
   * so freeze this player's row before that profile is detached. */
  CODOL_MatchReportClientDropped(clientnum);
  CODOL_DetachClientSecureProfile(clientnum);
  CODOL_DropCarriedSecureProfile(clientnum);
  CODOL_SetClientConnectIdentity(clientnum, 0);
  CODOL_ScriptProfileForgetLegacy(clientnum);
  CODOL_ResetClientSnapshotHistory(clientnum);
#endif

  SV_SApiSteamIDToString(drop->playerid, psti, sizeof(psti));
  if (drop->steamid > 0) {
    SV_SApiSteamIDToString(drop->steamid, ssti, sizeof(ssti));
    SV_EnterLeaveLog("^4Client %s %s ^4left this server from slot %d with "
                     "steamid %s playerid %s",
                     drop->name, NET_AdrToString(&drop->netchan.remoteAddress),
                     clientnum, ssti, psti);
  } else
    SV_EnterLeaveLog(
        "^4Client %s %s ^4left this server from slot %d with playerid %s",
        drop->name, NET_AdrToString(&drop->netchan.remoteAddress), clientnum,
        psti);

  clientnum = drop - svs.clients;

  if (!reason)
    reason = "Unknown reason for dropping";

  Com_Printf(CON_CHANNEL_SERVER, "Player %s^7, %i dropped: %s\n", clientName,
             clientnum, reason);
  HL2Rcon_EventClientLeave(clientnum);

  PHandler_Event(PLUGINS_ONPLAYERDC, drop, reason); // Plugin event

  SV_CloseAllClientHandles(drop);

  if (!Q_stricmp(reason, "silent")) {
    // Just disconnect him and don't tell anyone about it
    if (drop->netchan.remoteAddress.type == NA_BOT) {
      drop->state = CS_FREE;                // become free now
      drop->netchan.remoteAddress.type = 0; // Reset the botflag
      Com_DPrintf(CON_CHANNEL_SERVER, "Going to CS_FREE for Bot %s\n",
                  clientName);
    } else {

      drop->state = CS_ZOMBIE; // become free in a few seconds
      Com_DPrintf(CON_CHANNEL_SERVER, "Going to CS_ZOMBIE for %s\n",
                  clientName);
    }
    return;
  }

  if (SEH_StringEd_GetString(reason)) {
    var_01[0] = 0x14;
    var_01[1] = 0;
  } else {
    var_01[0] = 0;
  }

  if (!Q_stricmp(reason, "EXE_DISCONNECTED")) {
    dropreason = "EXE_LEFTGAME";
  } else {
    dropreason = reason;
  }

  // tell everyone why they got dropped
  if (notifyOthers) {
    SV_SendServerCommand(NULL, "%c \"\x15%s^7 %s%s\"\0", 0x65, clientName,
                         var_01, dropreason);
  }

#ifndef CODOL_SERVER
  SV_SendServerCommandNoLoss(NULL, "%c %d", 0x4b, clientnum);
#else
  /* Not in CoDOL. IW3's 'K <clientnum>' ("client left") is C1's live
   * profile write: J (0x469ABA) and K (0x469AD5) share handler 0x468BD0,
   * which needs <offset> <data> pairs and raises Com_Error "190" at
   * 0x468C19 on an even argc. Every drop -- the bot filler kicking a bot
   * when a second human arrives -- therefore disconnected every human
   * with "disconnect EXE_DISCONNECTED 190" at once. The player
   * configstring cleared in ClientDisconnect already tells C1 the slot
   * is empty. */
#endif
  // add the disconnect command

  drop->reliableSent = drop->reliableSequence =
      drop->reliableAcknowledge; // Reset unsentBuffer and Sequence to ommit the
                                 // outstanding junk from beeing transmitted
  drop->netchan.unsentFragments = qfalse;
  SV_SendServerCommandNoLoss(drop, "%c \"%s\" PB\0", SV_WIRE_DISCONNECT_COMMAND,
                             dropreason);

  if (drop->netchan.remoteAddress.type == NA_BOT) {
    drop->state = CS_FREE;                // become free now
    drop->netchan.remoteAddress.type = 0; // Reset the botflag
    Com_DPrintf(CON_CHANNEL_SERVER, "Going to CS_FREE for Bot %s\n",
                clientName);
  } else {

    drop->state = CS_ZOMBIE; // become free in a few seconds
    Com_DPrintf(CON_CHANNEL_SERVER, "Going to CS_ZOMBIE for %s\n", clientName);
  }

#ifdef CODOL_SERVER
  /* The match is over for the lobby when the last human walks out, whether or
     not the gametype ever reached its own end. Report here rather than only at
     map change: an empty server can sit on the same map indefinitely, and the
     player is already back in the lobby asking for their profile. The state
     change above is what stops this client counting as connected. */
  if (!CODOL_MatchReportHumansConnected())
    CODOL_WriteMatchReport("disconnect");
#endif

  // if this was the last client on the server, send a heartbeat
  // to the master so it is known the server is empty
  // send a heartbeat now so the master will get up to date info
  // if there is already a slot for this ip, reuse it
  for (i = 0; i < sv_maxclients->integer; i++) {
    if (svs.clients[i].state >= CS_CONNECTED) {
      break;
    }
  }
  if (i == sv_maxclients->integer) {
    SV_Heartbeat_f();
  }
}

__cdecl void SV_DropClient(client_t *drop, const char *reason) {

  SV_DropClientInternal(drop, reason, qtrue);
}

__cdecl void SV_DropClientNoNotify(client_t *drop, const char *reason) {

  SV_DropClientInternal(drop, reason, qfalse);
}

/*
==================
SV_UserMove

The message usually contains all the movement commands
that were in the last three packets, so that the information
in dropped packets can be recovered.

On very fast clients, there may be multiple usercmd packed into
each of the backup packets.
==================
*/
__optimize3 __regparm3 void SV_UserMove(client_t *cl, msg_t *msg,
                                        qboolean delta) {
#ifdef CODOL_SERVER
  /* QA needs its own clc-move reader; without it a probe client must not be
   * parsed as C1. codol_qaUsermoveProbe turns the decoder on. */
  qboolean qa_move = CODOL_QAUsermoveProbeEnabled();
  if (CODOL_QAGamestateProbeEnabled() && !qa_move)
    return;
#endif
  int x, y, z;
  int i, key, clientNum;
  unsigned int *ackTime;
  unsigned int sysTime;
  int cmdCount;
  usercmd_t nullcmd;
#ifdef CODOL_SERVER
  usercmd_t cmds[CODOL_MAX_USERCMDS];
  codol_usercmd_t wireCmds[CODOL_MAX_USERCMDS];
  codol_usercmd_t wireBase;
  float codolOrigin[3];
  uint32_t codolOriginTime;
  static int qa_last_weapon[MAX_CLIENTS]; /* QA: last non-zero ps->weapon,
                                             re-requested while holstered */
#else
  usercmd_t cmds[MAX_PACKET_USERCMDS];
#endif
  usercmd_t *cmd, *oldcmd;
  playerState_t *ps;
  //	extclient_t *extcl;

  if (delta) {
    cl->deltaMessage = cl->messageAcknowledge;
  } else {
    cl->deltaMessage = -1;
  }

  if (cl->reliableSequence - cl->reliableAcknowledge >= MAX_RELIABLE_COMMANDS) {
    return;
  }

  cmdCount = MSG_ReadByte(msg);

  if (cmdCount < 1) {
    Com_Printf(CON_CHANNEL_SERVER, "cmdCount < 1\n");
    return;
  }

  if (cmdCount > (int)(sizeof(cmds) / sizeof(cmds[0]))) {
    Com_Printf(CON_CHANNEL_SERVER, "cmdCount > MAX_PACKET_USERCMDS\n");
    return;
  }

  // save time for ping calculation
  ackTime = &cl->frames[cl->messageAcknowledge & PACKET_MASK].messageAcked;
  sysTime = Sys_Milliseconds();
  if (*ackTime == 0xFFFFFFFF)
    *ackTime = sysTime;

  clientNum = cl - svs.clients;

  // use the checksum feed in the key
  key = sv.checksumFeed;
  // also use the message acknowledge
  key ^= cl->messageAcknowledge;
  // also use the last acknowledged server command in the key
  key ^= Com_HashKey(cl->reliableCommands[cl->reliableAcknowledge &
                                          (MAX_RELIABLE_COMMANDS - 1)]
                         .command,
                     32);
#ifdef CODOL_SERVER
  if (qa_move) {
    /* the client hashes what it stored for the acked command: "!" for a binary
     * one (CL_ParseBinaryServerCommand 0x46E470), not the 0x01+hex ring text.
     * Keying on the hex dropped every move sent while a playerdata command was
     * the newest acked one, so the client never entered the world
     * (intermittently, depending on timing). */
    const char *acked = cl->reliableCommands[cl->reliableAcknowledge &
                                             (MAX_RELIABLE_COMMANDS - 1)]
                            .command;
    key = CODOL_QAUsercmdKey(cl->messageAcknowledge, sv.checksumFeed,
                             (const byte *)(acked[0] == 1 ? "!" : acked), 32);
  } else
    key = CODOL_UsercmdKey(cl->messageAcknowledge, sv.checksumFeed,
                           (const byte *)cl
                               ->reliableCommands[cl->reliableAcknowledge &
                                                  (MAX_RELIABLE_COMMANDS - 1)]
                               .command,
                           32);
#endif

  ps = SV_GameClientNum(clientNum);

  oldcmd = &nullcmd;

  MSG_SetDefaultUserCmd(ps, oldcmd);

#ifdef CODOL_SERVER
  /* Script registration can occur after the previous outgoing snapshot.
   * Resolve the current native IDs before translating this input batch.
   * A server registry failure is not a malformed client message. */
  if (qa_move)
    CODOL_SetAllowMissingNativeWeapons(1);
  if (!CODOL_RefreshServerWeaponMappings())
    return;
  {
    /* C1 bases the first command on its cl.snap: the newest snapshot it
     * holds at this messageAcknowledge, after the current gamestate (C1
     * clears cl on a gamestate). Rebuild that base from the server's own
     * held wire state for the same frame, never from the live ps: the
     * live view angles and weapons differ from what the client holds. */
    const codol_snapshot_state_t *received = CODOL_HistoryReceivedState(
        CODOL_ClientSnapshotHistory((unsigned)clientNum),
        (uint32_t)cl->messageAcknowledge,
        cl->gamestateMessageNum > 0 ? (uint32_t)cl->gamestateMessageNum : 0u);
    if (qa_move) {
      /* No QA snapshot stream exists yet, so the delta base is the live
       * playerState rather than the QA frame the client encoded against.
       * Unchanged-field inheritance is therefore UNVERIFIED for QA: it is
       * exact for any field the client marked changed (the client sends a
       * full command whenever the base is not one it just predicted). */
      if (!CODOL_DefaultWireUsercmd(ps, &wireBase))
        memset(&wireBase, 0, sizeof(wireBase));
      /* The client encodes against its snapshot, whose weapons are QA ids (held
       * weapon as its composed id, field 39/17): an unchanged weapon field must
       * inherit that, not the C1 wire id the default base carries (120 read as
       * QA id 120 -> no weapon -> the "keep current weapon" fallback cancelled
       * every switch after its first command). */
      {
        int qa = CODOL_QAWeaponFromEngine((unsigned)ps->weapon);
        wireBase.weapon =
            (uint16_t)(qa > 0 ? CODOL_QAWeaponHeldIdFor(ps->clientNum,
                                                        (unsigned)ps->weapon)
                              : 0);
        qa = CODOL_QAWeaponFromEngine((unsigned)ps->offHandIndex);
        wireBase.offHandIndex = (uint16_t)(qa > 0 ? qa : 0);
        wireBase.altModeWeapon = 0;
        {
          /* 3.19 clients encode against 3.19 weapon numbers (codol_319_csmap.h)
           */
          wireBase.weapon = (uint16_t)CODOL_319WeaponForClient(
              ps->clientNum, (unsigned)ps->weapon);
          wireBase.offHandIndex =
              (uint16_t)CODOL_319WeaponFromEngine((unsigned)ps->offHandIndex);
          /* The client encodes a packet's first command against its own last
           * command: inherit the weapon fields from the last one received, as
           * it sent them. Built from the server's state, an unchanged field
           * decoded as the server's guess: every first command of a packet read
           * "Liberty, second 0" while the client held its alternate fire, and
           * the switch restarted every other command (2026-11-17). */
          if ((unsigned)clientNum < MAX_CLIENTS &&
              codol_319_last_valid[clientNum] &&
              codol_319_last_gamestate[clientNum] == cl->gamestateMessageNum) {
            wireBase = codol_319_last_cmd[clientNum];
            wireBase.weapon = codol_319_last_weapon[clientNum];
            wireBase.offHandIndex = codol_319_last_offhand[clientNum];
            wireBase.altModeWeapon = codol_319_last_alt[clientNum];
          }
        }
      }
    } else
      CODOL_DefaultWireUsercmdFromFields(received ? received->player : NULL,
                                         &wireBase);
  }
  if (qa_move) {
    uint32_t qaTrailer;
    if (!CODOL_ReadQAUsermoveMSGFrom(msg, key, (unsigned)cmdCount, &wireBase,
                                     wireCmds, CODOL_MAX_USERCMDS, codolOrigin,
                                     &codolOriginTime, &qaTrailer))
      return;
    (void)qaTrailer;
  } else if (!CODOL_ReadUsermoveMSGFrom(msg, key, (unsigned)cmdCount, &wireBase,
                                        wireCmds, CODOL_MAX_USERCMDS,
                                        codolOrigin, &codolOriginTime))
    return;
  if (qa_move && cmdCount > 0 && (unsigned)clientNum < MAX_CLIENTS) {
    /* the packet's last command as the client sent it (before the rewrite to C1
     * wire ids below): the next packet's first command is encoded against it */
    codol_319_last_weapon[clientNum] = wireCmds[cmdCount - 1].weapon;
    codol_319_last_offhand[clientNum] = wireCmds[cmdCount - 1].offHandIndex;
    codol_319_last_alt[clientNum] = wireCmds[cmdCount - 1].altModeWeapon;
    codol_319_last_cmd[clientNum] = wireCmds[cmdCount - 1];
    codol_319_last_valid[clientNum] = 1;
    codol_319_last_gamestate[clientNum] = cl->gamestateMessageNum;
  }
  {
    /* set codol_traceUsercmdBase 1: one line per usermove with the delta
     * base and the first decoded command (compare with C1's own base at
     * MSG_WriteDeltaUsercmdKey 0x59fa30, [esp+8]). */
    static cvar_t *trace;
    if (!trace)
      trace = Cvar_FindVar("codol_traceUsercmdBase");
    /* codol_traceUsercmdBase is registered with Cvar_RegisterInt
     * (codol_network.c), so its value lives in the integer union member.
     * Reading ->string here reinterpreted the value as a pointer: at level 1
     * it passed 0x1 to atoi and the server SIGSEGV'd on the first human
     * usermove, leaving the client blank at CS_PRIMED. */
    if (trace && trace->integer)
      Com_Printf(
          CON_CHANNEL_SERVER,
          "CoDOL usercmd base %d: ack %d n %d base p%04x y%04x w%u/%u/%u b%x"
          " | cmd0 t%u p%04x y%04x b%x dir%u w%u/%u | live view %.3f %.3f "
          "delta %.3f %.3f psw %u pm %d/%x | org %.1f %.1f %.1f vel %.1f %.1f "
          "ct %d sv %d svs %d spd %d | client org %.1f %.1f %.1f t %u\n",
          clientNum, cl->messageAcknowledge, cmdCount, wireBase.angles[0],
          wireBase.angles[1], wireBase.weapon, wireBase.altModeWeapon,
          wireBase.offHandIndex, wireBase.buttons, wireCmds[0].serverTime,
          wireCmds[0].angles[0], wireCmds[0].angles[1], wireCmds[0].buttons,
          (unsigned)wireCmds[0].direction, (unsigned)wireCmds[0].weapon,
          (unsigned)wireCmds[0].offHandIndex, ps->viewangles[0],
          ps->viewangles[1], ps->delta_angles[0], ps->delta_angles[1],
          (unsigned)ps->weapon, ps->pm_type, (unsigned)ps->pm_flags,
          ps->origin[0], ps->origin[1], ps->origin[2], ps->velocity[0],
          ps->velocity[1], ps->commandTime, level.time, svs.time, ps->speed,
          codolOrigin[0], codolOrigin[1], codolOrigin[2], codolOriginTime);
  }
#endif

  for (i = 0; i < cmdCount; i++) {
    cmd = &cmds[i];
#ifdef CODOL_SERVER
    /* QA 3.3.3.3 sets button bit 0x10000000 on every command (observed constant
     * b10000000 while walking around in game). For C1, CODOL_FilterUsercmd
     * reads that bit as "input blocked" and zeroes the direction nibble, which
     * froze the QA player in place with free mouse look. The bit carries no C1
     * meaning for QA. */
    if (qa_move) {
      /* QA names weapons by net-const slot; CODOL_ToEngineUsercmd expects C1
       * wire ids */
      int w;
      {
        /* codol_319TraceAnims: each change of a 3.19 client's buttons, to map
         * its reload/inspect bits */
        static uint32_t last_buttons[MAX_CLIENTS];
        if (CODOL_319TraceWeaponAnims() && (unsigned)clientNum < MAX_CLIENTS &&
            last_buttons[clientNum] != wireCmds[i].buttons) {
          Com_Printf(CON_CHANNEL_SERVER,
                     "3.19 buttons client %d: %08x -> %08x\n", clientNum,
                     last_buttons[clientNum], wireCmds[i].buttons);
          last_buttons[clientNum] = wireCmds[i].buttons;
        }
      }
      wireCmds[i].buttons &= ~UINT32_C(0x10000000);
      {
        static unsigned qa_last_cmd_weapon[MAX_CLIENTS];
        unsigned requested = wireCmds[i].weapon;
        /* the 3.19 client's own weapon number, before it is rewritten to a C1
         * wire id below: codoMP_319's PM_Weapon takes it as it is (a composed
         * gun's alternate fire has no engine weapon at all) */
        if ((unsigned)clientNum < MAX_CLIENTS) {
          codol_319_requested_weapon[clientNum] = requested;
          /* 3.19's MSG_WriteDeltaUsercmdKey (sub_66F410) writes the weapon
           * fields as cmd+20, cmd+24, cmd+22: the reader's "offHandIndex"
           * is 3.19's +24 (the offhand) and its "altModeWeapon" is +22, the
           * second weapon of the pair (ps+1020; 0x424470 needs it for a type-3
           * alternate fire, else weapon 0) */
          codol_319_requested_weapon2[clientNum] = wireCmds[i].altModeWeapon;
          codol_319_requested_offhand[clientNum] = wireCmds[i].offHandIndex;
          /* per command too: the execution loop below sets the three again for
           * the command it runs, so a packet's earlier commands are not run
           * with its last command's weapon requests (a switch, an
           * alternate-fire toggle or a throw landed on the wrong command or not
           * at all, 2026-11-17) */
          if (i < 64) {
            codol_319_cmd_weapon[i] = requested;
            codol_319_cmd_weapon2[i] = wireCmds[i].altModeWeapon;
            codol_319_cmd_offhand[i] = wireCmds[i].offHandIndex;
          }
        }
        w = CODOL_319WeaponToC1WireOwned(ps, requested);
        if (requested != qa_last_cmd_weapon[clientNum]) {
          qa_last_cmd_weapon[clientNum] = requested;
          PMW_PRINTF(CON_CHANNEL_SERVER,
                     "CoDOL QA weapon request: client %d qa %u -> wire %d "
                     "(holding engine %d)\n",
                     clientNum, requested, w, ps->weapon);
        }
      }
      wireCmds[i].weapon = (uint16_t)(w > 0 ? w : 0);
      w = CODOL_319WeaponToC1WireOwned(ps, wireCmds[i].offHandIndex);
      wireCmds[i].offHandIndex = (uint16_t)(w > 0 ? w : 0);
      /* 3.19 clients name the alternate fire in 3.19 numbers too (codoMP_319's
       * PM_Weapon toggles alt mode only while this field is set, 0x42AA10); the
       * QA lookup turned it into 0 */
      w = CODOL_319WeaponToC1WireOwned(ps, wireCmds[i].altModeWeapon);
      wireCmds[i].altModeWeapon = (uint16_t)(w > 0 ? w : 0);
      /* QA never fills usercmd.weapon (cgameUserCmdWeapon stays 0); the C1
       * weapon code reads this staged wire command, so a 0 here is a switch to
       * "none" after the spawn gate. Hold the current weapon instead (C1 wire
       * id of the engine index). */
      /* The C1 code holsters to weapon 0 for mantles/ladders and re-raises
       * whatever the next command asks for; QA asks for nothing, so remember
       * the last held weapon per client. */
      if (ps->weapon)
        qa_last_weapon[clientNum] = ps->weapon;
      if (!wireCmds[i].weapon && (ps->weapon || qa_last_weapon[clientNum])) {
        w = CODOL_WeaponToWire(
            (unsigned)(ps->weapon ? ps->weapon : qa_last_weapon[clientNum]));
        if (w > 0)
          wireCmds[i].weapon = (uint16_t)w;
        else {
          static int qa_wire_miss_time;
          if (svs.time - qa_wire_miss_time > 2000) {
            qa_wire_miss_time = svs.time;
            Com_Printf(CON_CHANNEL_SERVER,
                       "CoDOL QA weapon: no C1 wire id for engine weapon %d "
                       "(kept 0)\n",
                       ps->weapon);
          }
        }
      }
    }
    CODOL_ToEngineUsercmd(&wireCmds[i], cmd, ps->weapon, ps->offHandIndex);
    CODOL_ApplySpawnWeaponGate(ps, cmd);
    /* QA 3.3.3.3 never fills usercmd.weapon: it comes from cl+0x3608 (IW4
     * cgameUserCmdWeapon), which its cgame leaves at 0, so after the 200 ms
     * spawn gate C1's PM_Weapon_CheckForChange honoured the 0 and the player
     * ended up holding nothing (psw 0, no viewmodel). Treat 0 as "keep the
     * current weapon" for QA clients. */
    if (qa_move && CODOL_UsercmdWeapon(cmd) == 0 &&
        (ps->weapon || qa_last_weapon[clientNum]))
      CODOL_UsercmdSetWeapon(
          cmd, (unsigned)(ps->weapon ? ps->weapon : qa_last_weapon[clientNum]));
#else
    MSG_ReadDeltaUsercmdKey(msg, key, oldcmd, cmd);
#endif
    if (!BG_IsWeaponValid(ps, CODOL_UsercmdWeapon(cmd))) {
      CODOL_UsercmdSetWeapon(cmd, ps->weapon);
    }
    if (!BG_IsWeaponValid(ps, cmd->offHandIndex)) {
      cmd->offHandIndex = ps->offHandIndex;
    }

    oldcmd = cmd;
  }

#ifdef CODOL_SERVER
  memcpy(cl->predictedOrigin, codolOrigin, sizeof(codolOrigin));
  cl->predictedOriginServerTime = codolOriginTime;
  /* One usermove packet, carrying cmdCount commands.  How many packets a
   * snapshot window contains -- and how many commands each carries -- is the
   * whole question behind the alternating ps.commandTime advance. */
  CODOL_PacingPacket((unsigned)clientNum, (int)cmdCount);
  /* The decomposition of this disagreement is NOT done here: the usercmds
   * this packet carries have not been simulated yet (SV_ClientThink runs
   * after the parse loop below), so the client is reporting a predicted
   * origin for a command the server has not run.  It is done from
   * CODOL_ReadOriginVelocityFlag in src/sv_snapshot.c instead, where the
   * command has run and where the rov gate makes the same comparison. */
#else
  x = MSG_ReadLong(msg);
  y = MSG_ReadLong(msg);
  z = MSG_ReadLong(msg);
  memcpy(&cl->predictedOrigin[0], &x, sizeof(x));
  memcpy(&cl->predictedOrigin[1], &y, sizeof(y));
  memcpy(&cl->predictedOrigin[2], &z, sizeof(z));
  cl->predictedOriginServerTime = MSG_ReadLong(msg);
#endif

  // TTimo
  // catch the no-cp-yet situation before SV_ClientEnterWorld
  // if CS_ACTIVE, then it's time to trigger a new gamestate emission
  // if not, then we are getting remaining parasite usermove commands, which we
  // should ignore

  if (sv_pure->integer != 0 && cl->pureAuthentic == 0 /*&& !cl->gotCP*/) {
    if (cl->state == CS_ACTIVE) {
      // we didn't get a cp yet, don't assume anything and just send the
      // gamestate all over again
      Com_DPrintf(CON_CHANNEL_SERVER,
                  "%s: didn't get cp command, resending gamestate\n", cl->name);
      SV_SendClientGameState(cl);
    }
    return;
  }

  // if this is the first usercmd we have received
  // this gamestate, put the client into the world
  if (cl->state == CS_PRIMED) {
#ifdef CODOL_SERVER
    CODOL_RecordUsercmd(clientNum, &wireCmds[0]);
    CODOL_StageNetworkCommandInput(clientNum, &wireCmds[0]);
#endif
    SV_ClientEnterWorld(cl, &cmds[0]);
#ifdef CODOL_SERVER
    /* EnterWorld consumes staging when it accepts lastUsercmd. Its
     * locked-out/pure rejection paths must not leave pending raw input. */
    CODOL_DiscardStagedWeaponInput(clientNum);
#endif
    return;
    // the moves can be processed normaly
  }

  if (cl->state != CS_ACTIVE) {
    cl->deltaMessage = -1;
    return;
  }

  // usually, the first couple commands will be duplicates
  // of ones we have previously received, but the servertimes
  // in the commands will cause them to be immediately discarded
  for (i = 0; i < cmdCount; i++) {
#ifdef CODOL_SERVER
    /* Before any skip: C1 predicts each command with the raw command
     * numbered just before it as oldcmd, executed or not. */
    CODOL_PmoveC1NoteWireCommand((unsigned)clientNum, &wireCmds[i]);
#endif
    // if this is a cmd from before a map_restart ignore it
    if (cmds[i].serverTime > cmds[cmdCount - 1].serverTime) {
      continue;
    }
    // extremely lagged or cmd from before a map_restart
    // if ( cmds[i].serverTime > svs.time + 3000 ) {
    //	continue;
    //}
    // don't execute if this is an old cmd which is already executed
    // these old cmds are included when cl_packetdup > 0
    if (cmds[i].serverTime <= cl->lastUsercmd.serverTime) { // Q3_MISSIONPACK
      //		if ( cmds[i].serverTime > cmds[cmdCount-1].serverTime )
      //{
#ifdef CODOL_SERVER
      /* An equal-millisecond command is still the next command's
       * oldcmd in the client's prediction; keep its raw buttons. An
       * older resend is not newer than anything already bound. */
      if (cmds[i].serverTime == cl->lastUsercmd.serverTime)
        CODOL_NoteSkippedNetworkCommandInput(clientNum, &wireCmds[i]);
#endif
      continue; // from just before a map_restart
    }

    cl->clFrames++;
#ifdef CODOL_SERVER
    /* Keep the raw extension paired with the command SV_ClientThink
     * accepts. Synchronous clients consume sess.cmd later in G_RunClient;
     * a rejected future command must not replace that command's buttons. */
    if (cmds[i].serverTime - svs.time <= 20000)
      CODOL_RecordUsercmd(clientNum, &wireCmds[i]);
#endif

#ifdef CODOL_SERVER
    /* The raw CoDOL word belonging to this native command, staged for the
     * acceptance point below to bind or drop. */
    CODOL_StageNetworkCommandInput(clientNum, &wireCmds[i]);
    if (qa_move && (unsigned)clientNum < MAX_CLIENTS && i < 64) {
      codol_319_requested_weapon[clientNum] = codol_319_cmd_weapon[i];
      codol_319_requested_weapon2[clientNum] = codol_319_cmd_weapon2[i];
      codol_319_requested_offhand[clientNum] = codol_319_cmd_offhand[i];
    }
#endif

#ifdef CODOL_SERVER
    {
      int weaponBefore = ps->weapon;
      SV_ClientThink(cl, &cmds[i]);
      if (qa_move && ps->weapon != weaponBefore)
        Com_Printf(CON_CHANNEL_SERVER,
                   "CoDOL QA weapon: client %d ps->weapon %d -> %d at %d (cmd "
                   "wire w%u eng w%u, pm %d/%x, buttons %x)\n",
                   clientNum, weaponBefore, ps->weapon, svs.time,
                   (unsigned)wireCmds[i].weapon, CODOL_UsercmdWeapon(&cmds[i]),
                   ps->pm_type, (unsigned)ps->pm_flags, wireCmds[i].buttons);
      /* Weapon hand state the QA client is sent: 1 s per client. */
      {
        static int qa_wstate_next[MAX_CLIENTS];
        if (qa_move && svs.time >= qa_wstate_next[clientNum]) {
          qa_wstate_next[clientNum] = svs.time + 1000;
          PMW_PRINTF(CON_CHANNEL_SERVER,
                     "CoDOL QA wstate: client %d weapon %d state %d time %d "
                     "delay %d anim %x flags %x pm %d/%x cmdw %u\n",
                     clientNum, ps->weapon, ps->weaponstate, ps->weaponTime,
                     ps->weaponDelay, (unsigned)ps->weapAnim,
                     (unsigned)ps->weapFlags, ps->pm_type,
                     (unsigned)ps->pm_flags, CODOL_UsercmdWeapon(&cmds[i]));
        }
      }
    }
#else
    SV_ClientThink(cl, &cmds[i]);
#endif

    PHandler_Event(PLUGINS_ONCLIENTMOVECOMMAND, cl, &cmds[i]);

    if (cl->demorecording && !cl->demowaiting &&
        cl->demofile.handleFiles.file.o)
      SV_WriteDemoArchive(cl);
  }
}

void SV_ClientCalcFramerate() {
  int i;
  client_t *cl;
  static int oldtime = 0;

  int now = Sys_Milliseconds();
  int elapsed = now - oldtime;
  if (elapsed <= 0) {
    elapsed = 1;
  }

  int calcfactor = ((1000 << 8) / (elapsed << 8));

  for (i = 0, cl = svs.clients; i < sv_maxclients->integer; ++i, ++cl) {
    if (cl->state == CS_ACTIVE) {
      cl->clFPS = cl->clFrames * calcfactor;
    } else {
      cl->clFPS = 0;
    }
    cl->clFrames = 0;
  }
  oldtime = now;
}

/*
==================
SV_ClientEnterWorld
==================
*/
void SV_ClientEnterWorld(client_t *client, usercmd_t *cmd) {
  int clientNum;
  gentity_t *ent;
  mvabuf;
  char ssti[128];
  char psti[128];

  if (client->lockedout) {
    return;
  }

  if (client->netchan.remoteAddress.type != NA_BOT &&
      ((sv_pure->integer != 0 && client->pureAuthentic == 0)))
    return;

#ifdef CODOL_SERVER
  /* A map restart (SV_ClearServer) drops every attached secure profile
   * while the client stays connected; the gametype's connect callback
   * runs again on the new level and reads it. Re-attach from the same
   * userinfo before the game sees the client. */
  /* Training bots use CSV loadouts and match-local script counters. They
   * have no authenticated account and must not attach the shared profile. */
  if (client->netchan.remoteAddress.type != NA_BOT &&
      !CODOL_ClientSecureProfile((unsigned)(client - svs.clients), NULL))
    CODOL_AutoBindClientSecureProfile((unsigned)(client - svs.clients),
                                      client->userinfo);
  /* Account scripts run synchronously in ClientBegin. An incomplete
   * connection must never enter them and shut down the whole match. */
  if (client->netchan.remoteAddress.type != NA_BOT &&
      !CODOL_ClientSecureProfile((unsigned)(client - svs.clients), NULL)) {
    SV_DropClient(
        client, "Secure player profile unavailable; reconnect from the lobby");
    return;
  }
#endif
  Com_DPrintf(CON_CHANNEL_SERVER, "Going from CS_PRIMED to CS_ACTIVE for %s\n",
              client->name);
  client->state = CS_ACTIVE;

  // set up the entity for the client
  clientNum = client - svs.clients;
  ent = SV_GentityNum(clientNum);
  ent->s.number = clientNum;
  client->gentity = ent;

  client->deltaMessage = -1;
  client->nextSnapshotTime = svs.time; // generate a snapshot immediately
  client->enteredWorldTime = svs.time;

  if (cmd) {
    client->lastUsercmd = *cmd;
#ifdef CODOL_SERVER
    /* Initial acceptance bypasses SV_ClientThink. Bind before ClientBegin
     * can run script spawn; its synthetic think saves/restores this input. */
    CODOL_BindExecutedWeaponInput((unsigned)clientNum, cmd);
#endif
  }

  // a bad cp command was sent, drop the client
  if (client->netchan.remoteAddress.type != NA_BOT && sv_pure->integer != 0 &&
      client->pureAuthentic == 2) {
    SV_DropClient(client, "EXE_UNPURECLIENTDETECTED");
    return;
  }

  // call the game begin function
  ClientBegin(clientNum);

  SV_SApiSteamIDToString(client->playerid ? client->playerid : client->steamid,
                         psti, sizeof(psti));

  // It was never intended to make a new demo for each fast_restart.
  // SV_SpawnServer() stops the demo and cleans the name which did not happen
  // here which resulted in strange naming bug

  if (sv_autodemorecord->boolean && !client->demorecording &&
      (client->netchan.remoteAddress.type == NA_IP ||
       client->netchan.remoteAddress.type == NA_IP6)) {
    SV_RecordClient(client, va("demo_%s_", psti));
  }

  if (client->connectedTime == 0 &&
      (client->netchan.remoteAddress.type == NA_IP ||
       client->netchan.remoteAddress.type == NA_IP6)) {
    if (client->steamid != 0) {
      SV_SApiSteamIDToString(client->steamid, ssti, sizeof(ssti));
      SV_EnterLeaveLog("^5Client %s %s ^5entered this server in slot %d with "
                       "steamid %s playerid %s",
                       client->name,
                       NET_AdrToString(&client->netchan.remoteAddress),
                       clientNum, ssti, psti);
      client->power = Auth_GetClPowerBySteamID(client->steamid);
    } else {
      SV_EnterLeaveLog(
          "^5Client %s %s ^5entered this server in slot %d with playerid %s",
          client->name, NET_AdrToString(&client->netchan.remoteAddress),
          clientNum, psti);
    }
  }

  if (client->connectedTime == 0) {
    client->connectedTime = svs.time;
  }

  HL2Rcon_EventClientEnterWorld(clientNum);
  PHandler_Event(PLUGINS_ONCLIENTENTERWORLD, client);
}

/* V2-style custom bot names: sv_botNames names a text file with one name per
 * line (blank lines and lines starting with // or # are skipped). It is looked
 * up in the game search path (main/ or the mod folder) and then in fs_homepath,
 * and re-read whenever it is needed, so edits apply from the next bot or map.
 * Colour codes follow sv_allowColoredNames, as for players; names shorter than
 * 3 characters are skipped.
 *
 * Two users: the training-bot script (_codol_bots.gsc) names its bots from
 * scr_codol_botname0..15, which SV_SetBotNameDvars fills from the file
 * (shuffled) at every map start, and addTestClient() without a name takes a
 * random name no connected client is using. Either falls back to its old names
 * ("Training N", "bot<slot>") when there is no file, the dvar is empty or the
 * file holds no usable name. */
#define SV_BOTNAMES_MAX 256
#define SV_BOTNAME_DVARS 16
static qboolean SV_BotNameInUse(const char *name) {
  int k;
  for (k = 0; k < sv_maxclients->integer; k++) {
    if (svs.clients[k].state != CS_FREE &&
        !Q_stricmp(svs.clients[k].name, name))
      return qtrue;
  }
  return qfalse;
}

static int SV_LoadBotNames(char names[][33], int max, qboolean skipConnected) {
  char file[MAX_QPATH];
  char *buf = NULL;
  int count = 0, len;
  char *p, *line;
  qboolean colors =
      Cvar_VariableIntegerValue("sv_allowColoredNames") ? qtrue : qfalse;

  Cvar_VariableStringBuffer("sv_botNames", file, sizeof(file));
  if (!file[0])
    return 0;
  len = FS_ReadFile(file, (void **)&buf);
  if (len <= 0 || !buf) {
    if (buf)
      FS_FreeFile(buf);
    buf = NULL;
    len = FS_SV_ReadFile(file, (void **)&buf);
  }
  if (len <= 0 || !buf) {
    if (buf)
      FS_FreeFile(buf);
    return 0;
  }

  for (p = buf; *p && count < max;) {
    char *end;
    int k;
    qboolean taken = qfalse;

    line = p;
    while (*p && *p != '\n' && *p != '\r')
      p++;
    end = p;
    while (*p == '\n' || *p == '\r')
      p++;
    *end = '\0';
    while (*line == ' ' || *line == '\t')
      line++;
    if (!line[0] || line[0] == '#' || (line[0] == '/' && line[1] == '/'))
      continue;

    ClientCleanName(line, names[count], 33, colors);
    if (strlen(names[count]) < 3)
      continue;
    if (skipConnected && SV_BotNameInUse(names[count]))
      taken = qtrue;
    for (k = 0; !taken && k < count; k++) {
      if (!Q_stricmp(names[k], names[count]))
        taken = qtrue;
    }
    if (!taken)
      count++;
  }
  FS_FreeFile(buf);
  return count;
}

static unsigned int SV_BotNameRandom(unsigned int n) {
  unsigned int r;
  Com_RandomBytes((byte *)&r, sizeof(r));
  return n ? r % n : 0;
}

static qboolean SV_PickBotName(char *out, int outSize) {
  static char names[SV_BOTNAMES_MAX][33];
  int count = SV_LoadBotNames(names, SV_BOTNAMES_MAX, qtrue);

  if (count == 0)
    return qfalse;
  Q_strncpyz(out, names[SV_BotNameRandom((unsigned int)count)], outSize);
  return qtrue;
}

void SV_SetBotNameDvars(void) {
  static char names[SV_BOTNAMES_MAX][33];
  char tmp[33];
  int count = SV_LoadBotNames(names, SV_BOTNAMES_MAX, qfalse);
  int i, j;

  if (count == 0)
    return; /* leave the dvars alone: a launcher may have set them */
  for (i = count - 1; i > 0; i--) {
    j = (int)SV_BotNameRandom((unsigned int)(i + 1));
    Q_strncpyz(tmp, names[i], sizeof(tmp));
    Q_strncpyz(names[i], names[j], sizeof(names[i]));
    Q_strncpyz(names[j], tmp, sizeof(names[j]));
  }
  for (i = 0; i < SV_BOTNAME_DVARS; i++)
    Cvar_Set(va("scr_codol_botname%d", i), i < count ? names[i] : "");
  Cvar_VariableStringBuffer("sv_botNames", tmp, sizeof(tmp));
  Com_Printf(CON_CHANNEL_SERVER, "Bot names: %d of %d from %s\n",
             count < SV_BOTNAME_DVARS ? count : SV_BOTNAME_DVARS, count, tmp);
}

gentity_t *SV_AddBotClient(char *requested_name) {

  int i;
  unsigned short qport;
  client_t *cl = NULL;
  const char *denied;
  char name[36];
  char userinfo[MAX_INFO_STRING];
  netadr_t botnet;
  usercmd_t ucmd;
  mvabuf;

  // Find a free serverslot for our bot
  for (i = sv_privateClients->integer; i < sv_maxclients->integer; i++) {
    cl = &svs.clients[i];
    if (cl->state == CS_FREE) {
      break;
    }
  }
  if (i == sv_maxclients->integer)
    return NULL; // No free slot

  if (!requested_name) {
    if (!SV_PickBotName(name, sizeof(name)))
      Q_strncpyz(name, va("bot%d", i), sizeof(name));
  } else {
    Q_strncpyz(name, requested_name, sizeof(name));
    /* the training-bot script cycles its name pool, so with more bots than
     * names it asks for one already in use: take an unused one from
     * sv_botNames, else number it ("Soap 2"); admin tools tell players apart by
     * name */
    if (SV_BotNameInUse(name) && !SV_PickBotName(name, sizeof(name))) {
      int n;
      for (n = 2; n < 100; n++) {
        char base[30];
        Q_strncpyz(base, requested_name, sizeof(base));
        Q_strncpyz(name, va("%s %d", base, n), sizeof(name));
        if (!SV_BotNameInUse(name))
          break;
      }
    }
  }

  // Connect our bot

  Com_RandomBytes((byte *)&qport, sizeof(short));

  *userinfo = 0;

  Info_SetValueForKey(userinfo, "cg_predictItems", "1");
  Info_SetValueForKey(userinfo, "color", "4");
  Info_SetValueForKey(userinfo, "head", "default");
  Info_SetValueForKey(userinfo, "model", "multi");
  Info_SetValueForKey(userinfo, "snaps", "20");
  Info_SetValueForKey(userinfo, "rate", "99999");
  Info_SetValueForKey(userinfo, "name", name);
  Info_SetValueForKey(userinfo, "protocol", va("%i", sv_protocol->integer));
  Info_SetValueForKey(userinfo, "qport", va("%hi", qport));

  Com_Memset(&botnet, 0, sizeof(botnet));
  botnet.type = NA_BOT;
  Info_SetValueForKey(userinfo, "ip", NET_AdrToString(&botnet));

  // gotnewcl:
  Com_Memset(cl, 0x00, sizeof(client_t));
#ifdef CODOL_SERVER
  CODOL_ResetClientInput((unsigned)(cl - svs.clients));
  CODOL_PlayerLinkResetClient((int)(cl - svs.clients));
  CODOL_ClearPlayerCommandNotifications((unsigned)(cl - svs.clients));
  CODOL_ResetClientStats((unsigned)(cl - svs.clients));
  /* Progression lives in the IW4-only root store, which is about to be
   * forgotten; write it out while the uid is still attached. */
  CODOL_SaveClientProgressIfAttached((unsigned)(cl - svs.clients));
  CODOL_DetachClientSecureProfile((unsigned)(cl - svs.clients));
  CODOL_DropCarriedSecureProfile((unsigned)(cl - svs.clients));
  CODOL_SetClientConnectIdentity((unsigned)(cl - svs.clients), 0);
  CODOL_ScriptProfileForgetLegacy((unsigned)(cl - svs.clients));
  CODOL_ResetClientSnapshotHistory((unsigned)(cl - svs.clients));
#endif

  cl->power = 0; // Sets the default power for the client
  // (build a new connection
  // accept the new client
  // this is the only place a client_t is ever initialized)
  Q_strncpyz(cl->legacy_pbguid, "BOT-Client", 33); // save the pbguid

  // save the userinfo
  Q_strncpyz(cl->userinfo, userinfo, 1024);

  cl->voicePacketCount = 0;
  cl->sendVoice = 0;
  cl->gentity = SV_GentityNum(i);
  cl->scriptId = Scr_AllocArray();

  denied = ClientConnect(i, cl->scriptId);
  if (denied) {
    Com_Printf(CON_CHANNEL_SERVER, "Bot couldn't connect: %s\n", denied);
    SV_FreeClientScriptId(cl);
    return NULL;
  }
  Com_Printf(CON_CHANNEL_SERVER,
             "Going from CS_FREE to CS_CONNECTED for %s num %i\n", name, i);

  // save the addressgamestateMessageNum
  // init the netchan queue
  Netchan_Setup(NS_SERVER, &cl->netchan, botnet, qport, cl->unsentBuffer,
                sizeof(cl->unsentBuffer), cl->fragmentBuffer,
                sizeof(cl->fragmentBuffer));

  /*	for(index = 0; index < MAX_RELIABLE_COMMANDS; index++ ){
                  if(index < MAX_RELIABLE_COMMANDS / 2){
                          cl->reliableCommands[index] =
     &cl->lowReliableCommands[index & (MAX_RELIABLE_COMMANDS - 1)]; } else {
                          cl->reliableCommands[index] =
     &svs.extclients[i].highReliableCommands[index & (MAX_RELIABLE_COMMANDS -
     1)];
                  }
          }
  */
  cl->state = CS_CONNECTED;
  cl->nextSnapshotTime = svs.time;
  cl->lastPacketTime = svs.time;
  cl->lastConnectTime = svs.time;

  SV_UserinfoChanged(cl);

  Q_strncpyz(cl->name, name, sizeof(cl->name));

  /* ClientSetUsername(i, name); */

  SV_UpdateClientConfigInfo(cl);

  // when we receive the first packet from the client, we will
  // notice that it is from a different serverid and that the
  // gamestate message was not just sent, forcing a retransmit
  cl->gamestateMessageNum = -1; // newcl->gamestateMessageNum = -1;

  cl->canNotReliable = 1;
  // Let enter our new bot the game

  Com_Memset(&ucmd, 0, sizeof(ucmd));

  SV_ClientEnterWorld(cl, &ucmd);

  return SV_GentityNum(i);
}

/*
============
SV_RemoveAllBots
============
*/

void SV_RemoveAllBots() {

  int i;
  client_t *cl;

  for (i = 0, cl = svs.clients; i < sv_maxclients->integer; i++, cl++) {
    if (cl->netchan.remoteAddress.type == NA_BOT && cl->state > CS_FREE) {
#ifdef CODOL_SERVER
      /* Only a level load removes every bot (SV_PreLevelLoad). The
       * humans get a new gamestate next, and C1 executes commands queued
       * before that gamestate after it, at the new level's first
       * snapshot: IW3's "<bot> dropped" line, one per bot, showed up as
       * a burst of game messages on the freshly loaded map. The bots
       * are not leaving the match; drop them without the notice. */
      SV_DropClientNoNotify(cl, NULL);
#else
      SV_DropClient(cl, NULL);
#endif
    }
  }
}

/*
============
SV_RemoveBot
============
*/

gentity_t *SV_RemoveBot() {

  int i;
  client_t *cl;

  for (i = 0, cl = svs.clients; i < sv_maxclients->integer; i++, cl++) {
    if (cl->netchan.remoteAddress.type == NA_BOT && cl->state > CS_FREE) {
      SV_DropClient(cl, "EXE_DISCONNECTED");
      return SV_GentityNum(i);
    }
  }
  return NULL;
}

typedef enum {
  DLSUBCMD_SERVERDL,
  DLSUBCMD_FILEINIT,
  DLSUBCMD_WWWRD,
  DLSUBCMD_FAIL
} downloadSubcommands_t;

/*
==================
SV_WWWRedirect

Send the client the full url of the http/ftp download server
==================
*/

void SV_WWWRedirect(client_t *cl, msg_t *msg) {

  Com_sprintf(cl->wwwDownloadURL, sizeof(cl->wwwDownloadURL), "%s/%s",
              sv_wwwBaseURL->string, cl->downloadName);

  Com_Printf(CON_CHANNEL_SERVER, "Redirecting client '%s' to %s\n", cl->name,
             cl->wwwDownloadURL);

  cl->wwwDownloadStarted = qtrue;

  MSG_WriteByte(msg, DLSUBCMD_WWWRD); // SubCommand
  MSG_WriteString(msg, cl->wwwDownloadURL);
  MSG_WriteLong(msg, cl->downloadSize);
  MSG_WriteLong(msg, (int32_t)sv_wwwDlDisconnected->boolean);

  cl->wwwDl_var01 = qfalse;

  if (cl->download) {
    FS_FCloseFile(cl->download);
  }

  cl->download = 0;
  //*cl->downloadName = 0;
}

/*
==================
SV_WriteDownloadToClient

Check to see if the client wants a file, open it if needed and start pumping the
client Fill up msg with data
==================
*/

__cdecl void SV_WriteDownloadToClient(client_t *cl) {
#ifdef CODOL_SERVER
  if (*cl->downloadName) {
    SV_DropClient(
        cl, "IW4OL file download protocol is unsupported by this CoDOL server");
  }
#else
  char errorMessage[1024];
  byte downloadBlock[0xffff];
  int blockSize, filepos, remaining;
  msg_t msg;
  byte data[0xffff + 64];

  if (!*cl->downloadName) {
    return; // Nothing being downloaded
  }

  if (cl->wwwDlAck) {
    return;
  }

  if (!cl->download) {
    // We open the file here
    // DHM - Nerve
    // CVE-2006-2082
    // validate the download against the list of pak files
    if (!FS_VerifyPak(cl->downloadName)) {
      // will drop the client and leave it hanging on the other side. good for
      // him
      SV_DropClient(cl, "illegal download request");
      return;
    }

    MSG_Init(&msg, data, sizeof(data));
    MSG_WriteLong(&msg, 0); // Size = 0
    MSG_WriteLong(&msg, svc_download);

    if (!sv_allowDownload->integer ||
        (cl->downloadSize =
             FS_SV_FOpenFileRead(cl->downloadName, &cl->download)) <= 0) {
      // cannot auto-download file
      if (!sv_allowDownload->integer) {
        Com_Printf(CON_CHANNEL_SERVER,
                   "clientDownload: %d : \"%s\" download disabled",
                   cl - svs.clients, cl->downloadName);

        if (sv_pure->integer) {
          Com_sprintf(errorMessage, sizeof(errorMessage),
                      "EXE_AUTODL_SERVERDISABLED_PURE\x15%s", cl->downloadName);
        } else {
          Com_sprintf(errorMessage, sizeof(errorMessage),
                      "EXE_AUTODL_SERVERDISABLED\x15%s", cl->downloadName);
        }

      } else {
        Com_Printf(CON_CHANNEL_SERVER,
                   "clientDownload: %d : \"%s\" file not found on server\n",
                   cl - svs.clients, cl->downloadName);
        Com_sprintf(errorMessage, sizeof(errorMessage),
                    "EXE_AUTODL_FILENOTONSERVER\x15%s", cl->downloadName);
      }
      MSG_WriteByte(&msg, DLSUBCMD_FAIL); // SubCommand
      MSG_WriteString(&msg, errorMessage);
      SV_SendReliableServerCommand(cl, &msg);

      cl->wwwDl_var01 = 0;
      if (cl->download) {
        FS_FCloseFile(cl->download);
      }
      cl->download = 0;
      *cl->downloadName = 0;

      return;
    }

    Com_Printf(CON_CHANNEL_SERVER, "clientDownload: %d : begining \"%s\"\n",
               cl - svs.clients, cl->downloadName);

    if (sv_wwwDownload->boolean && cl->wwwDownload && !cl->wwwDl_failed) {
      MSG_WriteByte(&msg, DLSUBCMD_FILEINIT);
      MSG_WriteLong(&msg, cl->downloadSize);
      SV_WriteChecksumInfo(&msg, cl->downloadName);
      SV_SendReliableServerCommand(cl, &msg);

      MSG_Clear(&msg);
      MSG_WriteLong(&msg, 0); // Size = 0
      MSG_WriteLong(&msg, svc_download);
      SV_WWWRedirect(cl, &msg);
      SV_SendReliableServerCommand(cl, &msg);
      cl->wwwDlAck = qtrue; // Reliable transport = ack will always succeed
      return;
    }

    // Init
    cl->downloadCurrentBlock = cl->downloadClientBlock = cl->downloadXmitBlock =
        0;
    cl->downloadCount = 0;
    // No block has been requested yet - waiting for client to tell which block
    // it wants
    cl->downloadEOF = qtrue;
    cl->downloadNumBytes = 0;
    cl->downloadBeginOffset = 0;
    cl->wwwDownloadStarted = 0;
    cl->wwwDl_failed = 0;

    MSG_WriteByte(&msg, DLSUBCMD_FILEINIT);
    MSG_WriteLong(&msg, cl->downloadSize);
    SV_WriteChecksumInfo(&msg, cl->downloadName);
    SV_SendReliableServerCommand(cl, &msg);
    return;
  }

  if (cl->downloadEOF) {
    return;
  }

  int i, numdl;

  for (i = 0, numdl = 0; i < sv_maxclients->integer; ++i) {
    if (svs.clients[i].state >= CS_CONNECTED &&
        svs.clients[i].downloadXmitBlock > 0) {
      ++numdl;
    }
  }

  if (numdl < 1) {
    numdl = 1;
  }

  int maxblockrate =
      (sv_maxDownloadRate->integer * 1024) / numdl / sv_fps->integer;

  int rate = ReliableMessageGetDataSendWindowSize(cl->reliablemsg.netstate);
  if (rate < 10000) {
    rate = 10000;
  }

  int outbuffersize =
      ReliableMessageGetSendBufferSize(cl->reliablemsg.netstate);

  if (outbuffersize > 2 * rate) {
    return;
  }

  int buffersize = 2 * rate / sv_fps->integer;

  //	Com_Printf(CON_CHANNEL_SERVER, "clientDownload: %d : Max blockrate
  //\"%d\" Buffersize: %d\n", cl - svs.clients, maxblockrate, buffersize);

  if (buffersize > maxblockrate) {
    buffersize = maxblockrate;
    if (buffersize < 600) {
      buffersize = 600;
    }
  } else if (buffersize < 300) {
    return;
  }

  cl->downloadBlockSize = buffersize;
  if (cl->downloadBlockSize < 1200) {
    cl->downloadBlockSize = 1200;
  }

  if (cl->downloadBlockSize > sizeof(downloadBlock)) {
    cl->downloadBlockSize = sizeof(downloadBlock);
  }

  remaining =
      cl->downloadBeginOffset + cl->downloadNumBytes - cl->downloadCount;

  filepos = cl->downloadCount;

  // No data to download - EOF
  if (cl->downloadNumBytes <= 0 || remaining <= 0) {
    cl->downloadEOF = qtrue; // We have added the EOF block
    blockSize = 0;
  } else {
    if (remaining < cl->downloadBlockSize) {
      cl->downloadBlockSize = remaining;
    }

    blockSize = FS_Read(downloadBlock, cl->downloadBlockSize, cl->download);
    if (blockSize <= 0) {
      // EOF right now
      cl->downloadEOF = qtrue; // We have added the EOF block
      blockSize = 0;
      filepos = cl->downloadCount;
    } else {
      cl->downloadCount += blockSize;
    }
  }

  MSG_Init(&msg, data, sizeof(data));
  MSG_WriteLong(&msg, 0); // Size = 0
  MSG_WriteLong(&msg, svc_download);
  MSG_WriteByte(&msg, DLSUBCMD_SERVERDL); // SubCommand
  MSG_WriteLong(&msg, filepos);
  MSG_WriteShort(&msg, blockSize);
  MSG_WriteData(&msg, downloadBlock, blockSize);

  Com_DPrintf(
      CON_CHANNEL_SERVER,
      "clientDownload: %d : writing position %d with %d bytes of %d bytes\n",
      cl - svs.clients, filepos, blockSize, cl->downloadSize);

  cl->downloadSendTime = svs.time;
  SV_SendReliableServerCommand(cl, &msg);
#endif
}

#ifdef _LAGDEBUG

// Hit counter
typedef struct {
  unsigned int lastcleared;
  int hitcount;
} dbghitcounter_t;
dbghitcounter_t hitcounter[64]; // ALL Clients

#endif

/*
================
SV_SendClientGameState

Sends the first message from the server to a connected client.
This will be sent on the initial connection and upon each new map load.

It will be resent if the client acknowledges a later message but has
the wrong gamestate.
================
*/
#ifdef CODOL_SERVER
/* When each client's gamestate last went out; paces the lost-gamestate
 * resend in SV_ExecuteClientMessage. */
#define CODOL_GAMESTATE_RESEND_MS 3000
static int codol_gamestate_sent_time[MAX_CLIENTS];
#endif

void SV_SendClientGameState(client_t *client) {
#ifdef CODOL_DEBUG_BUILD
  {
    int slot = client - svs.clients;
    if (slot >= 0 && slot < MAX_CLIENTS)
      codol_debug_hold_gamestate_until[slot] = 0;
  }
#endif
#ifdef CODOL_SERVER
  int previousState = client->state, previousGamestate = client->gamestateSent;
  int previousMessageNum = client->gamestateMessageNum,
      previousReliableSent = client->reliableSent;
  int previousPure = client->pureAuthentic;
  int codolPacket, codolWireAck;
  qboolean codolSent;
#endif
  msg_t msg;
  byte msgBuffer[MAX_MSGLEN];
  qboolean sapi, stats, returnNow;
  char banrejectmsg[1024];
  uint64_t playerid;
  uint64_t steamid;

#ifdef _LAGDEBUG

  dbghitcounter_t *dbgc = &hitcounter[client - svs.clients];
  unsigned int time = Sys_Milliseconds();
  if (dbgc->lastcleared + 300 < time) {
    dbgc->lastcleared = time;
    if (dbgc->hitcount > 80) {
      Com_DPrintfLogfile("Hitcount exceeded 80 in SV_SendClientGameState for "
                         "client %d Count %d\n",
                         client - svs.clients, dbgc->hitcount);
      void **traces;
      char **symbols;
      int numFrames;
      int i;

      Com_DPrintfLogfile("---------- Begin Backtrace ----------\n");
      traces = malloc(65536 * sizeof(void *));
      numFrames = backtrace(traces, 65536);
      symbols = backtrace_symbols(traces, numFrames);
      for (i = 0; i < numFrames; i++)
        Com_DPrintfLogfile("%5d: %s\n", numFrames - i - 1, symbols[i]);
      free(traces);
#ifdef _WIN32
      Com_DPrintfLogfile("Backtrace is not supported for Windows\n");
#endif
      Com_DPrintfLogfile("-------- Backtrace Completed --------\n");
    }
    dbgc->hitcount = 0;
  }
  dbgc->hitcount++;

#endif

  if (client->needupdate) {
    return;
  }

  while (client->state != CS_FREE && client->netchan.unsentFragments) {
    SV_Netchan_TransmitNextFragment(client);
  }

#ifdef CODOL_SERVER
  sapi = 1; /* codoMP_319: plaintext 3.19 peers too */
  stats = CODOL_ClientStatsUpload((unsigned)(client - svs.clients)) != NULL;
#else
  sapi = SV_ConnectSApi(client);
  stats = SV_RequestStats(client);
#endif

  if (!sapi || !stats) {
    return;
  }

  playerid = client->playerid;
  steamid = client->steamidPending;

  if (playerid == 0) {
    playerid = steamid;
  }

  returnNow = qfalse;
  banrejectmsg[0] = '\0';

  PHandler_Event(PLUGINS_ONPLAYERGOTAUTHINFO, &client->netchan.remoteAddress,
                 &playerid, &steamid, banrejectmsg, &returnNow, client);
  if (returnNow) {
    return;
  }

  if (banrejectmsg[0] ||
      SV_PlayerIsBanned(client->playerid, client->steamid,
                        &client->netchan.remoteAddress, client->name,
                        banrejectmsg, sizeof(banrejectmsg))) {
    SV_DropClient(client, banrejectmsg);
    return;
  }

#ifndef CODOL_SERVER
  SV_ConnectXAC(client);
#endif

  SV_SetServerStaticHeader();

  if (client->state < CS_PRIMED) {
    serverStatus_Write();
  }

  if (client->gamestateMessageNum ==
      -1) // It is the 1st time he connects to this server and receives a
          // gamestate. Limit that to this event
  {
    SV_UpdateClientConfigInfo(
        client); // Let everyone know about this client additional information
                 // (Clantag + Username atm.)
    Auth_ApplyUndercoverStatus(client);
  }

  Com_DPrintf(CON_CHANNEL_SERVER, "SV_SendClientGameState() for %s\n",
              client->name);
  Com_DPrintf(CON_CHANNEL_SERVER,
              "Going from CS_CONNECTED to CS_PRIMED for %s\n", client->name);
  client->state = CS_PRIMED;
  client->pureAuthentic = 0;

  // when we receive the first packet from the client, we will
  // notice that it is from a different serverid and that the
  // gamestate message was not just sent, forcing a retransmit
  client->gamestateMessageNum = client->netchan.outgoingSequence;

  MSG_Init(&msg, msgBuffer, sizeof(msgBuffer));

  MSG_ClearLastReferencedEntity(&msg);

  // NOTE, MRE: all server->client messages now acknowledge
  // let the client know which reliable clientCommands we have received
  MSG_WriteLong(&msg, client->lastClientCommand);

  // send any server commands waiting to be sent first.
  // we have to do this cause we send the client->reliableSequence
  // with a gamestate and it sets the clc.serverCommandSequence at
  // the client side
#ifdef CODOL_SERVER
  /* QA probe: the ring holds C1-indexed configstring commands and QA binary
   * commands (0x01 + hex) that must never go out as svc 1 text; a resent
   * gamestate carrying them killed the QA client. Its own snapshot path sends
   * the binary ones. */
  if (!CODOL_QAGamestateProbeEnabled())
#endif
    SV_UpdateServerCommandsToClient(client, &msg);

#ifdef CODOL_SERVER
  /* One ordinary CoDOL netchan message: reliable ACK, commands, gamestate.
   * IW4OL's extra reliable/config-data envelope is not part of this protocol.
   */
  SV_WriteGameState(&msg, client);
  if (msg.overflowed) {
    client->state = previousState;
    client->gamestateSent = previousGamestate;
    client->gamestateMessageNum = previousMessageNum;
    client->reliableSent = previousReliableSent;
    client->pureAuthentic = previousPure;
    SV_GetServerStaticHeader();
    Com_PrintError(CON_CHANNEL_SERVER,
                   "CoDOL gamestate rejected (metadata or message capacity)\n");
    return;
  }
  codolPacket = client->netchan.outgoingSequence;
  codolWireAck =
      (int)((uint32_t)msg.data[0] | ((uint32_t)msg.data[1] << 8) |
            ((uint32_t)msg.data[2] << 16) | ((uint32_t)msg.data[3] << 24));
  codolSent = SV_SendMessageToClient(&msg, client);
  SV_CodolTraceAckPublication(client, "gamestate", codolPacket, codolWireAck,
                              codolSent, qfalse);
  if (!codolSent) {
    /* A delayed drop may have changed the state during send. Do not revive
     * that client; only roll back a still-primed delivery attempt. */
    if (client->state == CS_PRIMED) {
      client->state = previousState;
      client->gamestateSent = previousGamestate;
      client->gamestateMessageNum = previousMessageNum;
      client->reliableSent = previousReliableSent;
      client->pureAuthentic = previousPure;
    }
    SV_GetServerStaticHeader();
    return;
  }
  CODOL_QAClientSentGamestate((int)(client - svs.clients));
#else
  MSG_WriteByte(&msg, svc_EOF);
  SV_SendMessageToClient(&msg, client);

  MSG_Clear(&msg);
  MSG_WriteLong(&msg, 0);
  MSG_WriteLong(&msg, svc_gamestate);
  // send the gamestate
  SV_WriteGameState(&msg, client);

  MSG_WriteLong(&msg, svs.configDataSequence);

  MSG_WriteLong(&msg, client - svs.clients);

  // write the checksum feed
  MSG_WriteLong(&msg, sv.checksumFeed);
  MSG_WriteLong(&msg, 0);

  // NERVE - SMF - debug info
  Com_DPrintf(CON_CHANNEL_SERVER,
              "Sending %i bytes in gamestate to client: %i\n", msg.cursize,
              client - svs.clients);

  // deliver this to the client

  SV_SendReliableServerCommand(client, &msg);
#endif

  SV_GetServerStaticHeader();

  // Gamestate contains all the config updates. So we acknowledge here all old
  // messages
  client->configDataAcknowledge = svs.configDataSequence;

  //	Com_DPrintf(CON_CHANNEL_SERVER,"configDataAcknowledge is now %d and
  // configDataSequence is now %d\n", client->configDataAcknowledge,
  // svs.configDataSequence);

#ifdef CODOL_SERVER
  /* The gamestate carries every current configstring; nothing recorded
   * before it is owed any more. */
  CODOL_ClearDeferredConfigstrings(client);
  codol_gamestate_sent_time[client - svs.clients] = svs.time;
#endif
  client->gamestateSent = 1;
#ifdef CODOL_SERVER
  /* C1 runs the commands queued before this gamestate after it; re-send
   * every configstring such a stale "d" would overwrite (see sv_main.c). */
  if (!CODOL_QAGamestateProbeEnabled())
    CODOL_ReassertConfigstringsAfterGamestate(client);
#endif
}

/*
==================
SV_CloseDownload

clear/free any download vars
==================
*/
static void SV_CloseDownload(client_t *cl) {
  // EOF
  if (cl->download) {
    FS_FCloseFile(cl->download);
  }
  cl->download = 0;
  *cl->downloadName = 0;
  cl->downloadXmitBlock =
      0; // reset so we can still count clients downloading from server
}

/*
===========================================================================

USER CMD EXECUTION

===========================================================================
*/

/*
===================
SV_ExecuteClientMessage

Parse a client packet
===================
*/

__optimize3 __regparm2 void SV_ExecuteClientMessage(client_t *cl, msg_t *msg) {
  int c, clnum;
  int serverId;
  static const char *clc_strings[256] = {"clc_move",          "clc_moveNoDelta",
                                         "clc_clientCommand", "clc_EOF",
                                         "clc_nop",           "clc_sApiData"};

  msg_t decompressMsg;
  byte buffer[NETCHAN_FRAGMENTBUFFER_SIZE + 1];

  MSG_Init(&decompressMsg, buffer, sizeof(buffer));

#ifdef CODOL_SERVER
  /* CoDOL's decrypted body is the interleaved message stream directly.
   * Applying CoD4's Huffman decoder here destroys command framing. */
  if (msg->readcount < 0 || msg->readcount > msg->cursize ||
      msg->cursize - msg->readcount >= decompressMsg.maxsize)
    return;
  MSG_WriteData(&decompressMsg, msg->data + msg->readcount,
                msg->cursize - msg->readcount);
#else
  decompressMsg.cursize = MSG_ReadBitsCompress(
      msg->data + msg->readcount, msg->cursize - msg->readcount,
      decompressMsg.data, decompressMsg.maxsize);
#endif
  if (decompressMsg.cursize == decompressMsg.maxsize) {
    SV_DropClient(cl, "SV_ExecuteClientMessage: Client sent oversize message");
    return;
  }

  clnum = cl - svs.clients;

  if (sv_shownet->integer == clnum) {
    Com_Printf(CON_CHANNEL_SERVER, "------------------\n");
  }

  serverId = cl->serverId;

#ifdef CODOL_SERVER
  if ((serverId & 0xff) != (sv_serverid->integer & 0xff))
#else
  if ((serverId & 0xffffff00) != (sv.start_frameTime & 0xffffff00) &&
      !cl->wwwDl_var01 && !cl->wwwDownloadStarted && !cl->wwwDlAck)
#endif
  {
#ifdef CODOL_SERVER
    /* CoDOL sends the gamestate as one ordinary netchan message, not
     * through IW4OL's retransmitting reliable envelope, so one lost
     * fragment loses all of it and C1 waits on its "setting up game"
     * screen forever (loopback never loses one; the internet does). A
     * client still on the old serverId that has acknowledged a later
     * message -- the 1 Hz keepalive every primed client gets -- has
     * provably missed it: send it again, at most once per
     * CODOL_GAMESTATE_RESEND_MS so a large gamestate has time to land. */
    SV_CodolTraceStaleServerId(cl, serverId);
    {
      /* Diagnostic, every 5 s per client while it is on a stale serverId. */
      static int codol_stale_log_time[MAX_CLIENTS];
      if (svs.time - codol_stale_log_time[clnum] >= 5000 ||
          svs.time < codol_stale_log_time[clnum]) {
        codol_stale_log_time[clnum] = svs.time;
        Com_Printf(CON_CHANNEL_SERVER,
                   "CoDOL: %s on stale serverId %d (server %d) state %d ack %d "
                   "gamestate %d out %d sent %d\n",
                   cl->name, serverId & 0xff, sv_serverid->integer & 0xff,
                   cl->state, cl->messageAcknowledge, cl->gamestateMessageNum,
                   cl->netchan.outgoingSequence, cl->gamestateSent);
      }
    }
    if (!cl->gamestateSent) {
      /* The first gamestate, as IW4OL sends it. */
#ifdef CODOL_DEBUG_BUILD
      if (clnum >= 0 && clnum < MAX_CLIENTS &&
          codol_debug_hold_gamestate_until[clnum] &&
          svs.time < codol_debug_hold_gamestate_until[clnum])
        return;
      if (clnum >= 0 && clnum < MAX_CLIENTS)
        codol_debug_hold_gamestate_until[clnum] = 0;
#endif
      if (cl->messageAcknowledge > cl->gamestateMessageNum) {
        SV_SendClientGameState(cl);
      }
      return;
    }
    if (cl->state == CS_PRIMED &&
        cl->messageAcknowledge > cl->gamestateMessageNum &&
        svs.time - codol_gamestate_sent_time[clnum] >=
            CODOL_GAMESTATE_RESEND_MS) {
      Com_Printf(
          CON_CHANNEL_SERVER,
          "CoDOL: %s missed the gamestate (ack %d, gamestate %d); resending\n",
          cl->name, cl->messageAcknowledge, cl->gamestateMessageNum);
      SV_SendClientGameState(cl);
    }
    return;
#else
    if (cl->gamestateSent) {
      return;
    }
    if (cl->messageAcknowledge > cl->gamestateMessageNum) {
      SV_SendClientGameState(cl);
    }
    return;
#endif
  }
  cl->gamestateSent = 2; // need this to know when player received the gamestate

  while (qtrue) {
    c = MSG_ReadBits(&decompressMsg, 3);
    if (decompressMsg.overflowed || c < 0 || c >= 256)
      return;

    if (sv_shownet->integer == clnum) {
      if (!clc_strings[c]) {
        Com_Printf(CON_CHANNEL_SERVER, "%3i:BAD CMD %i\n",
                   decompressMsg.readcount - 1, c);
      } else {
        Com_Printf(CON_CHANNEL_SERVER, "%3i:%s\n", decompressMsg.readcount - 1,
                   clc_strings[c]);
      }
    }

    switch (c) {
    case clc_EOF: // 3
      return;

    case clc_move: // 0
      SV_UserMove(cl, &decompressMsg, qtrue);
      return;

    case clc_moveNoDelta: // 1
      SV_UserMove(cl, &decompressMsg, qfalse);
      return;

    case clc_clientCommand: // 2
      if (!SV_ClientCommand(cl, &decompressMsg, 0) || cl->state == CS_ZOMBIE) {
        return; // we couldn't execute it because of the flood protection
      }
      break;

    case clc_nop: // 4, no payload
      break;

    default:
      Com_PrintWarning(CON_CHANNEL_SERVER,
                       "bad command byte %d for client %i\n", c,
                       cl - svs.clients);
#ifdef CODOL_SERVER
      {
        const char *k = cl->reliableCommands[cl->reliableAcknowledge &
                                             (MAX_RELIABLE_COMMANDS - 1)]
                            .command;
        Com_PrintWarning(CON_CHANNEL_SERVER,
                         "  key cmd: ack %d seq %d msgAck %d len %d: %.120s\n",
                         cl->reliableAcknowledge, cl->reliableSequence,
                         cl->messageAcknowledge, (int)strlen(k),
                         k[0] == 1 ? "<binary>" : k);
      }
#endif
      return;
    }
  }
}

#ifdef CODOL_SERVER
/*
==================
CODOL_LogUserinfoDelta

C1 strips almost every dvar name to a numeric id, but cl_paused is one of the
two that survive as a literal, and the measured connect capture shows it is the
FIRST key of C1's userinfo string.

Nothing on this server has ever parsed that key, and the only trace of an
in-game userinfo update was a Com_DPrintf in SV_ClientCommand that is silent
whenever developer is 0 -- which it is in a normal boot. So there was no way to
answer the first question about the stuck-pause bug: does C1 send the unpause
edge at all?

Print the changed keys on every userinfo update. Userinfo updates are rare
(menu transitions and the odd setu), so this is deliberately UNCONDITIONAL
rather than developer-gated: the whole point is that it has to show up in an
ordinary live boot without the user changing anything.
==================
*/
static void CODOL_LogUserinfoDelta(client_t *cl, const char *oldinfo,
                                   const char *newinfo) {
  char key[MAX_INFO_KEY];
  char oldval[MAX_INFO_VALUE];
  const char *p;
  int clientnum = (int)(cl - svs.clients);
  int changes = 0;

  Com_Printf(CON_CHANNEL_SERVER, "CoDOL userinfo %i raw: \"%s\"\n", clientnum,
             newinfo);

  for (p = newinfo; *p;) {
    const char *k, *v;
    size_t klen, vlen;

    if (*p == '\\')
      p++;
    k = p;
    while (*p && *p != '\\')
      p++;
    klen = (size_t)(p - k);
    if (*p)
      p++;
    v = p;
    while (*p && *p != '\\')
      p++;
    vlen = (size_t)(p - v);

    if (!klen)
      continue;
    if (klen >= sizeof(key))
      klen = sizeof(key) - 1;
    memcpy(key, k, klen);
    key[klen] = '\0';

    /* Info_ValueForKey rotates two static buffers -- copy out at once. */
    Q_strncpyz(oldval, Info_ValueForKey(oldinfo, key), sizeof(oldval));

    if (strlen(oldval) != vlen || strncmp(oldval, v, vlen)) {
      Com_Printf(CON_CHANNEL_SERVER,
                 "CoDOL userinfo %i: %s \"%s\" -> \"%.*s\"%s\n", clientnum, key,
                 oldval, (int)vlen, v,
                 !strcmp(key, "cl_paused") ? "   <== CL_PAUSED EDGE" : "");
      changes++;
    }
  }

  if (!changes)
    Com_Printf(CON_CHANNEL_SERVER, "CoDOL userinfo %i: no key changed\n",
               clientnum);
}
#endif

/*
==================
SV_UpdateUserinfo_f
==================
*/
static void SV_UpdateUserinfo_f(client_t *cl) {
#ifdef CODOL_SERVER
  CODOL_LogUserinfoDelta(cl, cl->userinfo, SV_Cmd_Argv(1));
#endif

  Q_strncpyz(cl->userinfo, SV_Cmd_Argv(1), sizeof(cl->userinfo));

  SV_UserinfoChanged(cl);

  // call prog code to allow overrides
  ClientUserinfoChanged(cl - svs.clients);
}

/*
=================
SV_Disconnect_f

The client is going to disconnect, so remove the connection immediately  FIXME:
move to game?
=================
*/
static void SV_Disconnect_f(client_t *cl) {
  SV_DropClient(cl, "EXE_DISCONNECTED");
}

extern int fs_checksumFeed;

void SV_ParseIWDHeader(client_t *cl, msg_t *msg) {
#if 0
	char pakName[1024];
	char bigbuf[65536];
	char filename[64];
	unsigned long *dataptr;

	Com_Printf(CON_CHANNEL_SERVER, "SV_ParseIWDHeader\n");

	int sum = MSG_ReadLong(msg);

	MSG_ReadString(msg, pakName, sizeof(pakName));

	int datalen = MSG_ReadLong(msg);
	if(datalen >= sizeof(bigbuf))
	{
		return;
	}

	MSG_ReadData(msg, bigbuf, datalen);

	if(datalen % 4 != 0)
	{
		return;//junk
	}

	sum = Com_BlockChecksumKey32(bigbuf, datalen, LittleLong(fs_checksumFeed));

	char checksumsstr[8192];
	char checksumstr[64];

	FS_LoadedIwdPureChecksums(checksumsstr, sizeof(checksumsstr));

	Com_sprintf(checksumstr, sizeof(checksumstr), "%d", LittleLong(sum));
	if(strstr(checksumsstr, checksumstr) != NULL)
	{
		Com_Printf(CON_CHANNEL_SERVER, "Pak already defined %s\n", pakName);
		return;
	}

	Com_Printf(CON_CHANNEL_SERVER, "Pak: %s Len: %d\n", pakName, datalen);
	Com_sprintf(filename, sizeof(filename), "headers/%s-%llu.dat", pakName, cl->playerid);
	
	fileHandle_t f = FS_SV_FOpenFileWrite(filename);
	if(f < 1)
	{
		return;
	}
//	dataptr = (unsigned long *)bigbuf;
	

	FS_Write( bigbuf, datalen, f);
/*
	FS_Printf(f, "file: %s len %d id: %lld\n", pakName, datalen, cl->playerid);

	int i;
	for(i = 0; i < datalen; ++i)
	{
		FS_Printf(f, "%d, ", dataptr[i]);
		if(i % 8 == 7)
		{
			FS_Printf(f, "\n");
		}
	}
*/
	FS_FCloseFile(f);
#endif
}

qboolean SV_VerifyFastFiles(client_t *cl) { return qtrue; }

/*
=================
SV_VerifyPaks_f

If we are pure, disconnect the client if they do no meet the following
conditions:

1. the first two checksums match our view of cgame and ui DLLs
   Wolf specific: the checksum is the checksum of the pk3 we found the DLL in
2. there are no any additional checksums that we do not have

This routine would be a bit simpler with a goto but i abstained

=================
*/

#ifdef CODOL_SERVER
extern unsigned codol_previous_checksum_feed; /* sv_main.c, diagnostics only */
#endif
void __cdecl SV_VerifyPaks_f(client_t *cl) {
#ifdef CODOL_SERVER
  const char *args[CODOL_MAX_PURE_IWDS + 3];
  char checksums[0x4000];
  int i, argc = SV_Cmd_Argc();
  uint32_t impliedFeed;
  if (argc < 3 || argc > CODOL_MAX_PURE_IWDS + 3) {
    cl->pureAuthentic = 2;
    return;
  }
  for (i = 0; i < argc; ++i)
    args[i] = SV_Cmd_Argv(i);
  FS_LoadedIwdPureChecksums(checksums, sizeof(checksums));
  if (CODOL_VerifyPureChecksums(argc, args, checksums,
                                (uint32_t)sv.checksumFeed)) {
    cl->pureAuthentic = 1;
    Com_DPrintf(CON_CHANNEL_SERVER, "CoDOL verified %d client IWD checksums\n",
                argc - 3);
    return;
  }
  /* C1 sends two cp per gamestate: the first is built from the gamestate
   * BEFORE this one (the previous map load here, or the client's previous
   * session on a join), the second from this one (measured 2026-09-28). A
   * well-formed cp built for another feed is no verdict on this gamestate:
   * leave the pure state alone. It cannot make a client pure;
   * SV_ClientEnterWorld still waits for a cp that verifies against the current
   * feed. A cp for the current feed that fails is a genuine mismatch. */
  if (CODOL_PureCommandFeed(argc, args, &impliedFeed) &&
      impliedFeed != (uint32_t)sv.checksumFeed) {
    Com_DPrintf(CON_CHANNEL_SERVER,
                "CoDOL ignored %d-checksum cp for feed %08x (current %08x, "
                "previous map load %08x)\n",
                argc - 3, impliedFeed, (unsigned)sv.checksumFeed,
                codol_previous_checksum_feed);
    return;
  }
  cl->pureAuthentic = 2;
#else
  signed int bGood = 1;
  char *pArg;
  char *pPaks;
  int j;
  int k;
  int nClientPaks;

  int nChkSum1;
  int nClientChkSum[1024];
  int nServerPaks;
  int i;
  int nServerChkSum[1025];
  int nCurArg;
  char chkbuf[0x4000];

  int bPrint = 0;

  nClientPaks = SV_Cmd_Argc();
  nCurArg = 1;
  if (nClientPaks >= 4) {
    pArg = SV_Cmd_Argv(nCurArg++);
#ifdef BLACKOPS
    if (*pArg == '#')
#else
    if (*pArg == '@')
#endif
    {
      pArg = SV_Cmd_Argv(nCurArg++);
      pArg++; // Skip L
      cl->localization = atoi(pArg);
      // #if(10*(SYS_COMMONVERSION) >= 200)
      pArg = SV_Cmd_Argv(nCurArg++);
      int clserverid = atoi(pArg);
      if ((clserverid & 0xffffff00) != (sv.start_frameTime & 0xffffff00)) {
        return;
      }
      // #endif
      // Parsing the PAK checksums
      i = 0;
      while (nCurArg < nClientPaks && SV_Cmd_Argv(nCurArg)[0] != '#') {
        nClientChkSum[i] = atoi(SV_Cmd_Argv(nCurArg));
        ++nCurArg;
        ++i;
      }
      // Duplicated checksum test
      nClientPaks = i - 1;
      for (i = 0; i < nClientPaks; ++i) {
        for (j = 0; j < nClientPaks; ++j) {
          if (i != j && nClientChkSum[i] == nClientChkSum[j]) {
            bGood = 0;
            break;
          }
        }
        if (!bGood) {
          break;
        }
      }

      if (bGood) {
        pPaks = (char *)FS_LoadedIwdPureChecksums(chkbuf, sizeof(chkbuf));
        SV_Cmd_TokenizeString(pPaks);
        nServerPaks = SV_Cmd_Argc();
        if (nServerPaks > 1024) {
          nServerPaks = 1024;
        }
        for (i = 0; i < nServerPaks; ++i) {
          nServerChkSum[i] = atoi(SV_Cmd_Argv(i));
        }
        SV_Cmd_EndTokenizedString();
        for (i = 0; i < nClientPaks; ++i) {
          for (k = 0; k < nServerPaks && nClientChkSum[i] != nServerChkSum[k];
               ++k) {
            ;
          }
          if (k >= nServerPaks) {
            Com_DPrintf(CON_CHANNEL_SERVER,
                        "Bad checksum %d Localization: %d\n", nClientChkSum[i],
                        cl->localization);
            bGood = 0; // Ignore this yet - logging only
            bPrint = 1;
            break;
          }
        }
        if (bGood) {
          nChkSum1 = sv.checksumFeed;
          for (i = 0; i < nClientPaks; ++i) {
            nChkSum1 ^= nClientChkSum[i];
          }
          if ((nClientPaks ^ nChkSum1) != nClientChkSum[nClientPaks]) {
            bGood = 0; // Ignore since it is impossible to validate this yet
                       // without localized iwd info
          }
        }
        if (bGood) {
          bGood = SV_VerifyFastFiles(cl);
        }
      }

    } else {
      bGood = 0;
    }
  } else {
    bGood = 0;
  }

  if (bPrint) {
    char buffer[1024];
    Com_DPrintf(CON_CHANNEL_SERVER, "My name: %s My cp: %s\n", cl->name,
                SV_Cmd_Argsv(0, buffer, sizeof(buffer)));
  }

  if (bGood) {
    cl->pureAuthentic = 1;
  } else {
    cl->pureAuthentic = 2;
  }
#endif
}

/*
=================
SV_ResetPureClient_f
=================
*/
static void SV_ResetPureClient_f(client_t *cl) { cl->pureAuthentic = 0; }

/*
==================
SV_StopDownload_f

Abort a download if in progress
==================
*/
void SV_StopDownload_f(client_t *cl) {
  if (*cl->downloadName) {
    Com_DPrintf(CON_CHANNEL_SERVER,
                "clientDownload: %d : file \"%s\" aborted\n", cl - svs.clients,
                cl->downloadName);
  }

  SV_CloseDownload(cl);
  cl->wwwDl_var01 = 0;
}

/*
==================
SV_DoneDownload_f

Downloads are finished
==================
*/
void SV_DoneDownload_f(client_t *cl) {
  Com_DPrintf(CON_CHANNEL_SERVER, "clientDownload: %s Done\n", cl->name);
  // resend the game state to update any clients that entered during the
  // download
  SV_CloseDownload(cl);
  cl->wwwDl_var01 = 0;
  SV_SendClientGameState(cl);
}

/*
==================
SV_NextDownload_f

The argument will be the last acknowledged block from the client, it should be
the same as cl->downloadClientBlock
==================
*/
void SV_NextDownload_f(client_t *cl) {

  return;

  int block = atoi(SV_Cmd_Argv(1));

  if (block == cl->downloadClientBlock) {
    Com_DPrintf(CON_CHANNEL_SERVER,
                "clientDownload: %d : client acknowledge of block %d\n",
                cl - svs.clients, block);

    // Find out if we are done.  A zero-length block indicates EOF
    if (cl->downloadEOF) {
      Com_Printf(CON_CHANNEL_SERVER,
                 "clientDownload: %d : file \"%s\" completed\n",
                 cl - svs.clients, cl->downloadName);
      SV_CloseDownload(cl);
      return;
    }

    cl->downloadSendTime = svs.time;
    //		cl->downloadClientBlock++;
    return;
  }
  // We aren't getting an acknowledge for the correct block, drop the client
  // FIXME: this is bad... the client will never parse the disconnect message
  //			because the cgame isn't loaded yet
  SV_DropClient(cl, "broken download");
}

/*
==================
SV_RetransmitDownload_f

The argument will be the last acknowledged block from the client, it should be
the same as cl->downloadClientBlock
==================
*/
void SV_RetransmitDownload_f(client_t *cl) {

  int block = atoi(SV_Cmd_Argv(1));

  if (block == cl->downloadClientBlock) {
    cl->downloadXmitBlock = block;
  }
}

/*
==================
SV_WWWDownload_f

==================
*/

void SV_WWWDownload_BBL8R_f(client_t *cl) {
  if (!cl->wwwDownloadStarted || !cl->wwwDlAck) {
    Com_PrintWarning(CON_CHANNEL_SERVER,
                     "SV_WWWDownload: unexpected wwwdl for client '%s'\n",
                     cl->name);
  }

  SV_DropClient(cl, "Client dropped to download files");
}

void SV_WWWDownload_Done_f(client_t *cl) {
  if (!cl->wwwDownloadStarted || !cl->wwwDlAck) {
    Com_PrintWarning(CON_CHANNEL_SERVER,
                     "SV_WWWDownload: unexpected wwwdl for client '%s'\n",
                     cl->name);
    SV_DropClient(cl, "Unexpected www download message.");
    return;
  }

  cl->wwwDl_var01 = 0;
  if (cl->download) {
    FS_FCloseFile(cl->download);
  }
  cl->download = 0;
  *cl->downloadName = 0;
  cl->wwwDownloadStarted = 0;
  cl->wwwDlAck = 0;
}

void SV_WWWDownload_Fail_f(client_t *cl) {
  if (!cl->wwwDownloadStarted || !cl->wwwDlAck) {
    Com_PrintWarning(CON_CHANNEL_SERVER,
                     "SV_WWWDownload: unexpected wwwdl for client '%s'\n",
                     cl->name);
    SV_DropClient(cl, "Unexpected www download message.");
    return;
  }

  Com_PrintWarning(CON_CHANNEL_SERVER,
                   "Client '%s' reported that the http download of '%s' "
                   "failed, falling back to a server download\n",
                   cl->name, cl->downloadName);
  cl->wwwDl_var01 = 0;
  if (cl->download) {
    FS_FCloseFile(cl->download);
  }
  cl->download = 0;
  *cl->downloadName = 0;
  cl->wwwDownloadStarted = 0;
  cl->wwwDlAck = 0;
  cl->wwwDl_failed = 1;

  SV_SendClientGameState(cl);
}

void SV_WWWDownload_ChkFail_f(client_t *cl) {
  if (!cl->wwwDownloadStarted || !cl->wwwDlAck) {
    Com_PrintWarning(CON_CHANNEL_SERVER,
                     "SV_WWWDownload: unexpected wwwdl for client '%s'\n",
                     cl->name);
    SV_DropClient(cl, "Unexpected www download message.");
    return;
  }

  Com_PrintWarning(
      CON_CHANNEL_SERVER,
      "Client '%s' reports that the redirect download for '%s' had wrong "
      "checksum.\n        You should make sure that your files on your "
      "redirect are the same files you have on your server\n",
      cl->name, cl->downloadName);

  cl->wwwDl_var01 = 0;
  if (cl->download) {
    FS_FCloseFile(cl->download);
  }
  cl->download = 0;
  *cl->downloadName = 0;
  cl->wwwDownloadStarted = 0;
  cl->wwwDlAck = 0;
  cl->wwwDl_failed = 1;
  SV_SendClientGameState(cl);
}

/*
==================
SV_BeginDownloadX_f
==================
*/
void SV_BeginDownloadX_f(client_t *cl, msg_t *msg) {

  // Kill any existing download
  SV_CloseDownload(cl);

  // cl->downloadName is non-zero now, SV_WriteDownloadToClient will see this
  // and open the file itself

  MSG_ReadString(msg, cl->downloadName, sizeof(cl->downloadName));

  if (!SV_FileStillActive(cl->downloadName)) {
    cl->downloadName[0] = 0;
    SV_SendClientGameState(
        cl); // Send new gamestate when he begins to download an old file
    return;
  }
  cl->wwwDl_var01 = 1;
}

/*
==================
SV_SelectDownloadBlocksX_f
Selects the blocks we want to download
==================
*/

void SV_SelectDownloadBlocksX_f(client_t *cl, msg_t *msg) {

  if (cl->download == 0) {
    Com_DPrintf(CON_CHANNEL_SERVER,
                "SV_SelectDownloadBlocksX_f a serverdownload is no longer in "
                "progress - ignoring this command\n");
    return;
  }

  cl->downloadBeginOffset = MSG_ReadLong(msg);
  cl->downloadNumBytes = MSG_ReadLong(msg);
  cl->downloadEOF = qfalse;

  // Expected file is longer than in reality
  if (cl->downloadBeginOffset > cl->downloadSize) {
    cl->downloadBeginOffset = cl->downloadSize;
  }
  // Expected file is longer than in reality
  if (cl->downloadBeginOffset + cl->downloadNumBytes > cl->downloadSize) {
    cl->downloadNumBytes = cl->downloadSize - cl->downloadBeginOffset;
  }
  FS_Seek(cl->download, cl->downloadBeginOffset, FS_SEEK_SET);
  cl->downloadCount = cl->downloadBeginOffset;
  Com_Printf(CON_CHANNEL_SERVER, "DL Get blocks: %d len %d\n",
             cl->downloadBeginOffset, cl->downloadNumBytes);
  return;
}

typedef enum {
  CLC_BEGINDOWNLOAD,
  CLC_DONEDOWNLOAD,
  CLC_STOPDOWNLOAD,
  CLC_REQUESTDLBLOCKS,
  CLC_WWWDLFAIL,
  CLC_WWWDLDONE,
  CLC_WWWDLBBL8R,
  CLC_WWWDLCHKFAIL
} clc_downloadsubcommands_t;

void SV_ExecuteDownloadCmd(client_t *client, msg_t *msg) {
  int subcmd = MSG_ReadByte(msg);

  switch (subcmd) {
  case CLC_BEGINDOWNLOAD:
    SV_BeginDownloadX_f(client, msg);
    return;

  case CLC_DONEDOWNLOAD:
    SV_DoneDownload_f(client);
    return;

  case CLC_STOPDOWNLOAD:
    SV_StopDownload_f(client);
    return;

  case CLC_REQUESTDLBLOCKS:
    SV_SelectDownloadBlocksX_f(client, msg);
    return;

  case CLC_WWWDLBBL8R:
    SV_WWWDownload_BBL8R_f(client);
    return;

  case CLC_WWWDLDONE:
    SV_WWWDownload_Done_f(client);
    return;

  case CLC_WWWDLFAIL:
    SV_WWWDownload_Fail_f(client);
    return;

  case CLC_WWWDLCHKFAIL:
    SV_WWWDownload_ChkFail_f(client);
    return;

  default:
    return;
  }
}

void SV_MutePlayer_f(client_t *cl) {

  int muteClient = atoi(SV_Cmd_Argv(1));

  if (muteClient > 63 || muteClient < 0)
    return;

  cl->muteList[muteClient] = 1;
}

void SV_UnmutePlayer_f(client_t *cl) {

  int muteClient = atoi(SV_Cmd_Argv(1));

  if (muteClient > 63 || muteClient < 0)
    return;

  cl->muteList[muteClient] = 0;
}

typedef struct {
  char *name;
  void (*func)(client_t *cl);
  qboolean indlcmd;
} ucmd_t;

#ifdef CODOL_SERVER
static void CODOL_MatchDataDone_f(client_t *cl) {
  CODOL_AcknowledgeClientMatchData((unsigned)(cl - svs.clients));
}
#endif
#ifdef CODOL_SERVER
/* "jr <uid> <members>": C1's room host is in this match and has a lobby
 * join request pending (built at 0x710743 from the list the typeId-6
 * handler fills at 0x712687; the joiner's JoinResponse is held until the
 * server rules). C1 waits for "} <n>" (dispatch 59, handler 0x469579 ->
 * 0x711B60), which answers every pending joiner itself: accepted while the
 * room has room for them plus max(n, room members). n is the number of
 * real players in this match. Unanswered, the joiner waited forever on
 * "awaiting connection" and every re-sent request drew a reliable
 * GAME_UNKNOWNCLIENTCOMMAND reply that crowded the host's own menu
 * commands out of its reliable window. "}" with nothing pending is a
 * no-op in C1, so each request can be answered. */
static void CODOL_JoinRequest_f(client_t *cl) {
  /* One "}" answers every pending joiner, and C1 sends jr in bursts of 16
   * (one per copy in a join batch) every ~218 ms: answering each queued 16
   * reliable commands per burst and overflowed the host's reliable window
   * (EXE_LOSTRELIABLECOMMANDS, VPS 2026-09-27 19:53:24). Answer at most
   * once a second per client. */
  static int answered_at[MAX_CLIENTS];
  int slot = (int)(cl - svs.clients);
  int i, humans = 0;
  if (slot >= 0 && slot < MAX_CLIENTS) {
    if (answered_at[slot] && svs.time - answered_at[slot] >= 0 &&
        svs.time - answered_at[slot] < 1000)
      return;
    answered_at[slot] = svs.time ? svs.time : 1;
  }
  for (i = 0; i < sv_maxclients->integer; ++i) {
    client_t *other = &svs.clients[i];
    if (other->state >= CS_CONNECTED &&
        other->netchan.remoteAddress.type != NA_BOT)
      ++humans;
  }
  SV_SendServerCommandNoLoss(cl, "} %d", humans);
}
#endif

static ucmd_t ucmds[] = {
#ifdef CODOL_SERVER
    {"matchdatadone", CODOL_MatchDataDone_f, 0},
    {"jr", CODOL_JoinRequest_f, 0},
#endif
    {"userinfo", SV_UpdateUserinfo_f, 0},
    {"disconnect", SV_Disconnect_f, 1},
    {"cp", SV_VerifyPaks_f, 0},
    {"vdr", SV_ResetPureClient_f, 0},
    /*
            {"download", SV_BeginDownload_f, 0},
            {"nextdl", SV_NextDownload_f, 0},
            {"stopdl", SV_StopDownload_f, 0},
            {"donedl", SV_DoneDownload_f, 0},
            {"retransdl", SV_RetransmitDownload_f, 0},

            {"wwwdl", SV_WWWDownload_f, 0},
    */
    {"muteplayer", SV_MutePlayer_f, 0},
    {"unmuteplayer", SV_UnmutePlayer_f, 0},
    {NULL, NULL, 0}};

/*
==================
SV_ExecuteClientCommand

Also called by bot code
==================
*/
void SV_ExecuteClientCommand(client_t *cl, const char *s, qboolean clientOK,
                             qboolean inDl) {
  ucmd_t *u;

  SV_Cmd_TokenizeString(s);

  if (SV_Cmd_Argc() < 1) {
    SV_Cmd_EndTokenizedString();
    return;
  }

#ifdef CODOL_SERVER
  /* Client-command visibility. The only previous trace was a Com_DPrintf in
   * SV_ClientCommand, silent whenever developer is 0, so a live boot showed
   * nothing at all about what C1 sends. Everything except the four
   * high-frequency verbs is rare, so logging the rest unconditionally costs
   * nothing and is the only way to notice a menu-close signal that is not a
   * userinfo update. "n" is the per-edge action notify (C1 499aa0), "s"/
   * "score" the scoreboard poll, "mr" the menu response. */
  {
    const char *verb = SV_Cmd_Argv(0);
    if (strcmp(verb, "n") && strcmp(verb, "s") && strcmp(verb, "score") &&
        strcmp(verb, "mr")) {
      Com_Printf(CON_CHANNEL_SERVER, "CoDOL clientcmd %i: %s\n",
                 (int)(cl - svs.clients), s);
    }
  }
#endif

  // see if it is a server level command
  for (u = ucmds; u->name; u++) {
    if (!strcmp(SV_Cmd_Argv(0), u->name)) {

      if (!inDl || u->indlcmd) {
        PHandler_Event(PLUGINS_ONCLIENTCOMMAND, cl, s);
        u->func(cl);
      }
      SV_Cmd_EndTokenizedString();
      return;
    }
  }

  if (clientOK) {
    // pass unknown strings to the game
    if (!u->name && sv.state == SS_GAME) {
      ClientCommand(cl - svs.clients);
    }
  }

  SV_Cmd_EndTokenizedString();
}

/*
===============
SV_ClientCommand
===============
*/
qboolean SV_ClientCommand(client_t *cl, msg_t *msg, qboolean inDl) {
  int seq;
  const char *s;
  qboolean clientOk = qtrue;
  qboolean floodprotect = qtrue;
  char stringbuf[MAX_STRING_CHARS];

#ifdef CODOL_SERVER
  {
    codol_msg_t wire;
    uint32_t wire_sequence;
    if (!msg || msg->overflowed || msg->splitData || msg->cursize < 0 ||
        msg->readcount < 0 || msg->bit < 0 || msg->readcount > msg->cursize ||
        msg->cursize > INT_MAX / 8 ||
        ((msg->bit & 7) && msg->bit / 8 >= msg->readcount)) {
      if (msg)
        msg->overflowed = qtrue;
      return qfalse;
    }
    CODOL_MsgReadInit(&wire, msg->data, (size_t)msg->cursize);
    wire.cursor = (size_t)msg->readcount;
    wire.bit = (size_t)msg->bit;
    if (!CODOL_ReadClientCommand(&wire, &wire_sequence, stringbuf,
                                 sizeof(stringbuf)) ||
        wire_sequence > INT_MAX) {
      msg->overflowed = qtrue;
      return qfalse;
    }
    msg->readcount = (int)wire.cursor;
    msg->bit = (int)wire.bit;
    seq = (int)wire_sequence;
    s = stringbuf;
  }
#else
  seq = MSG_ReadLong(msg);
  s = MSG_ReadString(msg, stringbuf, sizeof(stringbuf));
#endif

#ifdef CODOL_SERVER
  SV_CodolTraceClientCommand(cl, seq, s);
#endif
  // see if we have already executed it
  if (cl->lastClientCommand >= seq) {
    return qtrue;
  }

  Com_DPrintf(CON_CHANNEL_SERVER, "clientCommand: %s : %i : %s\n", cl->name,
              seq, s);

  // drop the connection if we have somehow lost commands
  if (seq > cl->lastClientCommand + 1) {
    Com_Printf(CON_CHANNEL_SERVER, "Client %s lost %i clientCommands\n",
               cl->name, seq - cl->lastClientCommand + 1);
    SV_DropClient(cl, "EXE_LOSTRELIABLECOMMANDS");
    return qfalse;
  }

  if (!sv_floodProtect->boolean || cl->state == CS_PRIMED ||
      cl->netchan.remoteAddress.type == NA_LOOPBACK
      // NERVE - SMF - some server game-only commands we cannot have flood
      // protect
      || !Q_strncmp("team", s, 4) || !Q_strncmp("mr", s, 2) ||
      !Q_strncmp("score", s, 5)) {
    // Com_DPrintf(CON_CHANNEL_SERVER, "Skipping flood protection for: %s\n", s
    // );
    floodprotect = qfalse;
  }

#ifdef CODOL_SERVER
  /* C1 499aa0 sends a reliable n <id> for action press/release edges.
   * Chat throttling would discard legitimate input while still ACKing it. */
  if (CODOL_IsActionNotifyCommand(s))
    floodprotect = qfalse;
  /* C1 renamed IW3's "score" to a bare "s" (CG_ScoresDown 0x436f4a), so
   * the NERVE "score" prefix exemption above never matched it: a scoreboard
   * poll that followed any other command inside the flood window was acked
   * and silently dropped, leaving the board empty until the next 2 s poll. */
  if (s[0] == 's' && (s[1] == '\0' || s[1] == ' '))
    floodprotect = qfalse;
  /* r1-mod's killcam card (once per match and on a change): dropped, the
   * player's card stays the default */
  if (!Q_strncmp("r1card ", s, 7))
    floodprotect = qfalse;
#endif

  // malicious users may try using too many string commands
  // to lag other players.  If we decide that we want to stall
  // the command, we will stop processing the rest of the packet,
  // including the usercmd.  This causes flooders to lag themselves
  // but not other people
  // We don't do this when the client hasn't been active yet since its
  // normal to spam a lot of commands when downloading

  if (inDl) {
    Com_DPrintf(CON_CHANNEL_SERVER, "client text ignored for %s: %s\n",
                cl->name, SV_Cmd_Argv(0));
    clientOk = qfalse;
  }

  if (floodprotect) {

    if (!inDl && !cl->floodprotect) {

      if (svs.time < cl->nextReliableTime) {
        Com_DPrintf(CON_CHANNEL_SERVER, "client text ignored for %s: %s\n",
                    cl->name, SV_Cmd_Argv(0));
        clientOk = qfalse;
      }
    }

    if (svs.time > cl->nextReliableTime) {

      cl->floodprotect = sv_floodProtect->integer - 1;
    } else {
      cl->floodprotect = cl->floodprotect - 1;

      if (cl->floodprotect < 0)
        cl->floodprotect = 0;
    }

    cl->nextReliableTime = svs.time + 800;
  }

  SV_ExecuteClientCommand(cl, s, clientOk, inDl);

  cl->lastClientCommand = seq;
  Q_strncpyz(cl->lastClientCommandString, s,
             sizeof(cl->lastClientCommandString));

  return qtrue; // continue procesing
}

void SV_DelayDropClient(client_t *client, const char *dropmsg) {
  if (client->state != CS_ZOMBIE && client->delayDropMsg == NULL) {
    client->delayDropMsg = dropmsg;
  }
}

client_t *SV_ReadPackets(netadr_t *from, unsigned short qport) {
  int i;
  client_t *cl;

  // find which client the message is from
  for (i = 0, cl = svs.clients; i < sv_maxclients->integer; i++, cl++) {

    if (cl->state == CS_FREE) {
      continue;
    }
    if (!NET_CompareBaseAdr(from, &cl->netchan.remoteAddress)) {
      continue;
    }

#ifdef CODOL_SERVER
    /* QA 3.3.3.3 sends no qport in either connect userinfo or netchan packets.
     * The bdDTLS association binds a client to one IP:port, so match on the
     * full address instead; legacy clients retain qport matching below. */
    if (CODOL_DtlsQa()) {
      if (cl->netchan.remoteAddress.port != from->port) {
        continue;
      }
      return cl;
    }
#endif
    // it is possible to have multiple clients from a single IP
    // address, so they are differentiated by the qport variable
    if (cl->netchan.qport != qport) {
      continue;
    }

    // the IP port can't be used to differentiate them, because
    // some address translating routers periodically change UDP
    // port assignments
    if (cl->netchan.remoteAddress.port != from->port) {
      //			Com_Printf(CON_CHANNEL_SERVER, "SV_ReceiveStats:
      // fixing up a translated port\n" ); //Some ISPs became terrible with
      // their CGNAT - we don't wanna see this anymore
      cl->netchan.remoteAddress.port = from->port;
    }
    return cl;
  }
  return NULL;
}

void SV_RelocateReliableMessageProtocolBuffer(msg_t *msg, int newsize) {

  byte *newbuffer;
  if (msg->cursize > newsize) {
    newsize = msg->cursize;
  }
  newbuffer = L_Malloc(newsize);

  if (newbuffer == NULL) {
    return;
  }
  if (msg->data != NULL) {
    memcpy(newbuffer, msg->data, msg->cursize);
    L_Free(msg->data);
  }
  msg->data = newbuffer;
  msg->maxsize = newsize;
}

void SV_ExecuteReliableMessage(client_t *client) {
  int command;
  msg_t *msg = &client->reliablemsg.recvbuffer;

  command = MSG_ReadLong(msg);
  Com_DPrintf(CON_CHANNEL_SERVER, "SV_ExecuteReliableMessage() cmd: %d\n",
              command);
  switch (command) {
  case clc_steamcommands:
    SV_SApiData(client, msg);
    break;
  case clc_statscommands:
    SV_ReceiveStats_f(client, msg);
    break;
  case clc_download:
    SV_ExecuteDownloadCmd(client, msg);
    break;
  case 0x866:
    SV_SApiReadSS(client, msg);
    break;
  case 0x35448:
    SV_SApiProcessModules(client, msg);
    break;
  case 11337:
    SV_ParseIWDHeader(client, msg);
    break;
  case clc_acdata:
    SV_PassNETMessageXAC(client, msg);
    break;
  default:
    Com_PrintWarning(CON_CHANNEL_SERVER, "Unknown clientcommand: %d\n",
                     command);
  }
}

#define RNET_DEFAULT_BUFFER_SIZE 16 * 1024

void SV_ReceiveReliableMessages(client_t *client) {
  int messagesize;

  msg_t *msg = &client->reliablemsg.recvbuffer;

  if (msg->maxsize < MAX_FRAGMENT_SIZE) {
    SV_RelocateReliableMessageProtocolBuffer(msg, MAX_FRAGMENT_SIZE);
  }

  while (1) {
    if (msg->cursize < 1) {
      msg->cursize =
          ReliableMessageReceive(client->reliablemsg.netstate, msg->data, 4);
    }

    if (msg->cursize < 1) {
      break;
    }

    MSG_BeginReading(msg);

    messagesize = MSG_ReadLong(msg);

    if (messagesize < 0) {
      return;
    }
    //		Com_Printf(CON_CHANNEL_SERVER,"Received %d bytes of %d\n",
    // msg->cursize - 4, messagesize);
    if (msg->cursize < messagesize + 4) { // Incomplete message
      if (messagesize + 4 > msg->maxsize) {
        SV_RelocateReliableMessageProtocolBuffer(msg, messagesize + 4);
        if (messagesize + 4 > msg->maxsize) {
          SV_DropClient(client, "Insufficient memory on server");
          return;
        }
      }
      msg->cursize += ReliableMessageReceive(client->reliablemsg.netstate,
                                             msg->data + msg->cursize,
                                             (messagesize + 4) - msg->cursize);
      if (msg->cursize < messagesize + 4) {
        return;
      }
    }
    /* Doing the important stuff here */
    SV_ExecuteReliableMessage(client);
    if (msg->cursize == 0) {
      // Client got dropped in meantime
      return;
    }
    Com_DPrintf(CON_CHANNEL_SERVER, "^2Processed %d bytes for client %s\n",
                msg->cursize - 4, client->name);
    MSG_Clear(msg);
  }

  if (msg->maxsize != RNET_DEFAULT_BUFFER_SIZE) {
    SV_RelocateReliableMessageProtocolBuffer(msg, RNET_DEFAULT_BUFFER_SIZE);
  }
  return;
}

/* Note: Netchan has to be setup already before you can do this */
qboolean SV_SetupReliableMessageProtocol(client_t *client) {
  byte *defaultbuffer;
  int size;

  size = RNET_DEFAULT_BUFFER_SIZE;
  defaultbuffer = L_Malloc(size);

  if (client->netchan.remoteAddress.type == NA_BAD) {
    Com_Error(ERR_FATAL, "SV_SetupRelibiableMessageProtocol() called without "
                         "setting up netchan");
  }

  client->reliablemsg.netstate =
      ReliableMessageSetup(client->netchan.qport, client->netchan.sock,
                           &client->netchan.remoteAddress);

  if (defaultbuffer == NULL) {
    size = 0;
  }

  MSG_Init(&client->reliablemsg.recvbuffer, defaultbuffer, size);

  if (client->reliablemsg.netstate == NULL)
    return qfalse;
  return qtrue;
}

/* Note: Netchan has to be setup already before you can do this */
void SV_DisconnectReliableMessageProtocol(client_t *client) {
  ReliableMessageDisconnect(client->reliablemsg.netstate);
  if (client->reliablemsg.recvbuffer.data) {
    L_Free(client->reliablemsg.recvbuffer.data);
  }
  client->reliablemsg.recvbuffer.data = NULL;
  client->reliablemsg.recvbuffer.cursize = 0;
  client->reliablemsg.recvbuffer.maxsize = 0;

  client->reliablemsg.netstate = NULL;
}

void SV_SendReliableServerCommand(client_t *client, msg_t *msg) {
#ifdef CODOL_SERVER
  /* This API carries IW4OL binary extensions, not GSC/server commands.
   * CoDOL uses its netchan command stream and authenticated OOB stats. */
  Com_PrintWarning(
      CON_CHANNEL_SERVER,
      "IW4OL binary reliable command is unsupported for CoDOL clients\n");
  return;
#else
  int cursizeback;

  cursizeback = msg->cursize;
  msg->cursize = 0;
  MSG_WriteLong(msg, cursizeback - 4);
  msg->cursize = cursizeback;

  ReliableMessageSend(client->reliablemsg.netstate, msg->data, msg->cursize);
#endif
}

void SV_SetClientStat(int clientNum, signed int index, int value) {
  client_t *cl;
  int arrayentry;

  cl = &svs.clients[clientNum];
  if (index < 2000) {
    arrayentry = index;
    if (cl->stats.data.bytedata[arrayentry] == value) {
      return;
    }
    cl->stats.data.bytedata[arrayentry] = value;

  } else if (index < 3498) {
    arrayentry = index - 2000;
    if (cl->stats.data.longdata[arrayentry] == value) {
      return;
    }
    cl->stats.data.longdata[arrayentry] = value;

  } else {

    return;
  }
  SV_SendServerCommandNoLoss(cl, "%c %i %i", 'N', index, value);
}

int SV_GetClientStat(int clientNum, signed int index) {
  client_t *cl;
  int arrayentry;

  cl = &svs.clients[clientNum];
  if (index < 2000) {
    arrayentry = index;
    return cl->stats.data.bytedata[arrayentry];

  } else if (index < 3498) {
    arrayentry = index - 2000;
    return cl->stats.data.longdata[arrayentry];

  } else {

    return 0;
  }
}

int SV_GetPredictedOriginAndTimeForClientNum(int clientNum, float *origin) {
  client_t *client = &svs.clients[clientNum];
  origin[0] = client->predictedOrigin[0];
  origin[1] = client->predictedOrigin[1];
  origin[2] = client->predictedOrigin[2];
  return client->predictedOriginServerTime;
}

void __cdecl SV_FreeClientScriptPers() {
  client_t *cl;
  int i;

  for (i = 0, cl = svs.clients; i < sv_maxclients->integer; ++i, ++cl) {
    if (cl->state >= CS_CONNECTED) {
      SV_FreeClientScriptId(cl);
      cl->scriptId = Scr_AllocArray();
      Com_DPrintf(CON_CHANNEL_SERVER, "SV_FreeClientScriptPers: %d, 0 -> %d\n",
                  cl - svs.clients, cl->scriptId);
    }
  }
}

void __cdecl SV_FreeClient(client_t *cl) {
  assert(cl->state >= CS_CONNECTED);

  //  BG_EvalVehicleName();
  SV_CloseDownload(cl);
  if (SV_Loaded()) {
    ClientDisconnect(cl - svs.clients);
  }
  SV_SetUserinfo(cl - svs.clients, "");
  SV_FreeClientScriptId(cl);
}

void __cdecl SV_FreeClients() {
  client_t *client;
  int i;

  for (i = 0, client = svs.clients; i < sv_maxclients->integer; ++i, ++client) {
    if (client->state >= CS_CONNECTED) {
      SV_FreeClient(client);
    }
  }
}

#ifdef CODOL_SERVER
/* Edge-triggered death-state trace (codol_debugTrace). A death the client can
 * see and a death the scripts can respawn are both driven by player_die: it
 * writes pm_type >= PM_DEAD and calls Scr_PlayerKilled. When one of its gates
 * refuses, health is already 0 but pm_type stays normal, so no death plays,
 * Callback_PlayerKilled never arms spawnClient, and every CheatsOk command
 * answers GAME_MUSTBEALIVE. CODOL_ReportDeathGateRefusal names a gate at the
 * moment it refuses; this trace also catches a health write that never
 * reaches player_die, and a client that stays dead with no respawn. */
static void CODOL_TraceClientDeathState(unsigned slot, const client_t *cl) {
  static int sampled[MAX_CLIENTS];
  static int last_health[MAX_CLIENTS];
  static int last_pm_type[MAX_CLIENTS];
  static int last_session[MAX_CLIENTS];
  static int dead_since[MAX_CLIENTS];
  static int dead_reported[MAX_CLIENTS];
  const gclient_t *gc;
  const playerState_t *ps;
  int health, pm_type, session;

  if (slot >= MAX_CLIENTS || !CODOL_TRACE_ON() || !cl || !cl->gentity ||
      !cl->gentity->client)
    return;
  gc = cl->gentity->client;
  ps = &gc->ps;
  health = cl->gentity->health;
  pm_type = ps->pm_type;
  session = (int)gc->sess.sessionState;

  if (!sampled[slot] || health != last_health[slot] ||
      pm_type != last_pm_type[slot] || session != last_session[slot]) {
    const char *dobj = Com_GetServerDObj(ps->clientNum) ? "yes" : "NO";
    if (sampled[slot])
      Com_Printf(
          CON_CHANNEL_SERVER,
          "CoDOL death state: client %u '%s' health %d->%d pm_type %d->%d "
          "session %d->%d; pm_flags 0x%x otherFlags 0x%x dobj %s\n",
          slot, cl->name, last_health[slot], health, last_pm_type[slot],
          pm_type, last_session[slot], session, (unsigned)ps->pm_flags,
          (unsigned)ps->otherFlags, dobj);
    else
      Com_Printf(CON_CHANNEL_SERVER,
                 "CoDOL death state: client %u '%s' health %d pm_type %d "
                 "session %d; pm_flags 0x%x otherFlags 0x%x dobj %s\n",
                 slot, cl->name, health, pm_type, session,
                 (unsigned)ps->pm_flags, (unsigned)ps->otherFlags, dobj);
    /* The normal respawn path also leaves health 0 with pm_type back at 0 while
     * the client waits as a following spectator (session 2, POF_FOLLOW);
     * exclude that window. Anything else with health 0 and pm_type below
     * PM_DEAD is the refused-death state: session 0 is a playing player the
     * engine thinks is alive, session 1 is a script-dead player the engine
     * never killed. */
    if (health <= 0 && pm_type < 8 && session != 2 &&
        !(ps->otherFlags & 0x800u))
      Com_Printf(
          CON_CHANNEL_SERVER,
          "CoDOL death state: client %u '%s' is health-dead but pm_type %d "
          "while playing (player_die gate: dobj %s, pm_ok %d, otherFlags bit2 "
          "%d); no death played, respawn not armed, commands answer "
          "GAME_MUSTBEALIVE\n",
          slot, cl->name, pm_type, dobj, (pm_type <= 1 || pm_type == 7) ? 1 : 0,
          (ps->otherFlags & 2u) ? 1 : 0);
    else if (pm_type >= 8 && health > 0)
      Com_Printf(
          CON_CHANNEL_SERVER,
          "CoDOL death state: client %u '%s' is pm_type %d with health %d\n",
          slot, cl->name, pm_type, health);
    sampled[slot] = 1;
    last_health[slot] = health;
    last_pm_type[slot] = pm_type;
    last_session[slot] = session;
  }

  /* spawnClient is armed from Scr_PlayerKilled inside player_die, so a dead
   * client that never returns is the "did not respawn" half of the report. */
  if (pm_type >= 8 && health <= 0) {
    if (!dead_since[slot]) {
      dead_since[slot] = svs.time;
      dead_reported[slot] = 0;
    } else if (!dead_reported[slot] && svs.time - dead_since[slot] >= 10000) {
      Com_Printf(CON_CHANNEL_SERVER,
                 "CoDOL death state: client %u '%s' still dead after %d ms "
                 "(health %d session %d); no respawn armed\n",
                 slot, cl->name, svs.time - dead_since[slot], health, session);
      dead_reported[slot] = 1;
    }
  } else {
    dead_since[slot] = 0;
    dead_reported[slot] = 0;
  }
}
#endif

void __cdecl SV_ClientThink(client_t *cl, struct usercmd_s *cmd) {

  //  PIXBeginNamedEvent(-1, va("SV_ClientThink '%s'", cl->name));

  if (cmd->serverTime - svs.time <= 20000) {
    memcpy(&cl->lastUsercmd, cmd, sizeof(cl->lastUsercmd));
#ifdef CODOL_SERVER
    /* This command is the one SV_GetUsercmd will hand the game, so bind the
     * raw CoDOL word staged for it here and nowhere else. A client with
     * nothing staged produced no CoDOL command -- the bot path -- and is
     * recorded as such instead of inheriting the last network word. */
    CODOL_BindExecutedWeaponInput((unsigned)(cl - svs.clients), cmd);
    CODOL_PacingExecuted((unsigned)(cl - svs.clients), cmd->serverTime);
#endif
    if (cl->state == CS_ACTIVE) {
#ifdef CODOL_SERVER
      /* Developer pacing trace: commands applied per second and how far the
       * command clock sits from the server clock at the moment it is applied.
       */
      if (CODOL_TRACE_ON()) {
        static int last_report[MAX_CLIENTS];
        static int applied[MAX_CLIENTS];
        static long lag_sum[MAX_CLIENTS];
        static int lag_min[MAX_CLIENTS], lag_max[MAX_CLIENTS];
        unsigned slot = (unsigned)(cl - svs.clients);
        int lag = svs.time - cmd->serverTime;
        if (!applied[slot]) {
          lag_min[slot] = lag;
          lag_max[slot] = lag;
        }
        if (lag < lag_min[slot])
          lag_min[slot] = lag;
        if (lag > lag_max[slot])
          lag_max[slot] = lag;
        ++applied[slot];
        lag_sum[slot] += lag;
        if (com_developer && com_developer->integer &&
            svs.time - last_report[slot] >= 2000) {
          {
            const playerState_t *tps = SV_GameClientNum((int)slot);
            static float prev_origin[MAX_CLIENTS][3];
            static int prev_time[MAX_CLIENTS];
            float cdx = cl->predictedOrigin[0] - prev_origin[slot][0],
                  cdy = cl->predictedOrigin[1] - prev_origin[slot][1];
            int cdt = cl->predictedOriginServerTime - prev_time[slot];
            float client_speed = cdt > 0 ? (float)sqrt(cdx * cdx + cdy * cdy) *
                                               1000.0f / (float)cdt
                                         : -1.0f;
            float server_speed =
                (float)sqrt(tps->velocity[0] * tps->velocity[0] +
                            tps->velocity[1] * tps->velocity[1]);
            prev_origin[slot][0] = cl->predictedOrigin[0];
            prev_origin[slot][1] = cl->predictedOrigin[1];
            prev_origin[slot][2] = cl->predictedOrigin[2];
            prev_time[slot] = cl->predictedOriginServerTime;
            {
              static float sprev[MAX_CLIENTS][3];
              static int sprev_time[MAX_CLIENTS];
              float sdx = tps->origin[0] - sprev[slot][0],
                    sdy = tps->origin[1] - sprev[slot][1];
              int sdt = cmd->serverTime - sprev_time[slot];
              float server_avg = sdt > 0 ? (float)sqrt(sdx * sdx + sdy * sdy) *
                                               1000.0f / (float)sdt
                                         : -1.0f;
              sprev[slot][0] = tps->origin[0];
              sprev[slot][1] = tps->origin[1];
              sprev[slot][2] = tps->origin[2];
              sprev_time[slot] = cmd->serverTime;
              Com_DPrintf(CON_CHANNEL_SERVER,
                          "CoDOL speed: client-predicted avg %.1f u/s over %d "
                          "ms; server avg %.1f u/s over %d ms of command time, "
                          "now %.1f u/s (multiplier %.3f)\n",
                          client_speed, cdt, server_avg, sdt, server_speed,
                          tps->moveSpeedScaleMultiplier);
            }
            Com_DPrintf(
                CON_CHANNEL_SERVER,
                "CoDOL pacing: client %u applied %d cmds in %d ms; "
                "server-minus-command clock avg %ld min %d max %d ms; "
                "snapshots sent %d; cmd fwd %d right %d buttons 0x%x; ps speed "
                "%d scale %.2f pm_flags 0x%x ground %d vel (%.0f %.0f %.0f) "
                "weapon %d viewheight %d pm_type %d origin (%.0f %.0f %.0f) "
                "client-origin (%.0f %.0f %.0f @%d)\n",
                slot, applied[slot], svs.time - last_report[slot],
                lag_sum[slot] / applied[slot], lag_min[slot], lag_max[slot],
                (int)cl->netchan.outgoingSequence, (int)cmd->forwardmove,
                (int)cmd->rightmove, (unsigned)cmd->buttons, tps->speed,
                tps->moveSpeedScaleMultiplier, (unsigned)tps->pm_flags,
                tps->groundEntityNum, tps->velocity[0], tps->velocity[1],
                tps->velocity[2], tps->weapon, tps->viewHeightTarget,
                tps->pm_type, tps->origin[0], tps->origin[1], tps->origin[2],
                cl->predictedOrigin[0], cl->predictedOrigin[1],
                cl->predictedOrigin[2], cl->predictedOriginServerTime);
          }
          last_report[slot] = svs.time;
          applied[slot] = 0;
          lag_sum[slot] = 0;
        }
      }
#endif
      G_SetLastServerTime(cl - svs.clients, cmd->serverTime);
      ClientThink(cl - svs.clients);
#ifdef CODOL_SERVER
      CODOL_TraceClientDeathState((unsigned)(cl - svs.clients), cl);
#endif
      /*
            if ( GetCurrentThreadId() == (_DWORD)g_DXDeviceThread && 0 ==
         dword_A8402BC )
            {
              D3DPERF_EndEvent();
            }
      */
    }
    /*
        else if ( GetCurrentThreadId() == (_DWORD)g_DXDeviceThread && 0 ==
       dword_A8402BC )
        {
          D3DPERF_EndEvent();
        }
    */
  } else {
    Com_PrintError(
        CON_CHANNEL_SERVER,
        "Invalid command time %i from client %s, current server time is %i\n",
        cmd->serverTime, cl->name, svs.time);
#ifdef CODOL_SERVER
    CODOL_DiscardStagedWeaponInput((unsigned)(cl - svs.clients));
#endif
    /*
        if ( GetCurrentThreadId() == (_DWORD)g_DXDeviceThread && 0 ==
       dword_A8402BC )
        {
          D3DPERF_EndEvent();
        }
    */
  }
}

void SV_UpdatePlayername(client_t *client, const char *name) {
  Q_strncpyz(client->name, name, sizeof(client->name));
  SV_UpdateClientConfigInfo(client);
}
// Can be used to change the name of any player connected to the server
void SV_UpdatePlayernameById(unsigned int clientnum, const char *name) {
  if (clientnum > sv_maxclients->integer) {
    return;
  }
  SV_UpdatePlayername(&svs.clients[clientnum], name);
}
