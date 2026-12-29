/* Clean-room PvE mode builtins (zhunt, zarena/coliseum, survival, zm, companion).
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_SCRIPT_PVE_BUILTINS_H
#define CODOL_SCRIPT_PVE_BUILTINS_H

#include <stdint.h>

void CODOL_RegisterPveBuiltins(void);
/* Retail 3.19 gate-12 (ps+14388, 16x13-bit -> sub_52BA80 -> cg+0x192FD4) backing
 * codol_publishZhuntHud(slot, value) in zhunt matches. */
void CODOL_ZhuntHudResetAll(void);
void CODOL_ZhuntHudResetClient(int client);
void CODOL_ZhuntFillGate12(int client, uint16_t out[16], uint16_t *mask);
/* Retail 3.19 Survival HUD wallet (ps.stats[5..7] = ps+440..448, 30-bit cash
 * (stats[5]<<15)+stats[6]) and multiplier ring (gate-12 slots 8..10). */
void CODOL_SurvivalHudResetAll(void);
void CODOL_SurvivalHudResetClient(int client);
void CODOL_SurvivalFillWalletStats(int client, int32_t stats[17], unsigned *stats_mask);
void CODOL_SurvivalFillGate12(int client, uint16_t out[16], uint16_t *mask);

#endif
