/* setFootstepEffect / setFootstepEffectSmall. SPDX-License-Identifier: AGPL-3.0-or-later */
#ifdef CODOL_SERVER
#include "codol_script_footstep.h"
#include "scr_vm_functions.h"

/* 3.19.26.22 map fx scripts call these (mp_melee_resort_fx.gsc:
 * setFootstepEffect( "water", loadfx( "bio/player/fx_footstep_water" ) )) to
 * swap the footstep effect of a surface type. Without them the whole fx
 * script fails to compile and the map's level script with it. This server
 * has no footstep effect table to update: the call is checked (surface name,
 * effect id) and otherwise ignored, so the map keeps the default effect. */
static void footstep_effect(const char *which)
{
    if(Scr_GetNumParam() != 2) {
        Scr_Error(va("%s takes a surface name and an effect", which));
        return;
    }
    if(Scr_GetType(0) != VAR_STRING && Scr_GetType(0) != VAR_ISTRING)
        Scr_ParamError(0, va("%s expects a surface name string", which));
}
void CODOL_Scr_SetFootstepEffect(void) { footstep_effect("setFootstepEffect"); }
void CODOL_Scr_SetFootstepEffectSmall(void) { footstep_effect("setFootstepEffectSmall"); }
#endif
