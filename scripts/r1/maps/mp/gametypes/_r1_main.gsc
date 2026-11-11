// r1-server: start of its own game scripts.
//
// The server runs init() on every map load and restart, right after the gametype's own start-up
// (R1_StartupGameType in src/scr_vm_main.c), so nothing in the game's scripts has to call it. Precaching is still
// allowed here. Scripts in this folder (scripts/r1, cvar codol_scriptR1Path) are read when no other script root has
// a file of the same name: copy one into your own script root to change it.

init()
{
	if ( isDefined( level.r1MainStarted ) )
		return;
	level.r1MainStarted = true;

	maps\mp\gametypes\_r1_trophy::init();	// deploy and run the trophy system
	maps\mp\gametypes\_r1_admin::init();	// the endgame host command
}
