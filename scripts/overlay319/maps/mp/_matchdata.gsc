// Clean-room multiplayer match telemetry recorder.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	if ( !isDefined( game[ "gamestarted" ] ) )
	{
		setMatchDataDef( "mp/matchdata.def" );
		setMatchData( "map", level.script );
		setMatchData( "gametype", level.gametype );
		setMatchData( "buildVersion", getBuildVersion() );
		setMatchData( "buildNumber", getBuildNumber() );
		setMatchData( "dateTime", getSystemTime() );
	}

	level.MaxLives = 250;
	level.MaxNameLength = 21;
	level.MaxEvents = 150;
	level.MaxKillstreaks = 125;
	level.MaxLogClients = 128;
	level.matchData = [];
}

logPlayerLife( lifeId )
{
}

logPlayerDeath( lifeId, attacker, iDamage, sMeansOfDeath, sWeapon, sPrimaryWeapon, sHitLoc )
{
}

logKillEvent( lifeId, event )
{
}

logKillstreakEvent( event, position )
{
}

logGameEvent( event, position )
{
}

logMultiKill( lifeId, multikillCount )
{
}
