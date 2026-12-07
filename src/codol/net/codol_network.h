/* SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_NETWORK_H
#define CODOL_NETWORK_H
#include "codol_admission.h"
#include "q_shared.h"
#include "sys_net.h" /* netadr_t for the prototypes below */
void CODOL_NetworkInit(void);
void CODOL_NetworkReset(void);
void CODOL_NetworkSaveSessions(void);
int CODOL_NetworkAuthenticated(netadr_t *);
/* Receive: 1 consumed, 0 plaintext diagnostic mode. Send: -1 diagnostic mode,
 * 0 failed/pending, 1 submitted. Raw handshakes bypass NET_SendPacket. */
int CODOL_NetworkReceive(netadr_t *, const void *, int);
int CODOL_NetworkSend(netadr_t *, const void *, int);
/* The lobby admission behind this source's established bdDTLS association:
 * the roster entry whose key the association authenticates with. -> 1/0. */
int CODOL_NetworkAdmission(const netadr_t *, codol_admission_entry_t *);
/* getmatchkey: the session key and security ID a player's backend puts in its
 * StartGame for this server (hex, NUL-terminated). 1 = handed out, 0 = wrong
 * r1_joinPassword, -1 = none (r1_matchKey off, or admission required). */
int CODOL_NetworkMatchKey(const char *password, char key_hex[33],
                          char id_hex[17]);
/* 1 for a plaintext connectionless request a remote address may send outside
 * the bdDTLS association: getmatchkey, getinfo, getstatus, rcon. Everything
 * else from a remote address is association traffic. */
int CODOL_NetworkRemoteQuery(const void *data, int len);
#endif
