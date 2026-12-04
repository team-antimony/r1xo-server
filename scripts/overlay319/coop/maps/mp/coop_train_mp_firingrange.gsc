// coop_train_mp_firingrange -- coop level script (playlist spelling).
// SPDX-License-Identifier: AGPL-3.0-or-later
//
// The PLAYLIST spelling of the level (the session zone the lobby names in
// codol_sessionMap).  See maps/mp/mp_firingrange.gsc in this folder for why
// both spellings exist and what is deliberately left out.  The vision ships in
// this spelling's own zone (vision/coop_train_mp_firingrange.vision, measured).

main()
{
	maps\mp\gametypes\_coopmode::levelMain( "coop_train_mp_firingrange" );
}
