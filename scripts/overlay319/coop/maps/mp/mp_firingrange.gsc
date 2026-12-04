// mp_firingrange -- coop level script (base spelling).  SPDX-License-Identifier: AGPL-3.0-or-later
//
// GScr_LoadScripts asks the engine for exactly one module, maps/mp/<mapname>,
// for every asset category (src/scr_vm_main.c), and the per-category source
// root makes this file coop's rather than multiplayer's
// (src/codol/script/codol_script_source.c).  A coop match has two names for
// the same level: the PLAYLIST name (coop_train_mp_firingrange) and the BASE
// level name (mp_firingrange) the lobby puts on the wire; both spellings are
// carried and do the identical work.
//
// DELIBERATELY NOT HERE:
//
//  * maps\mp\_load::main().  The multiplayer level loader; naming it compiles
//    the whole multiplayer script chain into a coop match.  Its jobs coop
//    needs (vision set, level.isSP) are done by _coopmode::levelMain().
//
//  * maps\mp\mp_firingrange_fx::main().  The effects module exists only as a
//    rawfile inside the zone, and whether Scr_ReadFile reaches CoDOL zone
//    rawfiles is unproven -- a wrong file::function reference is a fatal load
//    error, not a missing effect.  Effects are follow-on.
//
//  * maps\mp\_compass::setupMiniMap.  _compass is a multiplayer module.
//
// The vision name is the session zone's (vision/coop_train_mp_firingrange.vision,
// measured in coop_train_mp_firingrange.ff); the base zone ships no vision of
// its own for this map.  A VisionSetNaked of an unloaded vision is harmless,
// so this stays correct even if the session zone changes.

main()
{
	maps\mp\gametypes\_coopmode::levelMain( "coop_train_mp_firingrange" );
}
