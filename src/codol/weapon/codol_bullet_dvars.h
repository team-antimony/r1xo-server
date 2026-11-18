/* iw4x bullet dvars (bg_surfacePenetration, bg_bulletRange) for the server's bullets.
 * SPDX-License-Identifier: AGPL-3.0-or-later
 *
 * Same names, defaults and meaning as iw4x's Bullet component. The server is the
 * authority on hits, so these act on the server only: Bullet_Fire (_bullet.asm)
 * reads the range, BG_GetSurfacePenetrationDepth (_bg_weapons.asm) the depth. */
#ifndef CODOL_BULLET_DVARS_H
#define CODOL_BULLET_DVARS_H

#ifdef __cplusplus
extern "C" {
#endif

/* G_RegisterCvars */
void CODOL_RegisterBulletDvars(void);

/* bg_surfacePenetration: above 0, the depth every surface lets a bullet through for
 * weapons that penetrate at all; 0 (the default) keeps the weapon's table */
float CODOL_SurfacePenetration(void);

/* bg_bulletRange: how far a bullet travels (default 8192, the stock constant) */
float CODOL_BulletRange(void);

#ifdef __cplusplus
}
#endif

#endif
