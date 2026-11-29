#ifdef CODOL_SERVER
/* Steering for sidewinder-guided missiles that have no acceleration time (every 3.19 homing weapon: Stinger, AT4,
 * the SAM turret's TOW, the Harrier's rockets, the Missile Drone).
 *
 * The retained MissileTrajectory steers a guided missile only on its integrating trajectory (trType 1), which assumes a
 * thrust phase (timeToAccelerate > 0) that holds the missile's speed along its heading while it turns. These weapons
 * have none (timeToAccelerate 0), and there the retained branch bleeds the horizontal speed away: the Missile Drone
 * climbed straight up and hovered. G_FireRocket therefore leaves such a missile on TR_LINEAR (see _g_missile.asm) and
 * this hook, called from MissileTrajectory right after CODOL_RemoteMissileTrajectory, steers it: from projIgnitionDelay on,
 * the velocity direction turns toward the target (the entity's position plus the missile's target offset, or the CoDOL
 * point target) by at most maxSteeringAccel (units per second squared, as lateral acceleration) per second, and the speed
 * is unchanged. The linear trajectory is re-anchored every frame the way CODOL_RemoteMissileTrajectory does for a remote
 * missile (trBase at the current position, trTime at level.time), so the evaluator, tracing and the snapshot writer
 * see an ordinary linear trajectory that changes direction between frames. Returns 1 with the frame's position in out.
 */
#include "scr_vm_functions.h"
#include "bg_public.h"
#include "xassets/weapondef.h"
#include "g_shared.h"
#include "entity.h"
#include "q_math.h"
#include <math.h>
extern "C" {
#include "codol_weapon_lock.h"
}

static int s_lastAnchor[ENTITYNUM_WORLD];
static int s_launchTime[ENTITYNUM_WORLD];

extern "C" int CODOL_GuidedMissileTrajectory(gentity_t *missile, vec3_t out)
{
    const WeaponDef *def;
    unsigned number;
    vec3_t position, target, want, current, steered, velocity, angles;
    float speed, dt, maxTurn, dot, angle;
    int elapsed;

    if(!missile || !out || missile->s.eType != ET_MISSILE) return 0;
    number = (unsigned)missile->s.number;
    if(number >= ENTITYNUM_WORLD || missile->s.lerp.pos.trType != TR_LINEAR) return 0;

    def = BG_GetWeaponDef(missile->s.weapon);
    if(!def || def->guidedMissileType != MISSILE_GUIDANCE_SIDEWINDER || def->timeToAccelerate > 0.0f ||
       def->maxSteeringAccel <= 0.0f)
        return 0;

    /* A trajectory this function did not anchor is a new missile (or its first frame): trTime is its launch. */
    if(missile->s.lerp.pos.trTime != s_lastAnchor[number]) s_launchTime[number] = missile->s.lerp.pos.trTime;
    if(level.time - s_launchTime[number] < def->projIgnitionDelay) return 0;

    if(codol_missile_position_active[number]) {
        VectorCopy(codol_missile_positions[number], target);
    } else {
        gentity_t *aim = missile->missileTargetEnt.isDefined() ? missile->missileTargetEnt.ent() : NULL;
        if(!aim || !aim->r.inuse) return 0;
        VectorAdd(aim->r.currentOrigin, missile->missile.targetOffset, target);
    }

    elapsed = level.time - missile->s.lerp.pos.trTime;
    if(elapsed < 1) elapsed = 1;
    dt = (float)elapsed * 0.001f;
    VectorMA(missile->s.lerp.pos.trBase, dt, missile->s.lerp.pos.trDelta, position);

    VectorCopy(missile->s.lerp.pos.trDelta, velocity);
    speed = VectorLength(velocity);
    if(speed < 1.0f) return 0;
    VectorScale(velocity, 1.0f / speed, current);

    VectorSubtract(target, position, want);
    if(VectorNormalize(want) < 1.0f) return 0;

    if(elapsed > 100) elapsed = 100;
    maxTurn = def->maxSteeringAccel * ((float)elapsed * 0.001f) / speed;
    dot = DotProduct(current, want);
    if(dot > 1.0f) dot = 1.0f;
    if(dot < -1.0f) dot = -1.0f;
    angle = acosf(dot);
    if(angle <= maxTurn || angle < 1e-4f) {
        VectorCopy(want, steered);
    } else {
        /* Rotate current toward want by maxTurn in their common plane. */
        float t = maxTurn / angle;
        float s0 = sinf((1.0f - t) * angle) / sinf(angle);
        float s1 = sinf(t * angle) / sinf(angle);
        steered[0] = current[0] * s0 + want[0] * s1;
        steered[1] = current[1] * s0 + want[1] * s1;
        steered[2] = current[2] * s0 + want[2] * s1;
        VectorNormalize(steered);
    }
    VectorScale(steered, speed, velocity);
    vectoangles(steered, angles);

    VectorCopy(position, missile->s.lerp.pos.trBase);
    VectorCopy(velocity, missile->s.lerp.pos.trDelta);
    missile->s.lerp.pos.trTime = level.time;
    s_lastAnchor[number] = level.time;
    VectorCopy(angles, missile->s.lerp.apos.trBase);
    VectorCopy(angles, missile->r.currentAngles);

    VectorCopy(position, out);
    return 1;
}
#endif
