// r1-server: script side of the host commands.
//
// endgame (server console or rcon) sets r1_endgame; this ends the match the way a host's "end game" menu choice
// does in IW4 (forceEnd: the leading team or player wins, the usual end-of-game sequence follows) and clears it.
//
// IW4M-Admin's Game Interface is started by the server itself when its three scripts are present
// (scripts/_integration_base.gsc and _integration_shared.gsc from IW4M-Admin, _integration_r1.gsc from here):
// see tools/iw4madmin/README.md.

init()
{
	setDvar( "r1_endgame", "0" );
	level thread watchEndGame();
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
		level thread maps\mp\gametypes\_gamelogic::forceEnd();
		return;
	}
}
