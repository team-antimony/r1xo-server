// r1-server: start of its own game scripts.
//
// The server runs init() on every map load and restart, right after the gametype's own start-up
// (R1_StartupGameType in src/scr_vm_main.c), so nothing in the game's scripts has to call it. Precaching is still
// allowed here. Scripts in this folder (scripts/r1xo, cvar codol_scriptR1Path) are read when no other script root has
// a file of the same name: copy one into your own script root to change it.

init()
{
	if ( isDefined( level.r1MainStarted ) )
		return;
	level.r1MainStarted = true;

	maps\mp\gametypes\_r1xo_trophy::init();	// deploy and run the trophy system
	maps\mp\gametypes\_r1xo_admin::init();	// the endgame host command
	maps\mp\gametypes\_r1xo_motd::init();	// first-spawn sv_motd / g_motd display
	maps\mp\gametypes\_r1xo_score_bar319::init();
	maps\mp\gametypes\_r1xo_dwarf_pads319::init();
	maps\mp\gametypes\_r1xo_melee_slot319::init();
	level thread retireObjectivePointsAtGameEnd();
}

// 164 native _objpoints::retireAtGameEnd: objective waypoints include team HUD
// elements that are not owned by a player's freeGameplayHudElems(), so they
// stay on screen after the match ends. Hide them once the level is over.
retireObjectivePointsAtGameEnd()
{
	level waittill( "game_ended" );
	if ( !isDefined( level.objPointNames ) )
		return;

	for ( index = 0; index < level.objPointNames.size; index++ )
	{
		objPoint = maps\mp\gametypes\_objpoints::getObjPointByIndex( index );
		if ( !isDefined( objPoint ) )
			continue;
		objPoint notify( "stop_flashing_thread" );
		objPoint.isFlashing = false;
		objPoint.isShown = false;
		objPoint.baseAlpha = 0;
		objPoint fadeOverTime( 0.05 );
		objPoint.alpha = 0;
		objPoint ClearTargetEnt();
	}
}
