// Clean-room Tower Defence (td) gametype entrypoint for r1xo-server 3.19.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include common_scripts\utility;
#include maps\mp\_utility;

main()
{
	if ( getDvar( "mapname" ) == "mp_background" )
		return;

	maps\mp\gametypes\_globallogic::init();
	maps\mp\gametypes\_callbacksetup::SetupCallbacks();
	maps\mp\gametypes\_globallogic::SetupCallbacks();

	registerTimeLimitDvar( level.gameType, 0, 0, 1440 );
	registerScoreLimitDvar( level.gameType, 0, 0, 50000 );
	registerRoundLimitDvar( level.gameType, 1, 0, 10 );
	registerWinLimitDvar( level.gameType, 1, 0, 10 );
	registerNumLivesDvar( level.gameType, 0, 0, 10 );
	registerHalfTimeDvar( level.gameType, 0, 0, 1 );

	level.teamBased = true;
	level.onStartGameType = maps\mp\gametypes\_r1xo_td319::onStartGameType;
	level.getSpawnPoint = maps\mp\gametypes\_r1xo_td319::getSpawnPoint;
	level.onPlayerKilled = maps\mp\gametypes\_r1xo_td319::onPlayerKilled;
	level.onTimeLimit = maps\mp\gametypes\_r1xo_td319::onTimeLimit;

	game[ "dialog" ][ "gametype" ] = "tm_death";
}
