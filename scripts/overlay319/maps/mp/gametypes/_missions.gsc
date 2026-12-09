// Clean-room 3.19 multiplayer challenge hook module.
// Replaces the 1.1.1.13 IW4 _missions.gsc that loaded 57 legacy mp/challenges/*.csv
// tables and triggered 599 developer asserts on 3.19 maps.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	level.challengeInfo = [];
	level.missionCallbacks = [];
	level thread onPlayerConnect();
}

onPlayerConnect()
{
	for ( ;; )
	{
		level waittill( "connected", player );
		if ( !isDefined( player.pers[ "postGameChallenges" ] ) )
			player.pers[ "postGameChallenges" ] = 0;
	}
}

buildChallegeInfo()
{
	if ( !isDefined( level.challengeInfo ) )
		level.challengeInfo = [];
}

ch_getState( refString )
{
	return 0;
}

updateChallenges()
{
	self.challengeData = [];
}

completeAllChallenges()
{
}

processChallenge( baseName, progressInc, forceSetProgress )
{
}

genericChallenge( challengeType, value )
{
}

healthRegenerated()
{
}

lastManSD()
{
}

playerAssist()
{
}

playerDamaged( eInflictor, attacker, iDamage, sMeansOfDeath, sWeapon, sHitLoc )
{
}

playerKilled( eInflictor, attacker, iDamage, sMeansOfDeath, sWeapon, sPrimaryWeapon, sHitLoc, modifiers )
{
}

playerSpawned()
{
}

roundBegin()
{
}

roundEnd( winner )
{
}

useHardpoint( hardpointType )
{
}

vehicleKilled( owner, vehicle, eInflictor, attacker, iDamage, sMeansOfDeath, sWeapon )
{
}
