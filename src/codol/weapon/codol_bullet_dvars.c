/* iw4x bullet dvars (bg_surfacePenetration, bg_bulletRange) for the server's bullets.
 * SPDX-License-Identifier: AGPL-3.0-or-later
 *
 * iw4x (Components/Modules/Bullet.cpp) replaces the start of BG_GetSurfacePenetrationDepth
 * and the 8192 range load at the start of Bullet_Fire. Here the same two places in the
 * IW3 code call these functions (%ifdef CODOL_SERVER in _bg_weapons.asm / _bullet.asm).
 * Weapons whose penetrate type is none never reach the depth lookup, so the override
 * does not make them penetrate. Clients draw their own bullet impacts with the stock
 * depths, so with an override a shot through a wall hits but may show no exit mark. */
#ifdef CODOL_SERVER
#include "codol_bullet_dvars.h"
#include "q_shared.h"
#include "cvar.h"

static cvar_t *bg_surfacePenetration, *bg_bulletRange;

void CODOL_RegisterBulletDvars(void)
{
    bg_surfacePenetration = Cvar_RegisterFloat("bg_surfacePenetration", 0.0f, 0.0f, 1000000.0f, 0,
                                               "Set to a value greater than 0 to override the surface penetration depth");
    bg_bulletRange = Cvar_RegisterFloat("bg_bulletRange", 8192.0f, 0.0f, 1000000.0f, 0,
                                        "Max range used when calculating the bullet end position");
}

float CODOL_SurfacePenetration(void)
{
    return bg_surfacePenetration ? bg_surfacePenetration->value : 0.0f;
}

float CODOL_BulletRange(void)
{
    return bg_bulletRange ? bg_bulletRange->value : 8192.0f;
}
#endif
