// r1-server: script side of the host commands.
//
// endgame (server console or rcon) sets r1_endgame; this ends the match the way a host's "end game" menu choice
// does in IW4 (forceEnd: the leading team or player wins, the usual end-of-game sequence follows) and clears it.
//
// IW4M-Admin's Game Interface is started by the server itself when its three scripts are present
// (scripts/_integration_base.gsc and _integration_shared.gsc from IW4M-Admin, _integration_r1xo.gsc from here):
// see tools/iw4madmin/README.md.

init()
{
	setDvar( "r1_endgame", "0" );
	level thread watchEndGame();
}

// The game plays a final killcam only for the kill that ends the match (attacker.finalKill in _damage.gsc), so a
// match the host ends had none. The 3.19 overlay's _damage.gsc keeps the last killcam-able kill in
// level.r1_lastKill; replay it the same way (doFinalKillcam waits for round_end_finished) when it is recent enough
// for the killcam archive. Without the overlay (QA servers) level.r1_lastKill is never set and nothing changes.
finalKillcamForEnd()
{
	if ( !isDefined( level.r1_lastKill ) || level.showingFinalKillcam || isDefined( level.nukeDetonated ) )
		return;
	k = level.r1_lastKill;
	if ( getTime() - k.time > 15000 || !isDefined( k.victim ) || !isDefined( k.attacker ) )
		return;
	codolPrintLn( "r1 admin: final killcam of the last kill before the end" );
	level thread maps\mp\gametypes\_damage::doFinalKillcam( 5.0, k.victim, k.attacker, k.attackerNum, k.killcamentityindex,
		k.killcamentitystarttime, k.sWeapon, k.deathTimeOffset, k.psOffsetTime );
}

watchEndGame()
{
	level endon( "game_ended" );
	for ( ;; )
	{
		wait 0.25;
		if ( getDvar( "r1_endgame" ) != "1" )
			continue;
		setDvar( "r1_endgame", "0" );
		if ( level.gameEnded )
			return;
		codolPrintLn( "r1 admin: endgame requested, ending the match" );
		finalKillcamForEnd();
		level thread maps\mp\gametypes\_gamelogic::forceEnd();
		return;
	}
}
