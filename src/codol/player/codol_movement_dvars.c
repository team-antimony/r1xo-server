/* iw4x movement dvars (bg_bounces and friends) for the native C1 pmove.
 * SPDX-License-Identifier: AGPL-3.0-or-later
 *
 * The rules match iw4x's PlayerMovement and r1-mod's client copy
 * (r1-mod's src/client/component/movement.c), which patches the same tests
 * in the QA client's pmove: PM_StepSlideMove 0x421680, PM_ProjectVelocity
 * 0x415BC0, Jump_ApplySlowdown 0x40E5D0, Jump_Check 0x40EAC0, PM_CrashLand
 * 0x417E30, PM_CheckLadderMove 0x41C200, PM_CmdScaleForStance 0x416960,
 * CG_ClipMoveToEntity 0x458C30. bg_playerEjection and bg_rocketJump act on the
 * server only. */
#include "codol_movement_dvars.h"
#include "g_shared.h"
#include "server.h"
#include "cvar.h"
#include "g_sv_shared.h"
#include "q_shared.h"
#include "player.h"
#include "entity.h"
#include "bg_public.h"
#include "xassets/weapondef.h"
#include <math.h>
#include <stdio.h>
#include <string.h>

static const char *bounce_names[] = { "disabled", "enabled", "double", NULL };
static const char *all_angle_names[] = { "disabled", "simple", "all surfaces", NULL };
static const char *elevator_names[] = { "off", "normal", "easy", NULL }; /* iw4x's bg_elevators */

static cvar_t *bg_bounces, *bg_bouncesAllAngles, *bg_disableLandingSlowdown, *bg_bunnyHopAuto, *bg_elevators;
/* bg_legacyAnims: MW2 (IW4) weapon behaviour on codoMP_319 (r319/codol_319_iw4_timings.c: the times); registered by every build, acted on by codoMP_319 */
static cvar_t *bg_legacyAnims, *bg_legacyTimings, *bg_legacyDoubleTap;
static cvar_t *bg_playerCollision, *bg_playerEjection, *g_playerCollisionEjectSpeed, *bg_climbAnything;
static cvar_t *player_duckedSpeedScale, *player_proneSpeedScale, *cg_noclip_scaler, *cg_ufo_scaler;
static cvar_t *player_sprintUnlimited;
static cvar_t *bg_weaponSwapStyle, *bg_weaponAnimFix, *r1_clientMod;
static cvar_t *bg_rocketJump, *bg_rocketJumpScale;

/* what the clients were last sent: generation goes up when a value changes */
static char sent_values[512];
static unsigned generation = 1;
static unsigned client_generation[MAX_CLIENTS];
static int values_time = -1;

void CODOL_RegisterMovementDvars(void)
{
    bg_bounces = Cvar_RegisterEnum("bg_bounces", bounce_names, 0, 0, "Bounce glitch settings");
    bg_bouncesAllAngles = Cvar_RegisterEnum("bg_bouncesAllAngles", all_angle_names, 0, 0,
                                            "Force bounce from all angles");
    bg_disableLandingSlowdown = Cvar_RegisterBool("bg_disableLandingSlowdown", qfalse, 0, "Toggle landing slowdown");
    bg_bunnyHopAuto = Cvar_RegisterBool("bg_bunnyHopAuto", qfalse, 0, "Constantly jump when holding space");
    bg_playerCollision = Cvar_RegisterBool("bg_playerCollision", qtrue, 0, "Players collide with each other");
    bg_playerEjection = Cvar_RegisterBool("bg_playerEjection", qtrue, 0,
                                          "Push intersecting players away from each other");
    g_playerCollisionEjectSpeed = Cvar_RegisterInt("g_playerCollisionEjectSpeed", 25, 0, 32000, 0,
                                                   "Speed at which to push intersecting players away from each other");
    bg_climbAnything = Cvar_RegisterBool("bg_climbAnything", qfalse, 0, "Treat any surface as a ladder");
    /* iw4x's values; 0 here (C1 and QA have the later games' check), iw4x defaults to normal (IW4's own) */
    bg_elevators = Cvar_RegisterEnum("bg_elevators", elevator_names, 0, 0,
                                     "Elevators glitch settings: off, normal (IW4), easy");
    player_duckedSpeedScale = Cvar_RegisterFloat("player_duckedSpeedScale", 0.65f, 0.0f, 5.0f, 0,
                                                 "The scale applied to the player speed when ducking");
    player_proneSpeedScale = Cvar_RegisterFloat("player_proneSpeedScale", 0.15f, 0.0f, 5.0f, 0,
                                                "The scale applied to the player speed when crawling");
    cg_noclip_scaler = Cvar_RegisterFloat("cg_noclip_scaler", 3.0f, 0.001f, 1000.0f, 0,
                                          "The speed at which noclip camera moves");
    cg_ufo_scaler = Cvar_RegisterFloat("cg_ufo_scaler", 6.0f, 0.001f, 1000.0f, 0,
                                       "The speed at which ufo camera moves");
    player_sprintUnlimited = Cvar_RegisterBool("player_sprintUnlimited", qfalse, 0,
                                               "Sprint never runs out");
    bg_rocketJump = Cvar_RegisterBool("bg_rocketJump", qfalse, 0, "Enable CoD4 rocket jumps");
    bg_rocketJumpScale = Cvar_RegisterFloat("bg_rocketJumpScale", 64.0f, 1.0f, 100000.0f, 0,
                                            "The scale applied to the pushback force of a rocket");
    /* client only (r1-mod weapon_anims.c); timings are unchanged, so nothing here acts on them */
    bg_weaponSwapStyle = Cvar_RegisterInt("bg_weaponSwapStyle", 0, 0, 1, 0,
                                          "Weapon swap clips: 0 QA, 1 IW4 quick drop and raise");
    bg_weaponAnimFix = Cvar_RegisterInt("bg_weaponAnimFix", 1, 0, 1, 0,
                                        "Staged reloads keep one clip family: 1 on, 0 stock QA");
    /* MW2 (IW4) weapon behaviour, three opt-in switches (codol_319_iw4_timings.c, the generated 3.19 PM_Weapon).
 * Default 0: retail CoD Online 3.19 rules, matching the client's prediction and retail xanims.
 * 1 = the MW2 rule(s) that switch names (the legacy_anims.c client does the same). */
    bg_legacyTimings = Cvar_RegisterInt("bg_legacyTimings", 0, 0, 1, 0,
                                        "Legacy (MW2) weapon times for MW2 guns: reload and add-ammo points, rechamber and bolt, raise / drop, ADS, sprint, melee (codoMP_319 and r1-mod 3.19 clients)");
    bg_legacyDoubleTap = Cvar_RegisterInt("bg_legacyDoubleTap", 0, 0, 1, 0,
                                          "Legacy (MW2) double tap: switching back to the gun being put away makes it ready at once (codoMP_319 and r1-mod 3.19 clients)");
    bg_legacyAnims = Cvar_RegisterInt("bg_legacyAnims", 0, 0, 1, 0,
                                      "Legacy (MW2) weapon behaviour: a bolt-action reload rebolts at the bolt point, hip quick drop / raise clips (codoMP_319 and r1-mod 3.19 clients)");
    /* the r1-mod client mod (mods\<name>) this server's players should load; r1-mod loads it back in the lobby */
    r1_clientMod = Cvar_RegisterString("r1_clientMod", "", 0, "Client mod players load (r1-mod mods folder name)");

}

/* r1_clientMod as sent: a folder name (letters, digits, '_', '-', '.'), anything else sends "" */
static const char *clean_mod_name(void)
{
    const char *p, *v = r1_clientMod && r1_clientMod->string ? r1_clientMod->string : "";
    if (strlen(v) > 63) return "";
    for (p = v; *p; ++p)
        if (!((*p >= 'a' && *p <= 'z') || (*p >= 'A' && *p <= 'Z') || (*p >= '0' && *p <= '9') ||
              *p == '_' || *p == '-' || *p == '.')) return "";
    return v;
}

/* the dvars the client predicts with, as it is sent them */
static void client_values(char *out, size_t size)
{
    snprintf(out, size,
             "bg_bounces %d|bg_bouncesAllAngles %d|bg_disableLandingSlowdown %d|bg_bunnyHopAuto %d|"
             "bg_playerCollision %d|bg_climbAnything %d|bg_elevators %d|player_duckedSpeedScale %g|player_proneSpeedScale %g|"
             "cg_noclip_scaler %g|cg_ufo_scaler %g|player_sprintUnlimited %d|bg_weaponSwapStyle %d|bg_weaponAnimFix %d|bg_legacyAnims %d|bg_legacyTimings %d|bg_legacyDoubleTap %d|r1_clientMod %s",
             bg_bounces->integer, bg_bouncesAllAngles->integer, bg_disableLandingSlowdown->boolean,
             bg_bunnyHopAuto->boolean, bg_playerCollision->boolean, bg_climbAnything->boolean, bg_elevators->integer,
             player_duckedSpeedScale->value, player_proneSpeedScale->value, cg_noclip_scaler->value,
             cg_ufo_scaler->value, player_sprintUnlimited->boolean, bg_weaponSwapStyle->integer, bg_weaponAnimFix->integer, bg_legacyAnims->integer,
             bg_legacyTimings->integer, bg_legacyDoubleTap->integer,
             clean_mod_name());
}

void CODOL_ResetMovementDvarsClient(unsigned client)
{
    if(client<MAX_CLIENTS) client_generation[client]=0;
}

void CODOL_UpdateMovementDvars(unsigned client)
{
    char values[512], *name, *end;
    gentity_t *ent;
    if(!bg_bounces || client>=MAX_CLIENTS || client>=(unsigned)level.maxclients) return;
    ent=&g_entities[client];
    if(!ent->r.inuse || !ent->client) return;
    if(values_time!=level.time) {
        values_time=level.time;
        client_values(values,sizeof(values));
        if(strcmp(values,sent_values)) {
            memcpy(sent_values,values,sizeof(sent_values));
            ++generation;
        }
    }
    if(client_generation[client]==generation) return;
    client_generation[client]=generation;
    /* one `s <name> "<value>"` per dvar, PlayerCmd_SetClientDvar's wire form */
    memcpy(values,sent_values,sizeof(values));
    for(name=values;name && *name;name=end) {
        char *space;
        end=strchr(name,'|');
        if(end) *end++=0;
        space=strchr(name,' ');
        if(!space) continue;
        *space=0;
        SV_GameSendServerCommand((int)client,1,va("s %s \"%s\"",name,space+1));
    }
}

int BG_LegacyAnimsEnabled(void)
{
    return bg_legacyAnims ? bg_legacyAnims->integer : 0;
}

int BG_LegacyTimingsEnabled(void)
{
    return bg_legacyTimings ? bg_legacyTimings->integer : 0;
}

int BG_LegacyDoubleTapEnabled(void)
{
    return bg_legacyDoubleTap ? bg_legacyDoubleTap->integer : 0;
}

int CODOL_MovementRejectStep(int jump_step, float normal_z)
{
    if(bg_bounces && bg_bounces->integer>0) {
        if(bg_bouncesAllAngles && bg_bouncesAllAngles->integer==2) return 0;
        return normal_z<0.3f;
    }
    return jump_step || normal_z<0.3f;
}

int CODOL_MovementForceProjection(void)
{
    return bg_bouncesAllAngles && bg_bouncesAllAngles->integer!=0;
}

int CODOL_MovementSprintUnlimited(void)
{
    return player_sprintUnlimited && player_sprintUnlimited->boolean;
}

int CODOL_MovementKeepJumpState(void)
{
    return bg_bounces && bg_bounces->integer==2;
}

int CODOL_MovementAutoHop(void)
{
    return bg_bunnyHopAuto && bg_bunnyHopAuto->boolean;
}

int CODOL_MovementNoLandingSlowdown(void)
{
    return bg_disableLandingSlowdown && bg_disableLandingSlowdown->boolean;
}

float CODOL_MovementDuckedScale(void)
{
    return player_duckedSpeedScale ? player_duckedSpeedScale->value : 0.65f;
}

float CODOL_MovementProneScale(void)
{
    return player_proneSpeedScale ? player_proneSpeedScale->value : 0.15f;
}

float CODOL_MovementNoclipScale(void)
{
    return cg_noclip_scaler ? cg_noclip_scaler->value : 3.0f;
}

float CODOL_MovementUfoScale(void)
{
    return cg_ufo_scaler ? cg_ufo_scaler->value : 6.0f;
}

int CODOL_MovementClimbAnything(void)
{
    return bg_climbAnything && bg_climbAnything->boolean;
}

int CODOL_MovementElevators(void)
{
    return bg_elevators ? bg_elevators->integer : 0;
}

int CODOL_MovementSkipPlayerClip(int pass_entity, int touch_entity, int contentmask)
{
    if(!bg_playerCollision || bg_playerCollision->boolean) return 0;
    return pass_entity>=0 && pass_entity<MAX_CLIENTS && touch_entity>=0 && touch_entity<MAX_CLIENTS &&
           (contentmask&CONTENTS_PLAYERCLIP);
}

static int playing(gentity_t *ent)
{
    return ent->r.inuse && ent->client && ent->health>0 &&
           ent->client->sess.sessionState==SESS_STATE_PLAYING && ent->r.contents;
}

/* The first living player whose box overlaps ours pushes us away along the
 * line between the two origins, at g_playerCollisionEjectSpeed; each of the
 * two players runs this for itself, so they separate. */
void CODOL_MovementEjectPlayer(gentity_t *self)
{
    int i;
    float dx,dy,reach,length,speed;
    if(!bg_playerEjection || !bg_playerEjection->boolean || !self || !playing(self)) return;
    for(i=0;i<level.maxclients && i<MAX_CLIENTS;++i) {
        gentity_t *hit=&g_entities[i];
        if(hit==self || !playing(hit)) continue;
        if(self->r.absmax[0]<hit->r.absmin[0] || self->r.absmin[0]>hit->r.absmax[0] ||
           self->r.absmax[1]<hit->r.absmin[1] || self->r.absmin[1]>hit->r.absmax[1] ||
           self->r.absmax[2]<hit->r.absmin[2] || self->r.absmin[2]>hit->r.absmax[2]) continue;
        dx=self->r.currentOrigin[0]-hit->r.currentOrigin[0];
        dy=self->r.currentOrigin[1]-hit->r.currentOrigin[1];
        reach=self->r.maxs[0]+hit->r.maxs[0];
        if(dx*dx+dy*dy>reach*reach) continue;
        /* a little noise so two players on the same spot still part */
        dx+=(random()-0.5f)*2.0f;
        dy+=(random()-0.5f)*2.0f;
        length=(float)sqrt(dx*dx+dy*dy);
        if(length<=0.0f) { dx=1.0f; dy=0.0f; length=1.0f; }
        speed=(float)g_playerCollisionEjectSpeed->integer;
        self->client->ps.velocity[0]+=dx/length*speed;
        self->client->ps.velocity[1]+=dy/length*speed;
        return;
    }
}

float CODOL_RocketJumpKick(unsigned weapon)
{
    struct WeaponDef *def;
    if(!bg_rocketJump || !bg_rocketJump->boolean) return 0.0f;
    def=BG_GetWeaponDef((int)weapon);
    if(def && def->inventoryType==WEAPINVENTORY_EXCLUSIVE) return 0.0f;
    return -bg_rocketJumpScale->value;
}
