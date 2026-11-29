/* Script builtins that Ember Forge's zombies scripts (scripts/overlay319/zm, taken from its native-scripts.zip, the
 * CODOL Ember project: SPDX AGPL-3.0-or-later per file) call and this server did not define. Where a real answer is
 * cheap it is real (codol_isModelMounted); the rest answer what a server without that feature would: no weapon
 * recipes (version 1), no revive tokens, no backpack menu, no upgrade station, a single navigation component.
 * Attribution: the function names and their meaning come from Ember Forge's scripts; this file is our own code.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifdef CODOL_SERVER
#include "scr_vm_functions.h"
#include "qcommon_io.h"
#include "codol_xmodel.h"
#include "codol_sv_state.h"
#ifdef CODOL_319
#include "codol_319_csmap.h"
#endif
#include <string.h>

/* codol_isModelMounted( name ): the model is in a mounted zone. In codoMP_319 coop / zm matches also only when the
 * 3.19 client numbers it (its net-const model list), exactly like codol_isWeaponMounted: a model the client has no
 * number for cannot be drawn there. */
void CODOL_Scr_IsModelMounted(void)
{
    const char *name;
    const uint16_t *handles = NULL;
    unsigned count = 0;
    int status;
    if (Scr_GetNumParam() != 1) { Scr_Error("Usage: codol_isModelMounted( <model name> )"); return; }
    name = Scr_GetString(0);
    if (!name || !*name) { Scr_AddInt(0); return; }
    status = CODOL_LoadEngineModelBoneHandles(name, &handles, &count);
#ifdef CODOL_319
    {
        const char *zone = CODOL_ServerZoneType();
        if (status == 1 && zone && strcmp(zone, "mp") && !CODOL_319ModelId(name)) status = 0;
    }
#endif
    Scr_AddInt(status == 1 ? 1 : 0);
}

/* codol_getDefaultWeapon( name ): the weapon a gun is given as; a gun is composed at send time here, so the name itself */
void CODOL_Scr_GetDefaultWeapon(void)
{
    if (Scr_GetNumParam() != 1) { Scr_Error("Usage: codol_getDefaultWeapon( <weapon name> )"); return; }
    Scr_AddString(Scr_GetString(0));
}

/* codol_localizedText( key ): the key itself until the zone's localize strings are wired to scripts */
void CODOL_Scr_LocalizedText(void)
{
    if (Scr_GetNumParam() != 1) { Scr_Error("Usage: codol_localizedText( <key> )"); return; }
    Scr_AddString(Scr_GetString(0));
}

/* same test as codol_isWeaponMounted */
void CODOL_Scr_WeaponSourceAvailable(void)
{
    CODOL_Scr_IsWeaponMounted();
}
void CODOL_Scr_WeaponRecipeVersion(void) { Scr_AddInt(1); }           /* the original weapon system, not the v2 backpack */
void CODOL_Scr_RecordFinalOutcome(void) { }                           /* the match report is written by the server itself */
void CODOL_Scr_MatchResultReady(void) { Scr_AddInt(1); }
void CODOL_Scr_FxKillOnDelete(void) { }
void CODOL_Scr_NavComponent(void) { Scr_AddInt(0); }                   /* one connected component */
void CODOL_Scr_GetWeaponUpgradeLevel(void) { Scr_AddInt(0); }
void CODOL_Scr_GetWeaponUpgradeName(void) { Scr_AddString(""); }

/* entity methods */
void CODOL_Scr_HasTag(scr_entref_t ref) { (void)ref; Scr_AddInt(1); }
void CODOL_Scr_GetUseTarget(scr_entref_t ref) { (void)ref; }
void CODOL_Scr_SetWorldWeapon(scr_entref_t ref) { (void)ref; }
void CODOL_Scr_PlayJumpAnimation(scr_entref_t ref) { (void)ref; Scr_AddInt(0); }
void CODOL_Scr_HideFromPlayer(scr_entref_t ref) { (void)ref; }
void CODOL_Scr_SetDamageCallback(scr_entref_t ref) { (void)ref; }
void CODOL_Scr_ZmBackpackMenuReady(scr_entref_t ref) { (void)ref; Scr_AddInt(0); }
void CODOL_Scr_ZmReviveToken(scr_entref_t ref) { (void)ref; Scr_AddInt(0); }
void CODOL_Scr_ReviveTokenUi(scr_entref_t ref) { (void)ref; }                 /* the revive-token panel: no tokens here */
#endif
