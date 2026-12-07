/* Consolidated CoDOL script builtin declarations.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_SCRIPT_BUILTINS_H
#define CODOL_SCRIPT_BUILTINS_H

#include "g_public_mp.h"
#include "scr_vm.h"

#ifdef __cplusplus
extern "C" {
#endif

/* --- codol_script_glass.h --- */
void CODOL_Scr_GetGlass(void);
void CODOL_Scr_GetGlassArray(void);
void CODOL_Scr_GetGlassOrigin(void);
void CODOL_Scr_IsGlassDestroyed(void);
void CODOL_Scr_DestroyGlass(void);
void CODOL_Scr_DeleteGlass(void);

/* --- codol_script_contents.h --- */
void CODOL_Scr_IsPointInWater(void);
void CODOL_Scr_MayApplyScreenEffect(scr_entref_t ref);

/* --- codol_map_shadow.h --- */
void CODOL_Scr_SetMapSunSampleSize(void);
void CODOL_ResetMapSunSampleSize(void);
int CODOL_RefreshMapSunSampleSize(void);

/* --- codol_script_fog.h --- */
void CODOL_RegisterFogDvars(void);

/* --- codol_script_minimap.h --- */
void CODOL_Scr_PrecacheMinimapIcon(void);
void CODOL_Scr_SetNorthYaw(void);
void CODOL_Scr_SpawnPlane(void);

/* --- codol_script_footstep.h --- */
/* SPDX-License-Identifier: AGPL-3.0-or-later */
/* setFootstepEffect(surface, fx) / setFootstepEffectSmall(surface, fx), called by
 * 3.19 map fx scripts; argument-checked no-ops on this server. */
void CODOL_Scr_SetFootstepEffect(void);
void CODOL_Scr_SetFootstepEffectSmall(void);

/* --- codol_script_thermal_material.h --- */
/* IW4 5f4da0: global, string argument0, no count check, undefined return.
 * C1 configstring1304 consumer4675bf ->43de20 resolves a type5 Material,
 * or clears the thermal body override when the string is empty. */
void CODOL_Scr_SetThermalBodyMaterial(void);

/* --- codol_script_playeruse.h --- */
struct gentity_s;
void CODOL_Scr_DisablePlayerUse(scr_entref_t);
void CODOL_Scr_EnablePlayerUse(scr_entref_t);
int CODOL_PlayerUseAllowed(const struct gentity_s *player,const struct gentity_s *target);
void CODOL_PlayerUseResetClient(int slot);
void CODOL_PlayerUseResetAll(void);
void CODOL_PlayerUseClearTarget(int number);

/* --- codol_script_offhand_primary.h --- */
void CODOL_Scr_SetOffhandPrimaryClass(scr_entref_t ref);
void CODOL_Scr_SetOffhandSecondaryClass(scr_entref_t ref);
void CODOL_Scr_GetOffhandPrimaryClass(scr_entref_t ref);
void CODOL_Scr_GetOffhandSecondaryClass(scr_entref_t ref);

/* --- codol_script_appearance.h --- */
void CODOL_Scr_ApplyProfileCharacter(scr_entref_t);
void CODOL_Scr_GetZombieCharacter(scr_entref_t);
void CODOL_Scr_GetVoicePrefix(scr_entref_t);

/* --- codol_script_usehint.h --- */
struct gentity_s;
void CODOL_Scr_ForceUseHintOn(scr_entref_t ref);
void CODOL_Scr_ForceUseHintOff(scr_entref_t ref);
void CODOL_Scr_SetHintString(scr_entref_t ref);
qboolean CODOL_ForceUseHint_Apply(struct gentity_s *entity);
void CODOL_ForceUseHint_ResetClient(int slot);
void CODOL_ForceUseHint_ResetAll(void);

/* --- codol_location_selection.h --- */
void CODOL_BeginLocationSelection(scr_entref_t ref);
void CODOL_BeginLocationMortarSelection(scr_entref_t ref);
void CODOL_EndLocationSelection(scr_entref_t ref);
struct gentity_s;
void CODOL_ConfirmLocation(struct gentity_s *ent, const float *position);
int CODOL_LocationSelectionAction(struct gentity_s *ent);

/* --- codol_script_persist.h --- */
/* The clients' pers[] objects, the per-client roots the round-restart struct
 * sweep (Scr_FreeObjects) must spare; game[] is the VM's own root. */
unsigned CODOL_ScriptPersistRoots(unsigned *roots, unsigned max);

/* --- codol_script_profiler.h --- */
/* SPDX-License-Identifier: AGPL-3.0-or-later */
/* IW4 script profiler markers prof_begin(name) / prof_end(name). The retained
 * IW3 grammar has no token for them and this VM has no OP_prof_* handler, so
 * they are ordinary builtins here. Retail IW4 compiles the profiler out and
 * both markers only validate their argument; that is the behavior kept. */
void CODOL_Scr_ProfBegin(void);
void CODOL_Scr_ProfEnd(void);

/* --- codol_script_precache.h --- */
/* SPDX-License-Identifier: AGPL-3.0-or-later */
/* precacheItem(<weapon>): the retained IW3 precache, except that a weapon name
 * no mounted CoDOL zone defines is skipped with a developer trace instead of
 * ending the level. The IW4 gametype scripts enumerate IW4 weapon and
 * attachment-combination names from the stats table; CoDOL composes
 * attachments through its marketplace items, so those names are not assets. */
void CODOL_Scr_PrecacheItem(void);

/* --- codol_script_rank_experience.h --- */
/* Explicit total-XP adapters; generic structured data access stays raw. */
void CODOL_Scr_GetRankExperience(scr_entref_t);
void CODOL_Scr_SetRankExperience(scr_entref_t);

/* --- codol_script_vehicle_assets.h --- */
/* precachevehicle: the script producer of the CoDOL vehicle definition bank.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
/* precachevehicle(<vehicleInfo>): one string argument, no return value.
 * Measured IW4 precachevehicle4d4840 gates on level.initializing, resolves
 * Scr_GetString(0), registers the name in the vehicle configstring bank and
 * loads the definition once per slot; see codol_vehicle_assets.h for the
 * measured registrar, bank and loader. Register as
 * Scr_AddFunction("precachevehicle", CODOL_Scr_PrecacheVehicle, 0). */
void CODOL_Scr_PrecacheVehicle(void);

#ifdef __cplusplus
}
#endif

#endif /* CODOL_SCRIPT_BUILTINS_H */
