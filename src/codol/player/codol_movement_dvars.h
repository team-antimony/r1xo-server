/* iw4x movement dvars (bg_bounces and friends) for the native C1 pmove.
 * SPDX-License-Identifier: AGPL-3.0-or-later
 *
 * Same names, values and meaning as iw4x's PlayerMovement. The server is the
 * authority, so every client is sent the values (`s <name> "<value>"`) once
 * per connection and again whenever one changes; r1-mod's movement.c applies
 * the same rules to the QA client's prediction. */
#ifndef CODOL_MOVEMENT_DVARS_H
#define CODOL_MOVEMENT_DVARS_H

#ifdef __cplusplus
extern "C" {
#endif

struct gentity_s;

/* G_RegisterCvars */
void CODOL_RegisterMovementDvars(void);

/* ClientEndFrame, beside CODOL_UpdateLookAtEntity: sends the values to a
 * client that has not seen the current ones. */
void CODOL_UpdateMovementDvars(unsigned client);
/* client slot reset (codol_game.c) */
void CODOL_ResetMovementDvarsClient(unsigned client);

/* PM_StepSlideMove: reject a down trace that hit a non-walkable surface?
 * Stock: jump steps never land on one, other steps only when normal.z >= 0.3.
 * bg_bounces lets jump steps land like other steps; with bg_bouncesAllAngles 2
 * any slope is taken. */
int CODOL_MovementRejectStep(int jump_step, float normal_z);
/* PM_ProjectVelocity projects even when that would keep or raise the speed
 * along an upward slope (bg_bouncesAllAngles) */
int CODOL_MovementForceProjection(void);
/* Jump_ApplySlowdown keeps the jump state (bg_bounces 2, double bounces) */
int CODOL_MovementKeepJumpState(void);
/* Jump_Check: a jump held since the last command jumps again (bg_bunnyHopAuto) */
int CODOL_MovementAutoHop(void);
/* PM_CrashLand leaves the velocity alone (bg_disableLandingSlowdown) */
int CODOL_MovementNoLandingSlowdown(void);
/* PM_CmdScaleForStance crouch / prone scales (player_duckedSpeedScale,
 * player_proneSpeedScale; stock 0.65 / 0.15) */
float CODOL_MovementDuckedScale(void);
float CODOL_MovementProneScale(void);
/* noclip / ufo move scales (cg_noclip_scaler, cg_ufo_scaler; stock 3 / 6) */
float CODOL_MovementNoclipScale(void);
float CODOL_MovementUfoScale(void);
/* PM_CheckLadder: every surface is a ladder (bg_climbAnything) */
int CODOL_MovementClimbAnything(void);
/* bg_elevators (iw4x): 0 off (C1/QA: the ground trace after leaving a solid must not start solid either),
 * 1 normal (IW4: that second check is skipped), 2 easy (the first one too, and stance changes ignore headroom) */
int CODOL_MovementElevators(void);
/* SV_ClipMoveToEntity: players moving through each other (bg_playerCollision
 * 0). Only for a client's movement trace (passEntityNum a client, mask with
 * CONTENTS_PLAYERCLIP) against another client, never for shots. */
int CODOL_MovementSkipPlayerClip(int pass_entity, int touch_entity, int contentmask);
/* StuckInClient: overlapping players are pushed apart (bg_playerEjection) */
void CODOL_MovementEjectPlayer(struct gentity_s *self);
/* PM_UpdateSprint / PM_GetSprintLeft: sprint never expires (player_sprintUnlimited) */
int CODOL_MovementSprintUnlimited(void);
/* Weapon_RocketLauncher_Fire: velocity scale along the shot for the shooter,
 * 0 for none (bg_rocketJump, bg_rocketJumpScale; exclusive launchers such as
 * killstreak weapons never push) */
float CODOL_RocketJumpKick(unsigned weapon);

#ifdef __cplusplus
}
#endif
#endif
