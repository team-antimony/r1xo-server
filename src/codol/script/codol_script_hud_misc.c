/* Consolidated CoDOL script builtins (codol_script_hud_misc).
 * SPDX-License-Identifier: AGPL-3.0-or-later */

#include "codol_script_builtins.h"
#include "scr_vm_functions.h"
#include "g_hud.h"
#include <math.h>
#include <limits.h>
#include "g_shared.h"
#include "entity.h"
#include "codol_weapon_input.h"
#include "server.h"
#include "codol_assets.h"
#include "codol_weapon_native.h"
#include "qcommon.h"
#include "qcommon_io.h"
#include <string.h>
#include "codol_xmodel.h"
#include "codol_sv_state.h"
#include "codol_319_csmap.h"
#include "scr_vm.h"
#include "codol_profile_skill.h"
#include "cvar.h"
#include "codol_profile.h"
#include "codol_script_profile_vm.h"
#include "codol_stats.h"
#include "zlib/zlib.h"
#include <stdlib.h>
#include <stdio.h>
#include <errno.h>
#include "codol_vehicle_assets.h"
#include "xassets/sounds.h"
#include "../stats/codol_scoreboard_stats.h"

/* ==================== codol_script_hud_timer.c ==================== */
/* IW4 5e1780/5e1890 -> 5e1440. A static timer stores a duration in
 * milliseconds, without adding level.time. C1 draws raw time for types 7/10. */
static void static_timer(scr_entref_t ref,he_type_t type)
{
    float seconds,milliseconds;
    double rounded;
    game_hudelem_t *hud;
    if(ref.classnum!=1 || ref.entnum>=MAX_HUDELEMS || !g_hudelems[ref.entnum].elem.type) {
        Scr_ObjectError("static timer requires a HUD element");return;
    }
    if(Scr_GetNumParam()!=1) {
        Scr_Error("static timer requires exactly one duration");return;
    }
    seconds=Scr_GetFloat(0);
    milliseconds=(float)((double)seconds*1000.0);
    /* IW4 uses x87 nearest rounding after adding the double at 70f030.
     * Check representability before converting, and commit only after reads. */
    rounded=nearbyint((double)milliseconds+0.4999999990686774);
    if(!isfinite(rounded) || rounded<=0 || rounded>INT_MAX) {
        Scr_ParamError(0,"static timer duration must be positive and fit signed milliseconds");return;
    }
    hud=&g_hudelems[ref.entnum];
    HudElem_ClearTypeSettings(hud);
    hud->elem.type=type;
    hud->elem.time=(int)rounded;
}
void CODOL_Scr_SetTimerStatic(scr_entref_t ref)
{
    static_timer(ref,HE_TYPE_TIMER_STATIC);
}
void CODOL_Scr_SetTenthsTimerStatic(scr_entref_t ref)
{
    static_timer(ref,HE_TYPE_TENTHS_TIMER_STATIC);
}

/* ==================== codol_script_hud_waypoint.c ==================== */
static game_hudelem_t *hud_argument(scr_entref_t ref)
{
    if(ref.classnum!=1 || ref.entnum>=MAX_HUDELEMS || !g_hudelems[ref.entnum].elem.type) {
        Scr_ObjectError("waypoint method requires a HUD element");return NULL;
    }
    return &g_hudelems[ref.entnum];
}
/* IW4 5e1980: value, optional draw-icon flag, optional distance flag.
 * Absent options preserve their flags; no material-name argument is read. */
void CODOL_Scr_SetWaypoint(scr_entref_t ref)
{
    game_hudelem_t *hud=hud_argument(ref);
    int count,value,flags;
    if(!hud)return;
    count=Scr_GetNumParam();
    value=Scr_GetInt(0);
    flags=hud->elem.flags;
    if(count>2) {
        if(Scr_GetInt(2))flags|=0x10;else flags&=~0x10;
    }
    if(count>1) {
        if(Scr_GetInt(1))flags|=8;else flags&=~8;
    }
    hud->elem.type=HE_TYPE_WAYPOINT;
    hud->elem.value=(float)value;
    hud->elem.flags=flags;
}
static void waypoint_flag(scr_entref_t ref,int mask,int enabled)
{
    game_hudelem_t *hud=hud_argument(ref);
    if(!hud)return;
    if(hud->elem.type!=HE_TYPE_WAYPOINT) {
        Scr_Error("HUD element must be a waypoint");return;
    }
    if(enabled)hud->elem.flags|=mask;else hud->elem.flags&=~mask;
}
/* IW4 5e1a20/5e1a70 select opposite states of the same edge-style bit. */
void CODOL_Scr_SetWaypointEdgeStyleRotatingIcon(scr_entref_t ref)
{
    waypoint_flag(ref,0x20,1);
}
void CODOL_Scr_SetWaypointEdgeStyleSecondaryArrow(scr_entref_t ref)
{
    waypoint_flag(ref,0x20,0);
}
/* IW4 5e1ac0 sets the offscreen-only bit. C1 44aeda consumes bit six. */
void CODOL_Scr_SetWaypointIconOffscreenOnly(scr_entref_t ref)
{
    waypoint_flag(ref,0x40,1);
}

/* ==================== codol_location_selection.c ==================== */
/* C1 5161f0: selector(shader, directional, optional radius).
 * This is C1's own byte, not T5's separate locationSelectionType. */
extern int GScr_GetLocSelIndex(const char *name);
static gentity_t *selection_player(scr_entref_t ref)
{
    if(ref.classnum || ref.entnum>=MAX_CLIENTS || !g_entities[ref.entnum].r.inuse ||
       !g_entities[ref.entnum].client){Scr_ObjectError("location selection requires a player");return NULL;}
    return &g_entities[ref.entnum];
}
static void begin_selection(gentity_t *ent,const char *shader,int directional,
    int hasRadius,float radius,unsigned radiusArgument)
{
    int selector=GScr_GetLocSelIndex(shader);
    if(hasRadius){
        if(!isfinite(radius)||radius<=0){Scr_ParamError(radiusArgument,"Radius of location selector must be greater than zero");return;}
        radius/=level.compassMapWorldSize[1]>0?level.compassMapWorldSize[1]:1000.0f;
        if(radius>1)radius=1;
    }
    if(selector<1 || selector>3){Scr_Error("location selector must be precached");return;}
    /* 516360..5163b6: single precision product, add2^-30 then fistp.
     * Client431276..43128b reads five radius bits, leaving bit7 for direction. */
    ent->client->ps.locationSelectionInfo=(selector&3)|(((int)nearbyint((double)(float)(radius*31.0f)+9.313225746154785e-10)&31)<<2)|((directional&1)<<7);
}
void CODOL_BeginLocationSelection(scr_entref_t ref)
{
    gentity_t *ent=selection_player(ref);
    if(!ent)return;
    if(Scr_GetNumParam()<2 || Scr_GetNumParam()>3){Scr_Error("beginLocationSelection(shader, directional[, radius])");return;}
    begin_selection(ent,Scr_GetString(0),Scr_GetInt(1),Scr_GetNumParam()>2,
        Scr_GetNumParam()>2?Scr_GetFloat(2):.15f,2);
}
void CODOL_BeginLocationMortarSelection(scr_entref_t ref)
{
    gentity_t *ent=selection_player(ref);
    if(!ent)return;
    if(Scr_GetNumParam()<1 || Scr_GetNumParam()>2){Scr_Error("beginLocationMortarSelection(shader[, radius])");return;}
    /* T5 argument/receiver interface, native C1 selector representation.
     * Original mortar GSC counts three confirmations; C1 consumes its own
     * five-bit radius and nondirectional selector, not T5's typed PS offset. */
    begin_selection(ent,Scr_GetString(0),0,Scr_GetNumParam()>1,
        Scr_GetNumParam()>1?Scr_GetFloat(1):.15f,1);
}
void CODOL_EndLocationSelection(scr_entref_t ref)
{
    gentity_t *ent=selection_player(ref);
    if(ent)ent->client->ps.locationSelectionInfo=0;
}
int CODOL_LocationSelectionAction(gentity_t *ent)
{
    codol_weapon_input_t input;
    unsigned pressed;
    if(!CODOL_ExecutedWeaponInput(ent->s.number,&input) || !input.raw_valid)
        return 0;
    pressed=input.raw.buttons & ~(input.previous_raw_valid ? input.previous_raw_buttons : 0u);
    /* C1 client 490ae4/490af7 confirms; 490b10 cancels. Confirmation wins
     * when both are present, matching the retained script event ordering. */
    if(pressed & 0x20000u)return 1;
    if(pressed & 0x40000u)return 2;
    return 0;
}
void CODOL_ConfirmLocation(gentity_t *ent, const float *position)
{
    codol_weapon_input_t input;
    unsigned count=1;
    /* C1 50cb02..50cb3b pushes compass-relative yaw before the position.
     * Use the accepted command, not the latest network packet, which can
     * differ during synchronous/synthetic execution. */
    if(CODOL_ExecutedWeaponInput(ent->s.number,&input) && input.raw_valid) {
        float yaw=(float)(atan2(level.compassNorth[1],level.compassNorth[0])*(180.0/3.14159265358979323846));
        yaw+=input.raw.selectedLocationAngle*(360.0f/255.0f);
        yaw=fmodf(yaw,360.0f);
        if(yaw<0.0f)yaw+=360.0f;
        Scr_AddFloat(yaw);
        count=2;
    }
    Scr_AddVector(position);
    Scr_Notify(ent,scr_const.confirm_location,count);
}

/* ==================== codol_script_persist.c ==================== */
/* Script objects that outlive a round restart.
 *
 * Scr_ShutdownSystem clears every struct (Scr_FreeObjects) because IW3 kept
 * only primitives in game[] and pers[] across map_restart. CoDOL's scripts
 * follow IW4 and keep structs there (pers["killstreaks"][n], the _awards
 * stats), so the struct sweep spares what these roots still reach. */

unsigned CODOL_ScriptPersistRoots(unsigned *roots, unsigned max)
{
    unsigned count=0;
    int i;
    if(!roots || !level.clients) return 0;
    for(i=0;i<level.maxclients && count<max;++i) {
        unsigned id=level.clients[i].sess.scriptPersId;
        if(id) roots[count++]=id;
    }
    return count;
}

/* ==================== codol_script_profiler.c ==================== */
/* IW4 script profiler markers. SPDX-License-Identifier: AGPL-3.0-or-later */

/* IW4 emits OP_prof_begin/OP_prof_end for these calls and its retail VM
 * executes them as no-ops (the profiler is compiled out); the compiler still
 * requires exactly one string argument. The retained IW3 compiler has neither
 * the token nor the opcode, so the same contract is enforced here as a
 * builtin: one string, no return value, no other effect. */
static void profiler_marker(const char *which)
{
    if(Scr_GetNumParam() != 1) {
        Scr_Error(va("%s takes exactly one parameter", which));
        return;
    }
    if(Scr_GetType(0) != VAR_STRING && Scr_GetType(0) != VAR_ISTRING) {
        Scr_ParamError(0, va("%s expects a profile name string", which));
        return;
    }
}
void CODOL_Scr_ProfBegin(void) { profiler_marker("prof_begin"); }
void CODOL_Scr_ProfEnd(void) { profiler_marker("prof_end"); }

/* ==================== codol_script_precache.c ==================== */
/* Native precacheItem with mounted-zone awareness. SPDX-License-Identifier: AGPL-3.0-or-later */

void CODOL_Scr_PrecacheItem(void)
{
    const char *name;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: precacheItem( <weapon name> )");
        return;
    }
    name = Scr_GetString(0);
    /* Composed weapons ('*' names) and every zone-defined weapon take the
     * retained path, which registers the definition and its dependencies. */
    if (name && *name && name[0] != '*' && strcmp(name, "none") && strcmp(name, "defaultweapon_mp")) {
        const struct WeaponDef *weapon = NULL;
        int status = CODOL_LoadMountedNullWeapon(name, &weapon);
        if (status == 0) status = CODOL_LoadMountedNativeWeapon(name, CODOL_LoadEngineWeaponCore, &weapon);
        if (status == 0) {
            Com_DPrintf(CON_CHANNEL_SCRIPT, "precacheItem: weapon '%s' is not in any mounted zone; skipped\n", name);
            return;
        }
    }
    Scr_PrecacheItem();
}

/* ==================== codol_script_ef_compat.c ==================== */
/* Script builtins that the restored Ember Forge-derived zombies scripts (scripts/overlay319/zm) call and this server
 * did not define. License evidence for the native-scripts archives is mixed: archive files carry per-file
 * SPDX-License-Identifier: AGPL-3.0-or-later headers, while the Ember Forge distribution also ships a non-commercial
 * PROJECT-LICENSE.txt (LicenseRef-CODOL-Ember-NonCommercial-1.0); the restored legacy tree is 100% pending license
 * review (see NOTICE.md). Where a real answer is cheap it is real (codol_isModelMounted); the rest answer what a
 * server without that feature would: no weapon recipes (version 1), no revive tokens, no backpack menu, no upgrade
 * station, a single navigation component.
 * Attribution: the function names and their meaning come from Ember Forge's scripts; this file is our own code.
 * SPDX-License-Identifier: AGPL-3.0-or-later */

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
    {
        const char *zone = CODOL_ServerZoneType();
        if (status == 1 && zone && strcmp(zone, "mp") && !CODOL_319ModelId(name)) status = 0;
    }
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
/* ZM scoreboard integration: the legacy scripts track deaths/downs/revives on
 * player script fields; publish them into the C scoreboard row table. */
static int codol_zm_player_slot(scr_entref_t ref)
{
    if (ref.classnum || ref.entnum >= MAX_CLIENTS || !g_entities[ref.entnum].client) {
        Scr_ObjectError("codol_setzm* requires a player entity");
        return -1;
    }
    return ref.entnum;
}
void CODOL_Scr_SetZmDeaths(scr_entref_t ref)
{
    int slot = codol_zm_player_slot(ref);
    int value;
    if (slot < 0) return;
    if (Scr_GetNumParam() != 1) { Scr_Error("Usage: <player> codol_setzmdeaths( <count> )"); return; }
    value = Scr_GetInt(0);
    if (value < 0) value = 0;
    if (slot < MAX_CLIENTS && level.clients) level.clients[slot].sess.deaths = value;
}
void CODOL_Scr_SetZmScoreStat(scr_entref_t ref)
{
    int slot = codol_zm_player_slot(ref);
    int stat, value;
    if (slot < 0) return;
    if (Scr_GetNumParam() != 2) { Scr_Error("Usage: <player> codol_setzmscorestat( <stat>, <value> )"); return; }
    stat = Scr_GetInt(0);
    value = Scr_GetInt(1);
    if (stat < 0 || stat >= CODOL_SCORE_STAT_COUNT) { Scr_Error("codol_setzmscorestat: invalid stat"); return; }
    if (value < 0) value = 0;
    CODOL_SetScoreStat((unsigned)slot, (unsigned)stat, value);
}
void CODOL_Scr_ZmBackpackMenuReady(scr_entref_t ref) { (void)ref; Scr_AddInt(0); }
void CODOL_Scr_ZmReviveToken(scr_entref_t ref) { (void)ref; Scr_AddInt(0); }
void CODOL_Scr_ReviveTokenUi(scr_entref_t ref) { (void)ref; }                 /* the revive-token panel: no tokens here */

/* ==================== codol_script_table.c ==================== */
#ifdef CODOL_SERVER

/* Retained cdecl routines consume the engine table layout published by the
 * native asset loader, including its mounted-table/reference-CSV policy. */
extern void StringTable_GetAsset(const char *name, const codol_engine_table_t **table);
extern const char *StringTable_GetColumnValueForRow(const codol_engine_table_t *table,
                                                  int row, int column);

/* IW4 5f4720 is shared by tablelookupbyrow and tablelookupistringbyrow.
 * Both return an ordinary script string in that resolver table. T5 654590
 * (tablelookupcolumnforrow) reads the same filename, row, column arguments. */
void CODOL_Scr_TableLookupByRow(void)
{
    const codol_engine_table_t *table = NULL;
    const char *name;
    int row, column;
    if (Scr_GetNumParam() < 3) {
        Scr_Error("TableLookupByRow requires a table name, row and column"); return;
    }
    name = Scr_GetString(0);
    row = Scr_GetInt(1);
    column = Scr_GetInt(2);
    StringTable_GetAsset(name, &table);
    if (!table) { Scr_Error("string table is unavailable"); return; }
    if (com_developer && com_developer->integer > 1)
        Com_DPrintf(CON_CHANNEL_SCRIPT, "tableLookupByRow %s row %d column %d -> '%s'\n", name, row, column, StringTable_GetColumnValueForRow(table, row, column));
    Scr_AddString(StringTable_GetColumnValueForRow(table, row, column));
}

/* IW4 5f46c0 -> 4ac180 searches backward, comparing case-insensitively,
 * so a later duplicate row overrides an earlier one. Missing values yield -1. */
void CODOL_Scr_TableLookupRowNum(void)
{
    const codol_engine_table_t *table = NULL;
    const char *name, *value;
    int column, row;
    if (Scr_GetNumParam() < 3) {
        Scr_Error("TableLookupRowNum requires a table name, column and value"); return;
    }
    name = Scr_GetString(0);
    column = Scr_GetInt(1);
    value = Scr_GetString(2);
    StringTable_GetAsset(name, &table);
    if (!table) { Scr_Error("string table is unavailable"); return; }
    if (!table->columnCount) { Scr_AddInt(-1); return; }
    if (column < 0 || column >= table->columnCount) {
        Scr_ParamError(1, "string table column out of range"); return;
    }
    for (row = table->rowCount - 1; row >= 0; --row) {
        const char *cell = table->values[(size_t)row * table->columnCount + column];
        if (cell && !Q_stricmp(value, cell)) { Scr_AddInt(row); return; }
    }
    Scr_AddInt(-1);
}
#endif

/* tableLookup( <table>, <searchColumn>, <searchValue>, <returnColumn> ): the
 * retained Scr_TableLookup contract (four parameters, StringTable_GetAsset,
 * StringTable_Lookup, empty string when nothing matches) with a developer
 * trace of misses, so a script that searches a CoDOL table with an IW4 key is
 * visible in the console instead of failing later on the empty result. */
extern const char *StringTable_Lookup(const codol_engine_table_t *table, int searchColumn, const char *searchValue, int returnColumn);
/* Empty authored cells are successful lookups too. Only used for developer
 * diagnostics; preserve the retained lookup's result and duplicate ordering. */
static int table_has_key(const codol_engine_table_t *table, int column, const char *value)
{
    int row;
    if (column < 0 || column >= table->columnCount || !table->values) return 0;
    for (row = table->rowCount - 1; row >= 0; --row) {
        const char *cell = table->values[(size_t)row * table->columnCount + column];
        if (cell && !Q_stricmp(value, cell)) return 1;
    }
    return 0;
}
void CODOL_Scr_TableLookup(void)
{
    const codol_engine_table_t *table = NULL;
    const char *name, *value, *result;
    int searchColumn, returnColumn;
    if (Scr_GetNumParam() != 4) {
        Scr_Error("Usage: tableLookup( <table name>, <search column>, <search value>, <return column> )");
        return;
    }
    name = Scr_GetString(0);
    StringTable_GetAsset(name, &table);
    searchColumn = Scr_GetInt(1);
    value = Scr_GetString(2);
    returnColumn = Scr_GetInt(3);
    if (!table) { Scr_AddString(""); return; }
    result = StringTable_Lookup(table, searchColumn, value, returnColumn);
    if ((!result || !*result) && com_developer && com_developer->integer &&
        (returnColumn < 0 || returnColumn >= table->columnCount ||
         !table_has_key(table, searchColumn, value)))
        Com_DPrintf(CON_CHANNEL_SCRIPT, "tableLookup miss: %s column %d value '%s' return column %d (%dx%d)\n",
                    name, searchColumn, value, returnColumn, table->rowCount, table->columnCount);
    Scr_AddString(result ? result : "");
}

/* ==================== codol_script_skill.c ==================== */
/* Retained parser owns/reset/sets this flag, including script-load lifetime. */
extern qboolean Scr_LoadedImpureScript(void);

static int skill_player(gentity_t *entity,const char *role)
{
    if(!entity || !entity->client) {
        Scr_Error(va("USAGE: UpdateSkill: %s isn't a client.",role)); return -1;
    }
    if(entity->s.number<0 || entity->s.number>=level.maxclients ||
       entity->s.number>=MAX_CLIENTS || entity!=&g_entities[entity->s.number]) {
        Scr_Error("UpdateSkill: invalid player slot"); return -1;
    }
    return entity->s.number;
}
/* IW4 5f9650: receiverless global, >=2 entity args; mode defaults to tdm,
 * weight to1. Test clients exit before optional-argument parsing or writes.
 * IW4x src/Game/Server.cpp names4d6e40 SV_IsTestClient, matching the binary
 * exclusion calls5f96c0/5f96d3. Native bot producers use NA_BOT. */
void CODOL_Scr_UpdateSkill(void)
{
    gentity_t *winner,*loser;
    const char *mode="tdm";
    float weight=1.0f;
    int first,second,count=Scr_GetNumParam();
    if(count<2) { Scr_Error("USAGE: UpdateSkill( winner, loser )"); return; }
    winner=Scr_GetEntity(0);
    loser=Scr_GetEntity(1);
    first=skill_player(winner,"winner");
    if(first<0) return;
    second=skill_player(loser,"loser");
    if(second<0) return;
    if(svs.clients[first].netchan.remoteAddress.type==NA_BOT ||
       svs.clients[second].netchan.remoteAddress.type==NA_BOT) return;
    if(count>=3) mode=Scr_GetString(2);
    if(count>=4) weight=Scr_GetFloat(3);
    if(winner->client->sess.connected!=CON_CONNECTED ||
       loser->client->sess.connected!=CON_CONNECTED) {
        Scr_Error("UpdateSkill: player is not connected"); return;
    }
    /* IW4 persistent-write guard5f8da0. Use native parser/cvar state,
     * never copy reference offsets into this server's structures. */
    if(Scr_LoadedImpureScript()) {
        Scr_Error("cannot set persistent data: impure scripts loaded."); return;
    }
    if(Cvar_VariableBooleanValue("developer_script")) {
        Scr_Error("cannot set persistent data: developer_script must be false."); return;
    }
    if(!CODOL_UpdateProfileSkills((unsigned)first,(unsigned)second,mode,weight))
        Scr_Error("UpdateSkill: cannot update skills in playerdata");
}

/* ==================== codol_script_unlock.c ==================== */
/* <player> isItemUnlocked( <item> )
 *
 * IW4 method 0x5f9960 (table entry 0x79afc0). The requirement columns come
 * from the mounted CoDOL tables and the player's own secure profile; the
 * definition set and the profile blob are the ones the playerdata script
 * accessors observe, so a script write made this session is read back here.
 *
 * There is no unlocked-by-default answer for a missing or unreadable profile,
 * table or requirement: each of those is a script error. The single true
 * result this returns without proving a requirement is for an item that
 * mp/unlocktable.csv does not list at all, which is what IW4 itself answers
 * and what CODOL_ProfileItemUnlocked documents. */
/* Resolve one item for a player. On success returns 1 with *value set; on
 * failure returns 0 with *reason naming what could not be established. The
 * two script methods below differ only in what they do with a failure. */
static int item_unlocked(scr_entref_t ref,const char *item,int *value,const char **reason)
{
    const codol_structured_schema_t *schema;const uint8_t *profile;
    const codol_engine_table_t *unlocks=NULL,*ranks=NULL,*challenges=NULL;
    int status;cvar_t *root;
    schema=CODOL_ScriptProfileSchema(CODOL_PROFILE_SECURE);
    profile=CODOL_ScriptProfileBlob(ref.entnum,CODOL_PROFILE_SECURE);
    if(!schema){*reason="isItemUnlocked requires the mounted mp/playersecuredata.def";return 0;}
    if(!profile){*reason="isItemUnlocked requires a server-bound secure profile";return 0;}
    status=CODOL_LoadEngineStringTable("mp/unlocktable.csv",&unlocks);
    root=Cvar_FindVar("codol_scriptPath");
    if(!status && root)status=CODOL_LoadReferenceStringTable(root->string,"mp/unlocktable.csv",&unlocks);
    if(status!=1 || CODOL_LoadEngineStringTable("mp/rankTable.csv",&ranks)!=1 ||
       CODOL_LoadEngineStringTable("mp/allChallengesTable.csv",&challenges)!=1) {
        *reason="isItemUnlocked requires the mounted unlock, rank and challenge tables";return 0;
    }
    if(!CODOL_ProfileItemUnlocked(profile,CODOL_STATS_SIZE,schema,unlocks,ranks,challenges,item,value)) {
        *reason="isItemUnlocked: this profile does not satisfy the table's requirement semantics";return 0;
    }
    return 1;
}
static const char *player_item_param(scr_entref_t ref,const char *method)
{
    const char *item;
    if(ref.classnum || ref.entnum>=MAX_CLIENTS || !g_entities[ref.entnum].client ||
       !g_entities[ref.entnum].r.inuse) {Scr_Error(va("%s: entity must be a player entity",method));return NULL;}
    if(Scr_GetNumParam()!=1){Scr_Error(va("%s requires one item name",method));return NULL;}
    item=Scr_GetString(0);
    if(!item || !*item){Scr_ParamError(0,va("%s requires one item name",method));return NULL;}
    return item;
}
void CODOL_Scr_IsItemUnlocked(scr_entref_t ref)
{
    const char *item,*reason=NULL;int value;
    if(!(item=player_item_param(ref,"isItemUnlocked")))return;
    if(!item_unlocked(ref,item,&value,&reason)){Scr_Error(reason);return;}
    Scr_AddInt(value);
}
/* <player> codol_tryIsItemUnlocked( <item> )
 *
 * isItemUnlocked without the script error: the same resolution, but an item
 * whose requirement cannot be established returns undefined (and says why on
 * the console) instead of stopping the VM. A loadout asks this so that one
 * bad unlock row cannot abort a spawn; the caller decides what undefined
 * means. Argument errors (not a player, no item) are still script errors. */
void CODOL_Scr_TryIsItemUnlocked(scr_entref_t ref)
{
    const char *item,*reason=NULL;int value;
    if(!(item=player_item_param(ref,"codol_tryIsItemUnlocked")))return;
    if(!item_unlocked(ref,item,&value,&reason)) {
        Com_Printf(CON_CHANNEL_SCRIPT,"^3codol_tryIsItemUnlocked(%s) for client %d: %s\n",item,ref.entnum,reason);
        Scr_AddUndefined();
        return;
    }
    Scr_AddInt(value);
}
/* <player> codol_tryChallengeState( <challenge ref> )
 *
 * The derived state of one challenge for this player: one plus the number of
 * mp/allChallengesTable.csv targets the stored progress (secure profile
 * challenges[<column 4 id>]) has reached -- the value C1's unlock flags and
 * IW4's unlock rules compare against (a tier N gate is met when state > N).
 * Returns undefined, with the reason on the console, when the player has no
 * bound secure profile or the challenge cannot be resolved; it never stops
 * the VM, because a loadout asks it in the middle of a spawn. */
void CODOL_Scr_TryChallengeState(scr_entref_t ref)
{
    const codol_structured_schema_t *schema;const uint8_t *profile;
    const codol_engine_table_t *challenges=NULL;const char *ref_name,*reason=NULL;int state;
    if(!(ref_name=player_item_param(ref,"codol_tryChallengeState")))return;
    schema=CODOL_ScriptProfileSchema(CODOL_PROFILE_SECURE);
    profile=CODOL_ScriptProfileBlob(ref.entnum,CODOL_PROFILE_SECURE);
    if(!schema)reason="requires the mounted mp/playersecuredata.def";
    else if(!profile)reason="requires a server-bound secure profile";
    else if(CODOL_LoadEngineStringTable("mp/allChallengesTable.csv",&challenges)!=1)
        reason="requires the mounted challenge table";
    else if(!CODOL_ProfileChallengeState(profile,CODOL_STATS_SIZE,schema,challenges,ref_name,&state))
        reason="the challenge has no stored progress or targets";
    if(reason) {
        Com_Printf(CON_CHANNEL_SCRIPT,"^3codol_tryChallengeState(%s) for client %d: %s\n",ref_name,ref.entnum,reason);
        Scr_AddUndefined();
        return;
    }
    Scr_AddInt(state);
}

/* ==================== codol_script_rank_experience.c ==================== */
/* Native C1 profile rank/within-rank XP bridge for retained total-XP scripts.
 * Read conversion is CODOL_ProfileExperience's recovered C1 algorithm.
 * Writes normalize that representation against the current mounted rank table;
 * they edit the existing secure session view, never generic getter semantics.
 */

static int receiver(scr_entref_t ref)
{
    if(ref.classnum || ref.entnum>=MAX_CLIENTS ||
       !g_entities[ref.entnum].r.inuse || !g_entities[ref.entnum].client) {
        Scr_ObjectError("rank experience: entity must be a player");return 0;
    }
    return 1;
}
static int rank_view(unsigned client,const codol_structured_schema_t **schema,
    const codol_engine_table_t **table,const uint8_t **blob,int *rank,int *total)
{
    *schema=CODOL_ScriptProfileSchema(CODOL_PROFILE_SECURE);
    *blob=CODOL_ScriptProfileBlob(client,CODOL_PROFILE_SECURE);
    return *schema && *blob && CODOL_LoadEngineStringTable("mp/rankTable.csv",table)==1 &&
        CODOL_ProfileExperience(*blob,CODOL_STATS_SIZE,*schema,*table,rank,total);
}
void CODOL_Scr_GetRankExperience(scr_entref_t ref)
{
    const codol_structured_schema_t *schema;const codol_engine_table_t *table;
    const uint8_t *blob;int rank,total;
    if(!receiver(ref))return;
    if(Scr_GetNumParam()!=0) {Scr_Error("getRankExperience requires no arguments");return;}
    if(!rank_view(ref.entnum,&schema,&table,&blob,&rank,&total)) {
        Scr_Error("getRankExperience: secure rank/experience/version or mounted rank table is invalid");return;
    }
    Scr_AddInt(total);
}
static int integer(const char *s,int *out)
{
    char *end;long v;
    if(!s || !*s)return 0;
    errno=0;v=strtol(s,&end,10);
    if(errno==ERANGE || end==s || *end || v<0 || v>INT_MAX)return 0;
    *out=(int)v;return 1;
}
static const char **find_row(const codol_engine_table_t *t,const char *key)
{
    const char **found=NULL;int i;
    for(i=0;i<t->rowCount;++i) {
        const char **r=t->values+(size_t)i*t->columnCount;
        if(r[0] && !strcmp(r[0],key)) {if(found)return NULL;found=r;}
    }
    return found;
}
void CODOL_Scr_SetRankExperience(scr_entref_t ref)
{
    const codol_structured_schema_t *schema;const codol_engine_table_t *table;
    const codol_structured_definition_t *def;const uint8_t *blob,*record;
    codol_structured_field_t fields[3];size_t capacity;
    static const char *names[]={"rank","experience","rankVersion"};
    const char **row,**metadata;char key[16];int rank,total,oldrank,oldtotal,minimum,version,i;
    uint32_t values[3],crc;uint8_t *copy,*session;
    if(!receiver(ref))return;
    if(Scr_GetNumParam()!=1) {Scr_Error("setRankExperience requires total XP");return;}
    total=Scr_GetInt(0);
    if(total<0) {Scr_ParamError(0,"total XP must be nonnegative");return;}
    if(!rank_view(ref.entnum,&schema,&table,&blob,&oldrank,&oldtotal) ||
       !CODOL_RankForExperience(table,total,&rank) || rank==INT_MAX ||
       !CODOL_ProfileRecord(blob,CODOL_STATS_SIZE,schema,&def,&record,&capacity)) {
        Scr_Error("setRankExperience: invalid secure profile or rank table");return;
    }
    snprintf(key,sizeof(key),"%d",rank);row=find_row(table,key);metadata=find_row(table,"maxrank");
    if(!row || !metadata || !integer(row[2],&minimum) || total<minimum ||
       !integer(metadata[3],&version)) {
        Scr_Error("setRankExperience: invalid rank threshold/version");return;
    }
    values[0]=(uint32_t)rank+1;values[1]=(uint32_t)(total-minimum);values[2]=(uint32_t)version;
    for(i=0;i<3;++i) {
        codol_structured_path_t path={names[i],0};
        if(!CODOL_ResolveStructuredField(def,&path,1,&fields[i]) || fields[i].type.kind!=0) {
            Scr_Error("setRankExperience: rank fields must be secure integers");return;
        }
    }
    copy=malloc(CODOL_STATS_SIZE);
    if(!copy) {Scr_Error("setRankExperience: allocation failed");return;}
    memcpy(copy,blob,CODOL_STATS_SIZE);
    for(i=0;i<3;++i) {
        if(!CODOL_StructuredWriteScalar(&def->layout,0,fields[i].logical_index,copy+4,capacity,values[i])) {
            free(copy);Scr_Error("setRankExperience: rank field is outside profile storage");return;
        }
    }
    /* Check the normalized record through the same recovered read contract
     * before committing any part of the live session profile. */
    if(!CODOL_ProfileExperience(copy,CODOL_STATS_SIZE,schema,table,&oldrank,&oldtotal) ||
       oldrank!=rank || oldtotal!=total) {
        free(copy);Scr_Error("setRankExperience: normalized rank failed validation");return;
    }
    crc=(uint32_t)crc32(0,copy+4,CODOL_STATS_SIZE-4);
    for(i=0;i<4;++i)copy[i]=(uint8_t)(crc>>(8*i));
    session=CODOL_ClientSecureProfileWritable(ref.entnum);
    if(!session) {free(copy);Scr_Error("setRankExperience: no writable secure session");return;}
    memcpy(session,copy,CODOL_STATS_SIZE);free(copy);
}

/* ==================== codol_script_turret_operability.c ==================== */
/* IW4 0x5ed590/0x5ed600 clear/set turret flags bit 0x200. The retained
 * engine uses that bit for idle pitch, so G_IsTurretUsable consumes a
 * separate CoDOL flag. Allocation clears it; stance changes preserve it. */

static gentity_t *script_turret_entity(scr_entref_t ref)
{
    gentity_t *entity;
    if(ref.classnum || ref.entnum>=MAX_GENTITIES) {
        Scr_ObjectError("Not an entity"); return NULL;
    }
    entity=&g_entities[ref.entnum];
    if(!entity->pTurretInfo) {
        Scr_Error("maketurretoperable/maketurretinoperable requires a turret");
        return NULL;
    }
    return entity;
}

/* IW4 0x5ed590. */
void CODOL_Scr_MakeTurretOperable(scr_entref_t ref)
{
    gentity_t *entity=script_turret_entity(ref);
    if(entity) entity->pTurretInfo->flags&=~CODOL_TURRET_OPERABLE_DISABLED;
}

/* IW4 0x5ed600 changes eligibility without forcing an occupant out. */
void CODOL_Scr_MakeTurretInoperable(scr_entref_t ref)
{
    gentity_t *entity=script_turret_entity(ref);
    if(entity) entity->pTurretInfo->flags|=CODOL_TURRET_OPERABLE_DISABLED;
}

/* ==================== codol_script_vehicle_assets.c ==================== */
/* precachevehicle. SPDX-License-Identifier: AGPL-3.0-or-later */

void CODOL_Scr_PrecacheVehicle(void)
{
    const char *name;
    int slot;
    /* IW4 4d4840: the gate and its message precede argument handling. IW4
     * falls through to the registrar afterwards because its Scr_Error unwinds
     * the thread; this returns explicitly rather than depend on that. */
    if (!level.initializing) {
        Scr_Error("PrecacheVehicle must be called before any wait statements in script");
        return;
    }
    name = Scr_GetString(0);
    if (!name) return;
    /* IW4 443aa0 passes level.initializing as the create flag and discards the
     * returned slot; an empty name registers nothing and is not an error. */
    slot = CODOL_RegisterVehicleName(name, level.initializing);
    if (slot < 0) {
        Scr_ParamError(0, "precachevehicle: invalid vehicle name or exhausted vehicle definitions");
        return;
    }
    if (slot > 0 && !CODOL_LoadVehicleDefinition(slot)) {
        /* The archive conversion can fail independently of name registration.
         * Do not let the script continue as though a definition was loaded. */
        Scr_ParamError(0, "precachevehicle: vehicle definition could not be loaded");
        return;
    }
    if (slot > 0) {
        /* SpawnVehicle also resolves the fallback definition to select its
         * model path. Cache it while registration is legal, even if this
         * precached vehicle's first spawn happens after the first wait. */
        CODOL_VehicleInfoForSpawn("defaultvehicle");
    }
}

/* ==================== codol_script_weapon_asset_queries.c ==================== */
extern int BG_GetNumWeapons(void);

/* C1 mounted weapon sound-name view is retired on 3.19; return 0 so callers
 * use the native alias names directly. */
static int weapon_sound_names(const struct WeaponDef *definition,codol_native_weapon_sounds_t *out)
{
    (void)definition; (void)out;
    return 0;
}

static void weapon_pickup_sound(int player)
{
    int index,status;
    struct WeaponDef *definition;
    const snd_alias_list_t *alias;
    codol_native_weapon_sounds_t names;
    /* C1 0x558d90/0x558df0 call Scr_GetString (0x5cded0), resolve
     * the name, and return empty for an unresolved weapon. Keep the T5
     * 0x64d610/0x64d660 integer form as well: 0/-1 mean no weapon.
     * This distinction matters for CoDOL scripts using native names. */
    if(Scr_GetType(0)==VAR_INTEGER) index=Scr_GetInt(0);
    else index=G_GetWeaponIndexForName(Scr_GetString(0));
    if(index==0 || index==-1) { Scr_AddString("");return; }
    if(index<0 || index>=BG_GetNumWeapons()) {
        Scr_ParamError(0,"weapon pickup sound: weapon index out of range");return;
    }
    definition=BG_GetWeaponDef(index);
    status=weapon_sound_names(definition,&names);
    if(status<0) {
        Scr_Error("weapon pickup sound: invalid CoDOL sound dependencies");return;
    }
    if(status==1) {
        const char *name=player ? names.pickup_player : names.pickup;
        Scr_AddString(name ? name : "");return;
    }
    alias=player ? definition->pickupSoundPlayer : definition->pickupSound;
    Scr_AddString(alias && alias->aliasName ? alias->aliasName : "");
}
void CODOL_Scr_GetWeaponPickupSound(void) { weapon_pickup_sound(0); }
void CODOL_Scr_GetWeaponPickupSoundPlayer(void) { weapon_pickup_sound(1); }

/* T5 65ff20/65ffc0 resolve a weapon name and reject unresolved ones with
 * their own parameter errors before reading the definition. */
static struct WeaponDef *query_weapon(void)
{
    const char *name=Scr_GetString(0);
    int index=G_GetWeaponIndexForName(name);
    if(!index) {
        if(name[0]) Scr_ParamError(0,va("Invalid weapon name %s",name));
        else Scr_ParamError(0,"Invalid weapon name");
        return NULL;
    }
    return BG_GetWeaponDef(index);
}

void CODOL_Scr_GetWeaponProjExplosionSound(void)
{
    struct WeaponDef *definition=query_weapon();
    const snd_alias_list_t *alias;
    codol_native_weapon_sounds_t names;
    int status;
    if(!definition)return;
    status=weapon_sound_names(definition,&names);
    if(status<0) {
        Scr_Error("getweaponprojexplosionsound: invalid CoDOL sound dependencies");return;
    }
    if(status==1) { Scr_AddString(names.proj_explosion ? names.proj_explosion : "");return; }
    /* T5 660038 returns empty for an absent field instead of erroring. */
    alias=definition->projExplosionSound;
    Scr_AddString(alias && alias->aliasName ? alias->aliasName : "");
}

/* T5 65ff9a converts the integer definition field and returns milliseconds,
 * not seconds. Zero means the weapon has no timed detonation. */
void CODOL_Scr_GetWeaponFuseTime(void)
{
    struct WeaponDef *definition=query_weapon();
    if(definition)Scr_AddFloat((float)definition->fuseTime);
}
