/* Combat-training AI adapted from OpenBLOPS server_mp/sv_bot_mp.cpp:
 * script goals/enemies, visible threat acquisition and memory, reaction delay,
 * angular tracking, reload and per-fire-type pacing. Navigation uses the
 * supplied CoDOL CSV graph instead of assuming T5 pathnode binary layouts.
 * This is native usercmd gameplay; no teleporting or scripted bullet damage.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_bot.h"
#include "codol_bot_nav.h"
#include "codol_bot_loadout.h"
#include "r1xo_bot_spatial.h"
#include "../assets/codol_assets.h"
#include "codol_game.h"
#include "codol_weapon_input.h"
#include "codol_weapon_state.h"
#include "codol_pmove_c1_breath.h"
#include "../weapon/codol_weapon_bits.h"
#include "server.h"
#include "sv_bots.h"
#include "g_shared.h"
#include "scr_vm.h"
#include "scr_vm_functions.h"
#include "cm_public.h"
#include "bg_public.h"
#include "cvar.h"
#include "cscr_stringlist.h"
#include "dobj.h"
#include <math.h>
#include <string.h>
#include <stdlib.h>
#define PI 3.14159265358979323846f
#define PATH_CAP 2048
/* These are C1 command buttons, not T5's 64-bit button array. */
#define FIRE 1u
#define SPRINT 2u
#define RELOAD 16u
#define USE 40u
#define PRONE 256u
#define CROUCH 512u
#define JUMP 1024u
#define ADS 2048u
#define ADS_TRIGGER 0x100000u
#define MELEE 4u
typedef struct {
    int enabled,generation,lastTime,alive,deathTime,enemy,enemyGeneration,scriptEnemy,scriptAir;
    int acquired,lastSeen,reactionEnd,aimEnd,fireNext,adsEnd,useEnd,pathNext,stuckSince;
    int scriptGoal,pathLength,pathIndex,goalNode,pendingNotify,lastJump;
    int holdFireUntil,scriptUseMs,scriptCoverGoal;
    /* Stuck escalation (nudge -> repath -> regoal), crowd and diagnostics. */
    int stuckLevel,nudgeUntil,nudgeSide,stuckLogged,crowdSince,crowdLogged,diagNext,stuckCount,crowdCount;
    /* Mantle attempts (bot-side C1 PM_CheckMantle probe) and ladder state. */
    int mantleUntil,mantleNext,mantleStart,mantleAttempts,mantleOk,onLadder,ladderCount;
    /* Close-quarters melee cooldown; the lunge needs a rising button edge. */
    int meleeNext;
    /* Cover and flee (retreat_think): kind 0 none, 1 flee out of the enemy's
     * sight, 2 take low cover and peek. retreatNode is the nav node being
     * walked to; arrived is the time the bot got there; coverPhase 0 = ducked,
     * 1 = standing to shoot; fleeing is last command's "running, not fighting". */
    int retreatKind,retreatNode,retreatNext,retreatUntil,retreatCool,retreatArrived,coverPhase,coverPhaseEnd,fleeing;
    /* Last weapon this bot was seen holding. A C1 client names its held weapon
     * in every usercmd and therefore re-raises it by itself after the engine
     * holsters it; a bot has no such client, so it remembers it here. */
    unsigned heldWeapon;
    /* Weapon range (weapon_reach): the enemy is beyond what the held gun can
     * usefully hit (so close in, do not shoot), the enemy is not looking at
     * the bot (sprint in allowed), the next weapon-choice check, and the gun
     * this life started with (taken back once the fight is over). */
    int outOfReach,pushSprint,switchNext;unsigned mainWeapon;
    /* Aim error (degrees, added to the true target angles). The current error
     * drifts toward a goal that is re-rolled inside the table's inaccuracy
     * range; errScale starts high on a fresh target and settles to 1. */
    float errYaw,errPitch,errGoalYaw,errGoalPitch,errScale;
    /* Gamepad steering (aim_angles) and view recoil (recoil_update). */
    float steerYaw,steerPitch,smYaw,smPitch,yawRateLim,pitchRateLim,sentYaw,sentPitch;
    float kickYaw,kickPitch,kickVelYaw,kickVelPitch;
    int steerInit,kickClip,kickWeapon,resyncs,onTargetSince;
    /* View controller state (view_begin / view_step) and cached look choices. */
    float velYaw,velPitch,prevYaw,prevPitch,prevVelYaw,prevVelPitch;
    int viewInit,lookTag,heardLook,heardLookNext,blindChase,blindNext;
    /* Equipment throw (equipment_throw): when this life began, the next
     * allowed throw, and the button held until throwUntil. */
    int spawnTime,throwNext,throwUntil;unsigned throwMask;
    int errNext,burstEnd,adsSince,adsHeld;
    /* Hearing: the loudest enemy noise (footsteps or gunfire) in range, where
     * it was (with an error), when, and when the bot reacts to it. fight* is
     * distant gunfire that only steers the roam goal. lastHealth spots hits. */
    int noiseTime,noiseReact,noiseEnemy,hearNext,fightTime,lastHealth,noisePosTime;
    float noise[3],fight[3];
    /* Combat movement: strafe side (-1/0/1) and when to re-decide, crouch and
     * prone (drop-shot) windows, the engagement the drop roll was made for,
     * and a short pre-fire at the corner where the target vanished. */
    int moveDir,moveNext,crouchUntil,dropUntil,dropNext,dropRolled,wasSeen,cornerFireUntil;
    float mantleYaw,mantleRise;
    struct {int from,to,until;} blocked[16];
    unsigned blockedCursor;
    float goal[3],radius,lastKnown[3],lastPosition[3],stuckPosition[3];
    unsigned short path[PATH_CAP];
    unsigned random;
} bot_t;
static bot_t bots[MAX_CLIENTS];
static cvar_t *fov,*closeDistance,*difficulty,*hearing,*cover,*recoil,*turnSpeed,*viewModel,*viewLog;
typedef struct {
    int minAimResponse,maxAimResponse,reactionTime,minFireTime,maxFireTime,adsAllowed;
    int adsDelayFireTime,adsDelayFireTimeScoped,minCrouchTime,maxCrouchTime,diveDelay;
    float yawSpeed,yawSpeedAds,pitchSpeed,pitchSpeedAds,minInaccuracy,maxInaccuracy;
    float strafeChance,diveChance,cornerFireChance;
} bot_difficulty_t;
static bot_difficulty_t botDifficulties[4];
static int botDifficultiesReady,botDifficultyRetryTime;
static const char *botDifficultyNames[]={"recruit","regular","hardened","veteran",NULL};

/* The mounted mp/botdifficultytable.csv has a property in column 0 and the
 * four named difficulty values in columns 1..4. The 3.19 common_mp_reload copy
 * names the non-automatic fire delay minNonAutoFireDelay/maxNonAutoFireDelay
 * and has no crouch rows; the 1.1.1.13 copy calls the same rows
 * minFireTime/maxFireTime and adds minCrouchTime/maxCrouchTime. Read either
 * spelling and treat the crouch timers as optional. Copy validated values:
 * archive tables are retired on zone transitions. Never silently substitute
 * hand-tuned ranges if this exact-build asset is unavailable. */
static const char *difficulty_cell(const codol_engine_table_t *table,const char *key,int tier)
{
    int row;
    for(row=0;row<table->rowCount;++row)
        if(table->values[row*table->columnCount] && !strcmp(table->values[row*table->columnCount],key))
            return table->values[row*table->columnCount+tier+1];
    return NULL;
}
static int difficulty_int(const codol_engine_table_t *table,const char *key,int tier,int low,int high,int *out)
{
    const char *cell=difficulty_cell(table,key,tier);char *end;long value;
    if(!cell || !*cell)return 0;
    value=strtol(cell,&end,10);
    if(*end || value<low || value>high)return 0;
    *out=(int)value;return 1;
}
static int difficulty_int_alias(const codol_engine_table_t *table,const char *key,const char *alias,int tier,int low,int high,int *out)
{
    return difficulty_int(table,key,tier,low,high,out) ||
           difficulty_int(table,alias,tier,low,high,out);
}
static int difficulty_float(const codol_engine_table_t *table,const char *key,int tier,float low,float high,float *out)
{
    const char *cell=difficulty_cell(table,key,tier);char *end;float value;
    if(!cell || !*cell)return 0;
    value=strtof(cell,&end);
    if(*end || !isfinite(value) || value<low || value>high)return 0;
    *out=value;return 1;
}
static int load_difficulties(void)
{
    const codol_engine_table_t *table=NULL;bot_difficulty_t parsed[4];int tier;
    if(CODOL_LoadEngineStringTable("mp/botdifficultytable.csv",&table)!=1 ||
       !table || table->columnCount!=5 || table->rowCount<40 || !table->values)return 0;
    for(tier=0;tier<4;++tier){
        bot_difficulty_t *p=&parsed[tier];
        if(!difficulty_int(table,"minAimResponse",tier,0,5000,&p->minAimResponse) ||
           !difficulty_int(table,"maxAimResponse",tier,0,5000,&p->maxAimResponse) ||
           !difficulty_int(table,"reactionTime",tier,0,5000,&p->reactionTime) ||
           !difficulty_int_alias(table,"minFireTime","minNonAutoFireDelay",tier,1,5000,&p->minFireTime) ||
           !difficulty_int_alias(table,"maxFireTime","maxNonAutoFireDelay",tier,1,5000,&p->maxFireTime) ||
           !difficulty_int(table,"adsAllowed",tier,0,1,&p->adsAllowed) ||
           !difficulty_float(table,"yawSpeed",tier,0.1f,20,&p->yawSpeed) ||
           !difficulty_float(table,"yawSpeedAds",tier,0.1f,20,&p->yawSpeedAds) ||
           !difficulty_float(table,"pitchSpeed",tier,0.1f,20,&p->pitchSpeed) ||
           !difficulty_float(table,"pitchSpeedAds",tier,0.1f,20,&p->pitchSpeedAds) ||
           !difficulty_float(table,"minInaccuracy",tier,0,30,&p->minInaccuracy) ||
           !difficulty_float(table,"maxInaccuracy",tier,0,30,&p->maxInaccuracy) ||
           !difficulty_int(table,"adsDelayFireTime",tier,0,10000,&p->adsDelayFireTime) ||
           !difficulty_int(table,"adsDelayFireTimeScoped",tier,0,10000,&p->adsDelayFireTimeScoped) ||
           p->maxAimResponse<p->minAimResponse || p->maxFireTime<p->minFireTime || p->maxInaccuracy<p->minInaccuracy)
            return 0;
        /* Combat movement rows: a missing or bad cell turns that behaviour off
         * (0) for the tier rather than pausing every bot. */
        if(!difficulty_float(table,"strafeChance",tier,0,1,&p->strafeChance) ||
           !difficulty_float(table,"diveChance",tier,0,1,&p->diveChance) ||
           !difficulty_float(table,"cornerFireChance",tier,0,1,&p->cornerFireChance) ||
           !difficulty_int(table,"diveDelay",tier,0,60000,&p->diveDelay)){
            Com_PrintWarning(CON_CHANNEL_AI,"CoDOL bot difficulty: %s has no usable strafe/dive/corner rows; combat movement off for it\n",botDifficultyNames[tier]);
            p->strafeChance=p->diveChance=p->cornerFireChance=0;p->diveDelay=0;
        }
        /* The 3.19 table has no crouch timers; 0 keeps crouching out of the
         * movement decisions without turning off the rows it does define. */
        if(!difficulty_int(table,"minCrouchTime",tier,0,30000,&p->minCrouchTime) ||
           !difficulty_int(table,"maxCrouchTime",tier,0,30000,&p->maxCrouchTime) ||
           p->maxCrouchTime<p->minCrouchTime)
            p->minCrouchTime=p->maxCrouchTime=0;
    }
    memcpy(botDifficulties,parsed,sizeof(parsed));botDifficultiesReady=1;
    Com_Printf(CON_CHANNEL_AI,"CoDOL bot difficulty: loaded recruit/regular/hardened/veteran from mounted mp/botdifficultytable.csv\n");
    for(tier=0;tier<4;++tier)
        Com_Printf(CON_CHANNEL_AI,"CoDOL bot difficulty: %s inaccuracy %.2f-%.2f aim %d-%d ms reaction %d fire %d-%d ads delay %d/%d\n",
            botDifficultyNames[tier],parsed[tier].minInaccuracy,parsed[tier].maxInaccuracy,parsed[tier].minAimResponse,parsed[tier].maxAimResponse,
            parsed[tier].reactionTime,parsed[tier].minFireTime,parsed[tier].maxFireTime,parsed[tier].adsDelayFireTime,parsed[tier].adsDelayFireTimeScoped);
    for(tier=0;tier<4;++tier)
        Com_Printf(CON_CHANNEL_AI,"CoDOL bot difficulty: %s strafe %.2f drop %.2f (delay %d) corner fire %.2f crouch %d-%d ms\n",
            botDifficultyNames[tier],parsed[tier].strafeChance,parsed[tier].diveChance,parsed[tier].diveDelay,parsed[tier].cornerFireChance,
            parsed[tier].minCrouchTime,parsed[tier].maxCrouchTime);
    return 1;
}
static const bot_difficulty_t *bot_difficulty(void)
{
    int tier;
    if(!difficulty)return NULL;
    if(!botDifficultiesReady && svs.time>=botDifficultyRetryTime){
        botDifficultyRetryTime=svs.time+5000;
        if(!load_difficulties())Com_PrintWarning(CON_CHANNEL_AI,"CoDOL bot difficulty: exact table unavailable or invalid; bots paused\n");
    }
    if(!botDifficultiesReady)return NULL;
    tier=difficulty->integer;
    if(tier<0 || tier>=4)return NULL;
    return &botDifficulties[tier];
}
static float dist2(const float *a,const float *b)
{float x=a[0]-b[0],y=a[1]-b[1],z=a[2]-b[2];return x*x+y*y+z*z;}
static int random_range(bot_t *b,int low,int high)
{unsigned n;b->random=b->random*1664525u+1013904223u;n=b->random;if(high<low)high=low;return low+(int)(n%(unsigned)(high-low+1));}
static float angle180(float v){v=fmodf(v+180.0f,360.0f);if(v<0)v+=360;return v-180;}
static void eye(const gentity_t *ent,float *out)
{
    if(ent->client){memcpy(out,ent->client->ps.origin,12);out[2]+=ent->client->ps.viewHeightCurrent;}
    else{memcpy(out,ent->r.currentOrigin,12);out[2]+=ent->r.maxs[2]*0.5f;}
}
static int visible(const gentity_t *bot,const gentity_t *target,float *point)
{
    trace_t tr;float start[3];eye(bot,start);eye(target,point);
    if(target->client)point[2]-=target->client->ps.viewHeightCurrent*0.25f;
    G_LocationalTrace(&tr,start,point,bot->s.number,0x2806831,NULL);
    return !tr.startsolid && (tr.fraction>=1.0f || (tr.hitType==TRACE_HITTYPE_ENTITY && tr.hitId==target->s.number));
}
/* A lunge needs the body in reach, not just the head in sight: visible() aims at the target's eye, which a player
 * climbing over a wall shows above it, and bots lunged and knifed through the wall (2026-11-16). No lunge at a
 * target that is mantling or more than a step above or below, and only along a clear chest-to-chest line. */
static int melee_reachable(const gentity_t *bot,const gentity_t *target)
{
    trace_t tr;float start[3],end[3],dz;
    if(!target||!target->client)return 0;
    if(target->client->ps.pm_flags&0x4)return 0;           /* C1 PMF_MANTLE */
    dz=target->client->ps.origin[2]-bot->client->ps.origin[2];
    if(dz>32.0f||dz<-32.0f)return 0;
    memcpy(start,bot->client->ps.origin,12);start[2]+=40.0f;
    memcpy(end,target->client->ps.origin,12);end[2]+=40.0f;
    G_LocationalTrace(&tr,start,end,bot->s.number,0x2806831,NULL);
    return !tr.startsolid && (tr.fraction>=1.0f || (tr.hitType==TRACE_HITTYPE_ENTITY && tr.hitId==target->s.number));
}
static int enemy_valid(const gentity_t *self,const gentity_t *target)
{
    int team=self->client->sess.cs.team;
    return target!=self && target->r.inuse && target->client && target->health>0 &&
        target->client->sess.sessionState==SESS_STATE_PLAYING && target->client->sess.cs.team!=TEAM_SPECTATOR &&
        (!team || target->client->sess.cs.team!=team);
}
/* Scripted air/equipment target: no client, but a live entity with health. */
static int air_valid(const gentity_t *target)
{
    return target && target->r.inuse && target->health>0;
}
static void clear_enemy(bot_t *b)
{b->enemy=-1;b->enemyGeneration=0;b->scriptEnemy=0;b->scriptAir=0;b->lastSeen=0;b->acquired=0;b->reactionEnd=0;b->aimEnd=0;}
/* Who fired, sampled once per server time for every player: a drop of the held
 * weapon's clip on the same weapon is a shot (works for humans and bots alike,
 * no button or event layout needed). */
static struct {int weapon,clip,fired;} sense[MAX_CLIENTS];
static int senseTime=-1;
static void sense_update(int now)
{
    int i,clip;const gentity_t *ent;
    if(now==senseTime)return;
    senseTime=now;
    for(i=0;i<level.maxclients && i<MAX_CLIENTS;++i){
        ent=&g_entities[i];
        if(!ent->r.inuse||!ent->client||ent->health<=0||ent->client->sess.sessionState!=SESS_STATE_PLAYING){sense[i].weapon=-1;continue;}
        clip=-1;
        if(ent->client->ps.weapon>0&&ent->client->ps.weapon<BG_GetNumWeapons())CODOL_WeaponStateClipAmmo(&ent->client->ps,ent->client->ps.weapon,0,&clip);
        if(sense[i].weapon==(int)ent->client->ps.weapon && clip>=0 && clip<sense[i].clip)sense[i].fired=now;
        sense[i].weapon=(int)ent->client->ps.weapon;sense[i].clip=clip;
    }
}
static float hearing_scale(void){return (0.7f+0.1f*(float)difficulty->integer)*hearing->value;}
/* Line of sight between two players' eyes (walls only; players do not block). */
static int open_between(const gentity_t *a,const gentity_t *c)
{
    trace_t tr;float start[3],end[3];
    eye(a,start);eye(c,end);
    G_LocationalTrace(&tr,start,end,a->s.number,0x2806831,NULL);
    return !tr.startsolid && (tr.fraction>=1.0f || (tr.hitType==TRACE_HITTYPE_ENTITY && tr.hitId==c->s.number));
}
/* Footstep and gunfire hearing (radii in units, scaled by difficulty and
 * sv_botHearing). Gunfire 1500 (through walls too, but only a rough spot).
 * Footsteps (2026-11-26, user: bots tracked players through several walls
 * from footsteps): sprinting 400, running 250 in the open; behind a wall only
 * 160 / 100, i.e. right behind it; walking, ADS, crouching, prone and still
 * make no footstep noise; never through a floor. The bot gets the source
 * position with an error that grows with distance (much larger through a
 * wall), reacts after its reaction time, turns to look and, when it has
 * nothing better to do, goes to check. Unsuppressed gunfire up to 3000 away
 * is remembered as a fight to roam toward. Hearing never selects a target:
 * shooting still needs sight (acquire). */
static void hear(bot_t *b,const gentity_t *self,int now,const bot_difficulty_t *profile)
{
    int i,best=-1,bestShot=0,bestOpen=1,shot,open;float scale,bestScore=1,radius,d,dz,speed,vh,score;const gentity_t *ent;const float *v;
    if(now<b->hearNext)return;
    b->hearNext=now+100;
    scale=hearing_scale();if(scale<=0)return;
    for(i=0;i<level.maxclients && i<MAX_CLIENTS;++i){
        ent=&g_entities[i];
        if(!enemy_valid(self,ent))continue;
        d=sqrtf(dist2(ent->client->ps.origin,self->client->ps.origin));
        dz=fabsf(ent->client->ps.origin[2]-self->client->ps.origin[2]);
        v=ent->client->ps.velocity;speed=sqrtf(v[0]*v[0]+v[1]*v[1]);vh=ent->client->ps.viewHeightCurrent;
        shot=sense[i].fired && now-sense[i].fired<600;open=1;
        if(shot){
            radius=1500*scale;if(dz>160)radius*=0.5f;
            if(d<3000*scale && (!b->fightTime || now-b->fightTime>1000 || dist2(ent->client->ps.origin,b->fight)<512*512)){
                memcpy(b->fight,ent->client->ps.origin,12);b->fightTime=now;
            }
        } else {
            /* Walking (ADS speed), crouched or prone: silent. */
            if(vh<50||dz>72)radius=0;
            else if(speed>220)radius=400;
            else if(speed>150)radius=250;
            else radius=0;
            radius*=scale;
            if(radius>0 && d<radius && !open_between(self,ent)){open=0;radius*=0.4f;}
        }
        if(radius<=0||d>=radius)continue;
        if(shot && d<radius*0.5f)open=open_between(self,ent);
        else if(shot)open=0;
        score=d/radius;
        if(score<bestScore){bestScore=score;best=i;bestShot=shot;bestOpen=open;}
    }
    if(best<0)return;
    ent=&g_entities[best];
    /* The source position is taken once per noise (and at most every 1.5 s
     * after), not every 100 ms: re-reading it each tick tracked a player
     * through walls, which read as a wallhack (2026-11-18 live). */
    if(!b->noiseTime || now-b->noiseTime>1500 || b->noiseEnemy!=best){b->noiseReact=now+profile->reactionTime;b->noisePosTime=0;}
    if(b->noisePosTime && now-b->noisePosTime<1500){b->noiseTime=now;return;}
    b->noisePosTime=now;
    {
        /* Behind a wall (or gunfire far off) the bot only knows roughly where. */
        float err=bestOpen?24+bestScore*96:(bestShot?160+bestScore*320:96+bestScore*96),a=random_range(b,0,359)*PI/180;
        b->noise[0]=ent->client->ps.origin[0]+cosf(a)*err;b->noise[1]=ent->client->ps.origin[1]+sinf(a)*err;
        b->noise[2]=ent->client->ps.origin[2];
    }
    b->noiseTime=now;b->noiseEnemy=best;
}
/* Shot by someone it cannot see: turn on whoever has a line of fire to the bot,
 * preferring one that just fired, after the reaction time plus a turn penalty. */
static void hit_reaction(bot_t *b,gentity_t *self,int now,const bot_difficulty_t *profile)
{
    int i,best=-1,health=self->health;float bestScore=1e30f,point[3],score;gentity_t *target;
    if(health>=b->lastHealth || (b->enemy>=0 && now-b->lastSeen<500) || b->scriptEnemy){b->lastHealth=health;return;}
    b->lastHealth=health;
    for(i=0;i<level.maxclients && i<MAX_CLIENTS;++i){
        target=&g_entities[i];
        if(!enemy_valid(self,target)||!visible(self,target,point))continue;
        score=dist2(self->client->ps.origin,point);
        if(sense[i].fired && now-sense[i].fired<700)score*=0.1f;
        if(score<bestScore){bestScore=score;best=i;}
    }
    if(best<0)return;
    target=&g_entities[best];
    b->enemy=best;b->enemyGeneration=target->useCount;b->acquired=now;b->lastSeen=now;
    b->reactionEnd=now+profile->reactionTime+250;
    b->aimEnd=now+random_range(b,profile->minAimResponse,profile->maxAimResponse);
    b->errScale=3;b->errNext=0;b->burstEnd=0;b->onTargetSince=0;
    eye(target,b->lastKnown);b->lastKnown[2]-=target->client->ps.viewHeightCurrent*0.25f;
    b->pathNext=0;
}
static int acquire(bot_t *b,gentity_t *self,int now,const bot_difficulty_t *profile)
{
    /* View cone half-angles recruit..veteran (BO2 easy..top tier: 65 / 85 /
     * 100 / 160 degrees). sv_botFov > 0 overrides with a full cone angle. */
    static const float coneHalf[4]={65,85,100,160};
    int i,best=-1,checkedEnemy=-1,tier=difficulty->integer;float bestDistance=1e30f,bestScore=1e30f,point[3],dx,dy,heading,distance,half,off,score;
    gentity_t *target;
    if(b->enemy>=0){
        target=&g_entities[b->enemy];
        if(target->useCount!=b->enemyGeneration || (!enemy_valid(self,target) && !(b->scriptAir && air_valid(target))))clear_enemy(b);
        else {
            checkedEnemy=b->enemy;
            if(visible(self,target,point)){
                /* Back in sight after more than 700 ms behind cover: react
                 * again (2026-11-26, user: a remembered enemy was shot the
                 * moment it reappeared, as if tracked through the walls). */
                if(now-b->lastSeen>700){
                    b->reactionEnd=now+profile->reactionTime;b->onTargetSince=0;b->burstEnd=0;
                    if(b->errScale<2)b->errScale=2;
                    b->errNext=0;
                }
                memcpy(b->lastKnown,point,12);b->lastSeen=now;best=b->enemy;bestDistance=dist2(self->client->ps.origin,point);
            }
            else if(now-b->lastSeen>10000)clear_enemy(b); /* T5 threat memory. */
        }
    }
    /* BO2 keeps its target while it stays in sight; a visible current enemy
     * is not swapped for another one. */
    (void)bestDistance;
    if(b->scriptEnemy || best>=0)return best>=0;
    /* Nor is one that ducked out of sight under 700 ms ago: swapping targets
     * every time a line of sight flickered whipped the view back and forth. */
    if(b->enemy>=0 && now-b->lastSeen<700)return 0;
    half=fov->value>0?fov->value*0.5f:(tier>=0&&tier<4?coneHalf[tier]:65);
    /* T5 filters team/alive first, then FOV and actual sight before threat
     * selection. There is no knowledge of enemies behind walls. Of the ones in
     * view, BO2 takes the one nearest the crosshair, anyone inside 55 units
     * first (and inside 55 the cone is never narrower than 45 degrees). */
    for(i=0;i<level.maxclients;++i){
        /* This command already traced the current enemy, whether visible or
         * occluded. No VM callback or simulation step occurs during acquire. */
        if(i==checkedEnemy)continue;
        target=&g_entities[i];if(!enemy_valid(self,target))continue;
        dx=target->client->ps.origin[0]-self->client->ps.origin[0];dy=target->client->ps.origin[1]-self->client->ps.origin[1];
        heading=atan2f(dy,dx)*180/PI;
        off=fabsf(angle180(heading-self->client->ps.viewangles[1]));
        distance=dx*dx+dy*dy;
        if(off>(distance<55*55?fmaxf(half,45):half))continue;
        if(!visible(self,target,point))continue;
        score=off-(distance<55*55?1000:0);
        if(score<bestScore){best=i;bestScore=score;}
    }
    if(best>=0 && best!=b->enemy){
        b->enemy=best;b->enemyGeneration=g_entities[best].useCount;b->acquired=now;b->lastSeen=now;
        b->reactionEnd=now+profile->reactionTime;
        b->aimEnd=now+random_range(b,profile->minAimResponse,profile->maxAimResponse);
        b->errScale=3;b->errNext=0;b->burstEnd=0;b->onTargetSince=0;
        eye(&g_entities[best],b->lastKnown);b->lastKnown[2]-=g_entities[best].client->ps.viewHeightCurrent*0.25f;
        b->pathNext=0;
    }
    /* True only for the final selected enemy actually seen in this command.
     * Its exact tested aim point is now in lastKnown; memory alone is false. */
    return best>=0;
}
/* T5 clears stalled paths after two seconds and its path subsystem removes
 * disconnected links. The CSV graph has no T5 dynamic pathnode object: keep
 * a bounded per-bot exclusion cache instead of retrying the identical edge. */
static int allow_edge(int from,int to,void *context)
{
    bot_t *b=context;int i;
    for(i=0;i<16;++i)if(b->blocked[i].until>svs.time &&
        b->blocked[i].from==from && b->blocked[i].to==to)return 0;
    return 1;
}
static void block_edge(bot_t *b,int from,int to,int now)
{
    unsigned slot=b->blockedCursor++%16;
    b->blocked[slot].from=from;b->blocked[slot].to=to;b->blocked[slot].until=now+5000;
}
/* The node to join the graph at: a clearly reachable node within 256, chosen
 * by distance to it plus its straight-line distance to the goal, so a bot
 * that re-plans mid-run joins ahead of itself instead of turning back to the
 * nearest node behind it (the chase re-plan every second did exactly that). */
static int nearest_reachable(bot_t *b,const gentity_t *self,const float *goal)
{
    int i,best=-1;float bestScore=1e30f,start[3],end[3],d,score;trace_t tr;const float *point;
    memcpy(start,self->client->ps.origin,12);start[2]+=24;
    for(i=0;i<CODOL_BotNavCount();++i){
        point=CODOL_BotNavPoint(i);d=dist2(point,self->client->ps.origin);
        if(d>=256*256 || !allow_edge(-1,i,b))continue;
        score=sqrtf(d)+(goal?sqrtf(dist2(point,goal)):0);
        if(score>=bestScore)continue;
        memcpy(end,point,12);end[2]+=24;
        G_LocationalTrace(&tr,start,end,self->s.number,0x2814011,NULL);
        if(tr.startsolid||tr.fraction<1)continue;
        bestScore=score;best=i;
    }
    return best;
}
static int bot_active(int slot,const gentity_t *self)
{
    const gentity_t *ent=&g_entities[slot];
    return ent!=self && bots[slot].enabled && bots[slot].alive && ent->r.inuse && ent->client && ent->health>0 &&
        ent->client->sess.sessionState==SESS_STATE_PLAYING;
}
/* Goal reservation: a roaming destination another live bot already holds
 * (or one within 160 units of it) is not picked again while it is held. */
static int node_claimed(int node,const gentity_t *self)
{
    int i;const float *p=CODOL_BotNavPoint(node);
    if(!p)return 1;
    for(i=0;i<MAX_CLIENTS;++i){
        if(!bot_active(i,self))continue;
        if(bots[i].goalNode==node)return 1;
        if(bots[i].goalNode>=0 && bots[i].pathIndex<bots[i].pathLength && dist2(p,CODOL_BotNavPoint(bots[i].goalNode))<160*160)return 1;
    }
    return 0;
}
/* Roaming: toward gunfire heard in the last 6 s (a spot near the fight, not
 * on it, so several bots converge from different sides), else a random node
 * that is not claimed, preferring ones 512..2500 away over a random trip
 * across the whole map. */
static int pick_roam_goal(bot_t *b,const gentity_t *self,int now)
{
    int i,n=CODOL_BotNavCount(),to=0,fallback=-1;float d;
    if(b->fightTime && now-b->fightTime<6000 && dist2(b->fight,self->client->ps.origin)>384*384){
        float p[3],a=random_range(b,0,359)*PI/180,r=(float)random_range(b,128,384);
        p[0]=b->fight[0]+cosf(a)*r;p[1]=b->fight[1]+sinf(a)*r;p[2]=b->fight[2];
        to=CODOL_BotNavNearest(p);if(to>=0)return to;
    }
    if(difficulty){
        float spGoal[3];
        if(R1XO_BotSpatialPickGoal(self->client->ps.origin,difficulty->integer,b->random,spGoal)){
            to=CODOL_BotNavNearest(spGoal);
            if(to>=0 && !node_claimed(to,self))return to;
        }
    }
    for(i=0;i<16 && n>0;++i){
        to=random_range(b,0,n-1);if(node_claimed(to,self))continue;
        d=dist2(CODOL_BotNavPoint(to),self->client->ps.origin);
        if(d>512*512 && d<2500*2500)return to;
        if(d>256*256 && fallback<0)fallback=to;
    }
    return fallback>=0?fallback:to;
}
/* Separation steering: push away from every living player (any team) inside
 * a 48-unit ring; the 2D vector is blended into the movement direction. */
static int separation(const gentity_t *self,float *out)
{
    int i,n=0;float d,dx,dy,w;const gentity_t *ent;
    out[0]=out[1]=0;
    for(i=0;i<level.maxclients;++i){
        ent=&g_entities[i];
        if(ent==self||!ent->r.inuse||!ent->client||ent->health<=0||ent->client->sess.sessionState!=SESS_STATE_PLAYING)continue;
        dx=self->client->ps.origin[0]-ent->client->ps.origin[0];dy=self->client->ps.origin[1]-ent->client->ps.origin[1];
        if(fabsf(self->client->ps.origin[2]-ent->client->ps.origin[2])>72)continue;
        d=sqrtf(dx*dx+dy*dy);if(d>48)continue;
        if(d<1){dx=(float)((i+self->s.number)&1?1:-1);dy=(float)((i&2)?1:-1);d=1.4142f;}
        w=(48-d)/48;out[0]+=dx/d*w;out[1]+=dy/d*w;++n;
    }
    return n;
}
static void route(bot_t *b,const gentity_t *self,int now)
{
    int from,to;const float *p;
    if(now<b->pathNext)return;
    b->pathNext=now+1000;
    if(b->scriptGoal)to=CODOL_BotNavNearest(b->goal);
    else if(b->retreatKind && b->retreatNode>=0)to=b->retreatNode;
    else if(b->enemy>=0)to=CODOL_BotNavNearest(b->lastKnown);
    /* A heard enemy is checked out once the bot has reacted to it. */
    else if(b->noiseTime && now-b->noiseTime<4000 && now>=b->noiseReact &&
            dist2(b->noise,self->client->ps.origin)>96*96)to=CODOL_BotNavNearest(b->noise);
    else if(b->pathLength>0 && b->goalNode>=0 && b->goalNode<CODOL_BotNavCount() && dist2(self->client->ps.origin,CODOL_BotNavPoint(b->goalNode))>64*64)to=b->goalNode;
    else to=pick_roam_goal(b,self,now);
    /* A failed roaming route must choose a new destination on the next
     * refresh. Keeping an unreachable goal with an empty path leaves the
     * bot idle forever, before movement's stuck detector can run.
     * A periodic goal refresh must not send a moving bot back to its nearest
     * graph node. Retain progress while this route still reaches that goal. */
    if(to==b->goalNode && b->pathIndex<b->pathLength)return;
    b->pathLength=0;b->pathIndex=0;
    from=nearest_reachable(b,self,to>=0?CODOL_BotNavPoint(to):NULL);
    if(from<0){if(b->scriptGoal){b->scriptGoal=0;b->pendingNotify=2;}return;}
    p=CODOL_BotNavPoint(from);if(dist2(p,self->client->ps.origin)>256*256)return;
    b->goalNode=to;b->pathLength=CODOL_BotNavRouteFiltered(from,to,b->path,PATH_CAP,allow_edge,b);
    if(!b->pathLength && b->scriptGoal){b->scriptGoal=0;b->pendingNotify=2;}
}
static void angles_to(const playerState_t *ps,const float *point,float *yaw,float *pitch)
{
    float delta[3];int i;
    for(i=0;i<3;++i)delta[i]=point[i]-ps->origin[i];
    delta[2]-=ps->viewHeightCurrent;
    *yaw=atan2f(delta[1],delta[0])*180/PI;
    *pitch=-atan2f(delta[2],sqrtf(delta[0]*delta[0]+delta[1]*delta[1]))*180/PI;
}
static float random_unit(bot_t *b){return random_range(b,0,65535)/65535.0f;}
/* Human-like aim error from the table's minInaccuracy/maxInaccuracy (degrees).
 * Every 250-600 ms a new goal offset is drawn at a random direction with a
 * magnitude inside that range (vertical error at 60%, as players hold height
 * better than lead); the current offset slides toward it, so the crosshair
 * wanders instead of jumping. errScale (3 on a fresh target) settles to 1
 * with a 600 ms time constant, so the first shots after spotting someone
 * are the worst ones. A target moving faster than a walk widens the error. */
static void update_aim_error(bot_t *b,const gentity_t *target,int now,float dt,const bot_difficulty_t *profile)
{
    float speed,magnitude,direction,follow;static const float zeroVel[3]={0,0,0};const float *v=target->client?target->client->ps.velocity:zeroVel;
    if(b->errScale<1)b->errScale=1;
    b->errScale=1+(b->errScale-1)*expf(-dt/0.6f);
    if(now>=b->errNext){
        speed=sqrtf(v[0]*v[0]+v[1]*v[1]);
        magnitude=profile->minInaccuracy+(profile->maxInaccuracy-profile->minInaccuracy)*random_unit(b);
        if(speed>150)magnitude*=1+fminf(speed-150,150)/300;
        direction=random_unit(b)*2*PI;
        b->errGoalYaw=cosf(direction)*magnitude;b->errGoalPitch=sinf(direction)*magnitude*0.6f;
        b->errNext=now+random_range(b,450,900);   /* was 250..600: the wander read as stutter */
    }
    follow=fminf(1,dt*2.5f);
    b->errYaw+=(b->errGoalYaw-b->errYaw)*follow;b->errPitch+=(b->errGoalPitch-b->errPitch)*follow;
}
/* Turn speed multiplier per tier (recruit..veteran), as BO2 scales its
 * bot yaw speed 1 / 1.2 / 1.4 / 2 from easy to its top tier. */
static const float botTurnScale[4]={1.0f,1.2f,1.4f,2.0f};
/* Share of its own recoil a bot pulls against (recruit..veteran). BO2 bots
 * correct none; ours correct a little more per tier so a veteran's long
 * spray is not hopeless. */
static const float botRecoilComp[4]={0.40f,0.55f,0.70f,0.85f};   /* 2026-11-21: was 0/.25/.45/.65, bots sprayed into the sky */
/* The bot's own view: where it is steering (steer*), not where recoil has
 * pushed it. Resynced from the real view when something else moved it (spawn,
 * a script setting angles, a mantle or ladder facing the code forces). */
static void steer_sync(bot_t *b,const playerState_t *ps)
{
    float vy=ps->viewangles[1],vp=ps->viewangles[0];
    if(!b->steerInit || fabsf(angle180(vy-b->sentYaw))>2 || fabsf(angle180(vp-b->sentPitch))>2){
        b->steerYaw=vy-b->kickYaw;b->steerPitch=vp-b->kickPitch;
        if(b->steerInit)b->resyncs++;
        b->smYaw=b->steerYaw;b->smPitch=b->steerPitch;
        b->yawRateLim=b->pitchRateLim=0;b->steerInit=1;
    }
}
/* View recoil. The C1/3.19 client kicks its own view in BG_WeaponFireRecoil,
 * so a bot (no client) fired with none at all. Each shot adds the weapon's
 * view-kick velocity (pitch up by PitchMin..Max, yaw YawMin..Max, deg/s),
 * integrated in 5 ms steps, pulled back to centre at the weapon's
 * ViewKickCenterSpeed, clamped to +-10 degrees (BO2 Bot_KickAngles). */
static void recoil_update(bot_t *b,const playerState_t *ps,float dt)
{
    int clip=-1,shots=0,k;const struct WeaponDef *def=NULL;float center=1200,t;
    if(ps->weapon>0&&ps->weapon<BG_GetNumWeapons()){def=BG_GetWeaponDef(ps->weapon);CODOL_WeaponStateClipAmmo(ps,ps->weapon,0,&clip);}
    if(def && b->kickWeapon==(int)ps->weapon && clip>=0 && clip<b->kickClip)shots=b->kickClip-clip;
    b->kickWeapon=(int)ps->weapon;b->kickClip=clip;
    /* 2026-11-21: recoil no longer moves the networked view. A player's view
     * kick is client-side in this engine (other players never see it on the
     * model), while the bot's kicked its head left/right at random on every
     * shot, which read as constant jitter. Sustained fire now costs accuracy
     * instead: each shot widens the aim error (errScale +0.2 x sv_botRecoil,
     * up to 3.5 x), which drifts smoothly and decays in 0.6 s. */
    if(shots){b->errScale=fminf(3.5f,fmaxf(b->errScale,1)+0.2f*shots*recoil->value);}
    b->kickYaw=b->kickPitch=b->kickVelYaw=b->kickVelPitch=0;
    return;
    if(def){
        int ads=ps->fWeaponPosFrac>=0.5f;
        float pmin=ads?def->fAdsViewKickPitchMin:def->fHipViewKickPitchMin,pmax=ads?def->fAdsViewKickPitchMax:def->fHipViewKickPitchMax;
        float ymin=ads?def->fAdsViewKickYawMin:def->fHipViewKickYawMin,ymax=ads?def->fAdsViewKickYawMax:def->fHipViewKickYawMax;
        center=ads?def->fAdsViewKickCenterSpeed:def->fHipViewKickCenterSpeed;
        if(!isfinite(center)||center<=0)center=1200;
        for(k=0;k<shots && k<4;++k){
            float u=random_unit(b),w=random_unit(b);
            if(isfinite(pmin)&&isfinite(pmax))b->kickVelPitch-=(pmin+(pmax-pmin)*u)*recoil->value;
            if(isfinite(ymin)&&isfinite(ymax))b->kickVelYaw+=(ymin+(ymax-ymin)*w)*recoil->value;
        }
    }
    for(t=dt;t>0;t-=0.005f){
        float s=fminf(t,0.005f),len,pull;
        b->kickPitch+=b->kickVelPitch*s;b->kickYaw+=b->kickVelYaw*s;
        /* Velocity dies off quickly; the offset then walks back to centre. */
        b->kickVelPitch*=expf(-s*12);b->kickVelYaw*=expf(-s*12);
        len=sqrtf(b->kickPitch*b->kickPitch+b->kickYaw*b->kickYaw);
        if(len>10){b->kickPitch*=10/len;b->kickYaw*=10/len;len=10;}
        if(len>0){pull=fminf(len,center*0.01f*s)/len;b->kickPitch-=b->kickPitch*pull;b->kickYaw-=b->kickYaw*pull;}
    }
}
/* Turning. History (2026-11-21, all live-judged by the user):
 *  - BO2 gamepad model (low-pass, ~20%/frame, 260/90 deg/s caps, ramp from 0): "really really poor", too slow;
 *  - faster variant (35%/frame, 360 cap x tier 1..2, ramp 3600): "always jittery", "snapping is faster";
 *  - so back to the model the user found fine on 2026-11-18: each command the
 *    view closes the share of the gap the exact difficulty table gives
 *    (yawSpeed/pitchSpeed per second, ADS columns in ADS), times
 *    sv_botTurnSpeed, with one cap against snaps: 300 deg/s yaw / 180 pitch at
 *    the hip, 180 / 120 in ADS. No ramp. `smooth` (route/heard looks only)
 *    low-passes the target, which otherwise jumps from node to node; an enemy
 *    target is followed directly. Recoil is added after steering, minus the
 *    share the bot pulls against. */
/* ---- The view controller (2026-11-21 redesign) ----------------------------
 * One place moves a bot's view, once per command, from the state saved at the
 * start of that command (view_begin), so several look requests in one command
 * cannot stack and a command with none coasts to a stop instead of freezing.
 * The motion is a critically damped spring (smooth-damp): the turn SPEED is
 * continuous, so a new look target, however far away, starts the head moving
 * gradually and lands it without overshoot. That removes by construction what
 * read as jitter and snapping in the per-frame-fraction models (their speed
 * jumped whenever the target did), while a 90 degree turn still takes about
 * 2.5 x the smooth time (0.55 / 0.40 / 0.30 / 0.22 s recruit..veteran).
 * Looks along the route are calmer (1.8 x) than a turn onto an enemy. */
static const float botSmoothTime[4]={0.24f,0.19f,0.15f,0.12f};
static const float botMaxTurn[4]={240,270,300,330};          /* deg/s at the hip; ADS 60%. Sim: peaks stay at or under ~300 */
static const float botLead[4]={0.3f,0.6f,0.8f,1.0f};         /* share of the spring's lag on a moving target it leads away */
static float bot_smooth_time(void)
{
    int tier=difficulty->integer;float s=turnSpeed->value>0?turnSpeed->value:1;
    return (tier>=0&&tier<4?botSmoothTime[tier]:0.16f)/s;
}
static float smooth_damp_angle(float current,float target,float *velocity,float smoothTime,float maxSpeed,float dt)
{
    float omega,x,e,change,limit,temp,out,goal,original;
    if(smoothTime<0.02f)smoothTime=0.02f;
    omega=2/smoothTime;x=omega*dt;e=1/(1+x+0.48f*x*x+0.235f*x*x*x);
    original=current+angle180(target-current);          /* the target, unwrapped next to current */
    change=current-original;limit=maxSpeed*smoothTime;
    if(change>limit)change=limit; else if(change<-limit)change=-limit;
    goal=current-change;
    temp=(*velocity+omega*change)*dt;
    *velocity=(*velocity-omega*temp)*e;
    out=goal+(change+temp)*e;
    /* Never past the target. */
    if((original-current>0)==(out>original)){out=original;*velocity=0;}
    return out;
}
static void view_write(bot_t *b,const playerState_t *ps,codol_usercmd_t *cmd,int tag)
{
    int tier=difficulty->integer;float comp=tier>=0&&tier<4?botRecoilComp[tier]:0,outYaw,outPitch;
    if(b->steerPitch>85)b->steerPitch=85; else if(b->steerPitch<-85)b->steerPitch=-85;
    outYaw=b->steerYaw+b->kickYaw*(1-comp);outPitch=b->steerPitch+b->kickPitch*(1-comp);
    b->sentYaw=outYaw;b->sentPitch=outPitch;b->lookTag=tag;
    cmd->angles[0]=(unsigned short)ANGLE2SHORT(outPitch-ps->delta_angles[0]);
    cmd->angles[1]=(unsigned short)ANGLE2SHORT(outYaw-ps->delta_angles[1]);
}
static void view_step(bot_t *b,const playerState_t *ps,codol_usercmd_t *cmd,float yaw,float pitch,float dt,float smoothTime,int tag)
{
    int tier=difficulty->integer,ads=ps->fWeaponPosFrac>=0.5f;
    float s=turnSpeed->value>0?turnSpeed->value:1,maxSpeed=(tier>=0&&tier<4?botMaxTurn[tier]:400)*s*(ads?0.6f:1);
    if(dt<=0)dt=0.05f;
    if(dt>0.1f)dt=0.1f;
    b->velYaw=b->prevVelYaw;b->velPitch=b->prevVelPitch;
    b->steerYaw=angle180(smooth_damp_angle(b->prevYaw,yaw,&b->velYaw,smoothTime,maxSpeed,dt));
    b->steerPitch=smooth_damp_angle(b->prevPitch,pitch,&b->velPitch,smoothTime,maxSpeed*0.6f,dt);
    view_write(b,ps,cmd,tag);
}
/* Start of a command: adopt the real view if something else moved it, save
 * the state every look request of this command starts from, and coast. */
static void view_begin(bot_t *b,const playerState_t *ps,codol_usercmd_t *cmd,float dt)
{
    int resyncs=b->resyncs;
    steer_sync(b,ps);
    if(resyncs!=b->resyncs||!b->viewInit){b->velYaw=b->velPitch=0;b->viewInit=1;}
    b->prevYaw=b->steerYaw;b->prevPitch=b->steerPitch;b->prevVelYaw=b->velYaw;b->prevVelPitch=b->velPitch;
    if(viewModel->integer)view_step(b,ps,cmd,b->prevYaw,b->prevPitch,dt,bot_smooth_time(),'I');
    else view_write(b,ps,cmd,'I');
}
/* A look request. kind: 0 = combat aim, 1 = a heard enemy, 2 = along the
 * route. sv_botViewModel 0 keeps the older per-frame-fraction model (below)
 * for comparison. */
static void aim_angles(bot_t *b,const playerState_t *ps,codol_usercmd_t *cmd,float yaw,float pitch,float dt,const bot_difficulty_t *profile,int smooth)
{
    int tier=difficulty->integer,ads=ps->fWeaponPosFrac>=0.5f;
    float comp=tier>=0&&tier<4?botRecoilComp[tier]:0,scale=turnSpeed->value>0?turnSpeed->value:1;
    float ey,ep,sy,sp,capY,capP,outYaw,outPitch,f;
    (void)botTurnScale;
    if(dt<=0)dt=0.05f;
    if(viewModel->integer){
        view_step(b,ps,cmd,yaw,pitch,dt,bot_smooth_time()*(smooth==2?1.8f:smooth==1?1.3f:1),smooth==2?'R':smooth==1?'H':'A');
        return;
    }
    b->steerYaw=b->prevYaw;b->steerPitch=b->prevPitch;b->lookTag=smooth==2?'R':smooth==1?'H':'A';
    if(smooth){
        f=1-powf(0.66f,dt/0.05f);
        b->smYaw=angle180(b->smYaw+angle180(yaw-b->smYaw)*f);b->smPitch+=angle180(pitch-b->smPitch)*f;
        yaw=b->smYaw;pitch=b->smPitch;
    } else {b->smYaw=b->steerYaw;b->smPitch=b->steerPitch;}
    ey=angle180(yaw-b->steerYaw);ep=angle180(pitch-b->steerPitch);
    sy=ey*fminf(1,(ads?profile->yawSpeedAds:profile->yawSpeed)*scale*dt);
    sp=ep*fminf(1,(ads?profile->pitchSpeedAds:profile->pitchSpeed)*scale*dt);
    capY=(ads?180.0f:300.0f)*scale*dt;capP=(ads?120.0f:180.0f)*scale*dt;
    if(fabsf(sy)>capY)sy=sy>0?capY:-capY;
    if(fabsf(sp)>capP)sp=sp>0?capP:-capP;
    b->steerYaw=angle180(b->steerYaw+sy);b->steerPitch+=sp;
    if(b->steerPitch>85)b->steerPitch=85; else if(b->steerPitch<-85)b->steerPitch=-85;
    outYaw=b->steerYaw+b->kickYaw*(1-comp);outPitch=b->steerPitch+b->kickPitch*(1-comp);
    b->sentYaw=outYaw;b->sentPitch=outPitch;
    cmd->angles[0]=(unsigned short)ANGLE2SHORT(outPitch-ps->delta_angles[0]);
    cmd->angles[1]=(unsigned short)ANGLE2SHORT(outYaw-ps->delta_angles[1]);
}
/* Look at a point: kind 1 = a heard enemy, 2 = along the route. A route look
 * keeps the head near level (half the slope, at most 12 degrees): players run
 * with a level view, and nodding at each path node read as jitter. */
static void aim(bot_t *b,const playerState_t *ps,codol_usercmd_t *cmd,const float *point,float dt,const bot_difficulty_t *profile,int kind)
{
    float yaw,pitch;angles_to(ps,point,&yaw,&pitch);
    if(kind==2){pitch*=0.5f;if(pitch>12)pitch=12; else if(pitch<-12)pitch=-12;}
    aim_angles(b,ps,cmd,yaw,pitch,dt,profile,kind);
}
/* T5 Path_UpdateLookahead: advance the steering point along the path as far
 * as a player-bounds trace stays clear, so corners are never cut through
 * geometry and a node passed slightly off-line still counts as reached. */
static int clear_to(const gentity_t *self,const float *point)
{
    trace_t tr;static const float mins[3]={-15,-15,18},maxs[3]={15,15,48};float end[3];
    memcpy(end,point,12);
    if(fabsf(end[2]-self->client->ps.origin[2])>40)return 0;
    end[2]=self->client->ps.origin[2];
    G_TraceCapsule(&tr,self->client->ps.origin,mins,maxs,end,self->s.number,0x2814011);
    return !tr.startsolid && tr.fraction>=1;
}
/* Ground at 1/3 and 2/3 of the straight line to point: within 40 units below
 * the line, so a shortcut never steps off a ledge or across a gap. */
static int floor_along(const gentity_t *self,const float *point)
{
    static const float mins[3]={-8,-8,0},maxs[3]={8,8,8};
    const float *o=self->client->ps.origin;float start[3],end[3],t;int k;trace_t tr;
    for(k=1;k<=2;++k){
        t=k/3.0f;
        start[0]=end[0]=o[0]+(point[0]-o[0])*t;start[1]=end[1]=o[1]+(point[1]-o[1])*t;
        start[2]=o[2]+(point[2]-o[2])*t+18;end[2]=start[2]-58;
        G_TraceCapsule(&tr,start,mins,maxs,end,self->s.number,0x2814011);
        if(tr.startsolid||tr.fraction>=1)return 0;
    }
    return 1;
}
static void advance_path(bot_t *b,const gentity_t *self)
{
    const float *point;float dx,dy;int i,limit;
    while(b->pathIndex<b->pathLength){
        point=CODOL_BotNavPoint(b->path[b->pathIndex]);
        dx=point[0]-self->client->ps.origin[0];dy=point[1]-self->client->ps.origin[1];
        if(dx*dx+dy*dy>24*24 || fabsf(point[2]-self->client->ps.origin[2])>48)break;
        ++b->pathIndex;
    }
    /* Lookahead: skip up to four stand nodes within 512 units when the straight
     * line is clear and has floor under it, so bots run the line a player runs
     * instead of touching every node (two nodes without the floor test made
     * the zig-zag seen in killcams; the floor test keeps them off ledges). */
    limit=b->pathIndex+4;
    for(i=b->pathIndex+1;i<b->pathLength && i<=limit;++i){
        const float *p=CODOL_BotNavPoint(b->path[i]);
        if(CODOL_BotNavStance(b->path[i])!=CODOL_BOT_STAND || CODOL_BotNavStance(b->path[i-1])!=CODOL_BOT_STAND)break;
        if(dist2(p,self->client->ps.origin)>512*512)break;
        if(!clear_to(self,p) || !floor_along(self,p))break;
        b->pathIndex=i;
    }
}
static int sees_from(const gentity_t *self,const float *spot,const float *target);
/* A heard enemy the bot has reacted to in the last 2.5 s: where to look, but
 * only when that spot is in plain view. Behind a wall the bot looks along its
 * route toward the noise instead (through the doorway, not the wall). */
static int heard_point(bot_t *b,const gentity_t *self,int now,float *out)
{
    if(!b->noiseTime || now-b->noiseTime>=2500 || now<b->noiseReact){b->heardLook=0;b->heardLookNext=0;return 0;}
    memcpy(out,b->noise,12);out[2]+=self->client->ps.viewHeightCurrent;
    /* The sight test is re-run every 300 ms (500 once it holds), not every
     * command: a spot on the edge of a wall flipped the look between the
     * noise and the route frame by frame. */
    if(now>=b->heardLookNext){
        b->heardLook=sees_from(self,self->client->ps.origin,out);
        b->heardLookNext=now+(b->heardLook?500:300);
    }
    return b->heardLook;
}
/* Where to look while moving with no enemy: a path point about 192..640 units
 * ahead (so the view leads round corners like a player's), at eye height. */
static void look_ahead_point(const bot_t *b,const gentity_t *self,float *out)
{
    int i;const float *p=CODOL_BotNavPoint(b->path[b->pathIndex]);
    for(i=b->pathIndex;i<b->pathLength;++i){
        const float *q=CODOL_BotNavPoint(b->path[i]);
        if(dist2(q,self->client->ps.origin)>640*640)break;
        p=q;
        if(dist2(q,self->client->ps.origin)>192*192)break;
    }
    out[0]=p[0];out[1]=p[1];out[2]=p[2]+self->client->ps.viewHeightCurrent;
}
static int in_solid(const gentity_t *self)
{
    trace_t tr;static const float mins[3]={-15,-15,0},maxs[3]={15,15,60};
    G_TraceCapsule(&tr,self->client->ps.origin,mins,maxs,self->client->ps.origin,self->s.number,0x2814011);
    return tr.startsolid!=0;
}
/* C1 PM_CheckMantle (codol_pmove_c1_mantle.c:188) run as a bot probe along
 * the intended move yaw: a MANTLE-flagged surface within 35 units, the
 * facing within 60 degrees of its inward normal, and a 30x30x30 clear ledge
 * at +60/+40/+20 whose floor is walkable with 50 units of standing room.
 * Returns the yaw the pmove needs the view to face and the ledge rise. */
static int mantle_probe(const gentity_t *self,float yawDeg,float *faceYaw,float *rise)
{
    static const float heights[3]={60,40,20};
    static const float tmins[3]={-0.1f,-0.1f,0},tmaxs[3]={0.1f,0.1f,70},mins[3]={-15,-15,0};
    float maxs[3]={15,15,30};
    const float *org=self->client->ps.origin;
    float yaw=yawDeg*PI/180,fx=cosf(yaw),fy=sinf(yaw),start[3],end[3],dir[2],len,dot,ledge[3];trace_t tr;int i;
    start[0]=org[0]-fx*14.9f;start[1]=org[1]-fy*14.9f;start[2]=org[2];
    end[0]=org[0]+fx*34.9f;end[1]=org[1]+fy*34.9f;end[2]=org[2];
    G_TraceCapsule(&tr,start,tmins,tmaxs,end,self->s.number,0x1000000);
    if(tr.startsolid||tr.allsolid||tr.fraction>=1||!((unsigned)tr.sflags&0x6000000u))return 0;
    dir[0]=-tr.normal[0];dir[1]=-tr.normal[1];len=sqrtf(dir[0]*dir[0]+dir[1]*dir[1]);
    if(len<=0.0001f)return 0;
    dir[0]/=len;dir[1]/=len;
    dot=fx*dir[0]+fy*dir[1];if(dot<-1)dot=-1;if(dot>1)dot=1;
    if(acosf(dot)*180/PI>60)return 0;
    for(i=0;i<3;++i){
        start[0]=org[0];start[1]=org[1];start[2]=org[2]+heights[i];
        end[0]=start[0]+dir[0]*16;end[1]=start[1]+dir[1]*16;end[2]=start[2];
        G_TraceCapsule(&tr,start,mins,maxs,end,self->s.number,0x2814011);
        if(tr.startsolid||tr.fraction<1)continue;
        memcpy(start,end,12);end[2]=org[2]+18;
        G_TraceCapsule(&tr,start,mins,maxs,end,self->s.number,0x2814011);
        if(tr.startsolid||tr.fraction>=1||!tr.walkable)continue;
        ledge[0]=end[0];ledge[1]=end[1];ledge[2]=start[2]+tr.fraction*(end[2]-start[2]);
        maxs[2]=50;G_TraceCapsule(&tr,ledge,mins,maxs,ledge,self->s.number,0x2814011);maxs[2]=30;
        if(tr.startsolid)continue;
        *faceYaw=atan2f(dir[1],dir[0])*180/PI;*rise=ledge[2]-org[2];return 1;
    }
    return 0;
}
/* Forward blocked above step height (18): player box z 19..60 along the
 * move direction for 24 units. */
static int blocked_ahead(const gentity_t *self,float mx,float my)
{
    trace_t tr;static const float mins[3]={-15,-15,19},maxs[3]={15,15,60};float end[3];
    end[0]=self->client->ps.origin[0]+mx*24;end[1]=self->client->ps.origin[1]+my*24;end[2]=self->client->ps.origin[2];
    G_TraceCapsule(&tr,self->client->ps.origin,mins,maxs,end,self->s.number,0x2814011);
    return tr.startsolid||tr.fraction<1;
}
/* Start a mantle attempt: for 700 ms face the ledge, hold forward and JUMP.
 * C1 PM_CheckMantle is level-sensitive on JUMP (no press edge) and runs on
 * the ground and in the air, so the first frame jumps (PM_CheckJump edge)
 * if the ground probe misses and the held button lets the airborne probe
 * catch a higher ledge. */
static int try_mantle(bot_t *b,gentity_t *self,int now,float mx,float my)
{
    float face,rise;
    if(now<b->mantleNext || (self->client->ps.pm_flags&12) || (mx==0&&my==0))return 0;
    b->mantleNext=now+250;
    if(!blocked_ahead(self,mx,my) || !mantle_probe(self,atan2f(my,mx)*180/PI,&face,&rise))return 0;
    b->mantleUntil=now+700;b->mantleStart=now;b->mantleYaw=face;b->mantleRise=rise;b->mantleAttempts++;b->lastJump=now;
    b->mantleNext=now+2000;
    if(CODOL_TRACE_VERBOSE())
    Com_Printf(CON_CHANNEL_AI,"CoDOL bot: %d mantle attempt at (%.0f %.0f %.0f) height %.0f yaw %.0f pmf 0x%x mantle 0x%x\n",
        self->s.number,self->client->ps.origin[0],self->client->ps.origin[1],self->client->ps.origin[2],rise,face,
        self->client->ps.pm_flags,self->client->ps.mantleState.flags);
    return 1;
}
static void mantle_drive(bot_t *b,gentity_t *self,codol_usercmd_t *cmd,int now)
{
    const playerState_t *ps=&self->client->ps;
    if(!b->mantleUntil)return;
    if(ps->pm_flags&4){
        b->mantleOk++;b->mantleUntil=0;b->mantleNext=now+800;
        if(CODOL_TRACE_VERBOSE())
        Com_Printf(CON_CHANNEL_AI,"CoDOL bot: %d mantle at (%.0f %.0f %.0f) height %.0f -> ok after %d ms pmf 0x%x mantle 0x%x\n",
            self->s.number,ps->origin[0],ps->origin[1],ps->origin[2],b->mantleRise,now-b->mantleStart,ps->pm_flags,ps->mantleState.flags);
        return;
    }
    if(now>=b->mantleUntil){
        b->mantleUntil=0;
        if(CODOL_TRACE_VERBOSE())
        Com_Printf(CON_CHANNEL_AI,"CoDOL bot: %d mantle at (%.0f %.0f %.0f) height %.0f -> fail pmf 0x%x mantle 0x%x\n",
            self->s.number,ps->origin[0],ps->origin[1],ps->origin[2],b->mantleRise,ps->pm_flags,ps->mantleState.flags);
        return;
    }
    cmd->angles[0]=(unsigned short)ANGLE2SHORT(0-ps->delta_angles[0]);
    cmd->angles[1]=(unsigned short)ANGLE2SHORT(b->mantleYaw-ps->delta_angles[1]);
    cmd->direction=1;cmd->buttons=(cmd->buttons&~(unsigned)(SPRINT|CROUCH|PRONE))|JUMP;
}
static void stuck_escalate(bot_t *b,gentity_t *self,int now,int departure,float mx,float my)
{
    const char *action;
    b->stuckCount++;
    /* Nudge, repath and regoal all failed without a single unit of movement:
     * the player is wedged (spawned in solid, or on unwalkable collision).
     * Script owns the consequence (bot_wedged -> respawn); no teleport here. */
    if(b->stuckLevel==2 && dist2(self->client->ps.origin,b->stuckPosition)<2*2){
        Com_Printf(CON_CHANNEL_AI,"CoDOL bot: wedged %d '%s' at %.0f %.0f %.0f pmf 0x%x solid %d; notifying bot_wedged\n",
            self->s.number,svs.clients[self->s.number].name,self->client->ps.origin[0],self->client->ps.origin[1],self->client->ps.origin[2],
            self->client->ps.pm_flags,in_solid(self));
        b->pendingNotify=3;b->stuckLevel=0;b->pathLength=0;b->pathIndex=0;b->goalNode=-1;b->stuckSince=now;return;
    }
    if(b->stuckLevel==0){
        /* A mantle-height obstacle in the way is climbed before nudging. */
        b->mantleNext=0;
        if(try_mantle(b,self,now,mx,my))action="mantle";
        else {b->nudgeUntil=now+700;b->nudgeSide=random_range(b,0,1);action="nudge";}
    }
    else if(b->stuckLevel==1){
        if(b->pathIndex<b->pathLength)block_edge(b,departure,b->path[b->pathIndex],now);
        b->pathLength=0;b->pathIndex=0;b->pathNext=now;action="repath";
    } else {
        if(b->pathIndex<b->pathLength)block_edge(b,departure,b->path[b->pathIndex],now);
        if(b->scriptGoal){b->scriptGoal=0;b->pendingNotify=2;}
        b->pathLength=0;b->pathIndex=0;b->goalNode=-1;b->pathNext=now;b->nudgeUntil=now+500;b->nudgeSide=random_range(b,0,1);action="regoal";
    }
    if(CODOL_TRACE_VERBOSE())
    Com_Printf(CON_CHANNEL_AI,"CoDOL bot: stuck %d '%s' at %.0f %.0f %.0f level %d action %s goal %d path %d/%d (count %d)\n",
        self->s.number,svs.clients[self->s.number].name,self->client->ps.origin[0],self->client->ps.origin[1],self->client->ps.origin[2],
        b->stuckLevel,action,b->goalNode,b->pathIndex,b->pathLength,b->stuckCount);
    if(b->stuckLevel<2)b->stuckLevel++; else b->stuckLevel=0;
    memcpy(b->stuckPosition,self->client->ps.origin,12);b->stuckLogged=now;
    b->stuckSince=now;memcpy(b->lastPosition,self->client->ps.origin,12);
}
static void crowd_check(bot_t *b,gentity_t *self,int now)
{
    int i,n=0;const gentity_t *ent;
    for(i=0;i<level.maxclients;++i){
        ent=&g_entities[i];
        if(ent==self||!ent->r.inuse||!ent->client||ent->health<=0||ent->client->sess.sessionState!=SESS_STATE_PLAYING)continue;
        if(dist2(ent->client->ps.origin,self->client->ps.origin)<40*40)++n;
    }
    if(n<2){b->crowdSince=0;return;}
    if(!b->crowdSince)b->crowdSince=now;
    if(now-b->crowdSince>2000 && now-b->crowdLogged>2000){
        b->crowdLogged=now;b->crowdCount++;
        if(CODOL_TRACE_VERBOSE())
        Com_Printf(CON_CHANNEL_AI,"CoDOL bot: crowd %d '%s' at %.0f %.0f %.0f others %d for %d ms goal %d enemy %d (count %d)\n",
            self->s.number,svs.clients[self->s.number].name,self->client->ps.origin[0],self->client->ps.origin[1],self->client->ps.origin[2],
            n,now-b->crowdSince,b->goalNode,b->enemy,b->crowdCount);
    }
}
/* Fighting a visible enemy, from the table's strafeChance / diveChance /
 * minCrouchTime..maxCrouchTime / diveDelay:
 * - every 400..1100 ms the bot re-decides: with strafeChance it strafes
 *   (usually reversing, sometimes keeping its side), else it stands, and
 *   half of those times crouches for a crouch time;
 * - once per engagement, with diveChance, it drops prone for a crouch time
 *   (a drop-shot; diveDelay apart), unless the weapon refuses prone;
 * - a strafe step that would hit a wall or step off a ledge (64 units out)
 *   flips side, or stands if both sides are bad;
 * - closer than 160 it also backs off; separation still applies after. */
/* Line of sight from a standing spot (at this bot's eye height) to a point:
 * a strafe step that breaks it would be ducking behind cover mid-fight. */
static int sees_from(const gentity_t *self,const float *spot,const float *target)
{
    trace_t tr;float start[3];
    memcpy(start,spot,12);start[2]+=self->client->ps.viewHeightCurrent;
    G_LocationalTrace(&tr,start,target,self->s.number,0x2806831,NULL);
    return !tr.startsolid && (tr.fraction>=1.0f || tr.hitType==TRACE_HITTYPE_ENTITY);
}
/* Movement keys plus exact analog amounts (codol_usercmd.h CODOL_BotSetAnalogMove). The bits alone meant +-127 on
 * each axis: a bot could walk straight or at 45 degrees, and steering toward anything in between alternated straight
 * and diagonal command by command, a 3-14 unit zigzag on the server's path (2026-11-26). The larger axis is full
 * speed, like a key; the bits stay for the animation and "moving" checks. */
static void bot_move(codol_usercmd_t *cmd,int client,float forward,float right)
{
    float m=fabsf(forward)>fabsf(right)?fabsf(forward):fabsf(right);
    if(m<1e-4f)return;
    forward/=m;right/=m;
    if(fabsf(forward)>0.05f)cmd->direction|=forward>0?1:2;
    if(fabsf(right)>0.05f)cmd->direction|=right>0?4:8;
    CODOL_BotSetAnalogMove(client,cmd->serverTime,forward*127.0f,right*127.0f);
}

static void combat_move(bot_t *b,gentity_t *self,codol_usercmd_t *cmd,int now,const bot_difficulty_t *profile)
{
    const playerState_t *ps=&self->client->ps;
    float tx=b->lastKnown[0]-ps->origin[0],ty=b->lastKnown[1]-ps->origin[1],len=sqrtf(tx*tx+ty*ty),sx,sy,mx=0,my=0,yaw,forward,right,probe[3];
    int k;
    if(len<1)len=1;
    tx/=len;ty/=len;sx=-ty;sy=tx;
    if(b->dropRolled!=b->acquired){
        b->dropRolled=b->acquired;
        if(now>=b->dropNext && profile->diveChance>0 && random_unit(b)<profile->diveChance &&
           !CODOL_WeaponBlocksProneC1((unsigned)ps->weapon)){
            b->dropUntil=now+random_range(b,profile->minCrouchTime,profile->maxCrouchTime);
            b->dropNext=now+profile->diveDelay;b->moveDir=0;
        }
    }
    if(now<b->dropUntil){cmd->buttons=(cmd->buttons&~(unsigned)(CROUCH|SPRINT))|PRONE;return;}
    if(now>=b->moveNext){
        /* 2026-11-18 live: 400..1100 ms with 65% reversals read as constant
         * peeking against slow semi-automatics; slower and steadier now. */
        b->moveNext=now+random_range(b,800,1600);
        if(profile->strafeChance>0 && random_unit(b)<profile->strafeChance){
            if(!b->moveDir)b->moveDir=random_range(b,0,1)?1:-1;
            else if(random_unit(b)<0.4f)b->moveDir=-b->moveDir;
        } else {
            b->moveDir=0;
            if(profile->maxCrouchTime>0 && now>=b->crouchUntil+500 && random_unit(b)<0.5f)
                b->crouchUntil=now+random_range(b,profile->minCrouchTime,profile->maxCrouchTime);
        }
    }
    if(now<b->crouchUntil)cmd->buttons=(cmd->buttons&~(unsigned)(PRONE|SPRINT))|CROUCH;
    for(k=0;k<2 && b->moveDir;++k){
        probe[0]=ps->origin[0]+sx*b->moveDir*64;probe[1]=ps->origin[1]+sy*b->moveDir*64;probe[2]=ps->origin[2];
        if(clear_to(self,probe) && floor_along(self,probe) && sees_from(self,probe,b->lastKnown))break;
        b->moveDir=k?0:-b->moveDir;
    }
    if(b->moveDir){mx+=sx*b->moveDir;my+=sy*b->moveDir;}
    if(len<160){mx-=tx*0.7f;my-=ty*0.7f;}
    if(mx==0&&my==0)return;
    yaw=(SHORT2ANGLE(cmd->angles[1])+ps->delta_angles[1])*PI/180;
    forward=cosf(yaw)*mx+sinf(yaw)*my;right=sinf(yaw)*mx-cosf(yaw)*my;
    bot_move(cmd,self->s.number,forward,right);
}
/* Cover and flee. The bot weighs three things about the enemy it just saw:
 * how squarely that enemy faces it, how empty its own clip is, and how hurt it
 * is. score = facing - ammo - health: above 0.25 it runs for a node the enemy
 * cannot see (flee); between -0.25 and 0.25 it takes low cover, a node the
 * enemy sees at standing eye height but not at crouching eye height, ducks
 * there (reloading) and stands to shoot in short peeks; below that it simply
 * fights where it is. Recruit never retreats. sv_botCover 0 turns it off.
 * Behaviour modelled on BO2's bot_update_cover (see
 * D:\cod-mods-workspace\bo2_vs_r1server_bot_ai.md); code written from scratch. */
#define STAND_EYE 58.0f
#define CROUCH_EYE 38.0f
static int exposed(const gentity_t *enemy,const float *eyeFrom,const float *point,float height)
{
    trace_t tr;float end[3];
    memcpy(end,point,12);end[2]+=height;
    G_LocationalTrace(&tr,eyeFrom,end,enemy->s.number,0x2806831,NULL);
    return !tr.startsolid && tr.fraction>=1.0f;
}
/* Cosine of the angle between where the enemy looks and the line to this bot. */
static float facing_dot(const gentity_t *enemy,const gentity_t *self)
{
    const playerState_t *e;float from[3],to[3],d[3],len,yaw,pitch;
    if(!enemy->client)return 1.0f;   /* vehicles have no viewcone: never sprint at them */
    e=&enemy->client->ps;yaw=e->viewangles[1]*PI/180;pitch=e->viewangles[0]*PI/180;
    eye(enemy,from);eye(self,to);
    d[0]=to[0]-from[0];d[1]=to[1]-from[1];d[2]=to[2]-from[2];
    len=sqrtf(d[0]*d[0]+d[1]*d[1]+d[2]*d[2]);if(len<1)return 1;
    return (cosf(pitch)*cosf(yaw)*d[0]+cosf(pitch)*sinf(yaw)*d[1]-sinf(pitch)*d[2])/len;
}
static float ammo_fraction(const playerState_t *ps)
{
    int clip=-1;const struct WeaponDef *def;
    if(ps->weapon<=0||ps->weapon>=BG_GetNumWeapons())return 1;
    def=BG_GetWeaponDef(ps->weapon);CODOL_WeaponStateClipAmmo(ps,ps->weapon,0,&clip);
    if(!def||def->iClipSize<=0||clip<0)return 1;
    return clip>=def->iClipSize?1.0f:(float)clip/(float)def->iClipSize;
}
static float health_fraction(const gentity_t *self)
{
    int max=self->maxHealth>0?self->maxHealth:100;
    float f=(float)self->health/(float)max;
    return f<0?0:f>1?1:f;
}
static int retreat_route_ok(bot_t *b,const gentity_t *self,int to)
{
    unsigned short path[96];int from=nearest_reachable(b,self,CODOL_BotNavPoint(to)),n;
    if(from<0)return 0;
    n=CODOL_BotNavRouteFiltered(from,to,path,96,allow_edge,b);
    return n>0 && n<=40;
}
/* kind 1: 256..1024 away, hidden from the enemy at both eye heights, not
 * toward the enemy. kind 2: 64..384 away, a standing peek line to the enemy
 * but no line at crouching height, near the fight; crouch-cover nodes win.
 * The eight best by that ranking are traced and route-checked, nearest first. */
static int pick_retreat_node(bot_t *b,const gentity_t *self,const gentity_t *enemy,int kind)
{
    struct {int node;float score;} c[8];
    int n=0,i,j,count=CODOL_BotNavCount(),routed=0;
    float eyeE[3],dEnemy,minD=kind==1?256.0f:64.0f,maxD=kind==1?1024.0f:384.0f,maxDz=kind==1?256.0f:64.0f;
    const float *o=self->client->ps.origin,*e=enemy->client->ps.origin;
    eye(enemy,eyeE);dEnemy=sqrtf(dist2(o,e));
    for(i=0;i<count;++i){
        const float *p=CODOL_BotNavPoint(i);float d=sqrtf(dist2(p,o)),de,score;
        if(d<minD||d>maxD||fabsf(p[2]-o[2])>maxDz)continue;
        de=sqrtf(dist2(p,e));
        if(kind==1?de<dEnemy*0.8f:(de<150.0f||de>dEnemy*1.3f+64.0f))continue;
        score=d-(kind==2&&CODOL_BotNavStance(i)==CODOL_BOT_CROUCH?150.0f:0.0f)
               -(difficulty?R1XO_BotSpatialHoldBonus(p,difficulty->integer):0.0f);
        if(n==8&&score>=c[7].score)continue;
        j=n<8?n++:7;
        while(j>0&&c[j-1].score>score){c[j]=c[j-1];--j;}
        c[j].node=i;c[j].score=score;
    }
    for(i=0;i<n&&routed<4;++i){
        const float *p=CODOL_BotNavPoint(c[i].node);
        if(node_claimed(c[i].node,self))continue;
        if(kind==1){if(exposed(enemy,eyeE,p,STAND_EYE)||exposed(enemy,eyeE,p,CROUCH_EYE))continue;}
        else if(!exposed(enemy,eyeE,p,STAND_EYE)||exposed(enemy,eyeE,p,CROUCH_EYE))continue;
        ++routed;
        if(retreat_route_ok(b,self,c[i].node))return c[i].node;
    }
    return -1;
}
static void retreat_clear(bot_t *b,int now,int cooldown)
{
    b->retreatKind=0;b->retreatNode=-1;b->retreatArrived=0;b->fleeing=0;b->retreatCool=now+cooldown;b->pathNext=0;
}
static void retreat_think(bot_t *b,gentity_t *self,int now)
{
    const gentity_t *enemy;float dot,score;int kind,node;
    if(!cover->integer || difficulty->integer<1 || b->scriptGoal){if(b->retreatKind)retreat_clear(b,now,0);return;}
    if(b->retreatKind){
        const float *rp=b->retreatNode>=0?CODOL_BotNavPoint(b->retreatNode):NULL;
        if(!rp || now>=b->retreatUntil){retreat_clear(b,now,4000);return;}
        if(!b->retreatArrived){float dx=rp[0]-self->client->ps.origin[0],dy=rp[1]-self->client->ps.origin[1];
            if(dx*dx+dy*dy<48*48)b->retreatArrived=now;}
        if(b->retreatKind==1){
            /* Out of sight for a moment, or healed and reloaded: back to the fight. */
            if((b->retreatArrived && now-b->retreatArrived>2500) ||
               (health_fraction(self)>=0.75f && ammo_fraction(&self->client->ps)>=0.5f))retreat_clear(b,now,4000);
        } else if(b->enemy<0 || now-b->lastSeen>3000)retreat_clear(b,now,2500);
        return;
    }
    if(now<b->retreatCool || now<b->retreatNext)return;
    b->retreatNext=now+500;
    if(b->enemy<0 || b->scriptEnemy || now-b->lastSeen>1000)return;
    enemy=&g_entities[b->enemy];
    if(!enemy->client)return;
    dot=facing_dot(enemy,self);
    if(dot<0.8f)return;
    score=dot-ammo_fraction(&self->client->ps)-health_fraction(self);
    if(score>0.25f)kind=1; else if(score>-0.25f)kind=2; else return;
    node=pick_retreat_node(b,self,enemy,kind);
    if(node<0){b->retreatNext=now+1500;return;}
    b->retreatKind=kind;b->retreatNode=node;b->retreatUntil=now+(kind==1?7000:8000);
    b->retreatArrived=0;b->coverPhase=1;b->coverPhaseEnd=0;b->pathNext=0;
    if(CODOL_TRACE_VERBOSE())
        Com_Printf(CON_CHANNEL_AI,"CoDOL bot: %d %s to node %d (facing %.2f score %.2f hp %d)\n",
            self->s.number,kind==1?"flee":"cover",node,dot,score,self->health);
}
/* At the retreat node. Flee: crouch, reload, wait out the heal. Cover: ducked
 * for 0.5-1.1 s (no shooting, reload), standing to shoot for 1-1.8 s. */
static void retreat_hold(bot_t *b,gentity_t *self,codol_usercmd_t *cmd,int now)
{
    const playerState_t *ps=&self->client->ps;int clip=-1;const struct WeaponDef *def=NULL;
    if(!b->retreatArrived)b->retreatArrived=now;
    if(ps->weapon>0&&ps->weapon<BG_GetNumWeapons()){def=BG_GetWeaponDef(ps->weapon);CODOL_WeaponStateClipAmmo(ps,ps->weapon,0,&clip);}
    if(b->retreatKind==2 && now>=b->coverPhaseEnd){
        b->coverPhase=!b->coverPhase;
        b->coverPhaseEnd=now+(b->coverPhase?random_range(b,1000,1800):random_range(b,500,1100));
    }
    if(b->retreatKind==1 || !b->coverPhase){
        cmd->buttons=(cmd->buttons&~(unsigned)(SPRINT|PRONE))|CROUCH;
        if(b->retreatKind==2)cmd->buttons&=~(unsigned)(FIRE|ADS|ADS_TRIGGER|MELEE);
        if(def && clip>=0 && def->iClipSize>0 && clip<def->iClipSize && !CODOL_WeaponStateIsReloading(ps) && !CODOL_WeaponStateIsSwitching(ps))
            cmd->buttons|=RELOAD;
    }
}
/* How far a gun is worth firing (2026-11-26, user: bots used shotguns as
 * snipers). From the weapon's own minimum-damage range (3.19 data: shotguns
 * 313..500, SMGs 1250..1500, pistols 1000..1500, rifles 1500..3000):
 * shotguns 1.1x it (at most 600: the pellets spread past it anyway), SMGs
 * 1.6x, pistols 1.4x; rifles, MGs and snipers have no limit. */
static float weapon_reach(const struct WeaponDef *w)
{
    float r;
    if(!w)return 1e9f;
    r=w->fMinDamageRange;
    switch(w->weapClass){
    case WEAPCLASS_SPREAD:if(r<=1||r>=10000)r=450;return fminf(r*1.1f,600);
    case WEAPCLASS_SMG:if(r<=1||r>=10000)r=1400;return r*1.6f;
    case WEAPCLASS_PISTOL:if(r<=1||r>=10000)r=1200;return r*1.4f;
    default:return 1e9f;
    }
}
/* A gun the bot may pick itself: a bullet weapon in a primary or alt-mode
 * slot of a rifle..pistol class (never equipment, streaks or knives). */
static int bot_gun(unsigned weapon)
{
    const struct WeaponDef *w;
    if(!weapon||weapon>=(unsigned)BG_GetNumWeapons())return 0;
    w=BG_GetWeaponDef(weapon);
    return w && w->weapType==WEAPTYPE_BULLET &&
        (w->inventoryType==WEAPINVENTORY_PRIMARY||w->inventoryType==WEAPINVENTORY_ALTMODE) &&
        (w->weapClass==WEAPCLASS_RIFLE||w->weapClass==WEAPCLASS_MG||w->weapClass==WEAPCLASS_SMG||
         w->weapClass==WEAPCLASS_SPREAD||w->weapClass==WEAPCLASS_PISTOL);
}
/* Weapon choice for an enemy at range (0 = no fight: the life's first gun).
 * Switches only from a bot-pickable gun to an owned primary with ammo in the
 * clip, only when no script switch is pending, at most every 2.5 s:
 * - the held gun cannot reach: the owned gun that can, longest reach first;
 * - a scoped gun with the enemy inside 250: an unscoped gun that reaches. */
static void choose_weapon(bot_t *b,int slot,const playerState_t *ps,float range,int now)
{
    unsigned cur=(unsigned)ps->weapon,i,best=0,pending=g_botai[slot].weapon;
    const struct WeaponDef *w;float bestReach=0,reach;int clip,scoped;
    /* A scripted air/vehicle target keeps the launcher the script selected. */
    if(b->scriptAir)return;
    if(now<b->switchNext||!bot_gun(cur)||CODOL_WeaponStateIsSwitching(ps)||CODOL_WeaponStateIsReloading(ps))return;
    if(pending && pending!=cur && pending<(unsigned)BG_GetNumWeapons() && CODOL_WeaponBitsOwned(ps,pending))return;
    if(range<=0){
        /* Fight over: back to the gun this life started with. */
        if(b->mainWeapon && b->mainWeapon!=cur && bot_gun(b->mainWeapon) && CODOL_WeaponBitsOwned(ps,b->mainWeapon)){
            clip=-1;CODOL_WeaponStateClipAmmo(ps,b->mainWeapon,0,&clip);
            if(clip>0){g_botai[slot].weapon=b->mainWeapon;b->switchNext=now+2500;}
        }
        return;
    }
    scoped=CODOL_WeaponScopeOverlayC1(cur)!=0;
    if(range<=weapon_reach(BG_GetWeaponDef(cur)) && !(scoped && range<250))return;
    for(i=1;i<(unsigned)BG_GetNumWeapons();++i){
        if(i==cur||!CODOL_WeaponBitsOwned(ps,i)||!bot_gun(i))continue;
        w=BG_GetWeaponDef(i);
        if(w->inventoryType!=WEAPINVENTORY_PRIMARY)continue;
        clip=-1;CODOL_WeaponStateClipAmmo(ps,i,0,&clip);if(clip<=0)continue;
        reach=weapon_reach(w);if(range>reach)continue;
        if(scoped && CODOL_WeaponScopeOverlayC1(i))continue;
        if(range<250 && scoped)reach=-reach;   /* close: shortest-reach (handiest) gun */
        if(!best||reach>bestReach){best=i;bestReach=reach;}
    }
    b->switchNext=now+(best?2500:1000);
    if(best){
        g_botai[slot].weapon=best;
        if(CODOL_TRACE_VERBOSE())
            Com_Printf(CON_CHANNEL_AI,"CoDOL bot: %d switch %u -> %u for range %.0f\n",slot,cur,best,range);
    }
}
/* A live teammate of self within radius of point (never in free-for-all). */
static int friend_near(const gentity_t *self,const float *point,float radius)
{
    int i,team=self->client->sess.cs.team;const gentity_t *ent;
    if(!team)return 0;
    for(i=0;i<level.maxclients;++i){
        ent=&g_entities[i];
        if(ent==self||!ent->r.inuse||!ent->client||ent->health<=0||ent->client->sess.sessionState!=SESS_STATE_PLAYING)continue;
        if(ent->client->sess.cs.team==team && dist2(ent->client->ps.origin,point)<radius*radius)return 1;
    }
    return 0;
}
/* Who steers the view this command: the route/heard look (1) or the combat
 * aim (0). The look does when there is no enemy, before the bot has reacted
 * to a new one, or while chasing one lost over 1.2 s ago whose last spot is
 * behind a wall (aiming at it through the wall read as a wallhack). */
static int look_owns_view(bot_t *b,const gentity_t *self,int now)
{
    if(b->enemy<0 || now<b->aimEnd)return 1;
    if(now-b->lastSeen<1200){b->blindNext=0;return 0;}
    /* Re-tested every 300 ms, so the view cannot alternate between the last
     * spot and the route frame by frame at the edge of a wall. */
    if(now>=b->blindNext){b->blindChase=!sees_from(self,self->client->ps.origin,b->lastKnown);b->blindNext=now+300;}
    return b->blindChase;
}
static void movement(bot_t *b,gentity_t *self,codol_usercmd_t *cmd,int now,const bot_difficulty_t *profile)
{
    const float *point;float dx,dy,yaw,forward,right,len,sep[2],mx=0,my=0;int stance,departure,climbing=0,hold=0,retreating=0,atRetreat=0,fleeing=0;const codol_bot_annotation_t *annotation;
    if(b->scriptGoal && dist2(self->client->ps.origin,b->goal)<=b->radius*b->radius){
        if(b->scriptUseMs>0){b->useEnd=now+b->scriptUseMs;b->scriptUseMs=0;}
        if(b->scriptCoverGoal)cmd->buttons=(cmd->buttons&~(unsigned)(SPRINT|PRONE))|CROUCH;
        b->pathLength=0;b->pendingNotify=1;return;
    }
    if(b->retreatKind && b->retreatNode>=0 && b->retreatNode<CODOL_BotNavCount()){
        const float *rp=CODOL_BotNavPoint(b->retreatNode);float rx=rp[0]-self->client->ps.origin[0],ry=rp[1]-self->client->ps.origin[1];
        retreating=1;atRetreat=rx*rx+ry*ry<48*48 && fabsf(rp[2]-self->client->ps.origin[2])<64;
        fleeing=b->retreatKind==1 && !atRetreat;
    }
    b->fleeing=fleeing;
    /* A seen enemy is fought from here (combat_move) instead of being run at:
     * running onto its node stacks every bot that saw it on one spot, and a
     * player trades shots where they stand. A lost enemy is chased. */
    /* 1200 ms, not 500: a target that ducks for a moment is held and
     * pre-aimed, not chased and then stopped for again (in-out peeking). */
    /* Not when the held gun cannot reach the enemy: then the bot closes in. */
    if(b->enemy>=0 && !b->scriptGoal && now-b->lastSeen<1200 && !retreating && !b->outOfReach)hold=1;
    if(atRetreat)hold=1;
    if(!hold)route(b,self,now);
    advance_path(b,self);
    if(CODOL_TRACE_VERBOSE() && now-b->diagNext>=0){
        const float *v=self->client->ps.velocity;const float *g=b->pathIndex<b->pathLength?CODOL_BotNavPoint(b->path[b->pathIndex]):NULL;
        b->diagNext=now+2000;
        Com_Printf(CON_CHANNEL_AI,"CoDOL bot: %d '%s' org %.0f %.0f %.0f goal %d next %s%.0f %.0f %.0f path %d/%d speed %.0f vz %.0f pmf 0x%x ct %d solid %d enemy %d hold %d stuck %d crowd %d resync %d\n",
            self->s.number,svs.clients[self->s.number].name,self->client->ps.origin[0],self->client->ps.origin[1],self->client->ps.origin[2],
            b->goalNode,g?"":"- ",g?g[0]:0.0f,g?g[1]:0.0f,g?g[2]:0.0f,b->pathIndex,b->pathLength,sqrtf(v[0]*v[0]+v[1]*v[1]),v[2],self->client->ps.pm_flags,self->client->ps.commandTime,in_solid(self),b->enemy,hold,b->stuckCount,b->crowdCount,b->resyncs);
        if(b->mantleAttempts||b->ladderCount)Com_Printf(CON_CHANNEL_AI,"CoDOL bot: %d mantle %d/%d ladder %d\n",self->s.number,b->mantleOk,b->mantleAttempts,b->ladderCount);
    }
    crowd_check(b,self,now);
    if(hold || b->pathIndex>=b->pathLength){
        if(hold || !b->scriptGoal || !b->pathLength || dist2(b->goal,self->client->ps.origin)>256*256){
            /* Idle/holding: face a heard enemy, and still keep out of other players. */
            {float target[3];if(b->enemy<0 && heard_point(b,self,now,target))aim(b,&self->client->ps,cmd,target,(now-b->lastTime)*0.001f,profile,1);}
            if(hold){if(atRetreat)retreat_hold(b,self,cmd,now);else combat_move(b,self,cmd,now,profile);}
            if(separation(self,sep)){
                yaw=(SHORT2ANGLE(cmd->angles[1])+self->client->ps.delta_angles[1])*PI/180;
                forward=cosf(yaw)*sep[0]+sinf(yaw)*sep[1];right=sinf(yaw)*sep[0]-cosf(yaw)*sep[1];
                bot_move(cmd,self->s.number,forward,right);
            }
            if(hold || b->scriptGoal){b->stuckSince=now;memcpy(b->lastPosition,self->client->ps.origin,12);return;}
            /* Roaming with no route (nearest_reachable failed): fall through
             * to progress tracking so a wedged spawn is still escalated. */
            departure=-1;climbing=0;goto track;
        }
        point=b->goal;stance=CODOL_BOT_STAND;
    } else {point=CODOL_BotNavPoint(b->path[b->pathIndex]);stance=CODOL_BotNavStance(b->path[b->pathIndex]);}
    /* No enemy, or chasing one lost over 1.2 s ago whose last spot is behind
     * a wall: look toward a heard enemy in view, else ahead along the route.
     * (Aiming at the last-seen spot through the wall read as a wallhack.) */
    /* Also before the reaction (aimEnd): the view used to freeze there and then
     * jump. Exactly one of this look and the combat aim runs per command
     * (look_owns_view); two aims a command toward two points jittered. */
    if(fleeing || look_owns_view(b,self,now)){
        float target[3];int kind=1;
        if(!heard_point(b,self,now,target)){
            kind=2;
            if(!fleeing && difficulty &&
               R1XO_BotSpatialPreaimTarget(self->client->ps.origin,self->client->ps.viewHeightCurrent,difficulty->integer,target)){
                /* Pre-aim along the nearest tactical choke sightline. */
            } else if(b->pathIndex<b->pathLength)look_ahead_point(b,self,target);
            else {target[0]=point[0];target[1]=point[1];target[2]=point[2]+self->client->ps.viewHeightCurrent;}
        }
        aim(b,&self->client->ps,cmd,target,(now-b->lastTime)*0.001f,profile,kind);
    }
    /* C1 executes movement in this command's view frame. Project against the
     * final commanded yaw, not the previous playerState yaw before aiming. */
    dx=point[0]-self->client->ps.origin[0];dy=point[1]-self->client->ps.origin[1];
    yaw=(SHORT2ANGLE(cmd->angles[1])+self->client->ps.delta_angles[1])*PI/180;
    len=sqrtf(dx*dx+dy*dy);if(len<1)len=1;
    mx=dx/len;my=dy/len;
    if(separation(self,sep)){mx+=sep[0]*1.5f;my+=sep[1]*1.5f;}
    forward=cosf(yaw)*mx+sinf(yaw)*my;right=sinf(yaw)*mx-cosf(yaw)*my;
    bot_move(cmd,self->s.number,forward,right);
    if(stance==CODOL_BOT_CROUCH)cmd->buttons|=CROUCH;
    else if(stance==CODOL_BOT_PRONE)cmd->buttons|=PRONE;
    /* A ladder edge uses the departure node's recorded look direction.
     * Killhouse lower/upper nodes deliberately carry opposite pitches. */
    departure=b->pathIndex>0?b->path[b->pathIndex-1]:-1;
    annotation=CODOL_BotNavAnnotation(departure);
    if(stance==CODOL_BOT_CLIMB && CODOL_BotNavStance(departure)==CODOL_BOT_CLIMB &&
       annotation && annotation->hasAngles && dx*dx+dy*dy<64*64){
        cmd->angles[0]=(unsigned short)ANGLE2SHORT(annotation->angles[0]-self->client->ps.delta_angles[0]);
        cmd->angles[1]=(unsigned short)ANGLE2SHORT(annotation->angles[1]-self->client->ps.delta_angles[1]);
        cmd->direction=1;climbing=1;
        /* Line up on the ladder line (departure node along its yaw) before
         * pushing in: C1 PM_CheckLadder needs the shrunk bounds (9 half
         * width) to hit the ladder face, and bots arrived 8-11 units off. */
        if(!(self->client->ps.pm_flags&8)){
            const float *d=CODOL_BotNavPoint(departure);float ly=annotation->angles[1]*PI/180;
            float side=(self->client->ps.origin[0]-d[0])*sinf(ly)-(self->client->ps.origin[1]-d[1])*cosf(ly);
            if(side>3)cmd->direction|=8; else if(side<-3)cmd->direction|=4;
        }
    }
    if(self->client->ps.pm_flags&8){
        if(!b->onLadder){b->onLadder=1;b->ladderCount++;
            if(CODOL_TRACE_VERBOSE())
            Com_Printf(CON_CHANNEL_AI,"CoDOL bot: %d ladder attach at (%.0f %.0f %.0f) next %.0f %.0f %.0f\n",self->s.number,
                self->client->ps.origin[0],self->client->ps.origin[1],self->client->ps.origin[2],point[0],point[1],point[2]);}
    } else b->onLadder=0;
    /* Blocked by a mantle-height obstacle: climb it like a player would. */
    if(!climbing && stance==CODOL_BOT_STAND && now>=b->nudgeUntil && !b->mantleUntil && (b->enemy<0 || now-b->lastSeen>1000))try_mantle(b,self,now,mx,my);
    /* C1 ladder jump detaches. Only request mantle/jump on a low step edge,
     * with a released command between requests, never every ladder frame. */
    if(!climbing && !(self->client->ps.pm_flags&12) &&
       point[2]-self->client->ps.origin[2]>20 && point[2]-self->client->ps.origin[2]<=72 &&
       dx*dx+dy*dy<64*64 && now-b->lastJump>=500){cmd->buttons|=JUMP;b->lastJump=now;}
    /* Also closing in with a short-range gun on an enemy not looking this way. */
    if((b->enemy<0 || fleeing || b->pushSprint) && stance==CODOL_BOT_STAND && (len>512 || fleeing || b->pushSprint) && fabsf(right)<forward*0.3f)cmd->buttons|=SPRINT;
    /* Stuck nudge: back off, strafe to the chosen side and hop once. */
    if(!climbing && now<b->nudgeUntil){
        cmd->direction=2|(b->nudgeSide?4:8);cmd->buttons&=~(unsigned)(SPRINT|CROUCH|PRONE);
        if(now-b->lastJump>=500 && !(self->client->ps.pm_flags&12) && b->nudgeUntil-now<350){cmd->buttons|=JUMP;b->lastJump=now;}
    }
    mantle_drive(b,self,cmd,now);
    /* Progress tracking: 12 units in 1.5 s (4 s on a ladder) or escalate. */
track:
    if(dist2(self->client->ps.origin,b->lastPosition)>12*12){memcpy(b->lastPosition,self->client->ps.origin,12);b->stuckSince=now;}
    else if(!(self->client->ps.pm_flags&4) && now>=b->nudgeUntil && !b->mantleUntil && now-b->stuckSince>(climbing?4000:1500))stuck_escalate(b,self,now,departure,mx,my);
    if(b->stuckLevel && dist2(self->client->ps.origin,b->stuckPosition)>96*96){
        if(CODOL_TRACE_VERBOSE())
        Com_Printf(CON_CHANNEL_AI,"CoDOL bot: recovered %d '%s' at %.0f %.0f %.0f after %d ms\n",self->s.number,svs.clients[self->s.number].name,
            self->client->ps.origin[0],self->client->ps.origin[1],self->client->ps.origin[2],now-b->stuckLogged);
        b->stuckLevel=0;
    }
}
/* Scripted button holds for test clients (codol_botPressButtons). Kept apart
 * from bot_t because enableCombatBot memsets that record, and a test client
 * that is not a combat bot still needs its presses to reach the engine. The
 * generation ties a hold to one entity lifetime. */
static struct { unsigned mask; int until; int generation; } scripted_press[MAX_CLIENTS];
/* Script-driven bot control (IW4x / Bot Warfare surface: botMovement,
 * botAction, botWeapon, botStop). Feeds the same C1 usercmd + analog-move
 * pipeline as combat bots and works on both plain and combat bots. */
typedef struct {
    int active;
    int generation;
    int has_move;
    int forward;
    int right;
    unsigned held_buttons;
    unsigned pulse_buttons;
} bot_script_ctrl_t;
static bot_script_ctrl_t script_ctrl[MAX_CLIENTS];

static bot_script_ctrl_t *script_ctrl_active(int slot, const gentity_t *self)
{
    bot_script_ctrl_t *sc;
    if (slot < 0 || slot >= MAX_CLIENTS || !self)
        return NULL;
    sc = &script_ctrl[slot];
    if (!sc->active || sc->generation != self->useCount)
        return NULL;
    return sc;
}

static uint8_t move_to_direction(int forward, int right)
{
    uint8_t dir = 0;
    if (forward > 0) dir |= 1u;
    else if (forward < 0) dir |= 2u;
    if (right > 0) dir |= 4u;
    else if (right < 0) dir |= 8u;
    return dir;
}

static void apply_script_ctrl(int slot, bot_script_ctrl_t *sc, int now, codol_usercmd_t *cmd)
{
    if (!sc)
        return;
    if (sc->has_move) {
        cmd->direction = move_to_direction(sc->forward, sc->right);
        CODOL_BotSetAnalogMove(slot, (uint32_t)now, (float)sc->forward, (float)sc->right);
    }
    cmd->buttons |= sc->held_buttons | sc->pulse_buttons;
    sc->pulse_buttons = 0;
}

static unsigned scripted_press_mask(int slot,const gentity_t *self,int now)
{
    if(slot<0||slot>=MAX_CLIENTS||!self)return 0;
    if(!scripted_press[slot].mask || now>=scripted_press[slot].until ||
       scripted_press[slot].generation!=self->useCount)return 0;
    return scripted_press[slot].mask;
}
int CODOL_BotBuildCommand(client_t *client,usercmd_t *native)
{
    int slot=(int)(client-svs.clients),now=svs.time,clip=0;bot_t *b;gentity_t *self;playerState_t *ps;codol_usercmd_t cmd;const struct WeaponDef *def;const bot_difficulty_t *profile;float dx,dy,pitch,yaw,error;int seen=0;
    unsigned pressed;
    bot_script_ctrl_t *sc;
    if(slot<0||slot>=MAX_CLIENTS)return 0;
    b=&bots[slot];self=client->gentity;
    pressed=scripted_press_mask(slot,self,now);
    sc=script_ctrl_active(slot,self);
    if(!b->enabled) {
        /* Not a combat bot: a scripted hold or botMovement/botAction drives it. */
        if((!pressed && !sc)||!self->r.inuse||!self->client||client->netchan.remoteAddress.type!=NA_BOT)return 0;
        ps=&self->client->ps;
        if(!CODOL_DefaultWireUsercmd(ps,&cmd))memset(&cmd,0,sizeof(cmd));
        cmd.serverTime=now;cmd.buttons=pressed;cmd.direction=0;
        apply_script_ctrl(slot,sc,now,&cmd);
        goto weapon_command;
    }
    if(!self||!self->r.inuse||!self->client||client->netchan.remoteAddress.type!=NA_BOT||self->useCount!=b->generation){memset(b,0,sizeof(*b));return 0;}
    profile=bot_difficulty();if(!profile)return 0;
    ps=&self->client->ps;
    if(now<b->lastTime){memset(b,0,sizeof(*b));return 0;}
    if(!CODOL_DefaultWireUsercmd(ps,&cmd))memset(&cmd,0,sizeof(cmd));
    cmd.serverTime=now;cmd.buttons=0;cmd.direction=0;
    if(self->health<=0||self->client->sess.archiveTime||self->client->sess.sessionState!=SESS_STATE_PLAYING){clear_enemy(b);b->pathLength=0;
        if(b->alive){b->deathTime=now;b->alive=0;}
        if(self->health<=0 && now-b->deathTime>=3000 && ((now/100)&1))cmd.buttons=USE;
        goto done;}
    /* C1 PMF_FROZEN (0x800): script froze the controls (game end, streak
     * use, spawn protection). No movement is possible, so it is not stuck. */
    if(ps->pm_flags&0x800){b->stuckSince=now;b->nudgeUntil=0;b->stuckLevel=0;memcpy(b->lastPosition,ps->origin,12);goto done;}
    if(!b->alive){b->alive=1;b->pathNext=0;b->stuckSince=now;b->stuckLevel=0;b->nudgeUntil=0;b->mantleUntil=0;b->onLadder=0;b->crowdSince=0;b->goalNode=-1;b->heldWeapon=0;memcpy(b->lastPosition,ps->origin,12);
        b->lastHealth=self->health;b->noiseTime=0;b->noiseEnemy=-1;b->hearNext=0;
        b->moveDir=0;b->moveNext=0;b->crouchUntil=0;b->dropUntil=0;b->wasSeen=0;b->cornerFireUntil=0;
        b->steerInit=0;b->viewInit=0;b->heardLookNext=0;b->blindNext=0;b->kickYaw=b->kickPitch=b->kickVelYaw=b->kickVelPitch=0;b->kickWeapon=-1;b->kickClip=-1;
        b->spawnTime=now;b->throwUntil=0;b->throwMask=0;
        b->outOfReach=0;b->pushSprint=0;b->switchNext=0;b->mainWeapon=0;
        b->retreatKind=0;b->retreatNode=-1;b->retreatNext=0;b->retreatCool=0;b->retreatArrived=0;b->fleeing=0;}
    if(now-b->lastTime>200)b->lastTime=now-50;
    /* Reuse only acquire's observation from this exact command and world.
     * Do not retain visibility across commands, route changes or script calls. */
    sense_update(now);
    recoil_update(b,ps,(now-b->lastTime)*0.001f);
    view_begin(b,ps,&cmd,(now-b->lastTime)*0.001f);
    hit_reaction(b,self,now,profile);
    hear(b,self,now,profile);
    seen=acquire(b,self,now,profile);
    /* Target just broke line of sight: with cornerFireChance keep the trigger
     * on its last spot for 200..450 ms, the way players pre-fire a corner. */
    if(!seen && b->wasSeen && b->enemy>=0 && profile->cornerFireChance>0 && random_unit(b)<profile->cornerFireChance)
        b->cornerFireUntil=now+random_range(b,200,450);
    b->wasSeen=seen;
    retreat_think(b,self,now);
    if(!b->mainWeapon && bot_gun((unsigned)ps->weapon) && BG_GetWeaponDef(ps->weapon)->inventoryType==WEAPINVENTORY_PRIMARY)
        b->mainWeapon=(unsigned)ps->weapon;
    {int wasOut=b->outOfReach;b->outOfReach=0;b->pushSprint=0;
    if(b->enemy>=0 && !b->fleeing){
        float dt=(now-b->lastTime)*0.001f,aimYaw,aimPitch,gate,gateError,enemyRange,reach=1e9f;int adsDelay,canFire,fire=0,onTarget=0;
        if(seen)b->adsEnd=now+1000;
        /* Weapon range vs distance: pick the gun for it, and with a gun that
         * cannot reach (a shotgun at 900) hold fire and close in instead. */
        enemyRange=sqrtf(dist2(ps->origin,b->lastKnown));
        if(seen)choose_weapon(b,slot,ps,enemyRange,now);
        if(ps->weapon>0&&ps->weapon<BG_GetNumWeapons())reach=weapon_reach(BG_GetWeaponDef(ps->weapon));
        /* Closing in goes on to 85% of the reach, so the bot does not stop
         * and start again at the edge of it. */
        if(now-b->lastSeen<1200 && enemyRange>(wasOut?reach*0.85f:reach)){
            b->outOfReach=1;
            b->pushSprint=facing_dot(&g_entities[b->enemy],self)<0.8f && enemyRange>reach+250;
        }
        /* Aim at the true target angles plus this bot's current aim error. */
        update_aim_error(b,&g_entities[b->enemy],now,dt,profile);
        {
            /* A spring trails a moving target by its speed x the smooth time;
             * a player leads instead. Aim that far ahead of a target in sight,
             * by the tier's share (0.3 / 0.6 / 0.8 / 1.0). */
            static const float zeroVel[3]={0,0,0};float lead[3];const float *v=g_entities[b->enemy].client?g_entities[b->enemy].client->ps.velocity:zeroVel;int tier=difficulty->integer;
            float k=seen&&viewModel->integer?bot_smooth_time()*(tier>=0&&tier<4?botLead[tier]:0.6f):0;
            lead[0]=b->lastKnown[0]+v[0]*k;lead[1]=b->lastKnown[1]+v[1]*k;lead[2]=b->lastKnown[2];
            angles_to(ps,lead,&yaw,&pitch);
        }
        aimYaw=yaw+b->errYaw*b->errScale;aimPitch=pitch+b->errPitch*b->errScale;
        if(!(ps->pm_flags&12) && !look_owns_view(b,self,now))aim_angles(b,ps,&cmd,aimYaw,aimPitch,dt,profile,0);
        steer_sync(b,ps);
        dx=b->lastKnown[0]-ps->origin[0];dy=b->lastKnown[1]-ps->origin[1];
        /* The bot pulls the trigger when it believes it is on target, i.e.
         * when its own steering (not where recoil pushed the view) is on its
         * own (erroneous) aim point, as a player does. */
        error=fabsf(angle180(aimYaw-b->steerYaw))+fabsf(angle180(aimPitch-b->steerPitch));
        {
            /* Hip fire or ADS by weapon class and range (BO2 _bot_combat):
             * hip inside LMG 250 / SMG 350 / shotgun 400 / pistol 200 /
             * rifle 300 / scoped 500; ADS beyond only once lined up (within
             * 16 degrees). Dual wield never aims down sights. */
            float range=sqrtf(dist2(ps->origin,b->lastKnown)),hip=300;int wantAds=0;
            if(ps->weapon>0&&ps->weapon<BG_GetNumWeapons()){
                const struct WeaponDef *w=BG_GetWeaponDef(ps->weapon);
                /* 2026-11-21: BO2's ranges (scoped 500, MG 250, SMG 350,
                 * shotgun 400, pistol 200, rifle 300) left bots hip-firing at
                 * mid range with this game's wide hip spread. */
                if(CODOL_WeaponScopeOverlayC1((unsigned)ps->weapon))hip=150;
                else switch(w->weapClass){case WEAPCLASS_MG:hip=150;break;case WEAPCLASS_SMG:hip=200;break;
                    case WEAPCLASS_SPREAD:hip=350;break;case WEAPCLASS_PISTOL:hip=150;break;default:hip=150;break;}
            }
            wantAds=profile->adsAllowed && !(ps->pm_flags&12) && now<b->adsEnd && !CODOL_WeaponStateIsDualWielding(ps) &&
                range>hip && !b->outOfReach && (b->adsHeld || error<16);
            if(wantAds){
                cmd.buttons|=ADS|ADS_TRIGGER;
                if(!b->adsHeld){b->adsHeld=1;b->adsSince=now;}
            } else b->adsHeld=0;
            /* Fire gate in world units at the target (BO2: crosshair within
             * 45 units of the aim point, 30 on the top two tiers): wide up
             * close, tight far away, instead of a flat 6 degrees. */
            gate=atan2f(difficulty->integer>=2?30.0f:45.0f,fmaxf(range,1))*180/PI;
            gateError=sqrtf(angle180(aimYaw-b->steerYaw)*angle180(aimYaw-b->steerYaw)+(aimPitch-b->steerPitch)*(aimPitch-b->steerPitch));
        }
        if(ps->weapon>0&&ps->weapon<BG_GetNumWeapons()){
            def=BG_GetWeaponDef(ps->weapon);CODOL_WeaponStateClipAmmo(ps,ps->weapon,0,&clip);
            /* Table adsDelayFireTime(Scoped): settle into the sights first. */
            adsDelay=!b->adsHeld?0:CODOL_WeaponScopeOverlayC1((unsigned)ps->weapon)?profile->adsDelayFireTimeScoped:profile->adsDelayFireTime;
            /* On-target confirm (2026-11-21 live: bots fired the instant the
             * crosshair reached the player): the crosshair must stay inside the
             * gate 350 / 250 / 170 / 100 ms (recruit..veteran) before the first
             * shot; leaving it by half again restarts the wait. */
            {
                static const int confirmMs[4]={220,160,110,70};   /* the spring already settles onto the target */
                int tier=difficulty->integer;
                if(gateError<gate){if(!b->onTargetSince)b->onTargetSince=now;}
                else if(gateError>gate*1.5f)b->onTargetSince=0;
                onTarget=b->onTargetSince && now-b->onTargetSince>=(tier>=0&&tier<4?confirmMs[tier]:250);
            }
            canFire=!(ps->pm_flags&12)&&!b->outOfReach&&(seen||now<b->cornerFireUntil)&&gateError<gate&&onTarget&&now>=b->reactionEnd&&(!b->adsHeld||now-b->adsSince>=adsDelay)&&
                !CODOL_WeaponStateIsReloading(ps)&&!CODOL_WeaponStateIsSwitching(ps);
            if(!clip){cmd.buttons|=RELOAD;b->burstEnd=0;}
            else if(def->fireType){
                /* T5 releases the trigger between nonautomatic shots; the
                 * real weapon machine still owns fire/rechamber timing. */
                if(canFire&&now>=b->fireNext){fire=1;b->fireNext=now+random_range(b,profile->minFireTime,profile->maxFireTime);}
            } else {
                /* Full auto: bursts of minFireTime..maxFireTime ms, then a
                 * re-aim pause of one aim response with a fresh error goal. */
                if(b->burstEnd && now>=b->burstEnd){b->burstEnd=0;b->fireNext=now+random_range(b,profile->minAimResponse,profile->maxAimResponse);b->errNext=0;}
                if(canFire && !b->burstEnd && now>=b->fireNext)b->burstEnd=now+random_range(b,profile->minFireTime,profile->maxFireTime);
                if(canFire && b->burstEnd)fire=1;
            }
            if(fire){
                cmd.buttons|=FIRE;
                if(CODOL_WeaponStateIsDualWielding(ps))cmd.buttons|=ADS_TRIGGER;
            }
        }
        /* Equipment (replaces _codol_bots.gsc's throw at "anyone within 900"):
         * only to flush an enemy out of cover, never in a gunfight
         * (2026-11-26, user: bots threw stuns at players who were aiming at
         * them; swapping to a grenade there just loses the fight). The enemy
         * must have been out of sight for 400..1200 ms (the combat aim is
         * still on its last spot), that spot 350..1300 units away with no
         * teammate within 250, not in the first 7.5 s of a life, then 20..30 s
         * apart; not on recruit (BO2's easy bots throw nothing). Lethal 75%,
         * tactical 25%. The button is held 300 ms, then released to throw. */
        if(!b->throwUntil && difficulty->integer>0 && !seen && now-b->lastSeen>=400 && now-b->lastSeen<1200 &&
           now-b->spawnTime>=7500 && now>=b->throwNext &&
           !(ps->pm_flags&12) && error<10 && !CODOL_WeaponStateIsReloading(ps) && !CODOL_WeaponStateIsSwitching(ps)){
            float range=sqrtf(dist2(ps->origin,b->lastKnown));
            if(range>350 && range<1300 && !friend_near(self,b->lastKnown,250)){
                b->throwMask=random_unit(b)<0.75f?0x4000u:0x8000u;b->throwUntil=now+300;
                b->throwNext=now+random_range(b,20000,30000);
            }
        }
        if(b->throwUntil){
            if(now<b->throwUntil)cmd.buttons=(cmd.buttons&~(unsigned)(FIRE|ADS|ADS_TRIGGER))|b->throwMask;
            else b->throwUntil=0;
        }
        /* C1 picks the lunge target on the client and ships meleeChargeDist /
         * meleeChargeYaw alongside the melee button. Mirror that so bots drive
         * the same server melee path a player does. */
        if(seen && !(ps->pm_flags&12) && now>=b->meleeNext && now>=b->reactionEnd){
            float flat=sqrtf(dx*dx+dy*dy);
            if(flat<110.0f && error<30.0f && !CODOL_WeaponStateIsReloading(ps) && !CODOL_WeaponStateIsSwitching(ps) &&
               melee_reachable(self,&g_entities[b->enemy])){
                int lunge=(int)(flat-24.0f);
                if(lunge<0)lunge=0;
                if(lunge>255)lunge=255;
                cmd.buttons=(cmd.buttons&~(unsigned)(FIRE|ADS|ADS_TRIGGER))|MELEE;
                cmd.meleeChargeDist=(uint8_t)lunge;
                cmd.meleeChargeYaw=(uint16_t)(((int)(yaw*(65536.0f/360.0f)))&0xffff);
                b->meleeNext=now+1500;
            }
        }
    }}
    /* Quiet-time reload: no enemy seen for 3 s and under half a clip. A gun
     * picked for a fight is swapped back for the life's first gun first. */
    if((b->enemy<0 || now-b->lastSeen>3000) && ps->weapon>0 && ps->weapon<BG_GetNumWeapons()){
        const struct WeaponDef *w=BG_GetWeaponDef(ps->weapon);int have=-1;
        choose_weapon(b,slot,ps,0,now);
        CODOL_WeaponStateClipAmmo(ps,ps->weapon,0,&have);
        if(w && w->iClipSize>1 && have>=0 && have*2<w->iClipSize && !CODOL_WeaponStateIsReloading(ps) && !CODOL_WeaponStateIsSwitching(ps))
            cmd.buttons|=RELOAD;
    }
    movement(b,self,&cmd,now,profile);
    if(viewLog->integer==slot+1)
        Com_Printf(CON_CHANNEL_AI,"botview %d %.2f %.2f %c %d\n",now,b->sentYaw,b->sentPitch,b->lookTag?b->lookTag:'?',b->enemy);
    if(now<b->holdFireUntil)cmd.buttons&=~(unsigned)(FIRE|MELEE);
    if(now<b->useEnd){cmd.buttons=USE;cmd.direction=0;}
done:
    /* A scripted hold or botMovement/botAction overlays whatever the AI chose. */
    if(pressed)cmd.buttons|=pressed;
    apply_script_ctrl(slot,sc,now,&cmd);
    b->lastTime=now;
    if(b->pendingNotify){
        int generation=self->useCount;unsigned notify=SL_GetString(b->pendingNotify==1?"goal":b->pendingNotify==3?"bot_wedged":"bad_path",0);
        b->pendingNotify=0;Scr_Notify(self,notify,0);SL_RemoveRefToString(notify);
        if(!self->r.inuse || self->useCount!=generation || client->gentity!=self)return 2;
    }
weapon_command:
    /* G_SelectWeaponIndex publishes script switch requests through the bot
     * controller. Bots have no client to consume reliable weapon commands.
     * Sending ps.weapon here fed back the old selection indefinitely. */
    {
        /* A real C1 client names its held weapon in EVERY usercmd, so any
         * server producer that re-reads the command's weapon (the mantle /
         * weapon-change arms of PM_Weapon do) sees the weapon the player is
         * actually holding. This builder left cmd.weapon at the zeroed value
         * whenever the bot controller had no pending script switch, i.e. the
         * bot asked for weapon 0 ("none") on every command; a mantle is one of
         * the events that makes that request take effect, which is why a bot
         * ran around empty-handed afterwards. Fall back to the held weapon. */
        unsigned requested=g_botai[slot].weapon;
        int wire;
        /* Bot_Connect seeds g_botai[].weapon with 1 and only G_SelectWeaponIndex
         * ever replaces it, so an untouched bot asked for a weapon it does not
         * own on every single command (the live trace printed a garbage index
         * there). Most frames ignore an unowned request, but the arms of
         * PM_Weapon that re-select from the command honour it. */
        if(!requested || requested>=(unsigned)BG_GetNumWeapons() ||
           !CODOL_WeaponBitsOwned(ps,requested))
            requested=(unsigned)ps->weapon;
        /* A mantle whose transition animation is 8 or 9 (s_mantleTrans[0..4],
         * _bg_mantle.asm:1503) makes Mantle_IsWeaponInactive true for its whole
         * duration, and the retained PM_Weapon then holsters the weapon with
         * PM_BeginWeaponChange(ps, 0) (_bg_weapons.asm:7208/7780 ->
         * PM_Weapon_1930). C1 recovers because the CLIENT keeps naming its held
         * weapon in every usercmd and PM_Weapon raises it again the moment the
         * mantle releases. A bot's command is built from ps->weapon, which is
         * now 0, so it stayed empty-handed -- the reported defect. Live proof
         * (build 3d790936): every mantle with transIndex 2/3/4 ended on
         * weapon 0 and every one with transIndex 5 kept its weapon. */
        if(requested) b->heldWeapon=requested;
        else if(b->heldWeapon && b->heldWeapon<(unsigned)BG_GetNumWeapons())
            /* No ownership test here on purpose: the retained selector already
             * refuses an unowned request (_bg_weapons.asm PM_Weapon_2300 tests
             * CODOL_WB_OWNED before PM_BeginWeaponChange), and the first live
             * attempt with an ownership guard here never fired. heldWeapon is
             * cleared on every respawn, so a fresh loadout is never overridden
             * and CODOL_ApplySpawnWeaponGate still owns the spawn window. */
            requested=b->heldWeapon;
        wire=(int)(requested<(unsigned)BG_GetNumWeapons()?requested:0);
        cmd.weapon=(uint16_t)wire;
        /* Mantle-window weapon plumbing: the live 2026-09-16 trace showed bots
         * entering a mantle holding a weapon and leaving it on weapon 0, with
         * no other weapon producer logging in between, so this prints exactly
         * what the command carried across that window. */
        {
            static int lines;
            if(CODOL_TRACE_VERBOSE() && lines<120 &&
               ((ps->pm_flags&4) || b->mantleUntil)) {
                ++lines;
                Com_Printf(CON_CHANNEL_AI,
                    "CoDOL bot mantle weapon: %d ct %d pmf 0x%x alive %d held %u "
                    "heldOwned %d requested %u engine %d cmd.weapon %u ps.weapon %d state %d\n",
                    slot,ps->commandTime,ps->pm_flags,b->alive,b->heldWeapon,
                    b->heldWeapon<(unsigned)BG_GetNumWeapons()?
                        CODOL_WeaponBitsOwned(ps,b->heldWeapon):-1,
                    requested,wire,(unsigned)cmd.weapon,ps->weapon,ps->weaponstate);
            }
        }
        CODOL_ToEngineUsercmdDirect(&cmd,native,wire,(int)ps->offHandIndex,
                                    requested,ps->offHandIndex);
    }
    CODOL_StageBotCommandInput((unsigned)slot,&cmd);
    return 1;
}
static bot_t *receiver(scr_entref_t ref)
{
    gentity_t *ent;
    if(ref.classnum||ref.entnum>=MAX_CLIENTS){Scr_ObjectError("not a player");return NULL;}
    ent=&g_entities[ref.entnum];
    if(!ent->r.inuse||!ent->client||svs.clients[ref.entnum].netchan.remoteAddress.type!=NA_BOT){Scr_ObjectError("player is not a bot");return NULL;}
    return &bots[ref.entnum];
}
static void enable(scr_entref_t ref)
{
    bot_t *b=receiver(ref);int on;if(!b)return;
    if(Scr_GetNumParam()!=1){Scr_Error("enableCombatBot requires a boolean");return;}on=Scr_GetInt(0);
    memset(b,0,sizeof(*b));b->enabled=on!=0;b->generation=g_entities[ref.entnum].useCount;b->enemy=-1;b->goalNode=-1;b->random=ref.entnum+1;
}
static void set_goal(scr_entref_t ref)
{
    bot_t *b=receiver(ref);float point[3],radius;int i;if(!b)return;
    if(Scr_GetNumParam()!=2){Scr_Error("setScriptGoal requires position and radius");return;}
    Scr_GetVector(0,point);radius=Scr_GetFloat(1);
    for(i=0;i<3;++i)if(!isfinite(point[i])){Scr_ParamError(0,"goal must be finite");return;}
    if(!isfinite(radius)||radius<0){Scr_ParamError(1,"goal radius must be finite and nonnegative");return;}
    memcpy(b->goal,point,12);b->radius=radius;b->scriptGoal=1;b->scriptUseMs=0;b->scriptCoverGoal=0;b->pathNext=0;
}
static void clear_goal(scr_entref_t ref){bot_t *b=receiver(ref);if(b){b->scriptGoal=0;b->scriptUseMs=0;b->scriptCoverGoal=0;b->pathLength=0;b->pathNext=0;}}
static void has_goal(scr_entref_t ref){bot_t *b=receiver(ref);if(b)Scr_AddBool(b->scriptGoal);}
static void bot_patrol_goal(scr_entref_t ref){set_goal(ref);}
static void bot_cover_goal(scr_entref_t ref)
{
    bot_t *b=receiver(ref);float point[3],radius;int i;if(!b)return;
    if(Scr_GetNumParam()!=2){Scr_Error("codol_botCoverGoal requires position and radius");return;}
    Scr_GetVector(0,point);radius=Scr_GetFloat(1);
    for(i=0;i<3;++i)if(!isfinite(point[i])){Scr_ParamError(0,"goal must be finite");return;}
    if(!isfinite(radius)||radius<0){Scr_ParamError(1,"goal radius must be finite and nonnegative");return;}
    memcpy(b->goal,point,12);b->radius=radius;b->scriptGoal=1;b->scriptUseMs=0;b->scriptCoverGoal=1;b->pathNext=0;
}
static void bot_use_goal(scr_entref_t ref)
{
    bot_t *b=receiver(ref);float point[3],radius,secs=0.5f;int i;if(!b)return;
    if(Scr_GetNumParam()<2||Scr_GetNumParam()>3){Scr_Error("codol_botUseGoal requires position, radius, and optional use seconds");return;}
    Scr_GetVector(0,point);radius=Scr_GetFloat(1);
    if(Scr_GetNumParam()==3)secs=Scr_GetFloat(2);
    for(i=0;i<3;++i)if(!isfinite(point[i])){Scr_ParamError(0,"goal must be finite");return;}
    if(!isfinite(radius)||radius<0){Scr_ParamError(1,"goal radius must be finite and nonnegative");return;}
    if(!isfinite(secs)||secs<0||secs>60){Scr_ParamError(2,"use duration must be 0..60 seconds");return;}
    memcpy(b->goal,point,12);b->radius=radius;b->scriptGoal=1;b->scriptCoverGoal=0;b->scriptUseMs=(int)(secs*1000.0f);b->pathNext=0;
}
static void bot_hold_fire(scr_entref_t ref)
{
    bot_t *b=receiver(ref);float secs;if(!b)return;
    if(Scr_GetNumParam()!=1){Scr_Error("codol_botHoldFire requires duration in seconds");return;}
    secs=Scr_GetFloat(0);
    if(!isfinite(secs)||secs<0||secs>3600){Scr_ParamError(0,"hold-fire duration must be 0..3600 seconds");return;}
    b->holdFireUntil=secs>0?svs.time+(int)(secs*1000.0f):0;
}
static void set_enemy(scr_entref_t ref)
{
    bot_t *b=receiver(ref);gentity_t *enemy;const bot_difficulty_t *profile;if(!b)return;enemy=Scr_GetEntity(0);
    /* Players keep the normal validation; vehicles and other live entities
     * (counter-air, sentries) are script-owned targets. */
    if(!enemy||!enemy->r.inuse||enemy->health<=0){Scr_ParamError(0,"enemy must be a live entity");return;}
    if(enemy->client && !enemy_valid(&g_entities[ref.entnum],enemy)){Scr_ParamError(0,"enemy must be a live player entity");return;}
    profile=bot_difficulty();if(!profile)return;
    b->scriptAir=enemy->client?0:1;
    b->enemy=enemy->s.number;b->enemyGeneration=enemy->useCount;b->scriptEnemy=1;b->acquired=b->lastSeen=svs.time;
    b->reactionEnd=svs.time+profile->reactionTime;
    b->aimEnd=svs.time+random_range(b,profile->minAimResponse,profile->maxAimResponse);
    b->errScale=3;b->errNext=0;b->burstEnd=0;b->onTargetSince=0;
    eye(enemy,b->lastKnown);b->pathNext=0;
}
/* <bot> codol_botKnownEnemy( <maxAgeMs> ): the enemy this bot is fighting,
 * if it actually saw them within maxAgeMs; nothing otherwise. Lets the game
 * script aim equipment at a real target instead of "anyone within 900"
 * (which threw at teammates and through walls). */
static void known_enemy(scr_entref_t ref)
{
    bot_t *b=receiver(ref);int age;gentity_t *target;
    if(!b)return;
    age=Scr_GetNumParam()>0?Scr_GetInt(0):2000;
    if(!b->enabled||b->enemy<0||svs.time-b->lastSeen>age)return;
    target=&g_entities[b->enemy];
    if(!target->r.inuse||!target->client||target->health<=0||target->useCount!=b->enemyGeneration)return;
    Scr_AddEntity(target);
}
static void clear_script_enemy(scr_entref_t ref){bot_t *b=receiver(ref);if(b){b->scriptEnemy=0;clear_enemy(b);}}
static void press_use(scr_entref_t ref)
{
    bot_t *b=receiver(ref);float seconds;if(!b)return;seconds=Scr_GetFloat(0);
    if(!isfinite(seconds)||seconds<0||seconds>3600){Scr_ParamError(0,"use duration must be 0..3600 seconds");return;}b->useEnd=svs.time+(int)(seconds*1000);
}
/* <bot> codol_botSelectWeapon( <weapon name> ): make the next usercmd request
 * this owned weapon. switchToWeapon() writes playerState only, and the bot's
 * own command builder overwrites cmd.weapon every frame from g_botai[].weapon,
 * so a scripted reward weapon (airdrop marker, sentry carrier) was holstered
 * again before the use ran. Retail 1649370 exposes the same idea as the
 * native codol_botRewardThrow() helper. */
static void bot_select_weapon(scr_entref_t ref)
{
    bot_t *b=receiver(ref);const char *name;int idx;
    if(!b)return;
    if(Scr_GetNumParam()!=1){Scr_Error("codol_botSelectWeapon requires a weapon name");return;}
    name=Scr_GetString(0);
    if(!name||!*name){Scr_AddBool(0);return;}
    idx=G_GetWeaponIndexForName(name);
    if(idx<=0||idx>=BG_GetNumWeapons()){Scr_AddBool(0);return;}
    if(!CODOL_WeaponBitsOwned(&g_entities[ref.entnum].client->ps,idx)){Scr_AddBool(0);return;}
    b->heldWeapon=(unsigned)idx;
    g_botai[ref.entnum].weapon=idx;
    Scr_AddBool(1);
}
/* <bot> codol_botRewardThrow( <weapon name>, <seconds> ): equip an owned
 * reward weapon and hold FIRE. Retail 1649370 exposes this exact helper for
 * bot airdrops (the marker check by name is skipped for bots there, because
 * a composed/streak weapon index does not resolve to a name). */
static void bot_reward_throw(scr_entref_t ref)
{
    bot_t *b=receiver(ref);const char *name;int idx;float seconds=0.4f;
    if(!b)return;
    if(Scr_GetNumParam()<1||Scr_GetNumParam()>2){Scr_Error("usage: <bot> codol_botRewardThrow( <weapon>, [seconds] )");return;}
    name=Scr_GetString(0);
    if(Scr_GetNumParam()==2)seconds=Scr_GetFloat(1);
    if(!name||!*name||!isfinite(seconds)||seconds<0||seconds>10){Scr_AddBool(0);return;}
    idx=G_GetWeaponIndexForName(name);
    if(idx<=0||idx>=BG_GetNumWeapons()){Scr_AddBool(0);return;}
    if(!CODOL_WeaponBitsOwned(&g_entities[ref.entnum].client->ps,idx)){Scr_AddBool(0);return;}
    b->heldWeapon=(unsigned)idx;
    g_botai[ref.entnum].weapon=idx;
    /* A held marker/throwable weapon fires through its grenade button in this
     * engine; FIRE alone leaves it holstered. Hold both edges for the window. */
    scripted_press[ref.entnum].mask=FIRE|0x4000u;
    scripted_press[ref.entnum].until=svs.time+(int)(seconds*1000);
    scripted_press[ref.entnum].generation=g_entities[ref.entnum].useCount;
    Scr_AddBool(1);
}
/* <bot> codol_botPressButtons( <C1 usercmd button mask>, <seconds> ): hold the
 * given buttons in this bot's usercmds for the duration (0 releases). A test
 * facility: it drives the real weapon code the way a player's buttons do, so
 * an offhand throw (frag 0x4000, smoke 0x8000) produces the engine's own
 * grenade_fire. Works whether or not the bot is a combat bot. */
static void press_buttons(scr_entref_t ref)
{
    gentity_t *ent;float seconds;int mask;
    if(ref.classnum||ref.entnum>=MAX_CLIENTS){Scr_ObjectError("not a player");return;}
    ent=&g_entities[ref.entnum];
    if(!ent->r.inuse||!ent->client||svs.clients[ref.entnum].netchan.remoteAddress.type!=NA_BOT){Scr_ObjectError("player is not a bot");return;}
    if(Scr_GetNumParam()!=2){Scr_Error("usage: <bot> codol_botPressButtons( <mask>, <seconds> )");return;}
    mask=Scr_GetInt(0);seconds=Scr_GetFloat(1);
    if(!isfinite(seconds)||seconds<0||seconds>60){Scr_ParamError(1,"press duration must be 0..60 seconds");return;}
    scripted_press[ref.entnum].mask=(unsigned)mask;
    scripted_press[ref.entnum].until=svs.time+(int)(seconds*1000);
    scripted_press[ref.entnum].generation=ent->useCount;
}
/* <player> codol_deathGates(): prints the three inputs the retained player_die
 * (_g_combat_mp.asm:108) gates on before it will kill anyone - a server DObj
 * for the client, ps.pm_type normal (<=1) or last stand (7), and ps.otherFlags
 * bit 0x2 clear. A test facility for "health 0 but never died". */
void CODOL_ReportDeathGateRefusal(gentity_t *ent, int gate)
{
    const char *reason;
    const playerState_t *ps;
    if (!ent || !ent->client || ent->health > 0 || !com_developer || !com_developer->integer)
        return;
    ps = &ent->client->ps;
    switch (gate) {
    case 1: reason = "missing server DObj"; break;
    case 2: reason = "ineligible pm_type"; break;
    case 3: reason = "otherFlags bit 0x2"; break;
    default: reason = "unknown"; break;
    }
    Com_DPrintf(CON_CHANNEL_SERVER,
        "CoDOL player_die refused: client %d gate %s health %d pm_type %d otherFlags 0x%x\n",
        ent->s.number, reason, ent->health, ps->pm_type, (unsigned)ps->otherFlags);
}
static void death_gates(scr_entref_t ref)
{
    gentity_t *ent;playerState_t *ps;void *dobj;
    if(ref.classnum||ref.entnum>=MAX_CLIENTS){Scr_ObjectError("not a player");return;}
    ent=&g_entities[ref.entnum];
    if(!ent->r.inuse||!ent->client){Scr_ObjectError("not a player");return;}
    ps=&ent->client->ps;
    dobj=Com_GetServerDObj(ps->clientNum);
    Com_Printf(CON_CHANNEL_AI,"CoDOL death gates: client %d dobj %s pm_type %d otherFlags 0x%x health %d weapFlags 0x%x\n",
        ref.entnum,dobj?"yes":"NO",ps->pm_type,ps->otherFlags,ent->health,(unsigned)ps->weapFlags);
}
/* <player> codol_dumpOwnedAmmo(): every owned weapon with its ammo and clip
 * pool indices and what they hold. A test facility: G_InitializeAmmo skips a
 * weapon whose ammo pool another owned weapon already uses. */
static void dump_owned_ammo(scr_entref_t ref)
{
    gentity_t *ent;playerState_t *ps;int i,count;
    if(ref.classnum||ref.entnum>=MAX_CLIENTS){Scr_ObjectError("not a player");return;}
    ent=&g_entities[ref.entnum];
    if(!ent->r.inuse||!ent->client){Scr_ObjectError("not a player");return;}
    ps=&ent->client->ps;count=BG_GetNumWeapons();
    for(i=1;i<count;++i){
        const struct WeaponDef *def;
        if(!CODOL_WeaponBitsOwned(ps,(unsigned)i))continue;
        def=BG_GetWeaponDef(i);if(!def)continue;
        Com_Printf(CON_CHANNEL_PLAYERWEAP,"CoDOL owned ammo: client %d %s (%d) ammo %d=%d clip %d=%d start %d\n",
            ref.entnum,def->szInternalName?def->szInternalName:"?",i,
            def->iAmmoIndex,def->iAmmoIndex>=0&&def->iAmmoIndex<128?ps->ammo[def->iAmmoIndex]:-1,
            def->iClipIndex,def->iClipIndex>=0&&def->iClipIndex<128?ps->ammoclip[def->iClipIndex]:-1,def->iStartAmmo);
    }
}
static void load_graph(void)
{
    int count;const char *path=Scr_GetString(0);count=CODOL_BotNavLoad(path);
    CODOL_ResetBotLoadout();
    memset(bots,0,sizeof(bots));
    memset(script_ctrl,0,sizeof(script_ctrl));
    /* No waypoint CSV (every QA 3.3.3.3 map): route over the graph built from the map's own path nodes, as the
     * map load does for actors. The failed load above cleared it, so build it again. */
    if(!count){
        CODOL_BotNavBuildFromMapNodesIfEmpty();count=CODOL_BotNavCount();
        if(count)Com_Printf(CON_CHANNEL_AI,"CoDOL bot: no waypoint graph %s; using the map's path nodes, %d nodes\n",path,count);
    }
    else Com_Printf(CON_CHANNEL_AI,"CoDOL bot: waypoint graph %s loaded, %d nodes\n",path,count);
    if(!count)Com_PrintWarning(CON_CHANNEL_AI,"CoDOL bot: missing or invalid waypoint graph %s; no bots on this map\n",path);
    else {
        cvar_t *mn=Cvar_FindVar("mapname");
        R1XO_BotSpatialLoadForMap(mn && mn->string && mn->string[0] ? mn->string : path);
    }
    Scr_AddInt(count);
}
/* Bot/human discriminator for callers outside the server area (the C1 pmove
 * traces have to tell a 12-bot lobby apart from the one connected player).
 * NA_BOT and NA_BAD are both 0 (sys_net.h), so require an active/connecting
 * bot slot rather than treating any zeroed CS_FREE slot as a bot. */
int CODOL_ClientIsBotClient(unsigned client)
{
    const client_t *cl;
    if(client>=(unsigned)MAX_CLIENTS) return 0;
    cl=&svs.clients[client];
    if(cl->netchan.remoteAddress.type!=NA_BOT) return 0;
    return cl->state>=CS_CONNECTED || !strcmp(cl->legacy_pbguid,"BOT-Client");
}

void CODOL_ResetBotClient(unsigned client)
{
    if(client>=(unsigned)MAX_CLIENTS) return;
    memset(&bots[client],0,sizeof(bots[client]));
    memset(&script_ctrl[client],0,sizeof(script_ctrl[client]));
    memset(&scripted_press[client],0,sizeof(scripted_press[client]));
    memset(&sense[client],0,sizeof(sense[client]));
    sense[client].weapon=-1;
    memset(&g_botai[client],0,sizeof(g_botai[client]));
    CODOL_BotResetAnalogMove((int)client);
}

void CODOL_ResetAllBotClients(void)
{
    unsigned i;
    for(i=0;i<(unsigned)MAX_CLIENTS;++i)
        CODOL_ResetBotClient(i);
    senseTime=-1;
}

/* <player> isBot(): returns true if the player entity is a bot client. */
static void bot_is_bot(scr_entref_t ref)
{
    if (ref.classnum || ref.entnum >= MAX_CLIENTS) {
        Scr_ObjectError("not a player");
        return;
    }
    if (!g_entities[ref.entnum].r.inuse || !g_entities[ref.entnum].client) {
        Scr_ObjectError("not a player");
        return;
    }
    Scr_AddBool(CODOL_ClientIsBotClient(ref.entnum) != 0);
}

static bot_script_ctrl_t *bot_ctrl_receiver(scr_entref_t ref)
{
    gentity_t *ent;
    bot_script_ctrl_t *sc;
    if (ref.classnum || ref.entnum >= MAX_CLIENTS) {
        Scr_ObjectError("not a player");
        return NULL;
    }
    ent = &g_entities[ref.entnum];
    if (!ent->r.inuse || !ent->client ||
        svs.clients[ref.entnum].netchan.remoteAddress.type != NA_BOT) {
        Scr_ObjectError("player is not a bot");
        return NULL;
    }
    sc = &script_ctrl[ref.entnum];
    if (!sc->active || sc->generation != ent->useCount) {
        memset(sc, 0, sizeof(*sc));
        sc->active = 1;
        sc->generation = ent->useCount;
    }
    return sc;
}

static int clamp_move_axis(float v)
{
    int iv;
    if (!isfinite(v))
        return 0;
    iv = (int)lrintf(v);
    if (iv > 127) iv = 127;
    if (iv < -127) iv = -127;
    return iv;
}

/* <bot> botMovement( <forward>, <right> ): set analog movement in -127..127. */
static void bot_movement(scr_entref_t ref)
{
    bot_script_ctrl_t *sc = bot_ctrl_receiver(ref);
    if (!sc)
        return;
    if (Scr_GetNumParam() != 2) {
        Scr_Error("Usage: <bot> botMovement( <forward>, <right> )");
        return;
    }
    sc->has_move = 1;
    sc->forward = clamp_move_axis(Scr_GetFloat(0));
    sc->right = clamp_move_axis(Scr_GetFloat(1));
}

static unsigned bot_action_mask(const char *name)
{
    if (!Q_stricmp(name, "attack") || !Q_stricmp(name, "fire"))
        return FIRE;
    if (!Q_stricmp(name, "melee") || !Q_stricmp(name, "melee_zoom"))
        return MELEE;
    if (!Q_stricmp(name, "reload"))
        return RELOAD;
    if (!Q_stricmp(name, "activate") || !Q_stricmp(name, "usereload") || !Q_stricmp(name, "use"))
        return USE;
    if (!Q_stricmp(name, "prone"))
        return PRONE;
    if (!Q_stricmp(name, "stance") || !Q_stricmp(name, "crouch") || !Q_stricmp(name, "gocrouch"))
        return CROUCH;
    if (!Q_stricmp(name, "gostand") || !Q_stricmp(name, "jump"))
        return JUMP;
    if (!Q_stricmp(name, "speed_throw") || !Q_stricmp(name, "toggleads_throw") || !Q_stricmp(name, "ads"))
        return ADS | ADS_TRIGGER;
    if (!Q_stricmp(name, "sprint") || !Q_stricmp(name, "breath_sprint") || !Q_stricmp(name, "holdbreath"))
        return SPRINT;
    if (!Q_stricmp(name, "frag"))
        return 0x4000u;
    if (!Q_stricmp(name, "smoke"))
        return 0x8000u;
    return 0u;
}

/* <bot> botAction( <action> ): "+action" holds, "-action" releases, bare pulses once. */
static void bot_action(scr_entref_t ref)
{
    bot_script_ctrl_t *sc = bot_ctrl_receiver(ref);
    const char *raw;
    char prefix = 0;
    unsigned mask;

    if (!sc)
        return;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: <bot> botAction( <action> )");
        return;
    }
    raw = Scr_GetString(0);
    if (!raw || !raw[0]) {
        Scr_ParamError(0, "botAction: action cannot be empty");
        return;
    }
    if (raw[0] == '+' || raw[0] == '-') {
        prefix = raw[0];
        ++raw;
    }
    mask = bot_action_mask(raw);
    if (!mask) {
        Scr_ParamError(0, va("botAction: unknown action \"%s\"", raw));
        return;
    }
    if (prefix == '+') {
        sc->held_buttons |= mask;
    } else if (prefix == '-') {
        sc->held_buttons &= ~mask;
    } else {
        sc->pulse_buttons |= mask;
    }
}

/* <bot> botWeapon( <weaponName> ): request an owned weapon on the bot's usercmds.
 * Also matches 3.19 composed weapons whose base/internal name matches <weaponName>. */
static void bot_weapon(scr_entref_t ref)
{
    bot_t *b = receiver(ref);
    playerState_t *ps;
    const char *name;
    int idx, count, i;

    if (!b)
        return;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: <bot> botWeapon( <weaponName> )");
        return;
    }
    name = Scr_GetString(0);
    if (!name || !name[0]) {
        Scr_AddBool(0);
        return;
    }
    ps = &g_entities[ref.entnum].client->ps;
    count = BG_GetNumWeapons();
    idx = G_GetWeaponIndexForName(name);
    if (idx <= 0 || idx >= count || !CODOL_WeaponBitsOwned(ps, (unsigned)idx)) {
        idx = 0;
        for (i = 1; i < count; ++i) {
            const struct WeaponDef *def;
            if (!CODOL_WeaponBitsOwned(ps, (unsigned)i))
                continue;
            def = BG_GetWeaponDef(i);
            if (def && def->szInternalName && !Q_stricmp(def->szInternalName, name)) {
                idx = i;
                break;
            }
        }
    }
    if (idx <= 0) {
        Scr_AddBool(0);
        return;
    }
    b->heldWeapon = (unsigned)idx;
    g_botai[ref.entnum].weapon = idx;
    Scr_AddBool(1);
}

/* <bot> botStop(): clear scripted movement and held actions for this bot. */
static void bot_stop(scr_entref_t ref)
{
    if (ref.classnum || ref.entnum >= MAX_CLIENTS) {
        Scr_ObjectError("not a player");
        return;
    }
    if (!g_entities[ref.entnum].r.inuse || !g_entities[ref.entnum].client ||
        svs.clients[ref.entnum].netchan.remoteAddress.type != NA_BOT) {
        Scr_ObjectError("player is not a bot");
        return;
    }
    memset(&script_ctrl[ref.entnum], 0, sizeof(script_ctrl[ref.entnum]));
    memset(&scripted_press[ref.entnum], 0, sizeof(scripted_press[ref.entnum]));
}

void CODOL_RegisterBotMethods(void)
{
    botDifficultiesReady=0;botDifficultyRetryTime=0;
    fov=Cvar_RegisterFloat("sv_botFov",0,0,360,0,"Bot sight cone, full angle in degrees; 0 = per difficulty (130/170/200/320, BO2's cones)");
    closeDistance=Cvar_RegisterFloat("sv_botCloseDistance",256,0,4096,0,"Bot close threat retention distance");
    hearing=Cvar_RegisterFloat("sv_botHearing",1,0,4,0,"Bot hearing range scale for footsteps and gunfire (0 = deaf)");
    turnSpeed=Cvar_RegisterFloat("sv_botTurnSpeed",1,0.1f,5,0,"Bot view turn speed scale (gap closed per frame, rate caps and ramp)");
    viewModel=Cvar_RegisterInt("sv_botViewModel",1,0,1,0,"Bot view turning: 1 = spring-damped controller, 0 = older per-frame fraction model");
    viewLog=Cvar_RegisterInt("sv_botViewLog",0,0,64,0,"Print this bot slot + 1's view angles every command (0 = off); for measuring turn smoothness");
    recoil=Cvar_RegisterFloat("sv_botRecoil",1,0,4,0,"Bot view recoil scale (weapon view kick a human client applies to itself; 0 = none)");
    cover=Cvar_RegisterFloat("sv_botCover",1,0,1,0,"Bots flee or take cover when hurt, low on ammo or faced squarely (0 = off)");
    difficulty=Cvar_RegisterEnum("sv_botDifficulty",botDifficultyNames,1,0,
        "Training bot difficulty: recruit, regular, hardened, or veteran (exact 1.1.1.13 table)");
    CODOL_RegisterBotLoadoutMethods();
    R1XO_BotSpatialRegister();
    Scr_AddFunction("loadbotwaypoints",load_graph,0);
    Scr_AddMethod("enablecombatbot",enable,0);
    Scr_AddMethod("setscriptgoal",set_goal,0);Scr_AddMethod("clearscriptgoal",clear_goal,0);Scr_AddMethod("hasscriptgoal",has_goal,0);
    Scr_AddMethod("setscriptenemy",set_enemy,0);Scr_AddMethod("clearscriptenemy",clear_script_enemy,0);Scr_AddMethod("pressusebutton",press_use,0);
    Scr_AddMethod("codol_botpressbuttons",press_buttons,0);
    Scr_AddMethod("codol_botselectweapon",bot_select_weapon,0);
    Scr_AddMethod("codol_botrewardthrow",bot_reward_throw,0);
    Scr_AddMethod("codol_botknownenemy",known_enemy,0);
    Scr_AddMethod("codol_botpatrolgoal",bot_patrol_goal,0);
    Scr_AddMethod("codol_botcovergoal",bot_cover_goal,0);
    Scr_AddMethod("codol_botusegoal",bot_use_goal,0);
    Scr_AddMethod("codol_botholdfire",bot_hold_fire,0);
    Scr_AddMethod("codol_deathgates",death_gates,0);
    Scr_AddMethod("codol_dumpownedammo",dump_owned_ammo,0);
    /* IW4x / Bot Warfare GSC usercmd bot control surface */
    Scr_AddMethod("isbot",bot_is_bot,0);
    Scr_AddMethod("botmovement",bot_movement,0);
    Scr_AddMethod("botaction",bot_action,0);
    Scr_AddMethod("botweapon",bot_weapon,0);
    Scr_AddMethod("botstop",bot_stop,0);
}
