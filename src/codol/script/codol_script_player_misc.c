/* Consolidated CoDOL script builtins (codol_script_player_misc).
 * SPDX-License-Identifier: AGPL-3.0-or-later */

#include "codol_script_builtins.h"
#include "scr_vm_functions.h"
#include "codol_game.h"
#include "qcommon_io.h"
#include <stdint.h>
#include <string.h>
#include "codol_sv_state.h"
#include "server.h"
#include "codol_sprint_state.h"
#include <math.h>
#include "cscr_stringlist.h"
#include "codol_weapon_state.h"
#include "codol_recoil_state.h"
#include "codol_playerstate_ext.h"
#include "codol_perk_runtime.h"
#include "qcommon.h"
#include "codol_abilities.h"
#include "codol_bot_loadout.h"
#include "codol_player_appearance.h"

/* ==================== codol_script_action_buttons.c ==================== */
/* T5 6067f0..606ac0 OR held buttons with accumulated rising edges.
 * C1 action IDs are translated when received, never copied as T5 bit IDs. */
static void action_slot_pressed(scr_entref_t ref,unsigned slot)
{
    gentity_t *entity;
    if(ref.classnum || ref.entnum>=MAX_CLIENTS) {
        Scr_ObjectError("Action slot query requires a player");return;
    }
    entity=&g_entities[ref.entnum];
    if(!entity->client){Scr_ObjectError("Action slot query requires a player");return;}
    /* Native ClientThink suppresses non-selection buttons in this mode. */
    Scr_AddInt(!entity->client->ps.locationSelectionInfo &&
               (CODOL_ActionSlotButtons(ref.entnum)&(1u<<slot))!=0);
}
void CODOL_Scr_ActionSlotOneButtonPressed(scr_entref_t ref){action_slot_pressed(ref,0);}
void CODOL_Scr_ActionSlotTwoButtonPressed(scr_entref_t ref){action_slot_pressed(ref,1);}
void CODOL_Scr_ActionSlotThreeButtonPressed(scr_entref_t ref){action_slot_pressed(ref,2);}
void CODOL_Scr_ActionSlotFourButtonPressed(scr_entref_t ref){action_slot_pressed(ref,3);}

/* ==================== codol_script_footstep.c ==================== */
/* setFootstepEffect / setFootstepEffectSmall. SPDX-License-Identifier: AGPL-3.0-or-later */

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

/* ==================== codol_script_shellshock.c ==================== */
/* Retained BG_GetShellshockParms returns one 0x268-byte settings record.
 * BG_SetShellShockParmsFromDvars writes its fade interval at +0x14.
 * IW4 5ee350 and C1 538ac0 both read that same settings member. */
extern const void *BG_GetShellshockParms(int index);

/* PrecacheShellShock loads mounted raw text through DB_FindXAssetHeaderReal
 * and initializes BG_GetShellshockParms. C1 40e634 and the retained settings
 * writer both initialize +0x14 to 3000 ms. Snapshot/configstring publication
 * is supplied by codol_engine_state.c and codol_sv_assets.c. */
void CODOL_Scr_FadeOutShellShock(scr_entref_t ref)
{
    playerState_t *ps;
    int fade;
    uint32_t duration,end;
    if(ref.classnum) { Scr_ObjectError("not an entity"); return; }
    if(ref.entnum>=MAX_CLIENTS || (int)ref.entnum>=level.maxclients ||
       !g_entities[ref.entnum].client) {
        Scr_ObjectError(va("entity %i is not a player",ref.entnum)); return;
    }
    if(Scr_GetNumParam()) {
        Scr_Error("USAGE: <player> fadeoutshellshock()\n"); return;
    }
    ps=&g_entities[ref.entnum].client->ps;
    if(!(ps->pm_flags&0x8000) || ps->shellshockDuration<=0) return;
    if((unsigned)ps->shellshockIndex>=16) {
        Scr_Error("shellshock index out of range"); return;
    }
    memcpy(&fade,(const unsigned char *)BG_GetShellshockParms(ps->shellshockIndex)+0x14,4);
    end=(uint32_t)ps->shellshockTime+(uint32_t)ps->shellshockDuration-(uint32_t)fade;
    if((int32_t)end<=level.time) return;
    duration=(uint32_t)level.time+(uint32_t)fade-(uint32_t)ps->shellshockTime;
    /* C1 538b75..538b87 / IW4 5ee3d9..5ee3eb preserve the old low seven
     * bits after shortening the duration. They are not rounded to zero. */
    duration=(duration&~UINT32_C(127))|((uint32_t)ps->shellshockDuration&127u);
    ps->shellshockDuration=(int32_t)duration;
}

/* ==================== codol_script_thermal_material.c ==================== */
/* Native global thermal-body material configstring producer.
 * IW4 5f4da0 -> SV_SetConfigstring4982e0 at slot45b. C1's corresponding
 * client slot518 (1304) dispatches4675bf ->43de20 ->a78170, registering a
 * type5 Material into client+17447c; empty input clears that pointer.
 * SPDX-License-Identifier: AGPL-3.0-or-later */

void CODOL_Scr_SetThermalBodyMaterial(void)
{
    const char *name=Scr_GetString(0), *old, *p;
    codol_configstrings_t *bank=CODOL_ServerConfigstrings();
    int client;
    /* No receiver or explicit count check: extra args are ignored by IW4.
     * Bound/validate the name before changing the reliable-command bank. */
    if(strlen(name)>MAX_STRING_CHARS-32) {
        Scr_Error("Thermal body material name is too long"); return;
    }
    for(p=name;*p;++p)
        if((unsigned char)*p<=32 || *p==127 || *p=='"' || *p==';' || *p=='\\') {
            Scr_Error("Invalid thermal body material name"); return;
        }
    old=CODOL_GetConfigstring(bank,CODOL_CS_THERMAL_BODY_MATERIAL);
    if(old && !strcmp(old,name)) return;
    /* Own even an empty override, so an inherited map value cannot reappear.
     * The normal CoDOL bank supplies late join gamestates and map teardown;
     * no per-player state or separate reset lifecycle belongs here. */
    if(!CODOL_SetConfigstring(bank,CODOL_CS_THERMAL_BODY_MATERIAL,name)) {
        Scr_Error("Could not set thermal body material"); return;
    }
    if(!sv_maxclients) return;
    for(client=0;client<sv_maxclients->integer;++client) {
        client_t *target=&svs.clients[client];
        if(target->state>=CS_PRIMED && target->gamestateSent) {
            if(*name) SV_SendServerCommandNoLoss(target,"d %u %s",
                CODOL_CS_THERMAL_BODY_MATERIAL,name);
            else SV_SendServerCommandNoLoss(target,"d %u \"\"",
                CODOL_CS_THERMAL_BODY_MATERIAL);
        }
    }
}

/* ==================== codol_script_sprint.c ==================== */
/* T5 PlayerCmd_SetSprintDuration (CoDMPServer 60cb00) and
 * PlayerCmd_SetSprintCooldown (60cc40) share one shape:
 *   <player> setsprintduration( <seconds> )
 *   <player> setsprintcooldown( <seconds> )
 * Both take exactly one float parameter in seconds, return nothing, require a
 * player entref, reject seconds below zero (60cbce/60cd0e) or at/above 16383
 * (60cbee/60cd2e), and store seconds * 1000 as milliseconds into the caller's
 * playerState. Their usage, range and entity messages are reproduced. */
static void set_sprint_value(scr_entref_t ref, int cooldown)
{
    const char *name = cooldown ? "setsprintcooldown" : "setsprintduration";
    gentity_t *entity;
    float seconds;
    int milliseconds;

    if (ref.classnum) { Scr_ObjectError("not an entity"); return; }
    if (ref.entnum >= MAX_CLIENTS || (int)ref.entnum >= level.maxclients) {
        Scr_ObjectError(va("entity %i is not a player", ref.entnum)); return;
    }
    entity = &g_entities[ref.entnum];
    if (!entity->client) {
        Scr_ObjectError(va("entity %i is not a player", ref.entnum)); return;
    }
    if (Scr_GetNumParam() != 1) {
        Scr_Error(va("USAGE: <player> %s( <duration> )\n", name)); return;
    }
    seconds = Scr_GetFloat(0);
    /* T5's comparisons let a NaN reach its truncation; reject it instead. */
    if (!isfinite(seconds) || seconds < 0) {
        Scr_ParamError(0, va("%s: duration must be >= 0", name)); return;
    }
    if (seconds >= (float)CODOL_SPRINT_SECONDS_LIMIT) {
        Scr_ParamError(0, va("%s: duration must be < %d", name, CODOL_SPRINT_SECONDS_LIMIT));
        return;
    }
    milliseconds = (int)(seconds * 1000.0f);
    if (!(cooldown ? CODOL_SetSprintCooldownMs((int)ref.entnum, milliseconds) :
                    CODOL_SetSprintDurationMs((int)ref.entnum, milliseconds)))
        Scr_Error("sprint override state or ability mapping unavailable");
}

void CODOL_Scr_SetSprintDuration(scr_entref_t ref) { set_sprint_value(ref, 0); }
void CODOL_Scr_SetSprintCooldown(scr_entref_t ref) { set_sprint_value(ref, 1); }

/* ==================== codol_script_playeruse.c ==================== */
/* IW4 client+327c stores one disabled-use bit per target entity. This is
 * server selection state, not a playerState wire flag. It lives in IW4's
 * clientSession_t, which ClientSpawn preserves, so it survives a respawn and
 * is reset only with the client's connection and the level's input state. */
static uint32_t disabled[MAX_CLIENTS][(MAX_GENTITIES+31)/32];

static void set_player_use(scr_entref_t target,int blocked)
{
    gentity_t *player=Scr_GetEntity(0);
    int slot;
    uint32_t mask;
    if(!player || !player->client) {
        Scr_ParamError(0,"Not a player");return;
    }
    if(target.classnum || target.entnum>=MAX_GENTITIES) {
        Scr_ObjectError("Not an entity");return;
    }
    slot=player->s.number;
    if(slot<0 || slot>=MAX_CLIENTS) {
        Scr_ParamError(0,"Not a player");return;
    }
    mask=UINT32_C(1)<<(target.entnum&31);
    if(blocked)disabled[slot][target.entnum>>5]|=mask;
    else disabled[slot][target.entnum>>5]&=~mask;
}
/* IW4 4164d0 ->489a90 sets; 4d8d20 ->4bc370 clears. Both take
 * the player as script argument0 and the target as the method receiver. */
void CODOL_Scr_DisablePlayerUse(scr_entref_t target) {set_player_use(target,1);}
void CODOL_Scr_EnablePlayerUse(scr_entref_t target) {set_player_use(target,0);}

/* IW4 5fe737 calls4431e0 while constructing candidate use targets. */
int CODOL_PlayerUseAllowed(const struct gentity_s *player,const struct gentity_s *target)
{
    int slot,number;
    if(!player || !player->client || !target)return 0;
    slot=player->s.number;number=target->s.number;
    if(slot<0 || slot>=MAX_CLIENTS || number<0 || number>=MAX_GENTITIES)return 0;
    return !(disabled[slot][(unsigned)number>>5]&(UINT32_C(1)<<(number&31)));
}
void CODOL_PlayerUseResetClient(int slot)
{ if(slot>=0 && slot<MAX_CLIENTS)memset(disabled[slot],0,sizeof(disabled[slot])); }
void CODOL_PlayerUseResetAll(void) {memset(disabled,0,sizeof(disabled));}
/* IW4 G_FreeEntityRefs 416250 calls the clear-bit helper at416392 for
 * every active player. Clear all rows here as inactive rows reset on spawn. */
void CODOL_PlayerUseClearTarget(int number)
{
    unsigned slot;
    uint32_t keep;
    if(number<0 || number>=MAX_GENTITIES)return;
    keep=~(UINT32_C(1)<<(number&31));
    for(slot=0;slot<MAX_CLIENTS;++slot)disabled[slot][(unsigned)number>>5]&=keep;
}

/* ==================== codol_script_offhand_primary.c ==================== */
/* IW4 offhand class family: setters5d94d0/5d95f0, getters5d9580/5d96a0.
 * All use the same six-string table799bd0; native CoDOL selection is recorded
 * separately from the IW3 offhandSecondary field. */

static const char *const offhand_class_names[CODOL_OFFHAND_PRIMARY_CLASS_COUNT]={
    "none","frag","smoke","flash","throwingknife","other"
};
static playerState_t *offhand_player(scr_entref_t ref)
{
    if(ref.classnum) { Scr_ObjectError("not an entity"); return NULL; }
    if(ref.entnum>=MAX_CLIENTS || !g_entities[ref.entnum].client) {
        Scr_ObjectError(va("entity %i is not a player",ref.entnum)); return NULL;
    }
    return &g_entities[ref.entnum].client->ps;
}
static void set_offhand_class(scr_entref_t ref,int secondary)
{
    playerState_t *ps=offhand_player(ref);
    const char *name;
    unsigned selected;
    int recorded;
    if(!ps) return;
    if(Scr_GetNumParam()!=1) { Scr_Error("Incorrect number of parameters."); return; }
    name=SL_ConvertToString(Scr_GetConstString(0));
    for(selected=0;selected<CODOL_OFFHAND_PRIMARY_CLASS_COUNT;++selected)
        if(!strcmp(name,offhand_class_names[selected])) break;
    if(selected==CODOL_OFFHAND_PRIMARY_CLASS_COUNT) {
        Scr_Error(secondary?
            "Must specify 'smoke', 'flash', 'frag', 'throwingknife', or 'none' class to set secondary offhand to.":
            "Must specify 'smoke', 'flash', 'frag', 'throwingknife', or 'none' class to set primary offhand to.");
        return;
    }
    /* Both reference errors omit 'other', although their table accepts it.
     * Return remains undefined; a grant can occur after this call. */
    recorded=secondary?CODOL_WeaponStateSetOffhandSecondaryClass(ps,selected):
                       CODOL_WeaponStateSetOffhandPrimaryClass(ps,selected);
    if(!recorded) Scr_Error("could not record offhand class");
}
static void get_offhand_class(scr_entref_t ref,int secondary)
{
    playerState_t *ps=offhand_player(ref);
    unsigned selected;
    int recorded;
    if(!ps) return;
    /* IW4 getters have no argument-count check. Reset stores class0 (none),
     * and a setter retains its class even when no matching weapon is owned. */
    recorded=secondary?CODOL_WeaponStateOffhandSecondaryClass(ps,&selected):
                       CODOL_WeaponStateOffhandPrimaryClass(ps,&selected);
    if(!recorded || selected>=CODOL_OFFHAND_PRIMARY_CLASS_COUNT) {
        Scr_Error("offhand class state is unavailable"); return;
    }
    Scr_AddString(offhand_class_names[selected]);
}
void CODOL_Scr_SetOffhandPrimaryClass(scr_entref_t ref) { set_offhand_class(ref,0); }
void CODOL_Scr_SetOffhandSecondaryClass(scr_entref_t ref) { set_offhand_class(ref,1); }
void CODOL_Scr_GetOffhandPrimaryClass(scr_entref_t ref) { get_offhand_class(ref,0); }
void CODOL_Scr_GetOffhandSecondaryClass(scr_entref_t ref) { get_offhand_class(ref,1); }

/* ==================== codol_script_recoil.c ==================== */
/* <player> player_recoilScaleOn( <scale> ) / <player> player_recoilScaleOff()
 *
 * IW4 methods 0x5dd2d0 and 0x5dd370 (table entries 0x73c934 / 0x73c940) and the
 * identical C1 handlers 0x00519750 / 0x00519850:
 *   - reject a non-entity self with "not an entity" and a non-player entity
 *     with "entity %i is not a player";
 *   - On reads one integer, rejects scale < 0 or scale > 100 with
 *     "Given scale must be between %i and %i.", then arms weapFlags bit 0x400
 *     and stores the percentage (C1 ps+0x3330, IW4 ps+0x3110);
 *   - Off takes no parameter and clears the bit only, leaving the stored
 *     percentage in place;
 *   - both return nothing.
 * The armed bit and the percentage are consumed by BG_WeaponFireRecoil on both
 * ends of the connection; see codol_recoil_state.h. */
static gentity_t *recoil_player(scr_entref_t ref)
{
    gentity_t *entity;
    if (ref.classnum) { Scr_ObjectError("not an entity"); return NULL; }
    if (ref.entnum >= MAX_CLIENTS || (int)ref.entnum >= level.maxclients) {
        Scr_ObjectError(va("entity %i is not a player", ref.entnum)); return NULL;
    }
    entity = &g_entities[ref.entnum];
    if (!entity->client) {
        Scr_ObjectError(va("entity %i is not a player", ref.entnum)); return NULL;
    }
    /* IW4 0x5dd2ee and C1 0x00519775 accept any player entity and write that
     * player's own playerState. Both halves of the state are stored on this
     * playerState's storage, so arming a spectator writes the spectator's own
     * state - which SpectatorClientEndFrame overwrites on its next follow copy,
     * exactly as in the reference - and never reaches the followed player. */
    return entity;
}

void CODOL_Scr_PlayerRecoilScaleOn(scr_entref_t ref)
{
    gentity_t *entity = recoil_player(ref);
    int scale;
    if (!entity) return;
    /* IW4 5dd322 reads argument zero directly; additional arguments are
     * ignored and a missing argument follows Scr_GetInt's normal error path. */
    scale = Scr_GetInt(0);
    if (scale < CODOL_RECOIL_SCALE_MIN || scale > CODOL_RECOIL_SCALE_MAX) {
        Scr_Error(va("Given scale must be between %i and %i.",
                             CODOL_RECOIL_SCALE_MIN, CODOL_RECOIL_SCALE_MAX));
        return;
    }
    /* Records the magnitude on this playerState's storage and arms the flag
     * together, the way C1 0x0051982f/0x00519839 writes both. */
    if (!CODOL_ArmPlayerRecoilScale(&entity->client->ps, scale)) {
        Scr_ObjectError(va("entity %i is not a player", ref.entnum)); return;
    }
}

void CODOL_Scr_PlayerRecoilScaleOff(scr_entref_t ref)
{
    gentity_t *entity = recoil_player(ref);
    if (!entity) return;
    /* The reference does not inspect arguments to Off. It clears the bit and
     * keeps the magnitude; so does this. */
    CODOL_DisarmPlayerRecoilScale(&entity->client->ps);
}

/* ==================== codol_script_perks.c ==================== */
/* Native C1 perk slot VM methods. SPDX-License-Identifier: AGPL-3.0-or-later */
enum { PERK_SET, PERK_HAS, PERK_UNSET, PERK_CLEAR };
static void perk_method(scr_entref_t ref, unsigned operation)
{
    codol_ps_ext_t *extension;
    codol_perk_definition_t definition;
    const codol_engine_table_t *table;
    int status, present;
    codol_perk_state_t next;
    if(ref.classnum) { Scr_ObjectError("not an entity"); return; }
    if(ref.entnum>=MAX_CLIENTS || !g_entities[ref.entnum].client) {
        Scr_ObjectError(va("entity %i is not a player",ref.entnum)); return;
    }
    /* C1 ClearPerks has no parameter-count check; the other three require 1. */
    if(operation!=PERK_CLEAR) {
        const char *name;
        /* IW4's hasPerk takes an optional second flag (its scripts pass
         * "true" for the upgraded-perk check); the setters take one name. */
        if(Scr_GetNumParam()<1 || Scr_GetNumParam()>(operation==PERK_HAS ? 2 : 1)) {
            Scr_Error("perk operation requires one perk name"); return;
        }
        name=Scr_GetString(0);
        /* IW4's "specialty_null" is the empty perk slot: its scripts give it
         * and query it like any other perk and the engine answers with a
         * no-op. CoDOL's table has no such row, so it is answered here. */
        if(name && !Q_stricmp(name,"specialty_null")) {
            if(operation==PERK_HAS) Scr_AddInt(0);
            return;
        }
        if(CODOL_LoadEngineStringTable("mp/coPerkStatsTable.csv",&table)!=1) {
            Scr_Error("perk table unavailable"); return;
        }
        if(CODOL_ReadPerkDefinition(table,name,&definition)!=1) {
            /* The IW4 gametype scripts name IW4 perks that CoDOL's table does
             * not carry. Adaptation: an unknown name is reported once in
             * developer mode and treated as absent, instead of ending the
             * spawn. C1 itself rejects unknown names with this error. */
            static char reported[32][48]; static unsigned reported_count;
            unsigned i; int seen=0;
            for(i=0;i<reported_count;++i) if(!strcmp(reported[i],name)) { seen=1; break; }
            if(!seen && reported_count<32) {
                Q_strncpyz(reported[reported_count++],name,48);
                Com_DPrintf(CON_CHANNEL_SERVER,"CoDOL perk '%s' is not in mp/coPerkStatsTable.csv; "
                    "treated as absent (unknown or malformed perk in C1)\n",name);
            }
            if(operation==PERK_HAS) Scr_AddInt(0);
            return;
        }
    }
    extension=CODOL_PlayerStateExt(&g_entities[ref.entnum].client->ps);
    if(!extension) { Scr_Error("perk playerState storage unavailable"); return; }
    next=extension->perks;
    switch(operation) {
    case PERK_SET: status=CODOL_SetPerk(&next,&definition); break;
    case PERK_UNSET: status=CODOL_UnsetPerk(&next,&definition); break;
    case PERK_HAS:
        if(!CODOL_HasPerk(&extension->perks,&definition,&present)) {
            Scr_Error("invalid perk query"); return;
        }
        Scr_AddInt(present); return;
    default: CODOL_ClearPerks(&next); status=1; break;
    }
    if(!status || !CODOL_CommitPerkState(ref.entnum,&next))
        Scr_Error("invalid perk effect update or malformed modifier table");
}
void CODOL_Scr_SetPerk(scr_entref_t ref) { perk_method(ref,PERK_SET); }
void CODOL_Scr_HasPerk(scr_entref_t ref) { perk_method(ref,PERK_HAS); }
void CODOL_Scr_UnsetPerk(scr_entref_t ref) { perk_method(ref,PERK_UNSET); }
void CODOL_Scr_ClearPerks(scr_entref_t ref) { perk_method(ref,PERK_CLEAR); }

/* ==================== codol_script_abilities.c ==================== */
/* Native CoDOL ability VM methods. SPDX-License-Identifier: AGPL-3.0-or-later */
enum { ABILITY_SET,ABILITY_UNSET,ABILITY_HAS,ABILITY_CLEAR,ABILITY_VALUE };
static void ability_method(scr_entref_t ref,unsigned operation)
{
    codol_ps_ext_t *extension; codol_client_abilities_t next={0};
    codol_ability_definition_t definition; const codol_engine_table_t *table;
    const char *name; int status,present; float value=0;
    unsigned parameters=operation==ABILITY_CLEAR ? 0 : operation==ABILITY_VALUE ? 2 : 1;
    if(ref.classnum) { Scr_ObjectError("not an entity"); return; }
    if(ref.entnum>=MAX_CLIENTS || !g_entities[ref.entnum].client) {
        Scr_ObjectError(va("entity %i is not a player",ref.entnum)); return;
    }
    /* C1 518850 goes straight from receiver validation to clearing four
     * masks. Like ClearPerks, it does not enforce a zero-argument call. */
    if(operation!=ABILITY_CLEAR && (unsigned)Scr_GetNumParam()!=parameters) {
        Scr_Error(va("ability modifier operation requires %u parameters",parameters)); return;
    }
    if(operation!=ABILITY_CLEAR) {
        name=Scr_GetString(0);
        if(CODOL_LoadEngineStringTable("mp/coAbilityModifiersTable.csv",&table)!=1) {
            Scr_Error("ability modifier table unavailable"); return;
        }
        status=CODOL_ReadAbilityDefinition(table,name,&definition);
        if(status!=1) {
            Scr_ParamError(0,va("unknown or malformed ability modifier '%s'",name)); return;
        }
        if(operation==ABILITY_VALUE) {
            value=Scr_GetFloat(1);
            if(definition.value_slot<0 || !isfinite(value)) {
                Scr_ParamError(1,"ability modifier requires a value slot and finite float"); return;
            }
        }
    }
    extension=CODOL_PlayerStateExt(&g_entities[ref.entnum].client->ps);
    if(!extension) { Scr_Error("ability playerState storage unavailable"); return; }
    CODOL_GetScriptAbilities(ref.entnum,&next);
    if(operation==ABILITY_HAS) {
        if(!CODOL_HasAbility(&extension->abilities,&definition,&present)) {
            Scr_Error("invalid ability modifier query"); return;
        }
        Scr_AddInt(present); return;
    }
    switch(operation) {
    case ABILITY_SET: status=CODOL_SetAbility(&next,&definition); break;
    case ABILITY_UNSET: status=CODOL_UnsetAbility(&next,&definition); break;
    case ABILITY_VALUE: status=CODOL_SetAbilityValue(&next,&definition,value); break;
    default: CODOL_ClearAbilities(&next); status=1; break;
    }
    if(!status) { Scr_Error("invalid ability modifier update"); return; }
    if(!CODOL_CommitScriptAbilities(ref.entnum,&next,
        operation==ABILITY_VALUE ? definition.value_slot : -1))
        Scr_Error("ability effect publication failed");
}
void CODOL_Scr_SetAbilityModifier(scr_entref_t ref) { ability_method(ref,ABILITY_SET); }
void CODOL_Scr_UnsetAbilityModifier(scr_entref_t ref) { ability_method(ref,ABILITY_UNSET); }
void CODOL_Scr_HasAbilityModifier(scr_entref_t ref) { ability_method(ref,ABILITY_HAS); }
void CODOL_Scr_ClearAbilityModifiers(scr_entref_t ref) { ability_method(ref,ABILITY_CLEAR); }
void CODOL_Scr_SetAbilityModifierValue(scr_entref_t ref) { ability_method(ref,ABILITY_VALUE); }
/* r1xo script adaptation API, not a claimed C1 builtin. Exposes the native
 * selected-perk aggregation, including numeric effects without wire slots. */
void CODOL_Scr_GetSelectedPerkModifierValue(scr_entref_t ref)
{
    const codol_engine_table_t *table;
    codol_ability_definition_t definition;
    const char *name;
    float value;
    if(ref.classnum) { Scr_ObjectError("not an entity"); return; }
    if(ref.entnum>=MAX_CLIENTS || !g_entities[ref.entnum].client) {
        Scr_ObjectError(va("entity %i is not a player",ref.entnum)); return;
    }
    if(Scr_GetNumParam()!=1) { Scr_Error("getSelectedPerkModifierValue requires one modifier name"); return; }
    name=Scr_GetString(0);
    if(CODOL_LoadEngineStringTable("mp/coAbilityModifiersTable.csv",&table)!=1 ||
       CODOL_ReadAbilityDefinition(table,name,&definition)!=1) {
        Scr_ParamError(0,va("unknown or malformed ability modifier '%s'",name)); return;
    }
    if(CODOL_GetSelectedPerkValue(&g_entities[ref.entnum].client->ps,definition.id,&value))
        Scr_AddFloat(value);
    // No selected numeric contribution returns undefined, never a made-up default.
}

/* ==================== codol_script_appearance.c ==================== */
/* Native spawn bridge. Character selection/parts come from this client's
 * uploaded profile. Optional gender/camouflage are visual context, matching
 * the reference Python default m/urb until the gametype supplies another. */
void CODOL_Scr_ApplyProfileCharacter(scr_entref_t ref) {
  const char *faction, *weapon, *camo = "urb";
  int gender = 0, n = Scr_GetNumParam();
  if (ref.classnum || ref.entnum >= MAX_CLIENTS ||
      !g_entities[ref.entnum].r.inuse || !g_entities[ref.entnum].client) {
    Scr_ObjectError("codol_applyProfileCharacter requires a player");
    return;
  }
  if (n < 2 || n > 4) {
    Scr_Error("codol_applyProfileCharacter requires faction, weapon [, gender, "
              "camouflage]");
    return;
  }
  faction = Scr_GetString(0);
  weapon = Scr_GetString(1);
  if (strcmp(faction, "tf") && strcmp(faction, "sc") && strcmp(faction, "zm")) {
    Scr_ParamError(0, "character faction must be tf, sc or zm");
    return;
  }
  if (n >= 3)
    gender = Scr_GetInt(2);
  if (n >= 4)
    camo = Scr_GetString(3);
  if (gender < 0 || gender > 1) {
    Scr_ParamError(2, "character gender must be 0 or 1");
    return;
  }
  if (strlen(camo) != 3) {
    Scr_ParamError(3, "character camouflage must have three characters");
    return;
  }
  if (!CODOL_SelectClientCharacterForWeapon(ref.entnum, faction,
                                            (unsigned)gender, camo, weapon)) {
    /* A synthesized/test profile names no character, so nothing was
     * published and the client has no server DObj; player_die's first gate
     * (Com_GetServerDObj) then refuses every death, leaving health 0 with
     * pm_type normal. Publish the botClassTable body so the gate has one.
     * zm keeps its documented stand-in below. */
    if (strcmp(faction, "zm") &&
        CODOL_PublishDefaultCharacter(ref.entnum, faction, weapon))
      return;
    /* codoMP_319 zm: the character publish does not work against the zombies
     * zone's model constants (it works in mp: 0 failures on 28962). The
     * player's own body is not seen from the first-person view and the arms
     * come from codol_319Arms, so a warning instead of a script error that cut
     * the spawn code short (live 2026-11-18, _zombiemode.gsc:856). */
    Com_PrintWarning(CON_CHANNEL_SERVER,
                     "CoDOL appearance: client %d: no character "
                     "composed/published (%s, weapon %s); "
                     "keeping the default\n",
                     (int)ref.entnum, faction, weapon);
    return;
  }
}
/* <player> codol_getZombieCharacter(): the mp/cyborgclasstable.csv row key
 * (zm1..zm4) of this player's zombies character, the same row
 * codol_applyProfileCharacter composes. Undefined when the profile names no
 * roster character (a test client has no uploaded profile); C1 row 0 is the
 * fallback character, and choosing it is the caller's decision. */
void CODOL_Scr_GetZombieCharacter(scr_entref_t ref) {
  const char *key = NULL;
  if (ref.classnum || ref.entnum >= MAX_CLIENTS ||
      !g_entities[ref.entnum].r.inuse || !g_entities[ref.entnum].client) {
    Scr_ObjectError("codol_getZombieCharacter requires a player");
    return;
  }
  if (CODOL_ClientZombieCharacterKey(ref.entnum, &key) && key && *key)
    Scr_AddString(key);
}
/* <player> codol_getVoicePrefix(): the faction/gender voice prefix this
 * player's character speaks with, exactly the cg_vo_prefix the server sent
 * C1 ("UK_M1_", "AB_F1_"; mp/factiontable.csv voice column + gender + voice
 * 1). C1's player voice aliases are named <prefix><line>, e.g.
 * uk_m1_inform_reloading_generic, ab_f1_mp_death. Undefined until the
 * character is published. */
void CODOL_Scr_GetVoicePrefix(scr_entref_t ref) {
  const char *prefix;
  if (ref.classnum || ref.entnum >= MAX_CLIENTS ||
      !g_entities[ref.entnum].r.inuse || !g_entities[ref.entnum].client) {
    Scr_ObjectError("codol_getVoicePrefix requires a player");
    return;
  }
  if ((prefix = CODOL_ClientVoicePrefix(ref.entnum)) != NULL)
    Scr_AddString(prefix);
}

/* ==================== codol_script_usehint.c ==================== */
typedef struct
{
    qboolean active;
    int hintStringIndex;
} codol_force_use_hint_t;
static codol_force_use_hint_t forced_hints[MAX_CLIENTS];

/* Retained _g_scr_main_mp.asm: cdecl(out index, text), 32-slot pool. */
extern qboolean G_GetHintStringIndex(int *outIndex, const char *text);

/* IW5 equipment sets hints on script_origin and script_model receivers,
 * before makeUsable. Use the native hint pool and cursor-hint field without
 * the retained trigger_use-only classname restriction. */
void CODOL_Scr_SetHintString(scr_entref_t ref)
{
    gentity_t *entity;
    char text[1024];
    int index;
    if(ref.classnum || ref.entnum >= MAX_GENTITIES) {
        Scr_ObjectError("Not an entity"); return;
    }
    entity = &g_entities[ref.entnum];
    if(!entity->r.inuse) {
        Scr_ObjectError("Entity is not in use"); return;
    }
    if(!Scr_GetNumParam()) {
        Scr_Error("setHintString requires a hint message"); return;
    }
    if(Scr_GetType(0) == 2 && !Q_stricmp(Scr_GetString(0), "")) {
        entity->s.un1.hintStringIndex = 255;
        return;
    }
    Scr_ConstructMessageString(0, (int)Scr_GetNumParam()-1,
                              "Hint String", text, sizeof(text));
    if(!G_GetHintStringIndex(&index, text)) {
        Scr_Error("Too many hint strings (maximum 32)"); return;
    }
    entity->s.un1.hintStringIndex = index;
}

static int hint_client_slot(scr_entref_t ref)
{
    if(ref.classnum || ref.entnum>=MAX_CLIENTS) {
        Scr_ObjectError("Not a player"); return -1;
    }
    if(!g_entities[ref.entnum].client) {
        Scr_ObjectError("Not a player"); return -1;
    }
    return ref.entnum;
}

/* IW4 5f6110 -> 5f6000 builds all message arguments before interning.
 * The receiver's entity slot remains stable while ps.clientNum follows
 * another player during spectating. */
void CODOL_Scr_ForceUseHintOn(scr_entref_t ref)
{
    int slot=hint_client_slot(ref),index;
    char text[1024];
    if(slot<0)return;
    Scr_ConstructMessageString(0,(int)Scr_GetNumParam()-1,"Hint String",text,sizeof(text));
    if(!G_GetHintStringIndex(&index,text)) {
        Scr_Error("Too many hint strings (maximum 32)"); return;
    }
    forced_hints[slot].active=qtrue;
    forced_hints[slot].hintStringIndex=index;
}

/* IW4 5f01b0 clears the override without changing its stored string. */
void CODOL_Scr_ForceUseHintOff(scr_entref_t ref)
{
    int slot=hint_client_slot(ref);
    if(slot>=0)forced_hints[slot].active=qfalse;
}

/* IW4 49437d: generic-use hint, interned string, and no target entity.
 * Called after retained use restrictions and before the ordinary search. */
qboolean CODOL_ForceUseHint_Apply(struct gentity_s *entity)
{
    int slot;
    if(!entity || !entity->client)return qfalse;
    slot=entity->s.number;
    if(slot<0 || slot>=MAX_CLIENTS || !forced_hints[slot].active)return qfalse;
    entity->client->ps.cursorHint=1;
    entity->client->ps.cursorHintString=forced_hints[slot].hintStringIndex;
    entity->client->ps.cursorHintEntIndex=ENTITYNUM_NONE;
    return qtrue;
}

void CODOL_ForceUseHint_ResetClient(int slot)
{
    if(slot>=0 && slot<MAX_CLIENTS)memset(&forced_hints[slot],0,sizeof(forced_hints[slot]));
}
void CODOL_ForceUseHint_ResetAll(void)
{
    memset(forced_hints,0,sizeof(forced_hints));
}
