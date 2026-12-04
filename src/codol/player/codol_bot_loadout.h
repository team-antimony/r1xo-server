#ifndef CODOL_BOT_LOADOUT_H
#define CODOL_BOT_LOADOUT_H
void CODOL_ResetBotLoadout(void);
void CODOL_RegisterBotLoadoutMethods(void);
/* Publish the botClassTable body for a client whose profile names no usable
 * character, so the server DObj player_die gates on exists. */
int CODOL_PublishDefaultCharacter(unsigned client, const char *faction,
                                  const char *weapon);
#endif
