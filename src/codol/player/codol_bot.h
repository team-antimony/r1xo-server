#ifndef CODOL_BOT_H
#define CODOL_BOT_H
#include "player.h"
#ifdef __cplusplus
extern "C" {
#endif
struct client_s;
void CODOL_RegisterBotMethods(void);
/* 0 legacy bot, 1 command staged, 2 receiver disappeared during notify. */
int CODOL_BotBuildCommand(struct client_s *,usercmd_t *);
int CODOL_ClientIsBotClient(unsigned client);
void CODOL_ResetBotClient(unsigned client);
void CODOL_ResetAllBotClients(void);
/* Called only from the three native player_die early-return branches. */
void CODOL_ReportDeathGateRefusal(struct gentity_s *victim, int gate);
#ifdef __cplusplus
}
#endif
#endif
