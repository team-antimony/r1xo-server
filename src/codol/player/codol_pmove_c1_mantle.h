/* Native C1 mantle state machine. SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_PMOVE_C1_MANTLE_H
#define CODOL_PMOVE_C1_MANTLE_H

#include "codol_pmove_c1.h"

#ifdef __cplusplus
extern "C" {
#endif

int CODOL_PM_CheckMantleC1(codol_pmove_c1_t *move);
void CODOL_PM_MantleMoveC1(codol_pmove_c1_t *move);
/* Name of the mantle animation ps is in at its current mantle time ("mp_mantle_up_33",
 * "mp_mantle_over_low_fr", ...: the up anim until its length, then the over anim), or NULL
 * when ps is not mantling. A C1 client plays it itself from EF_MANTLE; QA needs it as the
 * entity's legs animation. Returns a static buffer. */
const char *CODOL_MantleAnimName(const playerState_t *ps);

#ifdef __cplusplus
}
#endif
#endif
