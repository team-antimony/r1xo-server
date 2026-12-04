// coop -- the co-op rules script.  SPDX-License-Identifier: AGPL-3.0-or-later
//
// This is the script name the client contracts for: mp_playlists carries
// `gametype coop` / `script coop` with no `teambased` line, code_post_gfx_mp's
// maps/mp/gametypes/_gametypes.txt lists `coop`, and mp/basemaps.arena gives
// every coop_* entry gametype "coop".  Without this file
// GScr_LoadGameTypeScript cannot find maps/mp/gametypes/coop and the coop
// category's policy (src/scr_vm_main.c, codol_gametype_policy) aborts the level
// instead of silently compiling a multiplayer gametype against coop zones.
//
// SCOPE.  Boot chain and per-player basics for the Build164 warehouse firing
// range (coop_train_mp_firingrange): load, publish a gamestate, place a player
// at the level's own Spec Ops start, arm him from the mission's weapon table,
// keep him alive.  The course, timer and scoring layer is the follow-on.

main()
{
	maps\mp\gametypes\_callbacksetup::SetupCallbacks();
	maps\mp\gametypes\_coopmode::init();
}
