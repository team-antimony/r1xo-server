/* Clean-room async consumable token & match-report HTTP client for r1xo-server.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_BACKEND_TOKENS_H
#define CODOL_BACKEND_TOKENS_H

#include <stddef.h>
#include <stdint.h>

/* Retail 3.19.26.22 consumable item IDs (mp_coMarketplaceItems319.csv) */
#define CODOL_ITEM_RESPAWN_TOKEN   50000
#define CODOL_ITEM_RENAME_CARD     50001
#define CODOL_ITEM_REPAIR_KIT      60134
#define CODOL_ITEM_TEAM_REVIVE     60207
#define CODOL_ITEM_AMMO_REFILL     60208
#define CODOL_ITEM_SUPPLY_BASIC    60216
#define CODOL_ITEM_SUPPLY_ADVANCED 60217

/* Initialize cvars and worker queue (safe to call multiple times). */
void CODOL_BackendTokensInit(void);
/* Stop background HTTP worker cleanly at server shutdown. */
void CODOL_BackendTokensShutdown(void);
/* Non-blocking mainthread pump: delivers completed results via GSC notify("codol_token_result", ...). */
void CODOL_BackendTokensPump(void);
/* Notify token subsystem that a client's secure profile uid has attached / detached. */
void CODOL_BackendTokensClientAttached(unsigned client, uint64_t uid);
void CODOL_BackendTokensClientDropped(unsigned client);
/* Queue an async match report POST when codol_backendUrl is configured (non-blocking).
 * Returns 1 if queued, 0 if offline / queue full. */
int CODOL_BackendTokensPostMatchReport(const char *json_body, size_t json_len, const char *report_id);
/* Export per-client token usage counts recorded this match for codol_match_report.c. */
void CODOL_BackendTokensUsageCounts(unsigned client, int *respawn_used, int *team_revive_used,
                                    int *ammo_refill_used, int *repair_kit_used);
void CODOL_BackendTokensResetUsage(unsigned client);
void CODOL_BackendTokensResetAllUsage(void);
/* Direct C helpers for synchronous PvE revive-token builtins (zhunt / zarena / coliseum). */
int CODOL_BackendTokensGetCount(unsigned client, int item_id);
int CODOL_BackendTokensConsumeImmediate(unsigned client, int item_id, int qty, const char *tag);

/* GSC player methods registered in src/scr_vm_main.c */
#ifndef SCR_ENTREF_DEFINED
#define SCR_ENTREF_DEFINED
typedef struct
{
    uint16_t entnum;
    uint16_t classnum;
} scr_entref_t;
#endif
void CODOL_Scr_GetTokenCount(scr_entref_t ref);
void CODOL_Scr_ConsumeToken(scr_entref_t ref);
void CODOL_Scr_RefundToken(scr_entref_t ref);

#endif
