/* Consolidated CoDOL script builtins (codol_script_world).
 * SPDX-License-Identifier: AGPL-3.0-or-later */

#include "codol_script_builtins.h"
#include "scr_vm_functions.h"
#include "server.h"
#include "g_shared.h"
#include "bg.h"
#include <math.h>
#include "codol_assets.h"
#include "codol_map_custom.h"
#include "cvar.h"
#include "qcommon.h"
#include "qcommon_io.h"
#include "codol_script_model_scale.h"
#include "q_shared.h"
#include <stdlib.h>
#include "codol_glass_world.h"
#include "codol_glass_load.h"
#include "cscr_stringlist.h"
#include "entity.h"
#include "player.h"
#include "scr_vm.h"
#include "codol_replicated_dvars.h"
#include "codol_sv_state.h"
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include <float.h>

/* ==================== codol_script_physics.c ==================== */
void CODOL_Scr_PhysicsLaunchClient(scr_entref_t reference)
{
    unsigned number=reference.entnum;
    if(reference.classnum || number>=ENTITYNUM_WORLD || !g_entities[number].r.inuse) {
        Scr_ObjectError("physicslaunchclient requires a live entity"); return;
    }
    /* IW4 method 407eb0 calls SetupPhysicsLaunch, clears contents/physicsObject,
     * then SV_LinkEntity (4e0880). Retained PhysicsLaunch performs the same
     * setup with IW3's native trajectory enum. Its vectors are linear/angular
     * deltas, not a point/force pair. Preserve its argument and class checks. */
    ScriptEntCmd_PhysicsLaunch(reference);
    SV_LinkEntity(g_entities+number);
}

/* ==================== codol_script_physics_sphere.c ==================== */
/* C1 545510 sphere VM producer; client event payload uses three floats.
 * Server ground-body impulse dispatch remains pending the native vehicle world.
 * This function implements the complete client physics event, not that solver. */
extern gentity_t *G_TempEntity(const vec3_t origin,int event);
void CODOL_Scr_PhysicsExplosionSphere(void)
{
    vec3_t origin;float outer,inner,magnitude;gentity_t *event;
    if(Scr_GetNumParam()!=4) {Scr_Error("physicsexplosionsphere requires origin, outer radius, inner radius, magnitude");return;}
    Scr_GetVector(0,origin);outer=Scr_GetFloat(1);inner=Scr_GetFloat(2);magnitude=Scr_GetFloat(3);
    if(!isfinite(origin[0])||!isfinite(origin[1])||!isfinite(origin[2])||
       !isfinite(outer)||!isfinite(inner)||!isfinite(magnitude)||inner<0||outer<inner) {
        Scr_Error("physicsexplosionsphere requires finite values and outer radius >= inner radius >= 0");return;
    }
    event=G_TempEntity(origin,EV_PHYS_EXPLOSION_SPHERE);
    event->s.eventParm=0;
    event->s.lerp.u.explosion.innerRadius=inner;
    event->s.lerp.u.explosion.outerRadius=outer;
    event->s.lerp.u.explosion.magnitude=magnitude;
}

/* ==================== codol_script_map.c ==================== */
void CODOL_Scr_GetMapCustom(void)
{
    const codol_engine_rawfile_t *raw=NULL;char value[1024];int status;const char *key;
    if(Scr_GetNumParam()<1){Scr_Error("getMapCustom requires a key");return;}
    key=Scr_GetString(0);
    status=CODOL_LoadEngineRawFile("mp/basemaps.arena",&raw);
    if(status<0){Scr_Error("getMapCustom: invalid arena asset");return;}
    if(!status){Scr_AddString("");return;}
    status=CODOL_MapCustom(raw->buffer,(size_t)raw->len,Cvar_GetVariantString("mapname"),key,value,sizeof(value));
    if(status<0){Scr_Error("getMapCustom: invalid arena metadata");return;}
    if (com_developer && com_developer->integer)
        Com_DPrintf(CON_CHANNEL_SCRIPT, "getMapCustom %s -> '%s'\n", key, status ? value : "");
    Scr_AddString(status ? value : "");
}

/* ==================== codol_spawn_keys.c ==================== */
/* CoDOL map spawn keys the retained IW3 ent_fields table drops.
 *
 * G_ParseEntityField only knows the eleven IW3 ent_fields; every other map key
 * ("modelscale", "role", "script_noteworthy", ...) reaches
 * G_SetEntityScriptVariableInternal, which resolves the field through
 * Scr_FindField and stores a dynamic script variable. The server never loads
 * radiant/keys.txt, so without the field definitions registered by
 * CODOL_AddSpawnFieldDefinitions (cscr_variable.cpp) those keys were rejected.
 *
 * modelscale additionally feeds the entityState +0x54 draw scale; the key is
 * parsed before or after "model", so the table is read per snapshot and the
 * order does not matter.
 * SPDX-License-Identifier: AGPL-3.0-or-later */

void CODOL_NoteSpawnKey(int entnum, const char *key, const char *value) {
  if (!key || !value)
    return;
  if (!Q_stricmp(key, "modelscale"))
    CODOL_EntityModelScaleSet(entnum, (float)atof(value));
}

/* ==================== codol_script_ground.c ==================== */
/* IW4 5f0e30..5f0f79: GetGroundPosition(origin, radius[, down[, up]]).
 * Defaults are down=1000 (738d24), up=min(radius,64) (7369b8).
 * Its Bounds has midpoint (0,0,radius) and half-size (radius,radius,radius).
 * Convert that representation to the retained trace's mins/maxs; do not
 * reuse IW4 entity-none 0x7ff in this engine's entity namespace. */
void CODOL_Scr_GetGroundPosition(void)
{
    vec3_t start,end,mins,maxs,result;
    float radius,down,up;
    trace_t trace;
    unsigned i;
    Scr_GetVector(0,start);
    radius=Scr_GetFloat(1);
    down=Scr_GetNumParam()>2 ? Scr_GetFloat(2) : 1000.0f;
    up=Scr_GetNumParam()>3 ? Scr_GetFloat(3) : (radius<64.0f ? radius : 64.0f);
    for(i=0;i<3;++i) end[i]=start[i];
    end[2]-=down;
    start[2]+=up;
    mins[0]=mins[1]=-radius; mins[2]=0.0f;
    maxs[0]=maxs[1]=radius; maxs[2]=2.0f*radius;
    G_TraceCapsule(&trace,start,mins,maxs,end,ENTITYNUM_NONE,0x820015);
    if(trace.startsolid) {
        Scr_Error("GetGroundPosition: check starts in solid");
        return;
    }
    /* Preserve the actual trace fraction, including the no-hit endpoint. */
    for(i=0;i<3;++i) result[i]=start[i]+trace.fraction*(end[i]-start[i]);
    Scr_AddVector(result);
}

/* ==================== codol_glass_script.c ==================== */
/* C1 glass script producers: 54a0e0(origin),54a1c0(query),54a2c0(shatter),54a410(remove). */
static int glass_id(unsigned minimum,unsigned maximum)
{
    int index;
    unsigned count=Scr_GetNumParam();
    if (count<minimum || count>maximum) { Scr_Error("wrong number of glass function parameters");return -1; }
    index=Scr_GetInt(0);
    if (!CODOL_GlassWorldEnsureMap()) { Scr_Error("active map glass data is unavailable");return -1; }
    if (index<0 || (unsigned)index>=CODOL_GlassWorldCount()) {
        Scr_ParamError(0,"glass ID is outside the active map's piece array");return -1;
    }
    return index;
}
void CODOL_Scr_GetGlassOrigin(void)
{
    vec3_t origin;
    int index=glass_id(1,1);
    if (index<0) return;
    CODOL_GlassWorldOrigin(index,origin);Scr_AddVector(origin);
}
void CODOL_Scr_IsGlassDestroyed(void)
{
    int index=glass_id(1,1);
    if (index>=0) Scr_AddInt(CODOL_GlassWorldState(index)>=2);
}
void CODOL_Scr_DestroyGlass(void)
{
    vec3_t direction={0,0,0};
    unsigned i;
    int index=glass_id(1,2);
    if (index<0) return;
    if (Scr_GetNumParam()==2) Scr_GetVector(1,direction);
    for (i=0;i<3;++i) if (!isfinite(direction[i])) {
        Scr_ParamError(1,"glass impact direction must be finite");return;
    }
    CODOL_GlassWorldShatter(index,direction,level.time);
}
void CODOL_Scr_DeleteGlass(void)
{
    int index=glass_id(1,1);
    if (index>=0) CODOL_GlassWorldRemove(index,level.time);
}

/* ==================== codol_script_glass.c ==================== */
/* IW4 5f5cc0/5f5d30: named, ordered glass-piece queries.
 * SPDX-License-Identifier: AGPL-3.0-or-later */

static int named_glass(const uint16_t **pieces,uint16_t *count)
{
    const codol_glass_groups_t *groups;
    const char *name;
    char world[MAX_QPATH];
    unsigned key;
    if(Scr_GetNumParam()!=1) {
        Scr_Error("glass query requires exactly one group name"); return 0;
    }
    key=(unsigned short)Scr_GetConstString(0);
    name=SL_ConvertToString(key);
    if(!sv_mapname || !sv_mapname->string || !*sv_mapname->string) {
        Scr_Error("glass query has no active map"); return 0;
    }
    Com_GetBspFilename(world,sizeof(world),sv_mapname->string);
    /* Resolve each query against the active mounted definition. Cache ownership
     * belongs to that archive; no global pointer survives unmount or map switch. */
    if(CODOL_LoadMountedGlassGroups(world,&groups)!=1 ||
       !CODOL_FindGlassGroup(groups,name,pieces,count)) {
        Scr_Error("glass query could not load the active map's glass groups"); return 0;
    }
    return 1;
}
void CODOL_Scr_GetGlass(void)
{
    const uint16_t *pieces;
    uint16_t count;
    if(!named_glass(&pieces,&count)) return;
    if(!count) { Scr_AddUndefined(); return; }
    if(count>1) {
        Scr_Error("getglass found more than one piece for the group name"); return;
    }
    Scr_AddInt(pieces[0]);
}
void CODOL_Scr_GetGlassArray(void)
{
    const uint16_t *pieces;
    uint16_t count;
    unsigned i;
    if(!named_glass(&pieces,&count)) return;
    Scr_MakeArray();
    for(i=0;i<count;++i) { Scr_AddInt(pieces[i]); Scr_AddArray(); }
}

/* ==================== codol_script_contents.c ==================== */
/* Native point-content query used by C1 equipment scripts.
 * SPDX-License-Identifier: AGPL-3.0-or-later */

void CODOL_Scr_MayApplyScreenEffect(scr_entref_t ref)
{
    int target;
    if (ref.classnum || ref.entnum >= MAX_GENTITIES ||
        !g_entities[ref.entnum].r.inuse || !g_entities[ref.entnum].client) {
        Scr_ObjectError("Must be called on a client");
        return;
    }
    if (Scr_GetNumParam()) {
        Scr_Error("Usage: player codol_mayApplyScreenEffect()");
        return;
    }
    /* Original T5 _utility::mayApplyScreenEffect excludes viewlockedentity.
     * OpenBLOPS ClientScr_GetEntityFromIndex treats WORLD/NONE as undefined.
     * Read the native field published to C1 ps+1b0; do not substitute a
     * script-only remote flag or T5's player-state offset/entity sentinels. */
    target = g_entities[ref.entnum].client->ps.viewlocked_entNum;
    Scr_AddBool(target == ENTITYNUM_NONE || target == ENTITYNUM_WORLD);
}

void CODOL_Scr_IsPointInWater(void)
{
    vec3_t point;
    unsigned axis;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: codol_isPointInWater(position)");
        return;
    }
    Scr_GetVector(0, point);
    for (axis = 0; axis != 3; ++axis) {
        if (!isfinite(point[axis])) {
            Scr_ParamError(0, "water query position must be finite");
            return;
        }
    }
    /* Same CONTENTS_WATER mask/pass entity as G_ExplodeMissile. This includes
     * linked brush contents through SV_PointContents, not just world BSP. */
    Scr_AddBool((SV_PointContents(point, -1, 0x20) & 0x20) != 0);
}

/* ==================== codol_map_shadow.c ==================== */
/* Authored map override; C1 renderer identity verified against A7C759/A853F1.
 * Stage only: replay an owned baseline into the next initialized map bank. */
static int server_owns_override;
static int map_baseline_pending;

void CODOL_Scr_SetMapSunSampleSize(void)
{
    float value;
    char text[32];
    if (Scr_GetNumParam()!=1) {
        Scr_Error("codol_setmapsunsamplesize requires one float"); return;
    }
    value=Scr_GetFloat(0);
    if (!isfinite(value) || value<0.015625f || value>32.0f) {
        Scr_Error("codol_setmapsunsamplesize is outside C1 range [0.015625,32]"); return;
    }
    if (!CODOL_ServerInheritedConfigstrings()) {
        Scr_Error("codol_setmapsunsamplesize requires installed map constants"); return;
    }
    if (!CODOL_RefreshMapSunSampleSize()) {
        Scr_Error("codol_setmapsunsamplesize could not publish map baseline"); return;
    }
    snprintf(text,sizeof(text),"%.9g",(double)value);
    if (!CODOL_PublishReplicatedDvar("1617",text)) {
        Scr_Error("codol_setmapsunsamplesize could not publish C1 map value"); return;
    }
    server_owns_override=1;
}

void CODOL_ResetMapSunSampleSize(void)
{
    /* Keep ownership across map reset. A final reliable command to the old
     * map could be discarded and cannot serve late joiners on the next map. */
    map_baseline_pending=server_owns_override;
}

int CODOL_RefreshMapSunSampleSize(void)
{
    if (!map_baseline_pending || !CODOL_ServerInheritedConfigstrings()) return 1;
    /* C1 registration and ui_viewer_hide use this baseline. This is not
     * recovery of an arbitrary earlier client preference. Keep it in the new
     * bank so reconnects and late joiners receive the same map-scoped state. */
    if (!CODOL_PublishReplicatedDvar("1617","0.25")) return 0;
    map_baseline_pending=0;
    return 1;
}

/* ==================== codol_script_ambient.c ==================== */
/* Native x87 implementation beside the retained ambient functions. */
int CODOL_AmbientFadeMillis(float seconds);

/* C1 SetAC130Ambience555cb0: global function, exactly one/two arguments.
 * Optional float1 is read before string0. No alias asset lookup or return.
 * Client4676b6 selects this bank when player flags contain0x8000;44f2e0
 * reads the n/t info keys and computes the remaining fade from client time. */
void CODOL_Scr_SetAC130Ambience(void)
{
    unsigned argc=Scr_GetNumParam();
    int fade=0, deadline, length, client;
    uint32_t deadline_bits;
    const char *name, *old;
    char value[CODOL_CONFIGSTRING_VALUE_CHARS+1];
    char stored[CODOL_CONFIGSTRING_VALUE_CHARS+1];
    codol_configstrings_t *bank=CODOL_ServerConfigstrings();
    if(argc!=1 && argc!=2) {
        Scr_Error("USAGE: SetAC130Ambience(alias_name, <fadetime>);");
        return;
    }
    if(argc==2) fade=CODOL_AmbientFadeMillis(Scr_GetFloat(1));
    name=Scr_GetString(0);
    if(!*name) { Scr_Error("SetAC130Ambience alias must not be empty"); return; }
    if(fade<0) { Scr_Error("SetAC130Ambience fade time must not be negative"); return; }
    deadline_bits=(uint32_t)level.time+(uint32_t)fade;
    memcpy(&deadline,&deadline_bits,sizeof(deadline));
    length=snprintf(value,sizeof(value),"n\\%s\\t\\%i",name,deadline);
    if(length<0 || (size_t)length>=sizeof(value)) {
        Scr_Error("SetAC130Ambience configstring is too long");
        return;
    }
    old=CODOL_GetConfigstring(bank,CODOL_CS_AC130_AMBIENT);
    if(old && !strcmp(old,value)) return;
    /* C1 SV_SetConfigstring5d3198 chooses lowercase storage at index>=1300
     * through5cb3f0, but broadcasts the original input at5d3235. */
    memcpy(stored,value,(size_t)length+1);
    Q_strlwr(stored);
    if(!CODOL_SetConfigstring(bank,CODOL_CS_AC130_AMBIENT,stored)) {
        Scr_Error("Could not store AC130 ambience");
        return;
    }
    /* Retain the override for initial gamestate; update existing recipients. */
    if((sv.state!=SS_GAME && !sv.restarting) || !sv_maxclients) return;
    for(client=0;client<sv_maxclients->integer;++client) {
        client_t *target=&svs.clients[client];
        if(target->state>=CS_PRIMED && target->gamestateSent)
            SV_SendServerCommandNoLoss(target,"d %u %s",CODOL_CS_AC130_AMBIENT,value);
    }
}

/* ==================== codol_script_fog.c ==================== */
extern cvar_t *g_fogColorReadOnly;
extern cvar_t *g_fogStartDistReadOnly;
extern cvar_t *g_fogHalfDistReadOnly;
static cvar_t *fog_color,*fog_start,*fog_half,*fog_opacity,*fog_sun;
static cvar_t *fog_sun_color,*fog_direction,*fog_begin,*fog_end,*fog_scale;

void CODOL_RegisterFogDvars(void)
{
    /* C1 registrations52c737..52c8f5: numeric names1411..1420.
     * Native read-only flags follow the retained fog diagnostic dvars;
     * C1 flag bits cannot be copied into the IW3 dvar implementation. */
    const unsigned short flags=0x10c0;
    fog_color=Cvar_RegisterColor("1411",1,0,0,1,flags,"Script fog color");
    fog_start=Cvar_RegisterFloat("1412",0,0,FLT_MAX,flags,"Script fog start distance");
    fog_half=Cvar_RegisterFloat("1413",0.1f,0,FLT_MAX,flags,"Script fog halfway distance");
    fog_opacity=Cvar_RegisterFloat("1414",1,0,1,flags,"Script fog maximum opacity");
    fog_sun=Cvar_RegisterBool("1415",qfalse,flags,"Script sun fog enabled");
    fog_sun_color=Cvar_RegisterColor("1416",1,0,0,1,flags,"Script sun fog color");
    fog_direction=Cvar_RegisterVec3("1417",0,0,0,-1,1,flags,"Script sun fog direction");
    fog_begin=Cvar_RegisterFloat("1418",0,0,180,flags,"Script sun fog begin angle");
    fog_end=Cvar_RegisterFloat("1419",180,0,180,flags,"Script sun fog end angle");
    fog_scale=Cvar_RegisterFloat("1420",1,0,100,flags,"Script sun fog scale");
}

/* IW4 5f41a0 and C1 546040 accept seven/fourteen arguments. The C1
 * usage string is misleading: arg10 is a vector, 11/12 are fade angles,
 * and13 is scale (546267..54629b), not a sun-opacity argument.
 * Build 1649370 adds three optional sky parameters (opacity scale, then the
 * begin and end fade angles) after either the base seven or the full fourteen.
 * Retain the old six-argument call as an IW3 script compatibility extension.
 * Diagnostic dvars update before common-helper validation, like C1. */
void CODOL_Scr_SetExponentialFog(void)
{
    unsigned argc=Scr_GetNumParam();
    float start,half,density,r,g,b,opacity,seconds;
    float sun[3]={0,0,0},direction[3]={0,0,0},begin=0,end=0,scale=1;
    float sky_scale=0,sky_begin=0,sky_end=0;
    int has_sun,has_sky;
    char value[512];
    int length;
    if(argc!=6 && argc!=7 && argc!=10 && argc!=14 && argc!=17) {
        Scr_Error("setexpfog requires 7/14 parameters, plus 3 optional sky parameters (6 for legacy scripts)"); return;
    }
    has_sun=(argc==14 || argc==17);
    has_sky=(argc==10 || argc==17);
    start=Scr_GetFloat(0);
    if(start<0) { Scr_Error("setexpfog start distance must be nonnegative"); return; }
    half=Scr_GetFloat(1);
    if(half<=0) { Scr_Error("setexpfog halfway distance must be positive"); return; }
    /* C1 c85470 is the promoted float ln(2), not full double ln(2). */
    density=(float)(0.6931471824645996/(double)half);
    r=Scr_GetFloat(2); g=Scr_GetFloat(3); b=Scr_GetFloat(4);
    opacity=argc==6 ? 1.0f : Scr_GetFloat(5);
    if(opacity<0 || opacity>1) { Scr_Error("setexpfog opacity must be in [0,1]"); return; }
    seconds=Scr_GetFloat(argc==6 ? 5 : 6);
    /* Reference updates these diagnostic dvars before reading sun args and
     * before the common helper validates RGB/transition time. */
    Cvar_SetColor(g_fogColorReadOnly,r,g,b,1);
    Cvar_SetFloat(g_fogStartDistReadOnly,start);
    Cvar_SetFloat(g_fogHalfDistReadOnly,half);
    Cvar_SetColor(fog_color,r,g,b,1);
    Cvar_SetFloat(fog_opacity,opacity);
    Cvar_SetFloat(fog_start,start);
    Cvar_SetFloat(fog_half,half);
    if(has_sun) {
        sun[0]=Scr_GetFloat(7); sun[1]=Scr_GetFloat(8); sun[2]=Scr_GetFloat(9);
        Scr_GetVector(10,direction);
        begin=Scr_GetFloat(11); end=Scr_GetFloat(12); scale=Scr_GetFloat(13);
        Cvar_SetBool(fog_sun,qtrue);
        Cvar_SetColor(fog_sun_color,sun[0],sun[1],sun[2],1);
        Cvar_SetVec3(fog_direction,direction[0],direction[1],direction[2]);
        Cvar_SetFloat(fog_begin,begin);
        Cvar_SetFloat(fog_end,end);
        Cvar_SetFloat(fog_scale,scale);
    } else {
        /* C1 546377 disables the extension without overwriting its mirrors. */
        Cvar_SetBool(fog_sun,qfalse);
    }
    if(has_sky) {
        unsigned base=argc==17 ? 14 : 7;
        sky_scale=Scr_GetFloat(base);
        sky_begin=Scr_GetFloat(base+1);
        sky_end=Scr_GetFloat(base+2);
    }
    if(r<0 || r>1 || g<0 || g>1 || b<0 || b>1) {
        Scr_Error("setexpfog RGB must be in [0,1]"); return;
    }
    if(seconds<0) { Scr_Error("setexpfog transition time must be nonnegative"); return; }
    if(has_sky && (sky_scale<0 || sky_scale>1)) {
        Scr_Error("setexpfog sky opacity scale must be in [0,1]"); return;
    }
    if(has_sky && (sky_begin<-90 || sky_begin>180 || sky_end<-90 || sky_end>180)) {
        Scr_Error("setexpfog sky fade angles must be in [-90,180]"); return;
    }
    if(has_sun) {
        if(sun[0]<0 || sun[0]>1 || sun[1]<0 || sun[1]>1 || sun[2]<0 || sun[2]>1) {
            Scr_Error("setexpfog sun RGB must be in [0,1]"); return;
        }
        if(begin<0 || begin>180 || end<0 || end>180) {
            Scr_Error("setexpfog sun fade angles must be in [0,180]"); return;
        }
        /* 3.19 PvP art data includes reversed fade pairs (e.g. 29.9..0); only the range is constrained. */
        if(scale<0) { Scr_Error("setexpfog sun scale must be nonnegative"); return; }
        /* 3.19 60ed00 parses both RGB triples with atoi into bytes.
         * Match Cvar_SetColor's byte quantization; normalized floats become black. */
        length=snprintf(value,sizeof(value),
            "%g %g %u %u %u %g %.0f 1 %u %u %u %g %g %g %g %g %g",
            start,density,(unsigned)(r*255.0f),(unsigned)(g*255.0f),(unsigned)(b*255.0f),
            opacity,(double)seconds*1000.0,
            (unsigned)(sun[0]*255.0f),(unsigned)(sun[1]*255.0f),(unsigned)(sun[2]*255.0f),
            direction[0],direction[1],direction[2],begin,end,scale);
    } else {
        length=snprintf(value,sizeof(value),"%g %g %u %u %u %g %.0f 0",
            start,density,(unsigned)(r*255.0f),(unsigned)(g*255.0f),(unsigned)(b*255.0f),
            opacity,(double)seconds*1000.0);
    }
    if(length>=0 && has_sky) {
        int used=length,more;
        if((size_t)used>=sizeof(value)) length=-1;
        else {
            more=snprintf(value+used,sizeof(value)-(size_t)used," %g %g %g",
                sky_scale,sky_begin,sky_end);
            if(more<0 || (size_t)more>=sizeof(value)-(size_t)used) length=-1;
            else length=used+more;
        }
    }
    if(length<0 || (size_t)length>=sizeof(value)) {
        Scr_Error("setexpfog payload is too long"); return;
    }
    /* Keep the full payload in native map storage so later refreshes and
     * initial gamestates reproduce it. The publisher translates slot9->13.
     * Do not invoke IW3 G_setfog's incompatible seven-field culling parser. */
    SV_SetConfigstring(9,value);
    level.fFogOpaqueDist=FLT_MAX;
    level.fFogOpaqueDistSqrd=FLT_MAX;
}

/* ==================== codol_script_minimap.c ==================== */
/* SPDX-License-Identifier: AGPL-3.0-or-later */

void CODOL_Scr_SetNorthYaw(void)
{
    float yaw=Scr_GetFloat(0);
    char value[32];
    float radians;
    /* IW4 5f36a0 publishes %g then updates compassNorth via sin/cos.
     * Retained getnorthyaw/worldspawn use 822; the CoDOL publisher maps
     * that native slot to 1302 for gamestate and reliable updates. */
    snprintf(value,sizeof(value),"%g",(double)yaw);
    SV_SetConfigstring(822,value);
    radians=(float)((double)yaw*0.01745329238474369);
    level.compassNorth[0]=(float)cos((double)radians);
    level.compassNorth[1]=(float)sin((double)radians);
}

static const char *minimap_icon(unsigned slot)
{
    unsigned index=CODOL_CS_MINIMAP_ICONS+slot;
    const char *name=CODOL_GetConfigstring(CODOL_ServerConfigstrings(),index);
    if(!name) name=CODOL_GetConfigstring(CODOL_ServerInheritedConfigstrings(),index);
    return name ? name : "";
}
static unsigned plane_icon(unsigned argument)
{
    const char *name;unsigned slot;
    if(Scr_GetNumParam()<=argument || Scr_GetType(argument)==VAR_UNDEFINED)return 0;
    name=Scr_GetString(argument);
    if(!*name)return 0;
    /* C1 54ffb0: distinct 15-entry minimap bank, not material indices. */
    for(slot=0;slot<CODOL_MINIMAP_ICON_SLOTS;++slot)
        if(!Q_stricmp(minimap_icon(slot),name))return slot+1;
    Scr_Error(va("Minimap icon '%s' was not precached",name));
    return 0;
}
void CODOL_Scr_SpawnPlane(void)
{
    gentity_t *owner=Scr_GetEntity(0),*plane;
    unsigned classname,friendly,enemy;int flags=0,ownerIndex;vec3_t origin;
    if(!owner->client){Scr_ParamError(0,"Owner entity is not a player");return;}
    classname=Scr_GetConstString(1);
    Scr_GetVector(2,origin);
    friendly=plane_icon(3);enemy=plane_icon(4);
    if(Scr_GetNumParam()>5)flags=Scr_GetInt(5);
    ownerIndex=(int)(owner->client-level.clients);
    if(ownerIndex<0 || ownerIndex>=level.maxclients){Scr_ParamError(0,"Invalid plane owner client");return;}
    plane=G_Spawn();
    Scr_SetString(&plane->classname,classname);
    VectorCopy(origin,plane->r.currentOrigin);
    plane->spawnflags=flags;
    if(!G_CallSpawnEntity(plane)){
        G_FreeEntity(plane);
        Scr_Error(va("unable to spawn \"%s\" entity",SL_ConvertToString(classname)));
        return;
    }
    /* C1 54c8ee/54c8f1/54c8f4: owner, friendly, enemy. No team packing. */
    plane->s.eType=ET_PLANE;
    plane->s.lerp.u.plane.ownerClient=ownerIndex;
    plane->s.lerp.u.plane.enemyIcon=(int)enemy;
    plane->s.lerp.u.plane.friendlyIcon=(int)friendly;
    Scr_AddEntity(plane);
}
void CODOL_Scr_PrecacheMinimapIcon(void)
{
    const char *name=Scr_GetString(0), *p;
    unsigned slot, index;
    int client;
    /* C1 54ff80 ->54f9d0: whole-bank case-insensitive duplicate pass before
     * first-empty search. Empty input matches an empty slot without writing. */
    for(slot=0;slot<CODOL_MINIMAP_ICON_SLOTS;++slot)
        if(!Q_stricmp(minimap_icon(slot),name)) return;
    for(slot=0;slot<CODOL_MINIMAP_ICON_SLOTS;++slot)
        if(!*minimap_icon(slot)) break;
    if(slot==CODOL_MINIMAP_ICON_SLOTS) {
        Scr_Error("Too many minimap icon precached. Max allowed is 15");
        return;
    }
    /* Use the existing asset-name command representation. Reject names that
     * cannot be represented as one reliable-command token before mutation. */
    if(strlen(name)>MAX_STRING_CHARS-32) {
        Scr_Error("Minimap icon name is too long"); return;
    }
    for(p=name;*p;++p)
        if((unsigned char)*p<=32 || *p==127 || *p=='"' || *p==';' || *p=='\\') {
            Scr_Error("Invalid minimap icon name"); return;
        }
    index=CODOL_CS_MINIMAP_ICONS+slot;
    if(!CODOL_SetConfigstring(CODOL_ServerConfigstrings(),index,name)) {
        Scr_Error("Could not register minimap icon"); return;
    }
    if(!sv_maxclients) return;
    for(client=0;client<sv_maxclients->integer;++client) {
        client_t *target=&svs.clients[client];
        if(target->state>=CS_PRIMED && target->gamestateSent)
            SV_SendServerCommandNoLoss(target,"d %u %s",index,name);
    }
}
