/* Even per-snapshot movement for human players (sv_smoothClients). See codol_smooth_origin.c. */
#ifndef CODOL_SMOOTH_ORIGIN_H
#define CODOL_SMOOTH_ORIGIN_H
/* after G_RunFrame, before the snapshots: replaces each human player's sent origin by its position at an even step */
void CODOL_SmoothClientOrigins(int serverTime);
#endif
