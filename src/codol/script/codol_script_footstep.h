/* SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_SCRIPT_FOOTSTEP_H
#define CODOL_SCRIPT_FOOTSTEP_H
#ifdef __cplusplus
extern "C" {
#endif
/* setFootstepEffect(surface, fx) / setFootstepEffectSmall(surface, fx), called by
 * 3.19 map fx scripts; argument-checked no-ops on this server. */
void CODOL_Scr_SetFootstepEffect(void);
void CODOL_Scr_SetFootstepEffectSmall(void);
#ifdef __cplusplus
}
#endif
#endif
